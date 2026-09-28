import type { Executor, ExecutorResult, ExecutorRunInput } from "../executor.ts";
import { AcpClient } from "./acp.ts";
import {
  BinaryNotFoundError,
  claimTrailer,
  childEnv,
  clip,
  Group,
  KILL_GRACE_MS,
  naradaMcpServer,
  parsePolicy,
  ProgressLimiter,
  resolveBinary,
  TextTail,
  timeoutMs,
  watchdog,
  type Emit,
  type PermissionPolicy,
} from "./stream.ts";

const GROK_AUTH_VARS = ["XAI_API_KEY", "GROK_API_KEY", "GROK_HOME", "XDG_CONFIG_HOME"];
const EDIT_SAFE_KINDS = new Set(["read", "edit", "search", "think"]);

export interface GrokOptions {
  /** Override the command (tests). Default: resolved `grok` + `agent stdio`. */
  cmd?: string[];
  policy?: PermissionPolicy;
  timeoutMs?: number;
  killGraceMs?: number;
}

export function decidePermission(policy: PermissionPolicy, kind: string | undefined): boolean {
  if (policy === "allow-all") return true;
  if (policy === "allow-edits") return !!kind && EDIT_SAFE_KINDS.has(kind);
  return false;
}

export class GrokAcpExecutor implements Executor {
  readonly name = "grok";
  constructor(private opts: GrokOptions = {}) {}

  async run(input: ExecutorRunInput, emit: Emit): Promise<ExecutorResult> {
    const policy = this.opts.policy ?? parsePolicy();
    let cmd: string[];
    try {
      cmd = this.opts.cmd ?? [resolveBinary("grok", ["~/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]), "agent", "stdio"];
    } catch (err) {
      if (err instanceof BinaryNotFoundError) return { ok: false, summary: err.message };
      throw err;
    }
    const proc = new Group(cmd, { cwd: input.cwd, env: childEnv(GROK_AUTH_VARS, input.env) });
    const acp = new AcpClient(proc, 60_000);
    const limiter = new ProgressLimiter(emit);
    const tail = new TextTail();
    let sessionId: string | undefined;
    let fired: "aborted" | "timeout" | null = null;
    let denied: string | null = null;
    let killTimer: ReturnType<typeof setTimeout> | undefined;

    acp.onNotification = (method, params) => {
      if (method !== "session/update") return;
      const u = params?.update;
      switch (u?.sessionUpdate) {
        case "agent_message_chunk":
          if (u.content?.type === "text" && typeof u.content.text === "string") {
            tail.add(u.content.text);
            limiter.progress(`agent writing (${tail.total} chars)`);
          }
          break;
        case "tool_call":
          limiter.progress(`tool: ${clip(String(u.title ?? u.kind ?? "call"), 120)}`);
          break;
        case "plan":
          limiter.progress(`plan updated (${Array.isArray(u.entries) ? u.entries.length : 0} steps)`);
          break;
      }
    };
    acp.onRequest = (method, params) => {
      if (method !== "session/request_permission") throw Object.assign(new Error("method not found"), { code: -32601 });
      const kind = params?.toolCall?.kind as string | undefined;
      const options: any[] = Array.isArray(params?.options) ? params.options : [];
      const allow = decidePermission(policy, kind);
      const pick = (kinds: string[]) => options.find((o) => kinds.includes(o?.kind))?.optionId;
      if (allow) {
        const id = pick(["allow_once", "allow_always"]);
        return id ? { outcome: { outcome: "selected", optionId: id } } : { outcome: { outcome: "cancelled" } };
      }
      const title = clip(String(params?.toolCall?.title ?? kind ?? "tool"), 120);
      denied ??= title;
      emit("needs_review", `permission requested (${kind ?? "unknown"}): ${title}; denied by policy ${policy}`);
      if (sessionId) acp.notify("session/cancel", { sessionId });
      const id = pick(["reject_once", "reject_always"]);
      return id ? { outcome: { outcome: "selected", optionId: id } } : { outcome: { outcome: "cancelled" } };
    };

    const stopWatch = watchdog(input.signal, this.opts.timeoutMs ?? timeoutMs(), (reason) => {
      fired = reason;
      if (sessionId) acp.notify("session/cancel", { sessionId });
      killTimer = setTimeout(() => void proc.kill(0), this.opts.killGraceMs ?? KILL_GRACE_MS);
    });

    try {
      await acp.request("initialize", {
        protocolVersion: 1,
        clientCapabilities: { fs: { readTextFile: false, writeTextFile: false }, terminal: false },
        clientInfo: { name: "narada", title: "Narada supervisor", version: "0" },
      });
      const mcp = naradaMcpServer(input.env);
      const session = await acp.request("session/new", {
        cwd: input.cwd,
        mcpServers: [{ name: "narada", command: mcp.command, args: mcp.args, env: Object.entries(mcp.env).map(([name, value]) => ({ name, value })) }],
      });
      sessionId = String(session?.sessionId ?? "");
      if (!sessionId) return { ok: false, summary: "grok agent returned no sessionId" };
      if (fired) acp.notify("session/cancel", { sessionId });
      const res = await acp.request("session/prompt", { sessionId, prompt: [{ type: "text", text: input.packet + claimTrailer(input.claimId) }] }, 2 ** 31 - 1);
      const stop = String(res?.stopReason ?? "unknown");
      if (denied) return { ok: false, summary: `needs review: agent asked permission for "${denied}" and policy is ${policy}; set NARADA_EXECUTOR_PERMISSIONS=allow-edits|allow-all to permit` };
      if (fired === "timeout") return { ok: false, summary: "grok executor timed out" };
      if (fired === "aborted") return { ok: false, summary: "grok executor aborted" };
      const text = clip(tail.text()) || `grok finished (${stop})`;
      return { ok: stop === "end_turn", summary: stop === "end_turn" ? text : `grok stopped: ${stop}. ${text}` };
    } catch (err: any) {
      if (denied) return { ok: false, summary: `needs review: agent asked permission for "${denied}" and policy is ${policy}` };
      if (fired) return { ok: false, summary: `grok executor ${fired === "timeout" ? "timed out" : "aborted"}` };
      const stderr = proc.stderr ? ` (stderr: ${clip(proc.stderr, 200)})` : "";
      return { ok: false, summary: clip(`grok executor failed: ${err?.message || err}${stderr}`) };
    } finally {
      stopWatch();
      clearTimeout(killTimer);
      await acp.close();
    }
  }
}
