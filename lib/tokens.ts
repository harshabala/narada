// Token baseline: reads what each agent already writes to disk (read-only), never stores or returns content.
// Formats are documented in docs/token-sources.md. Only numbers, timestamps, tool names and project names leave this file.
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { loadConfig } from "./config.ts";

export type TokenAgent = "claude-code" | "codex" | "grok" | "antigravity";

export interface Usage {
  /** Everything the model processed: fresh + cached. */
  total: number;
  /** Not served from a prompt cache: new input, cache writes and output. */
  fresh: number;
  cached: number;
  output: number;
}

export interface SessionTokens {
  agent: TokenAgent;
  project: string;
  /** False when the folder is gone or not in a git repo, so the name is only the folder name. */
  resolved: boolean;
  source: ProjectSource;
  sessionId: string;
  startedAt: string | null;
  usage: Usage;
  /** Usage up to and including the model call that made the first edit; null if the session never edited. */
  beforeFirstEdit: Usage | null;
  /** "call" = exact to the model call; "turn" = the whole turn that contained the edit (upper bound). */
  granularity: "call" | "turn";
  /** A cold start: not a resumed or sub-agent session. Only cold starts enter the baseline. */
  coldStart: boolean;
}

const zero = (): Usage => ({ total: 0, fresh: 0, cached: 0, output: 0 });
const add = (a: Usage, b: Usage): Usage => ({ total: a.total + b.total, fresh: a.fresh + b.fresh, cached: a.cached + b.cached, output: a.output + b.output });
const num = (v: unknown): number => (typeof v === "number" && Number.isFinite(v) ? v : 0);

/** Project key from a working directory: basename, worktree suffix stripped, lower-cased. */
export function projectFromCwd(cwd: string): string {
  let p = cwd.replace(/\/+$/, "");
  const i = p.indexOf("/.claude/worktrees/");
  if (i >= 0) p = p.slice(0, i);
  const j = p.indexOf("/.worktrees/");
  if (j >= 0) p = p.slice(0, j);
  return (path.basename(p) || "unknown").toLowerCase();
}

const projectCache = new Map<string, { project: string; resolved: boolean }>();

/**
 * Project identity. If the working directory still exists inside a git repository, the project is the main
 * repository's folder name (via the git common dir, so worktrees fold into their repo). Otherwise it falls back
 * to the folder name and is marked unresolved. Read-only git call.
 */
/** Owner-set aliases from config.toml; a broken config must not break the report. */
export function loadAliases(): Aliases {
  try {
    return loadConfig().project_aliases ?? {};
  } catch {
    return {};
  }
}

export type ProjectSource = "git" | "alias" | "folder";
export type Aliases = Record<string, string>;

/** Git identity first; for folders that are gone, an owner-set alias (config `[project_aliases]`); else the folder name. */
export function resolveProject(cwd: string, aliases: Aliases = {}): { project: string; resolved: boolean; source: ProjectSource } {
  const g = resolveGit(cwd);
  if (g.resolved) return { ...g, source: "git" };
  const alias = aliases[g.project];
  if (alias) return { project: alias.toLowerCase(), resolved: false, source: "alias" };
  return { ...g, source: "folder" };
}

function resolveGit(cwd: string): { project: string; resolved: boolean } {
  const hit = projectCache.get(cwd);
  if (hit) return hit;
  let out = { project: projectFromCwd(cwd), resolved: false };
  try {
    if (fs.statSync(cwd).isDirectory()) {
      const r = Bun.spawnSync(["git", "-C", cwd, "rev-parse", "--path-format=absolute", "--git-common-dir"], {
        stdout: "pipe",
        stderr: "ignore",
        env: { ...process.env, GIT_OPTIONAL_LOCKS: "0" },
      });
      const common = r.exitCode === 0 ? r.stdout.toString().trim() : "";
      if (common) {
        const main = path.basename(common) === ".git" ? path.dirname(common) : common.replace(/\.git$/, "");
        out = { project: (path.basename(main) || out.project).toLowerCase(), resolved: true };
      }
    }
  } catch {}
  projectCache.set(cwd, out);
  return out;
}

function* jsonLines(file: string): Generator<any> {
  let text: string;
  try {
    text = fs.readFileSync(file, "utf8");
  } catch {
    return;
  }
  for (const line of text.split("\n")) {
    if (!line) continue;
    try {
      yield JSON.parse(line);
    } catch {}
  }
}

// ---------- Claude Code ----------

const CLAUDE_EDIT_TOOLS = new Set(["Edit", "Write", "MultiEdit", "NotebookEdit"]);

interface ClaudeCall {
  id: string;
  ts: number;
  usage: Usage;
  edit: boolean;
}

function claudeCalls(file: string, sessionId: string | null): { calls: ClaudeCall[]; cwd: string | null; startedAt: string | null; foreign: boolean } {
  const byId = new Map<string, ClaudeCall>();
  let cwd: string | null = null;
  let startedAt: string | null = null;
  let foreign = false;
  for (const d of jsonLines(file)) {
    if (!cwd && typeof d.cwd === "string") cwd = d.cwd;
    if (!startedAt && typeof d.timestamp === "string") startedAt = d.timestamp;
    if (sessionId && typeof d.sessionId === "string" && d.sessionId !== sessionId) {
      foreign = true; // history copied in from the session this one resumed
      continue;
    }
    if (d.type !== "assistant") continue;
    const m = d.message;
    const u = m?.usage;
    if (!m || !u || typeof m.id !== "string" || m.model === "<synthetic>") continue;
    const output = num(u.output_tokens);
    const fresh = num(u.input_tokens) + num(u.cache_creation_input_tokens) + output;
    const cached = num(u.cache_read_input_tokens);
    let edit = false;
    for (const c of Array.isArray(m.content) ? m.content : []) {
      if (c?.type === "tool_use" && CLAUDE_EDIT_TOOLS.has(c.name)) {
        const fp = c.input?.file_path ?? c.input?.notebook_path;
        if (typeof fp !== "string" || !fp.includes("/.claude/")) edit = true; // memory and plan files do not count
      }
    }
    const prev = byId.get(m.id);
    // One API response is written as several lines that repeat the same usage: count it once.
    byId.set(m.id, { id: m.id, ts: Date.parse(d.timestamp) || 0, usage: { total: fresh + cached, fresh, cached, output }, edit: edit || !!prev?.edit });
  }
  return { calls: [...byId.values()], cwd, startedAt, foreign };
}

export function parseClaudeSession(file: string, aliases: Aliases = {}): SessionTokens | null {
  const sessionId = path.basename(file, ".jsonl");
  const main = claudeCalls(file, sessionId);
  if (!main.calls.length || !main.cwd) return null;
  const subDir = path.join(path.dirname(file), sessionId, "subagents");
  const subCalls: ClaudeCall[] = [];
  try {
    for (const f of fs.readdirSync(subDir)) if (f.endsWith(".jsonl")) subCalls.push(...claudeCalls(path.join(subDir, f), null).calls);
  } catch {}
  let usage = zero();
  for (const c of [...main.calls, ...subCalls]) usage = add(usage, c.usage);
  const idx = main.calls.findIndex((c) => c.edit);
  let before: Usage | null = null;
  if (idx >= 0) {
    const editTs = main.calls[idx]!.ts;
    before = zero();
    for (const c of main.calls.slice(0, idx + 1)) before = add(before, c.usage);
    for (const c of subCalls) if (c.ts <= editTs) before = add(before, c.usage); // exploration done by sub-agents counts
  }
  return { agent: "claude-code", ...resolveProject(main.cwd, aliases), sessionId, startedAt: main.startedAt, usage, beforeFirstEdit: before, granularity: "call", coldStart: !main.foreign };
}

// ---------- Codex ----------

export function parseCodexSession(file: string, aliases: Aliases = {}): SessionTokens | null {
  let meta: any = null;
  let last: Usage | null = null;
  let atEdit: Usage | null = null;
  let editSeen = false;
  for (const d of jsonLines(file)) {
    const p = d.payload;
    if (!p || typeof p !== "object") continue;
    if (d.type === "session_meta" && !meta) meta = p;
    if (d.type === "response_item" && p.type === "custom_tool_call" && p.name === "apply_patch") editSeen = true;
    if (d.type === "event_msg" && p.type === "token_count" && p.info?.total_token_usage) {
      const t = p.info.total_token_usage;
      const total = num(t.input_tokens) + num(t.output_tokens);
      const cached = num(t.cached_input_tokens);
      last = { total, cached, fresh: total - cached, output: num(t.output_tokens) };
      // The first count after the edit call includes the model call that produced it.
      if (editSeen && !atEdit) atEdit = last;
    }
  }
  if (!meta || !last || typeof meta.cwd !== "string") return null;
  return {
    agent: "codex",
    ...resolveProject(meta.cwd, aliases),
    sessionId: String(meta.id ?? path.basename(file, ".jsonl")),
    startedAt: typeof meta.timestamp === "string" ? meta.timestamp : null,
    usage: last,
    beforeFirstEdit: editSeen ? (atEdit ?? last) : null,
    granularity: "call",
    coldStart: !meta.parent_thread_id,
  };
}

// ---------- Grok ----------

const GROK_EDIT_TOOLS = new Set(["search_replace", "write"]);

const ANTIGRAVITY_EDIT = new Set(["edit_file", "write_file", "replace_file_content"]);

export function parseAntigravitySession(
  transcript: string,
  workspaceByConv: Map<string, string> = new Map(),
  aliases: Aliases = {},
  folder = "unknown",
): SessionTokens | null {
  const calls: { usage: Usage; edit: boolean }[] = [];
  let conv = folder;
  for (const line of transcript.split("\n")) {
    if (!line.trim()) continue;
    let row: any;
    try {
      row = JSON.parse(line);
    } catch {
      continue;
    }
    if (typeof row.conversation_id === "string") conv = row.conversation_id;
    if (row.type !== "PLANNER_RESPONSE") continue;
    const input = num(row.input_tokens);
    const cached = num(row.cache_read_tokens);
    const output = num(row.output_tokens);
    const edit = Array.isArray(row.tool_calls) && row.tool_calls.some((t: { name?: string }) => ANTIGRAVITY_EDIT.has(String(t?.name)));
    calls.push({ usage: { total: input + cached + output, fresh: input + output, cached, output }, edit });
  }
  if (!calls.length) return null;
  let usage = zero();
  let before: Usage | null = null;
  let acc = zero();
  for (const call of calls) {
    usage = add(usage, call.usage);
    if (before === null) {
      acc = add(acc, call.usage);
      if (call.edit) before = acc;
    }
  }
  const cwd = workspaceByConv.get(conv);
  const project = cwd
    ? resolveProject(cwd, aliases)
    : { project: folder.toLowerCase(), resolved: false, source: "folder" as const };
  return {
    agent: "antigravity",
    ...project,
    sessionId: conv,
    startedAt: null,
    usage,
    beforeFirstEdit: before,
    granularity: "call",
    coldStart: true,
  };
}

export function loadAntigravityWorkspaces(home: string): Map<string, string> {
  const map = new Map<string, string>();
  const dbPath = path.join(home, ".gemini", "antigravity", "conversation_summaries.db");
  if (!fs.existsSync(dbPath)) return map;
  try {
    const { Database } = require("bun:sqlite") as { Database: new (p: string, opts: { readonly: boolean }) => { query: (sql: string) => { all: () => Array<Record<string, unknown>> }; close: () => void } };
    const db = new Database(`file:${dbPath}?immutable=1`, { readonly: true });
    const rows = db.query("select conversation_id, cwd from conversation_summaries").all();
    db.close();
    for (const row of rows) {
      if (typeof row.conversation_id === "string" && typeof row.cwd === "string") map.set(row.conversation_id, row.cwd);
    }
  } catch {
    return new Map();
  }
  return map;
}

export function parseGrokSession(dir: string, aliases: Aliases = {}): SessionTokens | null {
  let summary: any;
  try {
    summary = JSON.parse(fs.readFileSync(path.join(dir, "summary.json"), "utf8"));
  } catch {
    return null;
  }
  const cwd = summary?.info?.cwd;
  if (typeof cwd !== "string") return null;
  const turnStarts: number[] = [];
  let firstEditTs: number | null = null;
  for (const e of jsonLines(path.join(dir, "events.jsonl"))) {
    const ts = Date.parse(e.ts);
    if (e.type === "turn_started") turnStarts.push(ts);
    else if (e.type === "tool_started" && firstEditTs === null && GROK_EDIT_TOOLS.has(e.tool_name)) firstEditTs = ts;
  }
  const turns: Usage[] = [];
  for (const x of jsonLines(path.join(dir, "updates.jsonl"))) {
    const u = x?.params?.update;
    if (u?.sessionUpdate !== "turn_completed" || !u.usage) continue;
    const total = num(u.usage.totalTokens);
    const cached = num(u.usage.cachedReadTokens);
    turns.push({ total, cached, fresh: total - cached, output: num(u.usage.outputTokens) });
  }
  if (!turns.length) return null;
  let usage = zero();
  for (const t of turns) usage = add(usage, t);
  let before: Usage | null = null;
  if (firstEditTs !== null && turnStarts.length === turns.length) {
    const k = Math.max(1, turnStarts.filter((s) => s <= firstEditTs!).length);
    before = zero();
    for (const t of turns.slice(0, k)) before = add(before, t);
  }
  const kind = typeof summary.session_kind === "string" ? summary.session_kind : "";
  return {
    agent: "grok",
    ...resolveProject(cwd, aliases),
    sessionId: String(summary.info?.id ?? path.basename(dir)),
    startedAt: typeof summary.created_at === "string" ? summary.created_at : null,
    usage,
    beforeFirstEdit: before,
    granularity: "turn",
    coldStart: !kind.startsWith("subagent"),
  };
}

// ---------- Scan and baseline ----------

export function scanSessions(home: string = os.homedir(), aliases: Aliases = {}): SessionTokens[] {
  const out: SessionTokens[] = [];
  const push = (s: SessionTokens | null) => s && out.push(s);
  const subdirs = (d: string): string[] => {
    try {
      return fs.readdirSync(d).map((n) => path.join(d, n));
    } catch {
      return [];
    }
  };
  for (const proj of subdirs(path.join(home, ".claude", "projects"))) {
    for (const f of subdirs(proj)) if (f.endsWith(".jsonl")) push(parseClaudeSession(f, aliases));
  }
  const walk = (d: string) => {
    for (const p of subdirs(d)) {
      if (p.endsWith(".jsonl")) push(parseCodexSession(p, aliases));
      else if (!path.basename(p).includes(".")) walk(p);
    }
  };
  walk(path.join(home, ".codex", "sessions"));
  for (const proj of subdirs(path.join(home, ".grok", "sessions"))) for (const s of subdirs(proj)) push(parseGrokSession(s, aliases));
  const workspaces = loadAntigravityWorkspaces(home);
  for (const conv of subdirs(path.join(home, ".gemini", "antigravity", "brain"))) {
    const file = path.join(conv, ".system_generated", "logs", "transcript_full.jsonl");
    if (!fs.existsSync(file)) continue;
    push(parseAntigravitySession(fs.readFileSync(file, "utf8"), workspaces, aliases, path.basename(conv)));
  }
  return out;
}

export interface BaselineRow {
  agent: TokenAgent;
  project: string;
  resolved: boolean;
  source: ProjectSource;
  sessions: number;
  coldSessions: number;
  coldWithEdit: number;
  /** Median over cold sessions that made an edit. */
  medianFreshBeforeEdit: number | null;
  medianTotalBeforeEdit: number | null;
  granularity: "call" | "turn";
  totalTokens: number;
}

const median = (xs: number[]): number | null => {
  if (!xs.length) return null;
  const s = [...xs].sort((a, b) => a - b);
  const m = s.length >> 1;
  return s.length % 2 ? s[m]! : Math.round((s[m - 1]! + s[m]!) / 2);
};

export function baseline(sessions: SessionTokens[]): BaselineRow[] {
  const groups = new Map<string, SessionTokens[]>();
  for (const s of sessions) {
    const k = `${s.agent}\u0000${s.project}\u0000${s.source}`;
    (groups.get(k) ?? groups.set(k, []).get(k)!).push(s);
  }
  const rows: BaselineRow[] = [];
  for (const g of groups.values()) {
    const cold = g.filter((s) => s.coldStart);
    const edited = cold.filter((s) => s.beforeFirstEdit);
    rows.push({
      agent: g[0]!.agent,
      project: g[0]!.project,
      resolved: g[0]!.resolved,
      source: g[0]!.source,
      sessions: g.length,
      coldSessions: cold.length,
      coldWithEdit: edited.length,
      medianFreshBeforeEdit: median(edited.map((s) => s.beforeFirstEdit!.fresh)),
      medianTotalBeforeEdit: median(edited.map((s) => s.beforeFirstEdit!.total)),
      granularity: g[0]!.granularity,
      totalTokens: g.reduce((n, s) => n + s.usage.total, 0),
    });
  }
  return rows.sort((a, b) => a.agent.localeCompare(b.agent) || b.coldWithEdit - a.coldWithEdit || a.project.localeCompare(b.project));
}

let cache: { at: number; rows: BaselineRow[] } | null = null;
let scanning = false;

/**
 * For the daemon: never scans on the request thread (a full scan reads every transcript and takes seconds).
 * The first call starts a worker and reports not ready; later calls return the last result, refreshed after a minute.
 */
export function tokenRowsNow(now: number = Date.now()): { ready: boolean; rows: BaselineRow[] } {
  const stale = !cache || now - cache.at > 60_000;
  if (stale && !scanning) {
    scanning = true;
    try {
      const w = new Worker(new URL("./tokens.worker.ts", import.meta.url));
      w.onmessage = (e: MessageEvent) => {
        cache = { at: Date.now(), rows: e.data as BaselineRow[] };
        scanning = false;
        w.terminate();
      };
      w.onerror = () => {
        scanning = false;
        w.terminate();
      };
    } catch {
      scanning = false;
    }
  }
  return { ready: cache !== null, rows: cache?.rows ?? [] };
}

export function formatBaseline(rows: BaselineRow[]): string {
  const n = (v: number | null) => (v === null ? "-" : v.toLocaleString("en-US"));
  const head = ["agent", "project", "cold sessions", "with edit", "median fresh tokens before first edit", "median total tokens before first edit", "precision"];
  const body = rows.map((r) => [r.agent, r.source === "git" ? r.project : `${r.project} (${r.source === "alias" ? "alias" : "unresolved"})`, String(r.coldSessions), String(r.coldWithEdit), n(r.medianFreshBeforeEdit), n(r.medianTotalBeforeEdit), r.granularity]);
  const w = head.map((h, i) => Math.max(h.length, ...body.map((b) => b[i]!.length)));
  const line = (c: string[]) => c.map((x, i) => (i < 2 ? x.padEnd(w[i]!) : x.padStart(w[i]!))).join("  ");
  return [line(head), ...body.map(line)].join("\n");
}
