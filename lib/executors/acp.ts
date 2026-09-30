import { DEFAULT_APPROVAL_TIMEOUT_MS, waitForApproval, type ApprovalRow } from "../approvals.ts";
import { openStore, type Store } from "../store.ts";
import { clip, Group, parseJson, readLines, type PermissionPolicy } from "./stream.ts";

export function isAuthFailureText(text: string): boolean {
  return /not logged in|please run \/?login|run \/login|authentication failed|invalid api key|unauthorized|auth error|login required/i.test(text);
}

export class AcpError extends Error {
  readonly reason?: "needs_login";
  constructor(
    message: string,
    public code?: number,
  ) {
    super(message);
    if (isAuthFailureText(message)) {
      this.reason = "needs_login";
    }
  }
}

export function checkAcpAuthGuard(agentName: string, text: string): { ok: false; reason: "needs_login"; summary: string } | null {
  if (isAuthFailureText(text)) {
    return {
      ok: false,
      reason: "needs_login",
      summary: `${agentName} requires authentication: ${text.trim() || "Not logged in"}`,
    };
  }
  return null;
}

export interface AcpApprovalOptions {
  defaultTimeoutMs?: number;
  store?: Store;
  project?: string;
  agent?: string;
  policy?: PermissionPolicy | "ask";
  approvalTimeoutMs?: number;
  approvalPollMs?: number;
  onPermissionRequest?: (
    params: any,
    approval?: ApprovalRow,
  ) =>
    | Promise<boolean | "approved" | "denied" | { decision: "approved" | "denied"; allowForProject?: boolean; optionId?: string }>
    | boolean
    | "approved"
    | "denied"
    | { decision: "approved" | "denied"; allowForProject?: boolean; optionId?: string };
  onApprovalRequested?: (approval: ApprovalRow) => void;
}

let defaultApprovalOptions: AcpApprovalOptions | null = null;

export function setDefaultAcpApprovalOptions(opts: AcpApprovalOptions | null): void {
  defaultApprovalOptions = opts;
}

export async function handleAcpPermissionRequest(
  params: any,
  opts: AcpApprovalOptions,
  notifyCancel?: (sessionId: string) => void,
): Promise<{ outcome: { outcome: "selected"; optionId: string } | { outcome: "cancelled" } }> {
  const options: any[] = Array.isArray(params?.options) ? params.options : [];
  const pick = (kinds: string[]) => options.find((o) => kinds.includes(o?.kind))?.optionId;
  const allowOptionId = (scope: "once" | "project" = "once") =>
    (scope === "project" ? pick(["allow_always", "allow_once"]) : pick(["allow_once", "allow_always"])) ??
    options.find((o) => /allow|yes|approve/i.test(String(o?.optionId ?? o?.name ?? "")))?.optionId ??
    "yes";
  const rejectOption = () => {
    const id =
      pick(["reject_once", "reject_always"]) ??
      options.find((o) => /reject|deny|no/i.test(String(o?.optionId ?? o?.name ?? "")))?.optionId;
    return id ? { outcome: { outcome: "selected" as const, optionId: String(id) } } : { outcome: { outcome: "cancelled" as const } };
  };

  const kind = params?.toolCall?.kind as string | undefined;
  const title = clip(String(params?.toolCall?.title ?? params?.title ?? kind ?? "permission request"), 200);
  const sessionId = typeof params?.sessionId === "string" ? params.sessionId : undefined;
  const waitMs = opts.approvalTimeoutMs ?? DEFAULT_APPROVAL_TIMEOUT_MS;
  const pollMs = opts.approvalPollMs ?? 50;

  let approval: ApprovalRow | undefined;
  const store = opts.store ?? (opts.policy === "ask" || process.env.NARADA_EXECUTOR_PERMISSIONS === "ask" ? openStore() : undefined);
  if (store) {
    const project = opts.project || process.env.NARADA_PROJECT || "default";
    const agent = opts.agent || "Grok";
    approval = store.requestApproval({
      project,
      agent,
      actionSummary: title,
      metadata: {
        kind: kind ?? "unknown",
        toolCallId: params?.toolCall?.toolCallId ?? null,
        sessionId: sessionId ?? null,
      },
      ttlSeconds: Math.max(1, Math.ceil(waitMs / 1000)),
    });
    opts.onApprovalRequested?.(approval);
  }

  if (opts.onPermissionRequest) {
    const custom = await opts.onPermissionRequest(params, approval);
    const approved =
      custom === true ||
      custom === "approved" ||
      (typeof custom === "object" && custom !== null && custom.decision === "approved");
    const allowForProject = typeof custom === "object" && custom !== null ? Boolean(custom.allowForProject) : false;
    if (store && approval && approval.status === "pending") {
      approval = store.resolveApproval({
        approvalId: approval.approvalId,
        decision: approved ? "approved" : "denied",
        resolvedBy: "human",
        allowForProject,
      });
    }
    if (approved) {
      const customOpt = typeof custom === "object" && custom !== null ? custom.optionId : undefined;
      return { outcome: { outcome: "selected", optionId: customOpt ?? allowOptionId(allowForProject ? "project" : "once") } };
    }
    if (sessionId) notifyCancel?.(sessionId);
    return rejectOption();
  }

  if (store && approval) {
    const resolved =
      approval.status === "pending"
        ? await waitForApproval(store, approval.approvalId, { pollMs, timeoutMs: waitMs })
        : approval;
    if (resolved.status === "approved") {
      return { outcome: { outcome: "selected", optionId: allowOptionId(resolved.scope) } };
    }
  }

  if (sessionId) notifyCancel?.(sessionId);
  return rejectOption();
}

type Pending = { resolve: (v: any) => void; reject: (e: Error) => void; timer: ReturnType<typeof setTimeout> };

/** Minimal ACP (JSON-RPC 2.0, newline-delimited) client over a child process. Narada is the client. */
export class AcpClient {
  private nextId = 1;
  private pending = new Map<number, Pending>();
  private closed = false;
  private defaultTimeoutMs: number;
  private approvalOpts: AcpApprovalOptions | null = null;
  malformed = 0;
  onNotification: (method: string, params: any) => void = () => {};
  /** Handles agent->client requests. Return the result; throw to send an error. */
  onRequest: (method: string, params: any) => Promise<unknown> | unknown = () => {
    throw new AcpError("method not found", -32601);
  };
  readonly lines: ReturnType<typeof readLines>;

  constructor(
    readonly proc: Group,
    timeoutOrOpts: number | AcpApprovalOptions = 60_000,
  ) {
    if (typeof timeoutOrOpts === "number") {
      this.defaultTimeoutMs = timeoutOrOpts;
    } else {
      this.defaultTimeoutMs = timeoutOrOpts.defaultTimeoutMs ?? 60_000;
      this.approvalOpts = timeoutOrOpts;
    }
    this.lines = readLines(proc.child, (l) => this.handle(l));
    proc.exited.then(() => this.failAll(new AcpError(`agent exited${proc.stderr ? `: ${proc.stderr.slice(0, 200)}` : ""}`)));
  }

  configureApprovals(opts: AcpApprovalOptions | null): this {
    this.approvalOpts = opts;
    return this;
  }

  private activeApprovalOpts(): AcpApprovalOptions | null {
    const opts = this.approvalOpts ?? defaultApprovalOptions;
    if (opts && (opts.policy === "ask" || opts.store || opts.onPermissionRequest)) return opts;
    if (process.env.NARADA_EXECUTOR_PERMISSIONS === "ask") {
      return opts ?? { policy: "ask" };
    }
    return null;
  }

  private write(obj: unknown): void {
    if (this.closed || this.proc.finished) return;
    try {
      this.proc.child.stdin!.write(JSON.stringify(obj) + "\n");
    } catch {}
  }

  private handle(line: string): void {
    const msg = parseJson(line);
    if (!msg || msg.jsonrpc !== "2.0") {
      this.malformed++;
      return;
    }
    const hasId = msg.id !== undefined && msg.id !== null;
    if (typeof msg.method === "string") {
      if (!hasId) {
        try {
          this.onNotification(msg.method, msg.params);
        } catch {}
        return;
      }
      const approvalCfg = msg.method === "session/request_permission" ? this.activeApprovalOpts() : null;
      const runRequest = approvalCfg
        ? () =>
            handleAcpPermissionRequest(msg.params, approvalCfg, (sessionId) => {
              this.notify("session/cancel", { sessionId });
            })
        : () => this.onRequest(msg.method, msg.params);
      Promise.resolve()
        .then(runRequest)
        .then(
          (result) => this.write({ jsonrpc: "2.0", id: msg.id, result: result ?? null }),
          (err: any) => this.write({ jsonrpc: "2.0", id: msg.id, error: { code: err?.code ?? -32603, message: String(err?.message || err).slice(0, 200) } }),
        );
      return;
    }
    if (hasId) {
      const p = this.pending.get(msg.id);
      if (!p) return;
      this.pending.delete(msg.id);
      clearTimeout(p.timer);
      if (msg.error) p.reject(new AcpError(String(msg.error.message ?? "error").slice(0, 300), msg.error.code));
      else p.resolve(msg.result);
    }
  }

  request(method: string, params: unknown, timeoutMs = this.defaultTimeoutMs): Promise<any> {
    if (this.closed || this.proc.finished) return Promise.reject(new AcpError("agent not running"));
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new AcpError(`${method} timed out after ${timeoutMs}ms`));
      }, timeoutMs);
      this.pending.set(id, { resolve, reject, timer });
      this.write({ jsonrpc: "2.0", id, method, params });
    });
  }

  notify(method: string, params: unknown): void {
    this.write({ jsonrpc: "2.0", method, params });
  }

  private failAll(err: Error): void {
    for (const [id, p] of this.pending) {
      clearTimeout(p.timer);
      p.reject(err);
      this.pending.delete(id);
    }
  }

  async close(): Promise<void> {
    if (!this.closed) {
      this.closed = true;
      this.failAll(new AcpError("client closed"));
      try {
        this.proc.child.stdin!.end();
      } catch {}
    }
    await this.proc.kill();
  }
}

