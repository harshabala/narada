import * as fs from "node:fs";
import * as path from "node:path";
import { PROJECT_NAME_RE, naradaHome } from "./security.ts";
import { type AuditRow, openStore } from "./store.ts";

/**
 * Metadata-only audit trail. Nothing here ever receives tool arguments, summaries, tokens or free text:
 * every string field is either a fixed code or passes a strict sanitizer below.
 */
export interface AuditEntry {
  transport: "stdio" | "http" | "rest";
  tool: string;
  project?: string | null;
  actor?: string | null;
  ok: boolean;
  errorCode?: string | null;
  durationMs?: number;
  bytesIn?: number;
  bytesOut?: number;
}

export const AUDIT_MAX_FILES = 3; // active file plus two rotated copies
export const DEFAULT_AUDIT_MAX_BYTES = 5 * 1024 * 1024;

export function auditLogPath(): string {
  return path.join(naradaHome(), "audit.log");
}

export function auditMaxBytes(): number {
  const n = Number(process.env.NARADA_AUDIT_MAX_BYTES);
  return Number.isInteger(n) && n > 0 ? n : DEFAULT_AUDIT_MAX_BYTES;
}

// A run of this many alphanumerics looks like key material, not a name.
const SECRET_SHAPE = /[A-Za-z0-9]{24,}/;

export function safeProject(v: unknown): string | null {
  return typeof v === "string" && PROJECT_NAME_RE.test(v) && !SECRET_SHAPE.test(v) ? v : null;
}

export function safeActor(v: unknown): string | null {
  if (typeof v !== "string") return null;
  const t = v.trim();
  return /^[A-Za-z][A-Za-z0-9 ._\/-]{0,39}$/.test(t) && !SECRET_SHAPE.test(t) ? t : "other";
}

function safeCode(v: unknown): string | null {
  return typeof v === "string" && /^[a-z][a-z0-9_]{0,39}$/.test(v) ? v : v ? "error" : null;
}

function num(v: unknown): number {
  return typeof v === "number" && Number.isFinite(v) && v >= 0 ? Math.round(v) : 0;
}

function rotateIfNeeded(file: string, incoming: number): void {
  let size = 0;
  try {
    size = fs.statSync(file).size;
  } catch {
    return;
  }
  if (size + incoming <= auditMaxBytes()) return;
  for (let i = AUDIT_MAX_FILES - 1; i >= 1; i--) {
    const from = i === 1 ? file : `${file}.${i - 1}`;
    const to = `${file}.${i}`;
    try {
      fs.renameSync(from, to);
    } catch {}
  }
}

function appendMirror(row: Record<string, unknown>): void {
  const file = auditLogPath();
  fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
  const line = `${JSON.stringify(row)}\n`;
  rotateIfNeeded(file, Buffer.byteLength(line));
  fs.appendFileSync(file, line, { mode: 0o600 });
  try {
    fs.chmodSync(file, 0o600);
  } catch {}
}

/** Records one audit row. Never throws: an audit failure must not break the request being audited. */
export function recordAudit(e: AuditEntry): void {
  try {
    const row: Omit<AuditRow, "id"> = {
      ts: new Date().toISOString(),
      transport: e.transport,
      tool: /^[A-Za-z][A-Za-z0-9_ /.:-]{0,63}$/.test(e.tool) && !SECRET_SHAPE.test(e.tool.replace(/[_/ .:-]/g, "")) ? e.tool : "unknown",
      project: safeProject(e.project),
      actor: e.actor == null ? null : safeActor(e.actor),
      ok: e.ok,
      errorCode: safeCode(e.errorCode ?? null),
      durationMs: num(e.durationMs),
      bytesIn: num(e.bytesIn),
      bytesOut: num(e.bytesOut),
    };
    let id: number | null = null;
    try {
      id = openStore().appendAudit(row);
    } catch (err: any) {
      console.error(`narada: audit db write failed (${err?.code || err?.name || "error"})`);
    }
    try {
      appendMirror({
        id,
        ts: row.ts,
        transport: row.transport,
        tool: row.tool,
        project: row.project,
        actor: row.actor,
        ok: row.ok,
        error_code: row.errorCode,
        duration_ms: row.durationMs,
        bytes_in: row.bytesIn,
        bytes_out: row.bytesOut,
      });
    } catch (err: any) {
      console.error(`narada: audit log write failed (${err?.code || err?.name || "error"})`);
    }
  } catch {}
}
