/**
 * bash-workdir — give the sandboxed bash tool a `workdir` input.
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
import { resolve } from "node:path";
import { Type } from "typebox";

/**
 * The one line the built-in prompt lacks: the directory is an input, so `cd`
 * is not how a command says where it runs. It rides the tool's own guidelines,
 * which reaches every seat and subagent that can call `bash`.
 */
const WORKDIR_GUIDELINE =
	"Every bash call starts in the session working directory; pass `workdir` instead of prefixing the command with `cd`.";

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

export default function (pi: ExtensionAPI) {
	const definition = createBashToolDefinition(process.cwd());

	pi.registerTool({
		...definition,
		parameters,
		promptGuidelines: [...(definition.promptGuidelines ?? []), WORKDIR_GUIDELINE],
		async execute(toolCallId, input, signal, onUpdate, ctx) {
			const { command, workdir, timeout } = input as BashWorkdirInput;
			const cwd = workdir ? resolve(ctx.cwd, workdir) : ctx.cwd;
			const tool = createBashTool(ctx.cwd, {
				spawnHook: ({ command: hooked, env }) => ({ command: hooked, cwd, env }),
			});
			return tool.execute(toolCallId, { command, timeout }, signal, onUpdate, ctx);
		},
	});
}
