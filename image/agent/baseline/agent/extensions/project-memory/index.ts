/**
 * project-memory — add the repository's curated memory as one prompt section.
 *
 * Runs at every seat's run start. `inject.sh` beside this file resolves the
 * repository from a checkout under the run's working directory, prints the
 * section (spec 0004, D2) and stamps the revision it read onto the ticket the
 * launcher resolved; this file only runs it, puts the output into
 * `systemPromptOptions.sections["project-memory"]` and relays its one
 * diagnostic line. A section rather than a forced system prompt: Pi diffs
 * sections, so an unchanged memory is not a cache miss.
 *
 * No section, one line in the run log, and the run completes: injection never
 * fails a run. `MULTICA_MEMORY_DISABLE=1` returns before anything is read, so
 * the off arm of a comparison differs in exactly one observable.
 */
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const TIMEOUT_MS = 10_000;
const SECTION = "project-memory";
const DISABLED = "1";

/**
 * The script sits beside this file in the agent directory, which the entrypoint
 * mounts and points `~/.pi` at. SBX_AGENT_DIR is the overlay's own name for it;
 * HOME/.pi is the symlink the entrypoint makes.
 */
function scriptPath(): string | undefined {
	const agentDir = process.env.SBX_AGENT_DIR;
	if (agentDir) return `${agentDir}/agent/extensions/project-memory/inject.sh`;
	const home = process.env.HOME;
	if (home) return `${home}/.pi/agent/extensions/project-memory/inject.sh`;
	return undefined;
}

function log(line: string): void {
	// stderr is the run log: stdout is the RPC/JSON protocol in those modes.
	console.error(line);
}

function logEachLine(stderr: string | undefined): void {
	for (const line of (stderr ?? "").split("\n")) {
		const text = line.trim();
		if (text) log(text);
	}
}

export default function projectMemory(pi: ExtensionAPI): void {
	pi.on("before_agent_start", async (event, ctx) => {
		const { sections } = event.systemPromptOptions;
		delete sections[SECTION];

		if (process.env.MULTICA_MEMORY_DISABLE === DISABLED) return;

		const script = scriptPath();
		if (!script) {
			log("project-memory: cannot locate inject.sh; no memory injected");
			return;
		}

		const cwd = event.systemPromptOptions.cwd ?? ctx.cwd;
		let result: Awaited<ReturnType<typeof pi.exec>>;
		try {
			result = await pi.exec("/bin/sh", [script, cwd], { timeout: TIMEOUT_MS });
		} catch (error) {
			const reason = error instanceof Error ? error.message : String(error);
			log(`project-memory: injection failed (${reason}); no memory injected`);
			return;
		}

		logEachLine(result.stderr);
		if (result.killed) {
			if (!result.stderr?.trim()) {
				log(`project-memory: injection timed out after ${TIMEOUT_MS} ms; no memory injected`);
			}
			return;
		}
		if (result.code !== 0) {
			if (!result.stderr?.trim()) {
				log(`project-memory: inject.sh exited ${result.code}; no memory injected`);
			}
			return;
		}

		const text = (result.stdout ?? "").trim();
		if (text) sections[SECTION] = text;
	});
}
