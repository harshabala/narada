import * as fs from "node:fs";
import * as path from "node:path";
import { PROJECT_NAME_RE } from "./security.ts";
import { EVENT_TYPES, type EventType, type Store } from "./store.ts";

export const MAX_LINE_BYTES = 64 * 1024;
export const MAX_FILE_BYTES = 10 * 1024 * 1024;
const MAX_EVENT_ID = 128;
const YEAR_MS = 365 * 24 * 3600 * 1000;
const DAY_MS = 24 * 3600 * 1000;

export interface ValidEvent {
  clientEventId: string;
  ts: string;
  project: string;
  actor: string;
  type: EventType;
  summary: string;
  payload: Record<string, unknown>;
}

export interface IngestResult {
  read: number;
  inserted: number;
  deduped: number;
  rejected: { line: number; reason: string }[];
}

export function parseFlags(rawArgs: string[]): { positional: string[]; flags: Record<string, string> } {
  const positional: string[] = [];
  const flags: Record<string, string> = {};
  for (let i = 0; i < rawArgs.length; i++) {
    const arg = rawArgs[i]!;
    if (!arg.startsWith("--")) {
      positional.push(arg);
      continue;
    }
    const eq = arg.indexOf("=");
    if (eq !== -1) {
      flags[arg.slice(2, eq).toLowerCase()] = arg.slice(eq + 1);
      continue;
    }
    const next = rawArgs[i + 1];
    if (next !== undefined && !next.startsWith("--")) {
      flags[arg.slice(2).toLowerCase()] = next;
      i++;
    } else {
      flags[arg.slice(2).toLowerCase()] = "true";
    }
  }
  return { positional, flags };
}

function isPlainObject(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

export function validateEvent(raw: unknown, now: number = Date.now()): ValidEvent | string {
  if (!isPlainObject(raw)) return "line is not a JSON object";
  const { client_event_id: id, ts, project, actor, type, summary, payload } = raw;
  if (typeof id !== "string" || !id.trim()) return "client_event_id is required";
  if (id.length > MAX_EVENT_ID) return `client_event_id too long (max ${MAX_EVENT_ID})`;
  if (typeof project !== "string" || !PROJECT_NAME_RE.test(project)) return "invalid project name";
  if (typeof actor !== "string" || !actor.trim()) return "actor is required";
  if (actor.trim().length > 80) return "actor too long (max 80)";
  if (typeof type !== "string" || !(EVENT_TYPES as readonly string[]).includes(type)) return "unknown event type";
  if (typeof summary !== "string") return "summary must be a string";
  if (summary.length > 8000) return "summary too long (max 8000)";
  if (typeof ts !== "string") return "ts must be an ISO-8601 string";
  const t = Date.parse(ts);
  if (Number.isNaN(t)) return "ts does not parse";
  if (t < now - YEAR_MS || t > now + DAY_MS) return "ts outside [now-1y, now+1d]";
  if (payload !== undefined && !isPlainObject(payload)) return "payload must be an object";
  let size: number;
  try {
    size = JSON.stringify(payload ?? {}).length;
  } catch {
    return "payload is not serializable";
  }
  if (size > 64_000) return "payload too large (max 64KB)";
  return {
    clientEventId: id,
    ts: new Date(t).toISOString(),
    project,
    actor: actor.trim(),
    type: type as EventType,
    summary,
    payload: (payload as Record<string, unknown> | undefined) ?? {},
  };
}

const dropProto = (key: string, value: unknown) => (key === "__proto__" ? undefined : value);

export function serializeEvent(e: {
  client_event_id: string;
  ts: string;
  project: string;
  actor: string;
  type: string;
  summary: string;
  payload?: unknown;
}): string {
  const line = JSON.stringify(e);
  if (Buffer.byteLength(line) + 1 > MAX_LINE_BYTES) throw new Error(`event line exceeds ${MAX_LINE_BYTES} bytes`);
  return `${line}\n`;
}

function* readLines(fd: number): Generator<{ line: number; text: string | null }> {
  const buf = Buffer.allocUnsafe(64 * 1024);
  let pending: Buffer[] = [];
  let pendingLen = 0;
  let overflow = false;
  let lineNo = 0;
  const flush = function* (): Generator<{ line: number; text: string | null }> {
    lineNo++;
    if (overflow) yield { line: lineNo, text: null };
    else if (pendingLen > 0) yield { line: lineNo, text: Buffer.concat(pending, pendingLen).toString("utf-8") };
    pending = [];
    pendingLen = 0;
    overflow = false;
  };
  for (;;) {
    const n = fs.readSync(fd, buf, 0, buf.length, null);
    if (n === 0) break;
    let start = 0;
    for (let i = 0; i < n; i++) {
      if (buf[i] !== 0x0a) continue;
      if (!overflow) {
        pending.push(Buffer.from(buf.subarray(start, i)));
        pendingLen += i - start;
        if (pendingLen > MAX_LINE_BYTES) overflow = true;
      }
      yield* flush();
      start = i + 1;
    }
    if (start < n && !overflow) {
      pending.push(Buffer.from(buf.subarray(start, n)));
      pendingLen += n - start;
      if (pendingLen > MAX_LINE_BYTES) {
        overflow = true;
        pending = [];
      }
    }
  }
  if (pendingLen > 0 || overflow) yield* flush();
}

export function ingestJsonl(
  file: string,
  opts: { store: Store; expectProject?: string; repoRoot?: string },
): IngestResult {
  const abs = path.resolve(file);
  const root = fs.realpathSync(opts.repoRoot ? path.resolve(opts.repoRoot) : path.dirname(path.dirname(abs)));
  const real = fs.realpathSync(abs);
  const rel = path.relative(root, real);
  if (rel === "" || rel.startsWith("..") || path.isAbsolute(rel)) {
    throw new Error(`Refusing ${file}: it resolves outside the repository root (${root}).`);
  }
  const size = fs.statSync(real).size;
  if (size > MAX_FILE_BYTES) {
    throw new Error(`Refusing ${file}: ${size} bytes exceeds the ${MAX_FILE_BYTES}-byte limit.`);
  }
  const tag = path.relative(root, abs).split(path.sep).join("/") || path.basename(abs);
  const result: IngestResult = { read: 0, inserted: 0, deduped: 0, rejected: [] };
  const reject = (line: number, reason: string) => result.rejected.push({ line, reason });

  const fd = fs.openSync(real, fs.constants.O_RDONLY);
  try {
    for (const { line, text } of readLines(fd)) {
      if (text === null) {
        result.read++;
        reject(line, `line exceeds ${MAX_LINE_BYTES} bytes`);
        continue;
      }
      if (!text.trim()) continue;
      result.read++;
      let parsed: unknown;
      try {
        parsed = JSON.parse(text, dropProto);
      } catch {
        reject(line, "invalid JSON");
        continue;
      }
      const ev = validateEvent(parsed, opts.store.clock());
      if (typeof ev === "string") {
        reject(line, ev);
        continue;
      }
      if (opts.expectProject !== undefined && ev.project !== opts.expectProject) {
        reject(line, `project "${ev.project}" does not match this repo's project`);
        continue;
      }
      try {
        const res = opts.store.appendEvent({
          project: ev.project,
          actor: ev.actor,
          type: ev.type,
          summary: ev.summary,
          payload: { ...ev.payload, ingested_from: tag },
          clientEventId: `ingest:${ev.project}:${ev.clientEventId}`,
          ts: ev.ts,
        });
        if (res.deduped) result.deduped++;
        else result.inserted++;
      } catch (err: any) {
        reject(line, String(err?.message ?? err).slice(0, 200));
      }
    }
  } finally {
    fs.closeSync(fd);
  }
  return result;
}
