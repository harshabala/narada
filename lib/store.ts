import { Database } from "bun:sqlite";
import { randomBytes, randomUUID } from "node:crypto";
import * as fs from "node:fs";
import * as path from "node:path";
import { resolveVaultPath } from "./paths.ts";
import { PROJECT_NAME_RE, naradaHome } from "./security.ts";

export const EVENT_TYPES = [
  "cycle_started",
  "claimed",
  "progress",
  "artifact",
  "issue",
  "blocked",
  "needs_review",
  "handoff",
  "goal_check",
  "unclaimed",
  "done",
  "approval.requested",
  "approval.resolved",
] as const;
export type EventType = (typeof EVENT_TYPES)[number];

export const DEFAULT_LEASE_SECONDS = 900;
export const MAX_LEASE_SECONDS = 24 * 3600;
export const DEFAULT_APPROVAL_TTL_SECONDS = 600;
const STATUS_EVENTS = ["blocked", "needs_review", "done", "progress", "cycle_started", "artifact", "handoff"];

/**
 * Post-append hooks. Fired after an event (or issue change) is committed, once per project per outermost write,
 * never inside a transaction. Hooks must not throw into the caller: failures are reported on stderr and swallowed.
 */
export type AppendHook = (store: Store, project: string) => void;
const appendHooks: AppendHook[] = [];

export function onEventsAppended(hook: AppendHook): () => void {
  appendHooks.push(hook);
  return () => {
    const i = appendHooks.indexOf(hook);
    if (i >= 0) appendHooks.splice(i, 1);
  };
}

export class ClaimConflictError extends Error {
  constructor(
    public owner: string,
    public until: string,
  ) {
    super(`claim_conflict: task is claimed by ${owner} until ${until}`);
  }
}

export class ClaimExpiredError extends Error {
  constructor() {
    super("claim_expired: the claim is unknown or its lease has expired; call claim again to take the task");
  }
}

export interface EventRow {
  id: number;
  ts: string;
  project: string;
  actor: string;
  type: EventType;
  summary: string;
  payload: unknown;
  clientEventId: string | null;
}

export interface TaskRow {
  id: string;
  project: string;
  title: string;
  status: "open" | "claimed" | "done";
  claimOwner: string | null;
  claimUntil: string | null;
}

export interface ActiveClaimRow {
  project: string;
  taskId: string;
  title: string;
  claimId: string;
  agent: string;
  claimUntil: string;
}

export interface IssueRow {
  id: number;
  project: string;
  severity: "info" | "warn" | "error";
  status: "open" | "closed";
  title: string;
  evidence: string | null;
  ts: string;
}

export interface ProjectRow {
  name: string;
  rootPath: string | null;
  createdTs: string;
}

export interface AuditRow {
  id: number;
  ts: string;
  transport: string;
  tool: string;
  project: string | null;
  actor: string | null;
  ok: boolean;
  errorCode: string | null;
  durationMs: number;
  bytesIn: number;
  bytesOut: number;
}

export type ApprovalStatus = "pending" | "approved" | "denied" | "expired";
export type ApprovalScope = "once" | "project";

export interface ApprovalRow {
  approvalId: string;
  approval_id: string;
  project: string;
  agent: string;
  actionSummary: string;
  action_summary: string;
  metadata: Record<string, unknown>;
  metadataJson: string;
  metadata_json: string;
  status: ApprovalStatus;
  scope: ApprovalScope;
  createdAt: string;
  created_at: string;
  expiresAt: string;
  expires_at: string;
  resolvedAt: string | null;
  resolved_at: string | null;
  resolvedBy: string | null;
  resolved_by: string | null;
  decisionReason: string | null;
  decision_reason: string | null;
}

export interface RequestApprovalOptions {
  approvalId?: string;
  approval_id?: string;
  project: string;
  agent: string;
  actionSummary?: string;
  action_summary?: string;
  summary?: string;
  metadata?: Record<string, unknown>;
  ttlSeconds?: number;
  ttl_seconds?: number;
}

export interface ResolveApprovalOptions {
  approvalId?: string;
  approval_id?: string;
  id?: string;
  decision: "approved" | "denied";
  resolvedBy?: string;
  resolved_by?: string;
  reason?: string;
  decisionReason?: string;
  decision_reason?: string;
  allowForProject?: boolean;
  allow_for_project?: boolean;
  scope?: ApprovalScope;
  transport?: string;
}

export interface ListApprovalsOptions {
  project?: string;
  status?: ApprovalStatus | "all";
}

export interface WaitForApprovalOptions {
  pollMs?: number;
  timeoutMs?: number;
  signal?: AbortSignal;
}

export const SCHEMA_VERSION = 6;

export function storePath(): string {
  return process.env.NARADA_DB_PATH || path.join(naradaHome(), "narada.db");
}

function assertProject(project: string): void {
  if (!PROJECT_NAME_RE.test(project)) throw new Error(`Invalid project name: ${JSON.stringify(project)}`);
}

function clip(value: string, max: number, label: string): string {
  if (value.length > max) throw new Error(`${label} is too long (max ${max} characters)`);
  return value;
}

export class Store {
  readonly db: Database;
  clock: () => number = () => Date.now();
  private txDepth = 0;
  private quietDepth = 0;
  private flushing = false;
  private dirty = new Set<string>();

  constructor(readonly file: string) {
    fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
    this.db = new Database(file, { create: true });
    try {
      fs.chmodSync(file, 0o600);
    } catch {}
    this.db.exec("PRAGMA busy_timeout = 5000");
    this.db.exec("PRAGMA synchronous = NORMAL");
    this.enableWal();
    this.db.transaction(() => this.migrate()).immediate();
  }

  private enableWal(): void {
    // Switching journal mode needs a lock; concurrent first-openers can still lose the race even with busy_timeout, so retry.
    for (let attempt = 0; ; attempt++) {
      try {
        this.db.exec("PRAGMA journal_mode = WAL");
        return;
      } catch (err: any) {
        if (attempt >= 50 || !/locked|busy/i.test(String(err?.message))) throw err;
        Bun.sleepSync(20 + attempt * 5);
      }
    }
  }

  private migrate(): void {
    this.db.exec(`
      CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ts TEXT NOT NULL,
        project TEXT NOT NULL,
        actor TEXT NOT NULL,
        type TEXT NOT NULL,
        summary TEXT NOT NULL DEFAULT '',
        payload TEXT NOT NULL DEFAULT '{}',
        client_event_id TEXT UNIQUE
      );
      CREATE INDEX IF NOT EXISTS events_project_id ON events (project, id);
      CREATE TABLE IF NOT EXISTS tasks (
        id TEXT PRIMARY KEY,
        project TEXT NOT NULL,
        title TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'open',
        claim_id TEXT,
        claim_owner TEXT,
        claim_until TEXT,
        created_ts TEXT NOT NULL
      );
      CREATE UNIQUE INDEX IF NOT EXISTS tasks_claim_id ON tasks (claim_id) WHERE claim_id IS NOT NULL;
      CREATE INDEX IF NOT EXISTS tasks_project ON tasks (project);
      CREATE INDEX IF NOT EXISTS tasks_active_claims ON tasks (claim_until) WHERE claim_id IS NOT NULL;
      CREATE TABLE IF NOT EXISTS issues (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        project TEXT NOT NULL,
        severity TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'open',
        title TEXT NOT NULL,
        evidence TEXT,
        created_ts TEXT NOT NULL
      );
      CREATE INDEX IF NOT EXISTS issues_project ON issues (project, status);
      CREATE TABLE IF NOT EXISTS projects (
        name TEXT PRIMARY KEY,
        root_path TEXT,
        created_ts TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS audit (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ts TEXT NOT NULL,
        transport TEXT NOT NULL,
        tool TEXT NOT NULL,
        project TEXT,
        actor TEXT,
        ok INTEGER NOT NULL,
        error_code TEXT,
        duration_ms INTEGER NOT NULL DEFAULT 0,
        bytes_in INTEGER NOT NULL DEFAULT 0,
        bytes_out INTEGER NOT NULL DEFAULT 0
      );
      CREATE TRIGGER IF NOT EXISTS audit_no_update BEFORE UPDATE ON audit BEGIN SELECT RAISE(ABORT, 'audit is append-only'); END;
      CREATE TRIGGER IF NOT EXISTS audit_no_delete BEFORE DELETE ON audit BEGIN SELECT RAISE(ABORT, 'audit is append-only'); END;
      CREATE TABLE IF NOT EXISTS approvals (
        approval_id TEXT PRIMARY KEY,
        project TEXT NOT NULL,
        agent TEXT NOT NULL,
        action_summary TEXT NOT NULL,
        metadata_json TEXT NOT NULL DEFAULT '{}',
        status TEXT NOT NULL DEFAULT 'pending',
        scope TEXT NOT NULL DEFAULT 'once',
        created_at TEXT NOT NULL,
        expires_at TEXT NOT NULL,
        resolved_at TEXT,
        resolved_by TEXT,
        decision_reason TEXT
      );
      CREATE INDEX IF NOT EXISTS idx_approvals_project_status ON approvals(project, status);
      CREATE TABLE IF NOT EXISTS agent_roster (
        name TEXT PRIMARY KEY,
        agent_key TEXT NOT NULL,
        launch TEXT NOT NULL DEFAULT '',
        tier TEXT NOT NULL DEFAULT 'standard',
        suited_to TEXT NOT NULL DEFAULT '',
        updated_ts TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS assignments (
        id TEXT PRIMARY KEY,
        project TEXT NOT NULL,
        task_id TEXT NOT NULL,
        from_agent TEXT NOT NULL,
        to_agent TEXT NOT NULL,
        to_key TEXT NOT NULL,
        spec TEXT NOT NULL,
        state TEXT NOT NULL DEFAULT 'pending',
        result TEXT NOT NULL DEFAULT '',
        superseded_by TEXT,
        created_ts TEXT NOT NULL,
        updated_ts TEXT NOT NULL
      );
      CREATE INDEX IF NOT EXISTS assignments_lookup ON assignments (project, to_key, state);
      CREATE TABLE IF NOT EXISTS learnings (
        id TEXT PRIMARY KEY,
        project TEXT NOT NULL,
        type TEXT NOT NULL,
        text TEXT NOT NULL,
        files TEXT NOT NULL,
        file_hashes TEXT NOT NULL,
        source TEXT NOT NULL,
        created_ts TEXT NOT NULL
      );
      CREATE INDEX IF NOT EXISTS learnings_project ON learnings (project, id);
      CREATE TABLE IF NOT EXISTS capacity (
        agent TEXT NOT NULL,
        window TEXT NOT NULL,
        used_pct REAL,
        resets_at TEXT,
        source TEXT NOT NULL CHECK (source IN ('live', 'estimated')),
        detail TEXT NOT NULL DEFAULT '',
        updated_ts TEXT NOT NULL,
        PRIMARY KEY (agent, window)
      );
      CREATE TABLE IF NOT EXISTS model_calls (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        session_id TEXT NOT NULL,
        agent TEXT NOT NULL,
        ts TEXT NOT NULL,
        model TEXT NOT NULL DEFAULT '',
        input INTEGER NOT NULL DEFAULT 0,
        output INTEGER NOT NULL DEFAULT 0,
        cache_read INTEGER NOT NULL DEFAULT 0,
        cache_write INTEGER NOT NULL DEFAULT 0,
        cost_usd REAL NOT NULL DEFAULT 0,
        duration_ms INTEGER NOT NULL DEFAULT 0,
        tool TEXT NOT NULL DEFAULT '',
        kind TEXT NOT NULL DEFAULT ''
      );
      CREATE INDEX IF NOT EXISTS model_calls_session_ts ON model_calls (session_id, ts);
      CREATE TABLE IF NOT EXISTS recipe_runs (
        id TEXT PRIMARY KEY,
        recipe TEXT NOT NULL,
        project TEXT NOT NULL,
        agent TEXT NOT NULL,
        assignment_id TEXT,
        started_ts TEXT NOT NULL,
        ended_ts TEXT,
        session_id TEXT,
        match TEXT NOT NULL DEFAULT 'none' CHECK (match IN ('marker', 'report', 'time', 'none')),
        tokens INTEGER,
        outcome TEXT NOT NULL DEFAULT 'unknown' CHECK (outcome IN ('done', 'declined', 'unfinished', 'unknown')),
        checks_passed TEXT
      );
      CREATE INDEX IF NOT EXISTS recipe_runs_project_started ON recipe_runs (project, started_ts DESC);
      INSERT INTO meta (key, value) VALUES ('schema_version', '${SCHEMA_VERSION}')
        ON CONFLICT(key) DO UPDATE SET value = excluded.value WHERE CAST(value AS INTEGER) < ${SCHEMA_VERSION};
    `);
  }

  /** Runs fn in an immediate transaction; append hooks fire once, after the outermost commit. */
  private tx<T>(fn: () => T): T {
    this.txDepth++;
    let out: T;
    try {
      out = this.db.transaction(fn).immediate();
    } catch (err) {
      this.txDepth--;
      if (this.txDepth === 0) this.dirty.clear();
      throw err;
    }
    this.txDepth--;
    if (this.txDepth === 0) this.flush();
    return out;
  }

  /** Suppresses append hooks while fn runs (bulk imports project once at the end). */
  quiet<T>(fn: () => T): T {
    this.quietDepth++;
    try {
      return fn();
    } finally {
      this.quietDepth--;
      if (this.quietDepth === 0 && this.txDepth === 0) this.dirty.clear();
    }
  }

  private touch(project: string): void {
    if (this.quietDepth > 0) return;
    this.dirty.add(project);
    if (this.txDepth === 0) this.flush();
  }

  private flush(): void {
    if (this.flushing || this.quietDepth > 0) return;
    this.flushing = true;
    try {
      // A hook may itself record a warning issue; give those one follow-up round.
      for (let round = 0; round < 2 && this.dirty.size > 0; round++) {
        const projects = [...this.dirty];
        this.dirty.clear();
        for (const project of projects) {
          for (const hook of [...appendHooks]) {
            try {
              hook(this, project);
            } catch (err: any) {
              console.error(`narada: post-append hook failed for ${project}: ${err?.message || err}`);
            }
          }
        }
      }
      this.dirty.clear();
    } finally {
      this.flushing = false;
    }
  }

  countEvents(project: string): number {
    assertProject(project);
    return (this.db.query("SELECT COUNT(*) AS n FROM events WHERE project = ?").get(project) as { n: number }).n;
  }

  /** Deletes imported events written by an older, lossy importer (payload.v < 2) so they can be re-imported faithfully. */
  purgeLegacyImports(project: string): number {
    assertProject(project);
    return this.db
      .query(
        "DELETE FROM events WHERE project = ? AND json_extract(payload, '$.imported') = 1 AND COALESCE(json_extract(payload, '$.v'), 0) < 2",
      )
      .run(project).changes;
  }

  appendAudit(r: Omit<AuditRow, "id">): number {
    const res = this.db
      .query("INSERT INTO audit (ts, transport, tool, project, actor, ok, error_code, duration_ms, bytes_in, bytes_out) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)")
      .run(r.ts, r.transport, r.tool, r.project, r.actor, r.ok ? 1 : 0, r.errorCode, r.durationMs, r.bytesIn, r.bytesOut);
    return Number(res.lastInsertRowid);
  }

  /** With sinceId: rows after it, oldest first. Without: the most recent `limit` rows, oldest first. */
  listAudit(opts: { sinceId?: number; limit?: number; project?: string } = {}): AuditRow[] {
    const limit = Math.max(1, Math.min(opts.limit ?? 50, 10_000));
    const where = opts.project === undefined ? "" : "AND project = ? COLLATE NOCASE";
    const scope = opts.project === undefined ? [] : [opts.project];
    const rows =
      opts.sinceId !== undefined
        ? (this.db.query(`SELECT * FROM audit WHERE id > ? ${where} ORDER BY id LIMIT ?`).all(opts.sinceId, ...scope, limit) as any[])
        : (this.db.query(`SELECT * FROM (SELECT * FROM audit WHERE 1 ${where} ORDER BY id DESC LIMIT ?) ORDER BY id`).all(...scope, limit) as any[]);
    return rows.map((r) => ({
      id: r.id,
      ts: r.ts,
      transport: r.transport,
      tool: r.tool,
      project: r.project,
      actor: r.actor,
      ok: r.ok === 1,
      errorCode: r.error_code,
      durationMs: r.duration_ms,
      bytesIn: r.bytes_in,
      bytesOut: r.bytes_out,
    }));
  }

  getMeta(key: string): string | null {
    const row = this.db.query("SELECT value FROM meta WHERE key = ?").get(key) as { value: string } | null;
    return row ? row.value : null;
  }

  setMeta(key: string, value: string): void {
    this.db.query("INSERT INTO meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value").run(key, value);
  }

  /**
   * Returns the existing spelling of `project` when one differs only by case. Export folders live on
   * case-insensitive filesystems, so "narada" and "Narada" must never become two projects.
   */
  canonicalProject(project: string): string {
    assertProject(project);
    const row = this.db
      .query(
        // Registered projects win, then the spelling with the most history.
        `SELECT name FROM (
           SELECT name, 0 AS rank, 0 AS n FROM projects WHERE name = ?1 COLLATE NOCASE
           UNION ALL
           SELECT project, 1, COUNT(*) FROM events WHERE project = ?1 COLLATE NOCASE GROUP BY project
         ) ORDER BY rank, n DESC, (name = ?1) DESC LIMIT 1`,
      )
      .get(project) as { name: string } | null;
    return row?.name ?? project;
  }

  registerProject(name: string, rootPath: string | null): boolean {
    name = this.canonicalProject(name);
    const res = this.db
      .query("INSERT OR IGNORE INTO projects (name, root_path, created_ts) VALUES (?, ?, ?)")
      .run(name, rootPath, this.nowIso());
    return res.changes > 0;
  }

  getProject(name: string): ProjectRow | null {
    assertProject(name);
    const r = this.db.query("SELECT * FROM projects WHERE name = ?").get(name) as any;
    return r ? { name: r.name, rootPath: r.root_path, createdTs: r.created_ts } : null;
  }

  listProjects(): ProjectRow[] {
    return (this.db.query("SELECT * FROM projects ORDER BY name").all() as any[]).map((r) => ({
      name: r.name,
      rootPath: r.root_path,
      createdTs: r.created_ts,
    }));
  }

  private nowIso(): string {
    return new Date(this.clock()).toISOString();
  }

  appendEvent(e: {
    project: string;
    actor: string;
    type: EventType;
    summary?: string;
    payload?: unknown;
    clientEventId?: string;
    ts?: string;
  }): { id: number; deduped: boolean } {
    e = { ...e, project: this.canonicalProject(e.project) };
    if (!EVENT_TYPES.includes(e.type)) throw new Error(`Unknown event type: ${JSON.stringify(e.type)}`);
    const actor = clip((e.actor || "").trim(), 80, "actor");
    if (!actor) throw new Error("actor cannot be empty");
    const summary = clip(e.summary ?? "", 8000, "summary");
    const payload = JSON.stringify(e.payload ?? {});
    clip(payload, 64_000, "payload");
    const clientEventId = e.clientEventId ? clip(e.clientEventId, 200, "client_event_id") : null;

    const existing = () =>
      clientEventId
        ? (this.db.query("SELECT id FROM events WHERE client_event_id = ?").get(clientEventId) as { id: number } | null)
        : null;
    const seen = existing();
    if (seen) return { id: seen.id, deduped: true };
    try {
      const res = this.db
        .query("INSERT INTO events (ts, project, actor, type, summary, payload, client_event_id) VALUES (?, ?, ?, ?, ?, ?, ?)")
        .run(e.ts ?? this.nowIso(), e.project, actor, e.type, summary, payload, clientEventId);
      const id = Number(res.lastInsertRowid);
      this.touch(e.project);
      return { id, deduped: false };
    } catch (err: any) {
      const raced = existing();
      if (raced) return { id: raced.id, deduped: true };
      throw err;
    }
  }

  listEvents(opts: { project?: string; sinceId?: number; limit?: number; types?: EventType[]; parsePayload?: boolean } = {}): EventRow[] {
    const where: string[] = ["id > ?"];
    const args: (string | number)[] = [opts.sinceId ?? 0];
    if (opts.project) {
      assertProject(opts.project);
      where.push("project = ?");
      args.push(opts.project);
    }
    if (opts.types?.length) {
      where.push(`type IN (${opts.types.map(() => "?").join(",")})`);
      args.push(...opts.types);
    }
    const limit = Math.min(Math.max(opts.limit ?? 100, 1), 1000);
    const rows = this.db
      .query(`SELECT * FROM events WHERE ${where.join(" AND ")} ORDER BY id ASC LIMIT ${limit}`)
      .all(...args) as any[];
    const parsePayload = opts.parsePayload !== false;
    return parsePayload ? rows.map(this.toEvent) : rows.map(this.toEventBrief);
  }

  recentEvents(limit = 5): EventRow[] {
    const cap = Math.min(Math.max(limit, 1), 50);
    const rows = this.db
      .query("SELECT * FROM events ORDER BY id DESC LIMIT ?")
      .all(cap) as any[];
    return rows.map(this.toEvent);
  }

  eventByClientId(clientEventId: string): EventRow | null {
    const r = this.db.query("SELECT * FROM events WHERE client_event_id = ?").get(clientEventId) as any;
    return r ? this.toEvent(r) : null;
  }

  maxEventId(): number {
    const r = this.db.query("SELECT COALESCE(MAX(id), 0) AS m FROM events").get() as { m: number };
    return r.m;
  }

  private toEvent = (r: any): EventRow => ({
    id: r.id,
    ts: r.ts,
    project: r.project,
    actor: r.actor,
    type: r.type,
    summary: r.summary,
    payload: JSON.parse(r.payload),
    clientEventId: r.client_event_id,
  });

  /** Same row mapping without JSON.parse of payload (SSE briefs discard it). */
  private toEventBrief = (r: any): EventRow => ({
    id: r.id,
    ts: r.ts,
    project: r.project,
    actor: r.actor,
    type: r.type,
    summary: r.summary,
    payload: undefined,
    clientEventId: r.client_event_id,
  });

  getClaim(claimId: string): { project: string; taskId: string; owner: string; until: string; live: boolean } | null {
    const row = this.db.query("SELECT * FROM tasks WHERE claim_id = ?").get(claimId) as any;
    if (!row) return null;
    return { project: row.project, taskId: row.id, owner: row.claim_owner, until: row.claim_until, live: row.claim_until > this.nowIso() };
  }

  /** Runs fn once per key; a retry with the same key returns the first result. */
  once<T>(key: string, fn: () => T): T {
    return this.tx(() => {
      const hit = this.db.query("SELECT value FROM meta WHERE key = ?").get(`once:${key}`) as { value: string } | null;
      if (hit) return JSON.parse(hit.value) as T;
      const out = fn();
      this.db.query("INSERT INTO meta (key, value) VALUES (?, ?)").run(`once:${key}`, JSON.stringify(out ?? null));
      return out;
    });
  }

  /** Appends an event and extends the lease of a live claim in one transaction. */
  postEventWithClaim(
    claimId: string,
    e: { project: string; actor: string; type: EventType; summary?: string; payload?: unknown; clientEventId?: string },
    ttlSeconds?: number,
  ): { id: number; deduped: boolean; expiresAt: string } {
    return this.tx(() => {
        const row = this.db.query("SELECT * FROM tasks WHERE claim_id = ?").get(claimId) as any;
        if (!row || row.claim_until <= this.nowIso() || row.project !== e.project) throw new ClaimExpiredError();
        const { until } = this.leaseUntil(ttlSeconds);
        const res = this.appendEvent({ ...e, payload: { ...(e.payload as object | undefined), claim_id: claimId, task_id: row.id } });
        if (!res.deduped) this.db.query("UPDATE tasks SET claim_until = ? WHERE id = ?").run(until, row.id);
        return { ...res, expiresAt: until };
      });
  }

  createTask(project: string, title: string): string {
    project = this.canonicalProject(project);
    const clean = clip(title.trim(), 500, "title");
    if (!clean) throw new Error("Task title cannot be empty");
    const id = `t_${randomBytes(4).toString("hex")}`;
    this.db.query("INSERT INTO tasks (id, project, title, created_ts) VALUES (?, ?, ?, ?)").run(id, project, clean, this.nowIso());
    return id;
  }

  completeTask(project: string, taskId: string, actor: string = "human"): void {
    assertProject(project);
    this.tx(() => {
      const row = this.db.query("SELECT * FROM tasks WHERE id = ? AND project = ?").get(taskId, project) as any;
      if (!row) throw new Error(`Task "${taskId}" does not exist in project "${project}".`);
      this.db.query("UPDATE tasks SET status = 'done', claim_id = NULL, claim_owner = NULL, claim_until = NULL WHERE id = ?").run(taskId);
      this.appendEvent({
        project,
        actor,
        type: "done",
        summary: row.title,
        payload: { task_id: taskId },
      });
    });
  }

  listTasks(project: string): TaskRow[] {
    assertProject(project);
    this.sweepExpired(project);
    return (this.db.query("SELECT * FROM tasks WHERE project = ? ORDER BY created_ts, id").all(project) as any[]).map(this.toTask);
  }

  listActiveClaims(): ActiveClaimRow[] {
    this.sweepExpired();
    const now = this.nowIso();
    const rows = this.db
      .query("SELECT * FROM tasks WHERE claim_id IS NOT NULL AND claim_until > ? ORDER BY claim_until ASC")
      .all(now) as any[];
    return rows.map((r) => ({
      project: r.project,
      taskId: r.id,
      title: r.title,
      claimId: r.claim_id,
      agent: r.claim_owner,
      claimUntil: r.claim_until,
    }));
  }

  private toTask = (r: any): TaskRow => ({
    id: r.id,
    project: r.project,
    title: r.title,
    status: r.status,
    claimOwner: r.claim_owner,
    claimUntil: r.claim_until,
  });

  private leaseUntil(ttlSeconds: number | undefined): { until: string; ttl: number } {
    const ttl = Math.min(Math.max(Math.floor(ttlSeconds ?? DEFAULT_LEASE_SECONDS), 1), MAX_LEASE_SECONDS);
    return { until: new Date(this.clock() + ttl * 1000).toISOString(), ttl };
  }

  claimTask(opts: { project: string; taskId: string; agent: string; ttlSeconds?: number }): {
    claimId: string;
    expiresAt: string;
    taskId: string;
  } {
    assertProject(opts.project);
    const agent = clip((opts.agent || "").trim(), 80, "agent");
    if (!agent) throw new Error("agent cannot be empty");
    const { until } = this.leaseUntil(opts.ttlSeconds);

    return this.tx(() => {
        const row = this.db.query("SELECT * FROM tasks WHERE id = ? AND project = ?").get(opts.taskId, opts.project) as any;
        if (!row) throw new Error(`Task "${opts.taskId}" does not exist in project "${opts.project}".`);
        if (row.status === "done") throw new Error(`Task "${opts.taskId}" is already done.`);
        const now = this.nowIso();
        const live = row.claim_id && row.claim_until > now;
        if (live && row.claim_owner !== agent) throw new ClaimConflictError(row.claim_owner, row.claim_until);
        if (live) {
          this.db.query("UPDATE tasks SET claim_until = ? WHERE id = ?").run(until, row.id);
          return { claimId: row.claim_id as string, expiresAt: until, taskId: row.id as string };
        }
        if (row.claim_id) this.expireRow(row, now);
        const claimId = randomUUID();
        this.db
          .query("UPDATE tasks SET status = 'claimed', claim_id = ?, claim_owner = ?, claim_until = ? WHERE id = ?")
          .run(claimId, agent, until, row.id);
        this.appendEvent({
          project: opts.project,
          actor: agent,
          type: "claimed",
          summary: row.title,
          payload: { task_id: row.id, expires_at: until },
        });
        return { claimId, expiresAt: until, taskId: row.id as string };
      });
  }

  heartbeat(claimId: string, ttlSeconds?: number): { expiresAt: string } {
    const { until } = this.leaseUntil(ttlSeconds);
    return this.tx(() => {
        const row = this.db.query("SELECT * FROM tasks WHERE claim_id = ?").get(claimId) as any;
        if (!row || row.claim_until <= this.nowIso()) throw new ClaimExpiredError();
        this.db.query("UPDATE tasks SET claim_until = ? WHERE id = ?").run(until, row.id);
        return { expiresAt: until };
      });
  }

  releaseClaim(claimId: string, opts: { done?: boolean; actor?: string } = {}): { taskId: string } {
    return this.tx(() => {
        const row = this.db.query("SELECT * FROM tasks WHERE claim_id = ?").get(claimId) as any;
        if (!row || row.claim_until <= this.nowIso()) throw new ClaimExpiredError();
        this.db
          .query("UPDATE tasks SET status = ?, claim_id = NULL, claim_owner = NULL, claim_until = NULL WHERE id = ?")
          .run(opts.done ? "done" : "open", row.id);
        this.appendEvent({
          project: row.project,
          actor: opts.actor || row.claim_owner,
          type: opts.done ? "done" : "unclaimed",
          summary: row.title,
          payload: { task_id: row.id },
        });
        return { taskId: row.id as string };
      });
  }

  private expireRow(row: any, now: string): void {
    this.db
      .query("UPDATE tasks SET status = 'open', claim_id = NULL, claim_owner = NULL, claim_until = NULL WHERE id = ?")
      .run(row.id);
    this.appendEvent({
      project: row.project,
      actor: "narada",
      type: "unclaimed",
      summary: row.title,
      payload: { task_id: row.id, reason: "expired", previous_owner: row.claim_owner, expired_at: row.claim_until },
    });
    const title = `Claim expired: ${row.title}`;
    const dup = this.db.query("SELECT id FROM issues WHERE project = ? AND title = ? AND status = 'open'").get(row.project, title);
    if (!dup) {
      this.db
        .query("INSERT INTO issues (project, severity, title, evidence, created_ts) VALUES (?, 'warn', ?, ?, ?)")
        .run(row.project, title, `Held by ${row.claim_owner}; lease ended ${row.claim_until}`, now);
    }
  }

  sweepExpired(project?: string): number {
    return this.tx(() => {
        const now = this.nowIso();
        const rows = (project
          ? this.db.query("SELECT * FROM tasks WHERE claim_id IS NOT NULL AND claim_until <= ? AND project = ?").all(now, project)
          : this.db.query("SELECT * FROM tasks WHERE claim_id IS NOT NULL AND claim_until <= ?").all(now)) as any[];
        for (const row of rows) this.expireRow(row, now);
        return rows.length;
      });
  }

  openIssue(opts: {
    project: string;
    severity: IssueRow["severity"];
    title: string;
    evidence?: string;
    actor?: string;
    clientEventId?: string;
  }): number {
    opts = { ...opts, project: this.canonicalProject(opts.project) };
    if (!["info", "warn", "error"].includes(opts.severity)) throw new Error(`Invalid severity: ${JSON.stringify(opts.severity)}`);
    const title = clip(opts.title.trim(), 500, "title");
    if (!title) throw new Error("Issue title cannot be empty");
    const evidence = opts.evidence ? clip(opts.evidence, 8000, "evidence") : null;
    return this.tx(() => {
        if (opts.clientEventId) {
          const seen = this.eventByClientId(opts.clientEventId);
          const prior = (seen?.payload as { issue_id?: number } | undefined)?.issue_id;
          if (seen && typeof prior === "number") return prior;
        }
        const res = this.db
          .query("INSERT INTO issues (project, severity, title, evidence, created_ts) VALUES (?, ?, ?, ?, ?)")
          .run(opts.project, opts.severity, title, evidence, this.nowIso());
        const id = Number(res.lastInsertRowid);
        this.appendEvent({
          project: opts.project,
          actor: opts.actor || "unknown",
          type: "issue",
          summary: title,
          payload: { issue_id: id, severity: opts.severity },
          clientEventId: opts.clientEventId,
        });
        return id;
      });
  }

  closeIssue(id: number): void {
    const row = this.db.query("SELECT project FROM issues WHERE id = ?").get(id) as { project: string } | null;
    const res = this.db.query("UPDATE issues SET status = 'closed' WHERE id = ? AND status = 'open'").run(id);
    if (res.changes === 0) throw new Error(`Issue ${id} does not exist or is already closed.`);
    if (row) this.touch(row.project);
  }

  listIssues(opts: { project?: string; status?: "open" | "closed" } = {}): IssueRow[] {
    const where: string[] = [];
    const args: string[] = [];
    if (opts.project) {
      assertProject(opts.project);
      where.push("project = ?");
      args.push(opts.project);
    }
    if (opts.status) {
      where.push("status = ?");
      args.push(opts.status);
    }
    const sql = `SELECT * FROM issues ${where.length ? `WHERE ${where.join(" AND ")}` : ""} ORDER BY id`;
    return (this.db.query(sql).all(...args) as any[]).map((r) => ({
      id: r.id,
      project: r.project,
      severity: r.severity,
      status: r.status,
      title: r.title,
      evidence: r.evidence,
      ts: r.created_ts,
    }));
  }

  isArchived(project: string): boolean {
    if (this.getMeta(`archived:${project}`) === "1") return true;
    try {
      const vaultPath = this.getMeta(`vault_path:${project}`) || resolveVaultPath();
      if (vaultPath) {
        if (
          fs.existsSync(path.join(vaultPath, "My Projects", ".archive", project)) ||
          fs.existsSync(path.join(vaultPath, ".archive", project))
        ) {
          return true;
        }
      }
    } catch {}
    return false;
  }

  attention(): { project: string; reasons: string[] }[] {
    this.sweepExpired();
    const projects = this.db
      .query("SELECT project FROM events UNION SELECT project FROM issues UNION SELECT project FROM tasks ORDER BY project")
      .all() as { project: string }[];
    if (!projects.length) return [];

    const archived = new Set<string>();
    const vaultByProject = new Map<string, string>();
    const metas = this.db
      .query("SELECT key, value FROM meta WHERE key LIKE 'archived:%' OR key LIKE 'vault_path:%'")
      .all() as { key: string; value: string }[];
    for (const m of metas) {
      if (m.key.startsWith("archived:") && m.value === "1") archived.add(m.key.slice("archived:".length));
      else if (m.key.startsWith("vault_path:")) vaultByProject.set(m.key.slice("vault_path:".length), m.value);
    }
    const defaultVault = resolveVaultPath();
    const names = projects.map((p) => p.project).filter((project) => {
      if (archived.has(project)) return false;
      try {
        const vaultPath = vaultByProject.get(project) || defaultVault;
        if (
          vaultPath &&
          (fs.existsSync(path.join(vaultPath, "My Projects", ".archive", project)) ||
            fs.existsSync(path.join(vaultPath, ".archive", project)))
        ) {
          return false;
        }
      } catch {}
      return true;
    });
    if (!names.length) return [];

    const lastByProject = new Map<string, string>();
    const lastRows = this.db
      .query(
        `SELECT e.project, e.type FROM events e
         INNER JOIN (
           SELECT project, MAX(id) AS id FROM events WHERE type IN (${STATUS_EVENTS.map(() => "?").join(",")}) GROUP BY project
         ) t ON e.id = t.id`,
      )
      .all(...STATUS_EVENTS) as { project: string; type: string }[];
    for (const r of lastRows) lastByProject.set(r.project, r.type);

    const issuesByProject = new Map<string, { severity: string; n: number }[]>();
    const issueRows = this.db
      .query(
        "SELECT project, severity, COUNT(*) AS n FROM issues WHERE status = 'open' AND severity IN ('warn','error') GROUP BY project, severity ORDER BY project, severity",
      )
      .all() as { project: string; severity: string; n: number }[];
    for (const r of issueRows) {
      const list = issuesByProject.get(r.project);
      if (list) list.push(r);
      else issuesByProject.set(r.project, [r]);
    }

    const out: { project: string; reasons: string[] }[] = [];
    for (const project of names) {
      const reasons: string[] = [];
      const last = lastByProject.get(project);
      if (last === "blocked") reasons.push("blocked");
      if (last === "needs_review") reasons.push("needs_review");
      for (const o of issuesByProject.get(project) ?? []) {
        reasons.push(`${o.n} open ${o.severity} issue${o.n === 1 ? "" : "s"}`);
      }
      if (reasons.length) out.push({ project, reasons });
    }
    return out;
  }

  private toApproval = (r: any): ApprovalRow => {
    let metadata: Record<string, unknown> = {};
    try {
      const parsed = JSON.parse(r.metadata_json || "{}");
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) metadata = parsed;
    } catch {}
    const metadataJson = typeof r.metadata_json === "string" ? r.metadata_json : "{}";
    return {
      approvalId: r.approval_id,
      approval_id: r.approval_id,
      project: r.project,
      agent: r.agent,
      actionSummary: r.action_summary,
      action_summary: r.action_summary,
      metadata,
      metadataJson,
      metadata_json: metadataJson,
      status: r.status as ApprovalStatus,
      scope: r.scope as ApprovalScope,
      createdAt: r.created_at,
      created_at: r.created_at,
      expiresAt: r.expires_at,
      expires_at: r.expires_at,
      resolvedAt: r.resolved_at ?? null,
      resolved_at: r.resolved_at ?? null,
      resolvedBy: r.resolved_by ?? null,
      resolved_by: r.resolved_by ?? null,
      decisionReason: r.decision_reason ?? null,
      decision_reason: r.decision_reason ?? null,
    };
  };

  private actionKeyOf(actionSummary: string, metadata: Record<string, unknown>): string | null {
    const k = metadata?.kind ?? metadata?.action ?? metadata?.tool ?? metadata?.tool_name;
    return typeof k === "string" && k.trim() ? k.trim() : null;
  }

  sweepExpiredApprovals(project?: string): number {
    const now = this.nowIso();
    const res = project
      ? this.db
          .query("UPDATE approvals SET status = 'expired', resolved_at = COALESCE(resolved_at, ?) WHERE status = 'pending' AND expires_at <= ? AND project = ?")
          .run(now, now, project)
      : this.db
          .query("UPDATE approvals SET status = 'expired', resolved_at = COALESCE(resolved_at, ?) WHERE status = 'pending' AND expires_at <= ?")
          .run(now, now);
    return res.changes;
  }

  requestApproval(opts: RequestApprovalOptions): ApprovalRow {
    opts = { ...opts, project: this.canonicalProject(opts.project) };
    const agent = clip((opts.agent || "").trim(), 80, "agent");
    if (!agent) throw new Error("agent cannot be empty");
    const rawSummary = (opts.actionSummary ?? opts.action_summary ?? opts.summary ?? "").trim();
    const actionSummary = clip(rawSummary, 2000, "actionSummary");
    if (!actionSummary) throw new Error("actionSummary cannot be empty");
    const metadata = opts.metadata && typeof opts.metadata === "object" && !Array.isArray(opts.metadata) ? opts.metadata : {};
    const metadataJson = clip(JSON.stringify(metadata), 64_000, "metadata");
    const ttl = Math.min(Math.max(Math.floor(opts.ttlSeconds ?? opts.ttl_seconds ?? DEFAULT_APPROVAL_TTL_SECONDS), 1), MAX_LEASE_SECONDS);
    const createdAt = this.nowIso();
    const expiresAt = new Date(this.clock() + ttl * 1000).toISOString();
    const approvalId = opts.approvalId ?? opts.approval_id ?? `apr_${randomBytes(6).toString("hex")}`;

    return this.tx(() => {
      this.sweepExpiredApprovals(opts.project);
      const reqKey = this.actionKeyOf(actionSummary, metadata);
      const blankets = this.db
        .query("SELECT * FROM approvals WHERE project = ? AND status = 'approved' AND scope = 'project' ORDER BY resolved_at DESC, created_at DESC")
        .all(opts.project) as any[];
      const matchedBlanket = blankets.find((b) => {
        if (b.action_summary === actionSummary) return true;
        let bMeta: Record<string, unknown> = {};
        try {
          bMeta = JSON.parse(b.metadata_json || "{}");
        } catch {}
        const bKey = this.actionKeyOf(b.action_summary, bMeta);
        if (bKey !== null && reqKey !== null) return bKey === reqKey;
        if (bKey === null && reqKey === null) return true;
        return false;
      });

      if (matchedBlanket) {
        const resolvedBy = matchedBlanket.resolved_by || "human";
        const reason = matchedBlanket.decision_reason || "auto-approved by project scope";
        this.db
          .query(
            `INSERT INTO approvals (approval_id, project, agent, action_summary, metadata_json, status, scope, created_at, expires_at, resolved_at, resolved_by, decision_reason)
             VALUES (?, ?, ?, ?, ?, 'approved', 'project', ?, ?, ?, ?, ?)`,
          )
          .run(approvalId, opts.project, agent, actionSummary, metadataJson, createdAt, expiresAt, createdAt, resolvedBy, reason);
        this.appendEvent({
          project: opts.project,
          actor: agent,
          type: "approval.requested",
          summary: actionSummary,
          payload: { approval_id: approvalId, agent, action_summary: actionSummary, expires_at: expiresAt, metadata },
        });
        this.appendEvent({
          project: opts.project,
          actor: resolvedBy,
          type: "approval.resolved",
          summary: `approved: ${actionSummary}`,
          payload: { approval_id: approvalId, decision: "approved", scope: "project", resolved_by: resolvedBy, auto: true },
        });
      } else {
        this.db
          .query(
            `INSERT INTO approvals (approval_id, project, agent, action_summary, metadata_json, status, scope, created_at, expires_at)
             VALUES (?, ?, ?, ?, ?, 'pending', 'once', ?, ?)`,
          )
          .run(approvalId, opts.project, agent, actionSummary, metadataJson, createdAt, expiresAt);
        this.appendEvent({
          project: opts.project,
          actor: agent,
          type: "approval.requested",
          summary: actionSummary,
          payload: { approval_id: approvalId, agent, action_summary: actionSummary, expires_at: expiresAt, metadata },
        });
      }
      const row = this.db.query("SELECT * FROM approvals WHERE approval_id = ?").get(approvalId) as any;
      return this.toApproval(row);
    });
  }

  resolveApproval(opts: ResolveApprovalOptions): ApprovalRow {
    const approvalId = (opts.approvalId ?? opts.approval_id ?? opts.id ?? "").trim();
    if (!approvalId) throw new Error("approvalId cannot be empty");
    if (opts.decision !== "approved" && opts.decision !== "denied") {
      throw new Error(`Invalid approval decision: ${JSON.stringify(opts.decision)}`);
    }
    const resolvedBy = clip((opts.resolvedBy ?? opts.resolved_by ?? "human").trim(), 80, "resolvedBy") || "human";
    const rawReason = opts.reason ?? opts.decisionReason ?? opts.decision_reason;
    const reason = typeof rawReason === "string" && rawReason.trim() ? clip(rawReason.trim(), 2000, "reason") : null;
    const allowForProject = Boolean(opts.allowForProject ?? opts.allow_for_project ?? opts.scope === "project");
    const scope: ApprovalScope = opts.decision === "approved" && allowForProject ? "project" : "once";

    return this.tx(() => {
      this.sweepExpiredApprovals();
      const existing = this.db.query("SELECT * FROM approvals WHERE approval_id = ?").get(approvalId) as any;
      if (!existing) throw new Error(`Approval "${approvalId}" does not exist.`);
      if (existing.status === "expired") throw new Error(`Approval "${approvalId}" has expired.`);
      if (existing.status !== "pending") throw new Error(`Approval "${approvalId}" is already ${existing.status}.`);

      const resolvedAt = this.nowIso();
      this.db
        .query("UPDATE approvals SET status = ?, scope = ?, resolved_at = ?, resolved_by = ?, decision_reason = ? WHERE approval_id = ?")
        .run(opts.decision, scope, resolvedAt, resolvedBy, reason, approvalId);
      this.appendEvent({
        project: existing.project,
        actor: resolvedBy,
        type: "approval.resolved",
        summary: `${opts.decision}: ${existing.action_summary}`,
        payload: {
          approval_id: approvalId,
          decision: opts.decision,
          scope,
          resolved_by: resolvedBy,
          ...(reason ? { reason } : {}),
        },
      });
      this.appendAudit({
        ts: resolvedAt,
        transport: opts.transport ?? "local",
        tool: "approval.resolve",
        project: existing.project,
        actor: resolvedBy,
        ok: true,
        errorCode: null,
        durationMs: 0,
        bytesIn: 0,
        bytesOut: 0,
      });
      const updated = this.db.query("SELECT * FROM approvals WHERE approval_id = ?").get(approvalId) as any;
      return this.toApproval(updated);
    });
  }

  getApproval(approvalId: string): ApprovalRow | null {
    this.sweepExpiredApprovals();
    const row = this.db.query("SELECT * FROM approvals WHERE approval_id = ?").get(approvalId) as any;
    return row ? this.toApproval(row) : null;
  }

  listApprovals(opts: ListApprovalsOptions = {}): ApprovalRow[] {
    this.sweepExpiredApprovals(opts.project);
    const where: string[] = [];
    const args: string[] = [];
    if (opts.project) {
      assertProject(opts.project);
      where.push("project = ?");
      args.push(opts.project);
    }
    if (opts.status && opts.status !== "all") {
      where.push("status = ?");
      args.push(opts.status);
    }
    const sql = `SELECT * FROM approvals ${where.length ? `WHERE ${where.join(" AND ")}` : ""} ORDER BY created_at DESC, rowid DESC`;
    return (this.db.query(sql).all(...args) as any[]).map(this.toApproval);
  }

  async waitForApproval(approvalId: string, opts: WaitForApprovalOptions = {}): Promise<ApprovalRow> {
    const pollMs = Math.max(5, opts.pollMs ?? 50);
    const timeoutMs = Math.max(1, opts.timeoutMs ?? DEFAULT_APPROVAL_TTL_SECONDS * 1000);
    const startWall = Date.now();
    const startClock = this.clock();

    for (;;) {
      const row = this.getApproval(approvalId);
      if (!row) throw new Error(`Approval "${approvalId}" does not exist.`);
      if (row.status !== "pending") return row;

      const elapsedWall = Date.now() - startWall;
      const elapsedClock = this.clock() - startClock;
      if (opts.signal?.aborted || elapsedWall >= timeoutMs || elapsedClock >= timeoutMs) {
        const now = this.nowIso();
        this.db
          .query("UPDATE approvals SET status = 'expired', resolved_at = COALESCE(resolved_at, ?) WHERE approval_id = ? AND status = 'pending'")
          .run(now, approvalId);
        return this.getApproval(approvalId)!;
      }

      await Bun.sleep(Math.min(pollMs, Math.max(1, timeoutMs - elapsedWall)));
    }
  }

  integrityCheck(): string {
    const row = this.db.query("PRAGMA integrity_check").get() as { integrity_check: string };
    return row.integrity_check;
  }

  purgeProject(project: string): void {
    assertProject(project);
    this.db.transaction(() => {
      for (const table of ["events", "tasks", "issues", "approvals"]) this.db.query(`DELETE FROM ${table} WHERE project = ?`).run(project);
    })();
  }

  closed = false;

  close(): void {
    this.closed = true;
    this.db.close();
  }
}

let cached: Store | null = null;

export function openStore(file: string = storePath()): Store {
  if (cached && cached.file === file && !cached.closed) return cached;
  cached?.close();
  cached = new Store(file);
  return cached;
}

export function closeStore(): void {
  cached?.close();
  cached = null;
}
