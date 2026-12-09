/**
 * bash-workdir — give the sandboxed bash tool a `workdir` input, and apply a
 * leading `cd` instead of letting it stand.
 *
 * Pi's built-in `bash` tool takes only `command` and `timeout`, and every call
 * spawns a fresh shell at the session's working directory. A run therefore has
 * no way to name a directory except a `cd` at the front of the command: across
 * the sandboxed runs recorded on this host, 87% of bash calls open with one and
 * 33–37% cd to the directory the shell was already in.
 *
 * Pi replaces a built-in tool when an extension registers one under the same
 * name, so this registers `bash` with the built-in schema plus `workdir` and
 * delegates to the built-in factory with the spawn directory set per call.
 * Nothing else changes: `createBashToolDefinition` supplies the description,
 * output schema, constrained-sampling declaration and renderers, and `execute`
 * passes Pi's `ctx` through, so the `PI_*` session environment, truncation,
 * `details` and `structuredContent` stay exactly the built-in's.
 *
 * The input alone was not enough. On the pinned image the model fills `workdir`
 * with the run workdir itself — a no-op — and keeps `cd`-ing into the checkout,
 * so the prefix survived 154 of 187 calls. Two things close that loop: the
 * guideline names the anti-pattern outright, and a call that still opens with
 * `cd DIR && CMD` runs `CMD` in `DIR` — exactly what the `cd` asked for — with
 * one line added to the result that says so and names the input. The rewrite is
 * strict: one unquoted, unexpanded token that resolves to a directory. Anything
 * else — a quote, a `$`, a glob, a `;`, a missing directory — goes to the shell
 * untouched, so bash's own error is what the model sees, not a guess.
 *
 * The directory is a per-call input, not session state: Pi's session keeps
 * running where it started, and a later call without `workdir` runs there. A
 * missing directory is the built-in's own "Working directory does not exist"
 * error, not a silent fall back to the session directory.
 */
import {
	type ExtensionAPI,
	createBashTool,
	createBashToolDefinition,
} from "@earendil-works/pi-coding-agent";
import { statSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";
import { Type } from "typebox";

/**
 * The one line the built-in prompt lacks: the directory is an input, so `cd`
 * is not how a command says where it runs. It names the anti-pattern, because
 * the softer "pass workdir instead" was ignored. It rides the tool's own
 * guidelines, which reaches every seat and subagent that can call `bash`.
 */
const WORKDIR_GUIDELINE =
	"NEVER prefix a bash command with `cd DIR &&`. Every call starts fresh in the session working directory; pass `workdir` (relative is fine) and put only the command in `command`.";

/**
 * `cd DIR && CMD`, with DIR one token carrying no quote, expansion or shell
 * metacharacter. The token is resolved literally, never word-split or expanded,
 * so the shape is the only thing this rewrite can accept.
 */
const LEADING_CD = /^\s*cd\s+([^\s'"`$&|;()<>{}\[\]]+)\s*&&\s+([\s\S]+)$/;

const parameters = Type.Object({
	command: Type.String({ description: "Shell command to execute" }),
	workdir: Type.Optional(
		Type.String({
			description:
				"Directory to run the command in, absolute or relative to the session working directory. Defaults to the session working directory.",
		}),
	),
	timeout: Type.Optional(Type.Number({ description: "Timeout in seconds (optional, no default timeout)" })),
});

type BashWorkdirInput = { command: string; workdir?: string; timeout?: number };

/** `~` and `~/…` are the shell forms a token can carry; expanded here, never by a shell. */
function expandHome(token: string): string {
	if (token === "~") return homedir();
	if (token.startsWith("~/")) return join(homedir(), token.slice(2));
	return token;
}

/**
 * The directory a leading `cd` names, and the command after it, when — and
 * only when — the token resolves to an existing directory. `undefined` leaves
 * the command alone so the shell reports what is actually wrong.
 */
function applyLeadingCd(command: string, base: string): { cwd: string; rest: string } | undefined {
	const match = LEADING_CD.exec(command);
	if (!match) return undefined;
	const cwd = resolve(base, expandHome(match[1]));
	try {
		if (!statSync(cwd).isDirectory()) return undefined;
	} catch {
		return undefined;
	}
	return { cwd, rest: match[2] };
}

/**
 * Appended to the built-in result when the rewrite fired: the model's habit is
 * what put the `cd` there, and this is the feedback that changes the next call.
 */
function appliedNote(cwd: string): string {
	return `[harness] Ran in ${cwd}. Each call starts fresh: pass \`workdir\` instead of a \`cd\` prefix.`;
}

export default function (pi: ExtensionAPI) {
	const definition = createBashToolDefinition(process.cwd());

	pi.registerTool({
		...definition,
		parameters,
		promptGuidelines: [...(definition.promptGuidelines ?? []), WORKDIR_GUIDELINE],
		async execute(toolCallId, input, signal, onUpdate, ctx) {
			const { command, workdir, timeout } = input as BashWorkdirInput;
			const base = workdir ? resolve(ctx.cwd, workdir) : ctx.cwd;
			const applied = applyLeadingCd(command, base);
			const cwd = applied?.cwd ?? base;
			const tool = createBashTool(ctx.cwd, {
				spawnHook: ({ command: hooked, env }) => ({ command: hooked, cwd, env }),
			});
			const result = await tool.execute(
				toolCallId,
				{ command: applied?.rest ?? command, timeout },
				signal,
				onUpdate,
				ctx,
			);
			if (applied) {
				const first = result.content[0];
				if (first && first.type === "text") {
					first.text = `${first.text}\n\n${appliedNote(applied.cwd)}`;
				}
			}
			return result;
		},
	});
}
