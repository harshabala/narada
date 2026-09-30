import type { Executor, ExecutorResult, ExecutorRunInput } from "../executor.ts";
import {
  BinaryNotFoundError,
  childEnv,
  clip,
  parsePolicy,
  ProgressLimiter,
  resolveBinary,
  runStreamJson,
  TextTail,
  timeoutMs,
  type Emit,
  type PermissionPolicy,
} from "./stream.ts";

const AGY_AUTH_VARS = ["GEMINI_API_KEY", "GOOGLE_API_KEY", "GOOGLE_CLOUD_PROJECT", "GOOGLE_APPLICATION_CREDENTIALS", "XDG_CONFIG_HOME"];

export interface AgyOptions {
  cmd?: string[];
  policy?: PermissionPolicy;
  timeoutMs?: number;
  killGraceMs?: number;
}

export function isAuthFailureText(text: string): boolean {
  return /not logged in|please run \/?login|run \/login|authentication failed|invalid api key|unauthorized|auth error|login required/i.test(text);
}

export function agyArgs(policy: PermissionPolicy): string[] {
  // NOTE: agy's flag parser treats `-p`/`--print` as a string flag that always consumes the
  // NEXT token as its value (verified: `-p --input-format ...` fails with "-p took
  // \"--input-format\" as its prompt"). `-p=` sets the value to the empty string so the
  // prompt is read from stdin instead (the stream-json message below), matching the
  // documented `--input-format stream-json` behavior.
  const a = ["-p=", "--input-format", "stream-json", "--output-format", "stream-json", "--mode", policy === "deny" ? "plan" : "accept-edits"];
  if (policy === "allow-all") a.push("--dangerously-skip-permissions");
  return a;
}

/**
 * agy has no per-run MCP injection, so this executor reports only through its stdout stream;
 * the supervisor records the resulting events on its behalf. The user's agy config is never modified.
 *
 * agy's stream-json wire format (verified against the real `agy` binary, not documented in
 * --help) is NOT the Claude Code Agent SDK shape: input is `{"event":"user","message":{...}}`
 * and output is a sequence of `{"event":"init"|"step_update"|"result", ...}` lines. A
 * step_update has `step_update.step_type` ("user_input" | "agent_response" | "tool" |
 * "system_message") and, for agent_response, an incremental `text_delta`. The final
 * `result` event carries `status` ("SUCCESS" | "ERROR"), `response`, `error`, and — when a
 * tool was denied under `--mode plan` (our "deny" policy) — a non-empty `denied_actions`
 * array, which is agy's analog of Claude's `permission_denials`. `--mode plan` denies
 * non-interactively (it never blocks waiting for a TTY confirmation), so this never hangs.
 */
export class AgyExecutor implements Executor {
  readonly name = "agy";
  constructor(private opts: AgyOptions = {}) {}

  async run(input: ExecutorRunInput, emit: Emit): Promise<ExecutorResult> {
    const policy = this.opts.policy ?? parsePolicy();
    let bin: string[];
    try {
      bin = this.opts.cmd ?? [resolveBinary("agy", ["~/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"])];
    } catch (err) {
      if (err instanceof BinaryNotFoundError) return { ok: false, summary: err.message };
      throw err;
    }
    const limiter = new ProgressLimiter(emit);
    const tail = new TextTail();
    let result: any = null;
    const prompt = JSON.stringify({ event: "user", message: { role: "user", content: [{ type: "text", text: input.packet }] } }) + "\n";
    const run = await runStreamJson({
      cmd: [...bin, ...agyArgs(policy)],
      cwd: input.cwd,
      env: childEnv(AGY_AUTH_VARS, input.env),
      stdinText: prompt,
      signal: input.signal,
      timeoutMs: this.opts.timeoutMs ?? timeoutMs(),
      killGraceMs: this.opts.killGraceMs,
      onMessage: (m) => {
        if (m.event === "result") result = m.result;
        else if (m.event === "step_update") {
          const s = m.step_update;
          if (s?.step_type === "agent_response" && typeof s.text_delta === "string") {
            tail.add(s.text_delta);
            limiter.progress(`agent writing (${tail.total} chars)`);
          } else if (s?.step_type === "tool") limiter.progress(`tool: ${clip(String(s.tool_name ?? "call"), 80)}`);
        }
      },
    });
    if (run.fired === "timeout") return { ok: false, summary: "agy executor timed out" };
    if (run.fired === "aborted") return { ok: false, summary: "agy executor aborted" };
    const denied: any[] = Array.isArray(result?.denied_actions) ? result.denied_actions : [];
    if (denied.length) {
      const names = [...new Set(denied.map((d) => String(d?.display_name ?? d?.action ?? "tool")))].slice(0, 5).join(", ");
      emit("needs_review", clip(`permission denied for ${names} under policy ${policy}`));
      return { ok: false, summary: `needs review: agy was denied permission for ${names} (policy ${policy}); set NARADA_EXECUTOR_PERMISSIONS=allow-edits|allow-all to permit` };
    }
    if (!result) {
      const why = run.exitCode === 0 ? "no result event in stream" : `exited with code ${run.exitCode}`;
      const summary = clip(`agy executor failed: ${why}${run.stderr ? ` (stderr: ${clip(run.stderr, 200)})` : ""}`);
      if (isAuthFailureText(summary) || isAuthFailureText(run.stderr)) {
        return { ok: false, reason: "needs_login", summary };
      }
      return { ok: false, summary };
    }
    const text = clip(typeof result.response === "string" && result.response ? result.response : tail.text()) || "agy finished";
    if (isAuthFailureText(text) || isAuthFailureText(String(result.error ?? "")) || isAuthFailureText(run.stderr)) {
      return {
        ok: false,
        reason: "needs_login",
        summary: clip(`agy requires authentication: ${text || result.error || "Not logged in"}`),
      };
    }
    const ok = result.status === "SUCCESS" && run.exitCode === 0;
    return { ok, summary: ok ? text : clip(`agy reported ${result.status ?? "error"}${result.error ? `: ${result.error}` : ""}. ${text}`) };
  }
}
