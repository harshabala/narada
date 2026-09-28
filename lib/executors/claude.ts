import * as fs from "node:fs";
import * as path from "node:path";
import type { Executor, ExecutorResult, ExecutorRunInput } from "../executor.ts";
import {
  BinaryNotFoundError,
  claimTrailer,
  childEnv,
  clip,
  naradaMcpServer,
  parsePolicy,
  ProgressLimiter,
  resolveBinary,
  runStreamJson,
  tempDir0700,
  TextTail,
  timeoutMs,
  type Emit,
  type PermissionPolicy,
} from "./stream.ts";

const CLAUDE_AUTH_VARS = ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN", "ANTHROPIC_BASE_URL", "CLAUDE_CONFIG_DIR"];
const NARADA_TOOLS = ["mcp__narada__narada_heartbeat", "mcp__narada__narada_post_event", "mcp__narada__narada_open_issue"];

export interface ClaudeOptions {
  cmd?: string[];
  policy?: PermissionPolicy;
  timeoutMs?: number;
  killGraceMs?: number;
}

export function claudeArgs(policy: PermissionPolicy, mcpConfigPath: string): string[] {
  const a = ["-p", "--output-format", "stream-json", "--verbose", "--no-session-persistence", "--mcp-config", mcpConfigPath, "--strict-mcp-config", "--allowedTools", ...NARADA_TOOLS];
  if (policy === "allow-edits") a.push("--permission-mode", "acceptEdits");
  else if (policy === "allow-all") a.push("--permission-mode", "bypassPermissions");
  return a;
}

export class ClaudeExecutor implements Executor {
  readonly name = "claude";
  constructor(private opts: ClaudeOptions = {}) {}

  async run(input: ExecutorRunInput, emit: Emit): Promise<ExecutorResult> {
    const policy = this.opts.policy ?? parsePolicy();
    let bin: string[];
    try {
      bin = this.opts.cmd ?? [resolveBinary("claude", ["~/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"])];
    } catch (err) {
      if (err instanceof BinaryNotFoundError) return { ok: false, summary: err.message };
      throw err;
    }
    const dir = tempDir0700("narada-claude-");
    try {
      const cfg = path.join(dir, "mcp.json");
      fs.writeFileSync(cfg, JSON.stringify({ mcpServers: { narada: { type: "stdio", ...naradaMcpServer(input.env) } } }), { mode: 0o600 });
      fs.chmodSync(cfg, 0o600);

      const limiter = new ProgressLimiter(emit);
      const tail = new TextTail();
      let result: any = null;
      const run = await runStreamJson({
        cmd: [...bin, ...claudeArgs(policy, cfg)],
        cwd: input.cwd,
        env: childEnv(CLAUDE_AUTH_VARS, input.env),
        stdinText: input.packet + claimTrailer(input.claimId),
        signal: input.signal,
        timeoutMs: this.opts.timeoutMs ?? timeoutMs(),
        killGraceMs: this.opts.killGraceMs,
        onMessage: (m) => {
          if (m.type === "result") result = m;
          else if (m.type === "assistant" && Array.isArray(m.message?.content)) {
            for (const c of m.message.content) {
              if (c?.type === "text" && typeof c.text === "string") {
                tail.add(c.text);
                limiter.progress(`agent writing (${tail.total} chars)`);
              } else if (c?.type === "tool_use") limiter.progress(`tool: ${clip(String(c.name ?? "call"), 80)}`);
            }
          }
        },
      });

      if (run.fired === "timeout") return { ok: false, summary: "claude executor timed out" };
      if (run.fired === "aborted") return { ok: false, summary: "claude executor aborted" };
      const denials: any[] = Array.isArray(result?.permission_denials) ? result.permission_denials : [];
      if (denials.length && policy !== "allow-all") {
        const names = [...new Set(denials.map((d) => String(d?.tool_name ?? "tool")))].slice(0, 5).join(", ");
        emit("needs_review", clip(`permission denied for ${names} under policy ${policy}`));
        return { ok: false, summary: `needs review: claude was denied permission for ${names} (policy ${policy}); set NARADA_EXECUTOR_PERMISSIONS=allow-edits|allow-all to permit` };
      }
      if (!result) {
        const why = run.exitCode === 0 ? "no result event in stream" : `exited with code ${run.exitCode}`;
        return { ok: false, summary: clip(`claude executor failed: ${why}${run.stderr ? ` (stderr: ${clip(run.stderr, 200)})` : ""}`) };
      }
      const text = clip(typeof result.result === "string" && result.result ? result.result : tail.text()) || "claude finished";
      const ok = result.is_error !== true && result.subtype === "success" && run.exitCode === 0;
      return { ok, summary: ok ? text : clip(`claude reported ${result.subtype ?? "error"}: ${text}`) };
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  }
}
