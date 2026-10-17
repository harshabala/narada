import { spawn, type ChildProcess } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import type { EventType } from "../store.ts";

export type Emit = (type: EventType, summary: string, payload?: unknown) => void;
export type PermissionPolicy = "deny" | "allow-edits" | "allow-all";

export const SUMMARY_MAX = 300;
export const STDERR_CAP = 4096;
export const MAX_LINE_BYTES = 1024 * 1024;
export const PROGRESS_INTERVAL_MS = 2000;
export const KILL_GRACE_MS = 3000;
export const DEFAULT_TIMEOUT_S = 30 * 60;
export const REPO_ROOT = path.resolve(import.meta.dir, "..", "..");

export function clip(s: string, max = SUMMARY_MAX): string {
  const t = s.replace(/\s+/g, " ").trim();
  return t.length > max ? t.slice(0, max - 1) + "…" : t;
}

export function parsePolicy(raw: string | undefined = process.env.NARADA_EXECUTOR_PERMISSIONS): PermissionPolicy {
  return raw === "allow-edits" || raw === "allow-all" ? raw : "deny";
}

export function timeoutMs(raw: string | undefined = process.env.NARADA_EXECUTOR_TIMEOUT_S): number {
  const n = Number(raw);
  return (Number.isFinite(n) && n > 0 ? n : DEFAULT_TIMEOUT_S) * 1000;
}

/** Minimal environment for vendor CLIs: base vars, that vendor's auth vars, NARADA_*, and the run's own env. */
export function childEnv(vendorVars: string[], extra: Record<string, string> = {}): Record<string, string> {
  const out: Record<string, string> = {};
  const allow = new Set(["PATH", "HOME", "LANG", "TERM", ...vendorVars]);
  for (const [k, v] of Object.entries(process.env)) {
    if (v !== undefined && (allow.has(k) || k.startsWith("NARADA_"))) out[k] = v;
  }
  for (const [k, v] of Object.entries(extra)) if (k.startsWith("NARADA_")) out[k] = v;
  return out;
}

/** The Narada stdio MCP server, as an executor should be given it. */
export function naradaMcpServer(claimEnv: Record<string, string> = {}) {
  const env: Record<string, string> = {};
  for (const k of ["NARADA_HOME", "NARADA_EXPORT_DIR", "OBSIDIAN_VAULT_PATH", "NARADA_SKIP_VAULT_GIT"]) if (process.env[k]) env[k] = process.env[k]!;
  for (const [k, v] of Object.entries(claimEnv)) if (k.startsWith("NARADA_")) env[k] = v;
  return { command: process.execPath, args: ["run", path.join(REPO_ROOT, "server.ts")], env };
}

export function claimTrailer(claimId: string): string {
  return `\n\n---\nNarada claim_id: ${claimId}. You have Narada MCP tools: call narada_heartbeat with this claim_id periodically and narada_post_event to report progress, blockers, or needs_review. Do not call narada_unclaim: the supervisor releases the claim when you finish.`;
}

export class BinaryNotFoundError extends Error {}

/** Resolve a vendor binary; the error lists every place searched. */
export function resolveBinary(name: string, extraDirs: string[] = []): string {
  const home = process.env.HOME || os.homedir();
  const dirs = [...(process.env.PATH || "").split(path.delimiter).filter(Boolean), ...extraDirs.map((d) => d.replace(/^~/, home))];
  for (const d of dirs) {
    const p = path.join(d, name);
    try {
      fs.accessSync(p, fs.constants.X_OK);
      if (fs.statSync(p).isFile()) return p;
    } catch {}
  }
  throw new BinaryNotFoundError(`"${name}" not found. Searched: ${dirs.join(", ") || "(empty PATH)"}. Install it or add it to PATH.`);
}

export class Group {
  readonly child: ChildProcess;
  stderr = "";
  exited: Promise<number | null>;
  private done = false;
  constructor(cmd: string[], opts: { cwd: string; env: Record<string, string> }) {
    this.child = spawn(cmd[0]!, cmd.slice(1), { cwd: opts.cwd, env: opts.env, stdio: ["pipe", "pipe", "pipe"], detached: true });
    this.child.stderr!.on("data", (d: Buffer) => {
      if (this.stderr.length < STDERR_CAP) this.stderr = (this.stderr + d.toString("utf-8")).slice(0, STDERR_CAP);
    });
    this.child.stdin!.on("error", () => {});
    this.exited = new Promise((resolve) => {
      this.child.once("error", (err) => {
        this.stderr = (this.stderr + `spawn error: ${err.message}`).slice(0, STDERR_CAP);
        this.done = true;
        resolve(null);
      });
      this.child.once("close", (code) => {
        this.done = true;
        resolve(code);
      });
    });
  }
  get pid(): number | undefined {
    return this.child.pid;
  }
  signal(sig: NodeJS.Signals): void {
    const pid = this.child.pid;
    if (!pid) return;
    try {
      process.kill(-pid, sig);
    } catch {
      try {
        process.kill(pid, sig);
      } catch {}
    }
  }
  /** SIGTERM the group, SIGKILL after the grace period. Always kills leftovers in the group. */
  async kill(graceMs = KILL_GRACE_MS): Promise<void> {
    this.signal("SIGTERM");
    const t = setTimeout(() => this.signal("SIGKILL"), graceMs);
    await this.exited;
    clearTimeout(t);
    this.signal("SIGKILL");
  }
  get finished(): boolean {
    return this.done;
  }
}

/** Reads newline-delimited lines with a per-line cap; oversized lines are dropped (and counted). */
export function readLines(child: ChildProcess, onLine: (line: string) => void, maxBytes = MAX_LINE_BYTES): { dropped: () => number; end: Promise<void> } {
  let buf = "";
  let skipping = false;
  let dropped = 0;
  const end = new Promise<void>((resolve) => {
    child.stdout!.setEncoding("utf-8");
    child.stdout!.on("data", (chunk: string) => {
      buf += chunk;
      let i: number;
      while ((i = buf.indexOf("\n")) >= 0) {
        const line = buf.slice(0, i);
        buf = buf.slice(i + 1);
        if (skipping) skipping = false;
        else if (line.trim()) onLine(line);
      }
      if (buf.length > maxBytes) {
        if (!skipping) dropped++;
        skipping = true;
        buf = "";
      }
    });
    child.stdout!.on("end", () => {
      if (!skipping && buf.trim()) onLine(buf);
      resolve();
    });
    child.stdout!.on("error", () => resolve());
  });
  return { dropped: () => dropped, end };
}

export function parseJson(line: string): any | null {
  try {
    const v = JSON.parse(line);
    return v && typeof v === "object" ? v : null;
  } catch {
    return null;
  }
}

/** At most one `progress` event per interval; everything else is dropped. */
export class ProgressLimiter {
  private last = 0;
  constructor(
    private emit: Emit,
    private intervalMs = PROGRESS_INTERVAL_MS,
    private now: () => number = Date.now,
  ) {}
  progress(summary: string, payload?: unknown): boolean {
    const t = this.now();
    if (this.last && t - this.last < this.intervalMs) return false;
    this.last = t;
    this.emit("progress", clip(summary), payload);
    return true;
  }
}

/** Tail buffer of assistant text, for the final summary. Never emitted as-is beyond SUMMARY_MAX. */
export class TextTail {
  private s = "";
  total = 0;
  add(t: string) {
    this.total += t.length;
    this.s = (this.s + t).slice(-2000);
  }
  text() {
    return this.s;
  }
}

/** Abort/timeout wiring: resolves reason when the signal fires or the wall clock elapses. */
export function watchdog(signal: AbortSignal, ms: number, onFire: (reason: "aborted" | "timeout") => void): () => void {
  const fire = (r: "aborted" | "timeout") => onFire(r);
  const timer = setTimeout(() => fire("timeout"), ms);
  const onAbort = () => fire("aborted");
  if (signal.aborted) queueMicrotask(onAbort);
  else signal.addEventListener("abort", onAbort, { once: true });
  return () => {
    clearTimeout(timer);
    signal.removeEventListener("abort", onAbort);
  };
}

export function tempDir0700(prefix: string): string {
  return fs.mkdtempSync(path.join(os.tmpdir(), prefix));
}

export interface StreamRun {
  exitCode: number | null;
  fired: "aborted" | "timeout" | null;
  stderr: string;
  malformed: number;
  dropped: number;
}

/**
 * Spawn a stream-json vendor CLI, feed `stdinText`, hand each parsed JSON line to `onMessage`.
 * Kills the whole process group on abort/timeout/finish. Never rejects for vendor failures.
 */
export async function runStreamJson(o: {
  cmd: string[];
  cwd: string;
  env: Record<string, string>;
  stdinText: string;
  signal: AbortSignal;
  timeoutMs: number;
  killGraceMs?: number;
  onMessage: (msg: any) => void;
}): Promise<StreamRun> {
  const proc = new Group(o.cmd, { cwd: o.cwd, env: o.env });
  let fired: "aborted" | "timeout" | null = null;
  let malformed = 0;
  const lines = readLines(proc.child, (l) => {
    const m = parseJson(l);
    if (m) {
      try {
        o.onMessage(m);
      } catch {}
    } else malformed++;
  });
  const stop = watchdog(o.signal, o.timeoutMs, (r) => {
    fired = r;
    void proc.kill(o.killGraceMs ?? KILL_GRACE_MS);
  });
  try {
    try {
      proc.child.stdin!.end(o.stdinText);
    } catch {}
    const exitCode = await proc.exited;
    await Promise.race([lines.end, new Promise((r) => setTimeout(r, 500))]);
    return { exitCode, fired, stderr: proc.stderr, malformed, dropped: lines.dropped() };
  } finally {
    stop();
    await proc.kill(0);
  }
}
