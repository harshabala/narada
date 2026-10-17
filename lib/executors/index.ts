import { registerExecutor } from "../executor.ts";
import { AgyExecutor } from "./agy.ts";
import { ClaudeExecutor } from "./claude.ts";
import { CodexExecutor } from "./codex.ts";
import { GrokAcpExecutor } from "./grok-acp.ts";

registerExecutor("grok", () => new GrokAcpExecutor());
registerExecutor("claude", () => new ClaudeExecutor());
registerExecutor("agy", () => new AgyExecutor());
registerExecutor("codex", () => new CodexExecutor());

export { AgyExecutor, ClaudeExecutor, CodexExecutor, GrokAcpExecutor };
