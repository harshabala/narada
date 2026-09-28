import { Group, parseJson, readLines } from "./stream.ts";

export class AcpError extends Error {
  constructor(
    message: string,
    public code?: number,
  ) {
    super(message);
  }
}

type Pending = { resolve: (v: any) => void; reject: (e: Error) => void; timer: ReturnType<typeof setTimeout> };

/** Minimal ACP (JSON-RPC 2.0, newline-delimited) client over a child process. Narada is the client. */
export class AcpClient {
  private nextId = 1;
  private pending = new Map<number, Pending>();
  private closed = false;
  malformed = 0;
  onNotification: (method: string, params: any) => void = () => {};
  /** Handles agent->client requests. Return the result; throw to send an error. */
  onRequest: (method: string, params: any) => Promise<unknown> | unknown = () => {
    throw new AcpError("method not found", -32601);
  };
  readonly lines: ReturnType<typeof readLines>;

  constructor(
    readonly proc: Group,
    private defaultTimeoutMs = 60_000,
  ) {
    this.lines = readLines(proc.child, (l) => this.handle(l));
    proc.exited.then(() => this.failAll(new AcpError(`agent exited${proc.stderr ? `: ${proc.stderr.slice(0, 200)}` : ""}`)));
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
      Promise.resolve()
        .then(() => this.onRequest(msg.method, msg.params))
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
