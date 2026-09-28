import { registerExecutor } from "../executor.ts";
import { AgyExecutor } from "./agy.ts";
import { ClaudeExecutor } from "./claude.ts";
import { GrokAcpExecutor } from "./grok-acp.ts";

registerExecutor("grok", () => new GrokAcpExecutor());
registerExecutor("claude", () => new ClaudeExecutor());
registerExecutor("agy", () => new AgyExecutor());

export { AgyExecutor, ClaudeExecutor, GrokAcpExecutor };
