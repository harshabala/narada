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
  TextTail,
  timeoutMs,
  type Emit,
  type PermissionPolicy,
} from "./stream.ts";

const CODEX_AUTH_VARS = ["OPENAI_API_KEY", "CODEX_API_KEY", "CODEX_HOME", "OPENAI_BASE_URL"];

export interface CodexOptions {
  cmd?: string[];
  policy?: PermissionPolicy;
  timeoutMs?: number;
  killGraceMs?: number;
}

const SANDBOX: Record<PermissionPolicy, string> = {
  deny: "read-only",
  "allow-edits": "workspace-write",
  "allow-all": "danger-full-access",
};

/** TOML literal for a `-c key=value` override (JSON strings and arrays are valid TOML). */
function toml(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(toml).join(", ")}]`;
  if (value && typeof value === "object") {
    return `{ ${Object.entries(value).map(([k, v]) => `${JSON.stringify(k)} = ${toml(v)}`).join(", ")} }`;
  }
  return JSON.stringify(value);
}

/**
 * `codex exec --json` reads the prompt from stdin (`-`). The Narada MCP server is injected per
 * run with `-c mcp_servers.narada.*` overrides, so the user's ~/.codex/config.toml is never modified.
 */
export function codexArgs(policy: PermissionPolicy, claimEnv: Record<string, string> = {}): string[] {
  const mcp = naradaMcpServer(claimEnv);
  return [
    "exec",
    "--json",
    "--ephemeral",
    "--color",
    "never",
    "--sandbox",
    SANDBOX[policy],
    "-c",
    `mcp_servers.narada.command=${toml(mcp.command)}`,
    "-c",
    `mcp_servers.narada.args=${toml(mcp.args)}`,
    "-c",
    `mcp_servers.narada.env=${toml(mcp.env)}`,
    "-",
  ];
}

export function isAuthFailureText(text: string): boolean {
  return /not logged in|please run \/?login|codex login|authentication failed|invalid api key|unauthorized|401|login required/i.test(text);
}

export function isUpgradeRequiredText(text: string): boolean {
  return /requires a newer version of codex|upgrade to the latest/i.test(text);
}

/** turn.failed / error messages are often a JSON-encoded API error; return the innermost message. */
export function codexErrorMessage(raw: unknown): string {
  let msg = typeof raw === "string" ? raw : String((raw as any)?.message ?? raw ?? "");
  for (let i = 0; i < 3; i++) {
    try {
      const o = JSON.parse(msg);
      const inner = o?.error?.message ?? o?.message;
      if (typeof inner !== "string" || inner === msg) break;
      msg = inner;
    } catch {
      break;
    }
  }
  return msg;
}

declare module "../executor.ts" {
  interface ExecutorResult {
    reason?: string;
  }
}

/**
 * Codex's `exec --json` wire format (verified against codex-cli 0.142): one JSON object per line,
 * `thread.started`, `turn.started`, then `item.started` / `item.updated` / `item.completed` whose
 * `item.type` is `agent_message` (`text`), `command_execution` (`command`), `file_change`,
 * `mcp_tool_call`, `reasoning`, or `error` (non-fatal warnings), and finally `turn.completed`
 * (success) or `turn.failed` (`error.message`). A top-level `error` line precedes `turn.failed`.
 */
export class CodexExecutor implements Executor {
  readonly name = "codex";
  constructor(private opts: CodexOptions = {}) {}

  async run(input: ExecutorRunInput, emit: Emit): Promise<ExecutorResult> {
    const policy = this.opts.policy ?? parsePolicy();
    let bin: string[];
    try {
      bin = this.opts.cmd ?? [resolveBinary("codex", ["~/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"])];
    } catch (err) {
      if (err instanceof BinaryNotFoundError) return { ok: false, summary: err.message };
      throw err;
    }

    const limiter = new ProgressLimiter(emit);
    const tail = new TextTail();
    let completed = false;
    let lastMessage = "";
    let failure: string | null = null;
    const run = await runStreamJson({
      cmd: [...bin, ...codexArgs(policy, input.env)],
      cwd: input.cwd,
      env: childEnv(CODEX_AUTH_VARS, input.env),
      stdinText: input.packet + claimTrailer(input.claimId),
      signal: input.signal,
      timeoutMs: this.opts.timeoutMs ?? timeoutMs(),
      killGraceMs: this.opts.killGraceMs,
      onMessage: (m) => {
        if (m.type === "turn.completed") completed = true;
        else if (m.type === "turn.failed") failure = codexErrorMessage(m.error?.message ?? m.error);
        else if (m.type === "error" && !failure) failure = codexErrorMessage(m.message);
        else if (m.type === "item.completed" || m.type === "item.started") {
          const item = m.item ?? {};
          if (item.type === "agent_message" && m.type === "item.completed" && typeof item.text === "string") {
            tail.add(item.text);
            lastMessage = item.text;
            limiter.progress(`agent writing (${tail.total} chars)`);
          } else if (item.type === "command_execution" && m.type === "item.started") {
            limiter.progress(`command: ${clip(String(item.command ?? "shell"), 80)}`);
          } else if (item.type === "file_change" && m.type === "item.completed") {
            const n = Array.isArray(item.changes) ? item.changes.length : 1;
            limiter.progress(`edited ${n} file${n === 1 ? "" : "s"}`);
          } else if (item.type === "mcp_tool_call" && m.type === "item.started") {
            limiter.progress(`tool: ${clip(String(item.tool ?? "call"), 80)}`);
          }
        }
      },
    });
    if (run.fired === "timeout") return { ok: false, summary: "codex executor timed out" };
    if (run.fired === "aborted") return { ok: false, summary: "codex executor aborted" };

    // Codex's final agent_message is its answer; earlier ones are running commentary.
    const text = clip(lastMessage.trim() || tail.text());
    const why = failure ?? (completed ? "" : run.exitCode === 0 ? "no turn.completed event in stream" : `exited with code ${run.exitCode}`);
    if (!completed || failure || run.exitCode !== 0) {
      const detail = why || `exited with code ${run.exitCode}`;
      if (isUpgradeRequiredText(detail)) {
        return { ok: false, reason: "needs_upgrade", summary: clip(`codex CLI is too old for the configured model: ${detail}`) };
      }
      if (isAuthFailureText(detail) || isAuthFailureText(run.stderr)) {
        return { ok: false, reason: "needs_login", summary: clip(`codex requires authentication: ${detail}`) };
      }
      return { ok: false, summary: clip(`codex executor failed: ${detail}${run.stderr ? ` (stderr: ${clip(run.stderr, 200)})` : ""}`) };
    }
    return { ok: true, summary: text || "codex finished" };
  }
}
