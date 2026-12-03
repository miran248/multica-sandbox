/**
 * project-memory — add the repository's curated memory as one prompt section,
 * and keep the root graph for the run.
 *
 * Two jobs, and the kill switch separates them.
 *
 * At run start, `inject.sh` beside this file resolves the repository from a
 * checkout under the run's working directory, prints the section (spec 0004,
 * D2) and stamps the revision it read onto the ticket the launcher resolved.
 * This file runs it, puts the output into
 * `systemPromptOptions.sections["project-memory"]` and relays its diagnostics.
 * A section rather than a forced system prompt: Pi diffs sections, so an
 * unchanged memory is not a cache miss. No section, one line in the run log,
 * and the run completes: injection never fails a run.
 *
 * The second job is the root graph (spec 0004, D9 and D10), and it is not part
 * of the store. `bin/memory roots` opens a run's evidence file beside its
 * session file, appends one line per fetched source as it lands, writes the
 * status the run claims at the end, and folds all of it into the root document
 * the run belongs to. Evidence is appended at the moment it exists rather than
 * announced at the end, because the end is exactly what does not happen to a
 * run that is torn down; a local write also cannot fail expensively.
 *
 * `MULTICA_MEMORY_DISABLE=1` turns off injection and nothing else: the graph
 * still records the same roots, artifacts and classifications, and only the
 * revision column reads `unstamped`, because injection is what reads a
 * revision (spec 0004, D12). That is the whole point of the switch being the
 * off arm of a comparison.
 *
 * Two event shapes here are easy to get wrong, so both are commented where they
 * are used: `tool_execution_end` carries no `args` — only
 * `tool_execution_start` does — and `session_shutdown` fires for a replaced or
 * forked session as well as for a quit.
 */
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const TIMEOUT_MS = 10_000;
const EVIDENCE_TIMEOUT_MS = 2_500;
const ROOTS_TIMEOUT_MS = 5_000;
const SECTION = "project-memory";
const DISABLED = "1";

/** The one line `inject.sh` prints when it read a revision. A contract. */
const REVISION_LINE = /^project-memory: read revision (\S+)\s*$/m;

/** A fetch-shaped tool fetched its URL; a path tool wrote a file. */
const FETCH_TOOL = /fetch/i;
const PATH_TOOLS = new Set(["write", "edit"]);

/**
 * The script sits beside this file in the agent directory, which the entrypoint
 * mounts and points `~/.pi` at. SBX_AGENT_DIR is the overlay's own name for it;
 * HOME/.pi is the symlink the entrypoint makes.
 */
function agentDir(): string | undefined {
	const dir = process.env.SBX_AGENT_DIR;
	if (dir) return dir;
	const home = process.env.HOME;
	if (home) return `${home}/.pi`;
	return undefined;
}

function scriptPath(): string | undefined {
	const dir = agentDir();
	return dir ? `${dir}/agent/extensions/project-memory/inject.sh` : undefined;
}

/** The memory command, seeded into every seat's agent dir by the image. */
function memoryPath(): string | undefined {
	const dir = agentDir();
	return dir ? `${dir}/agent/bin/memory` : undefined;
}

function log(line: string): void {
	// stderr is the run log: stdout is the RPC/JSON protocol in those modes.
	console.error(line);
}

function logEachLine(text: string | undefined): void {
	for (const line of (text ?? "").split("\n")) {
		const trimmed = line.trim();
		if (trimmed) log(trimmed);
	}
}

function reason(error: unknown): string {
	return error instanceof Error ? error.message : String(error);
}

/** The URLs a fetch tool was asked for, and the path a write tool produced. */
function artifactsOf(
	toolName: string | undefined,
	input: unknown,
): Array<{ kind: "url" | "path"; value: string }> {
	const name = toolName ?? "";
	const args = (input ?? {}) as Record<string, unknown>;
	if (FETCH_TOOL.test(name)) {
		const urls: string[] = [];
		if (typeof args.url === "string") urls.push(args.url);
		if (Array.isArray(args.urls)) {
			for (const url of args.urls) if (typeof url === "string") urls.push(url);
		}
		return urls.filter((url) => url !== "").map((url) => ({ kind: "url" as const, value: url }));
	}
	if (PATH_TOOLS.has(name) && typeof args.path === "string" && args.path !== "") {
		return [{ kind: "path" as const, value: args.path }];
	}
	return [];
}

export default function projectMemory(pi: ExtensionAPI): void {
	let evidence: string | undefined;
	let finished = false;
	let dirty = false;
	/** Set by `agent_settled`, read when the session ends. */
	let aborted = false;
	/**
	 * What a call fetched, computed while the arguments are still available.
	 * `tool_execution_end` carries the result and no arguments, so this map is
	 * the only place an artifact can be read from; a call that never ends is
	 * left behind rather than dropped, and a process that dies takes it with it.
	 */
	const artifactsByCall = new Map<string, Array<{ kind: "url" | "path"; value: string }>>();

	/**
	 * Run one `memory roots` subcommand. The command's own subcommand — `roots` —
	 * is named on this line and nowhere else: a caller passes only the verb, so
	 * the one place that can drop it is here. It was once dropped, and every call
	 * exited 2 on `unknown command: begin`.
	 */
	async function roots(verb: string, args: string[], timeout: number) {
		const binary = memoryPath();
		if (!binary) return undefined;
		try {
			// `/bin/sh` rather than the binary directly: the command is a POSIX
			// shell script whose execute bit an unpacked agent dir may not carry.
			return await pi.exec("/bin/sh", [binary, "roots", verb, ...args], { timeout });
		} catch (error) {
			log(`project-memory: roots ${verb} failed (${reason(error)}); the run continues`);
			return undefined;
		}
	}

	/**
	 * Open this run's evidence file. Runs whether or not injection is on: the
	 * graph is not the store (spec 0004, D12), and a kill-switch arm that dropped
	 * its roots would not be a control for memory.
	 *
	 * The run id is the session id Pi hands us, not what the file will be called:
	 * this runs from `before_agent_start`, before the session header is written,
	 * so a `begin` left to read the header keyed the row by the file name — a
	 * sub-agent's `session` colliding with its parent's.
	 */
	async function beginRun(
		sessionFile: string | undefined,
		sessionId: string | undefined,
		revision: string | undefined,
	) {
		const args: string[] = [];
		if (sessionFile) args.push("--session", sessionFile);
		if (sessionId) args.push("--run", sessionId);
		if (revision) args.push("--revision", revision);
		const result = await roots("begin", args, ROOTS_TIMEOUT_MS);
		if (!result || result.killed || result.code !== 0) {
			logEachLine(result?.stderr);
			if (!result?.stderr?.trim()) {
				log("project-memory: no evidence file was opened; the run's root will not see it");
			}
			return undefined;
		}
		const lines = (result.stdout ?? "").trim().split("\n").filter((line) => line !== "");
		return lines.pop();
	}

	/** Publish what the run has so far. Idempotent, so repeating it is cheap. */
	async function fold() {
		if (!evidence) return;
		dirty = false;
		const result = await roots("fold", ["--evidence", evidence], ROOTS_TIMEOUT_MS);
		if (!result) return;
		logEachLine(result.stderr);
		logEachLine(result.stdout);
	}

	pi.on("before_agent_start", async (event, ctx) => {
		const { sections } = event.systemPromptOptions;
		delete sections[SECTION];

		const sessionFile = ctx.sessionManager.getSessionFile() ?? undefined;
		const sessionId = ctx.sessionManager.getSessionId() ?? undefined;
		let revision: string | undefined;

		if (process.env.MULTICA_MEMORY_DISABLE !== DISABLED) {
			const script = scriptPath();
			if (!script) {
				log("project-memory: cannot locate inject.sh; no memory injected");
			} else {
				const cwd = event.systemPromptOptions.cwd ?? ctx.cwd;
				let result: Awaited<ReturnType<typeof pi.exec>> | undefined;
				try {
					result = await pi.exec("/bin/sh", [script, cwd], { timeout: TIMEOUT_MS });
				} catch (error) {
					log(`project-memory: injection failed (${reason(error)}); no memory injected`);
				}
				if (result) {
					logEachLine(result.stderr);
					revision = REVISION_LINE.exec(result.stderr ?? "")?.[1];
					if (result.killed) {
						if (!result.stderr?.trim()) {
							log(
								`project-memory: injection timed out after ${TIMEOUT_MS} ms; no memory injected`,
							);
						}
					} else if (result.code !== 0) {
						if (!result.stderr?.trim()) {
							log(`project-memory: inject.sh exited ${result.code}; no memory injected`);
						}
					} else {
						const text = (result.stdout ?? "").trim();
						if (text) sections[SECTION] = text;
					}
				}
			}
		}

		// A resumed session starts again without a new run: keep the evidence file
		// this session already opened, and the revision stays what that read was.
		if (evidence) return;
		evidence = await beginRun(sessionFile, sessionId, revision);
		dirty = evidence !== undefined;
		aborted = false;
	});

	// The arguments are here and nowhere later: `tool_execution_end` carries the
	// result, the name and whether it failed, but not the input.
	pi.on("tool_execution_start", async (event) => {
		if (!evidence) return;
		const artifacts = artifactsOf(event.toolName, event.args);
		if (artifacts.length > 0) artifactsByCall.set(event.toolCallId, artifacts);
	});

	// Every finalized call, so a fetch that landed is recorded even if the next
	// thing that happens is the sandbox disappearing.
	pi.on("tool_execution_end", async (event) => {
		const artifacts = artifactsByCall.get(event.toolCallId) ?? [];
		artifactsByCall.delete(event.toolCallId);
		if (!evidence || event.isError) return;
		for (const artifact of artifacts) {
			const result = await roots(
				"artifact",
				[
					"--evidence",
					evidence,
					"--kind",
					artifact.kind,
					"--value",
					artifact.value,
					"--what",
					event.toolName ?? "unrecorded",
				],
				EVIDENCE_TIMEOUT_MS,
			);
			if (result && !result.killed && result.code === 0) dirty = true;
			else logEachLine(result?.stderr);
		}
	});

	// A settled turn publishes what it gathered, so a root is current without
	// waiting for the sweep. Nothing is published when nothing was gathered.
	pi.on("agent_settled", async (event) => {
		aborted = event.aborted;
		if (dirty) await fold();
	});

	// The end of the session: the status the run claims for itself, then the
	// fold that carries it. A run that never gets here leaves the status to the
	// sweep, which classifies it from the transcript — and never restarts it.
	//
	// Only a quit is the end of the run: `new`, `resume`, `fork` and `reload`
	// replace the session under a live run, and an aborted run ended because
	// something stopped it — a status written there would be `completed` for a
	// run nobody finished. Not writing one is not losing it: the transcript is
	// still there and the sweep classifies it.
	pi.on("session_shutdown", async (event) => {
		if (!evidence) return;
		if (!finished && event.reason === "quit" && !aborted) {
			finished = true;
			const result = await roots(
				"finish",
				["--evidence", evidence, "--status", "completed"],
				ROOTS_TIMEOUT_MS,
			);
			if (!result || result.killed || result.code !== 0) logEachLine(result?.stderr);
		}
		await fold();
	});
}
