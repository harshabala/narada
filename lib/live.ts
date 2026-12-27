// In-memory Live View event store & SSE broadcaster (PRD R1, R3, R7).
//
// PRIVACY INVARIANT (R7):
// `text` (user prompt, thinking summary, reply) lives ONLY in RAM here.
// It is NEVER written to SQLite, Markdown projections, logs, or backups.
// Only `session_start`, `waiting`, `session_end`, and `error` emit a
// text-free metadata row to `store.appendEvent(...)`.

import type { Store } from "./store.ts";

export const LIVE_MAX_EVENTS_PER_SESSION = 500;
export const LIVE_SESSION_TTL_MS = 30 * 60 * 1000;
export const LIVE_TARGET_MAX_CHARS = 120;
export const LIVE_TEXT_MAX_CHARS = 4_000;

export const LIVE_AGENTS = [
  "claude-code",
  "grok",
  "antigravity",
  "codex",
  "web:claude",
  "web:chatgpt",
] as const;
export type LiveAgent = (typeof LIVE_AGENTS)[number];

export const LIVE_KINDS = [
  "session_start",
  "prompt",
  "plan",
  "step_start",
  "step_end",
  "waiting",
  "thinking",
  "idle",
  "session_end",
  "error",
] as const;
export type LiveKind = (typeof LIVE_KINDS)[number];

export type LivePlanState = "pending" | "in_progress" | "done";

export interface LivePlanItem {
  text: string;
  state: LivePlanState;
}

export interface LivePlan {
  items: LivePlanItem[];
}

export interface LiveEvent {
  agent: LiveAgent;
  session_id: string;
  model: string | null;
  project: string | null;
  ts: string;
  kind: LiveKind;
  tool: string | null;
  target: string | null;
  status: "ok" | "failed" | null;
  duration_ms: number | null;
  plan: LivePlan | null;
  text: string | null;
}

export interface LiveSessionSnapshot {
  session_id: string;
  agent: LiveAgent;
  project: string | null;
  model: string | null;
  started_ts: string;
  last_ts: string;
  last_kind: LiveKind;
  waiting: boolean;
  failed: boolean;
  ended: boolean;
  tool: string | null;
  target: string | null;
  plan: LivePlan | null;
  prompt: string | null;
  thinking: string | null;
  seen_paths: string[];
  edited_paths: string[];
  events: LiveEvent[];
}

const PERSISTED_KINDS = new Set<LiveKind>([
  "session_start",
  "waiting",
  "session_end",
  "error",
]);

const READ_TOOLS = new Set(["read", "read_file", "grep", "glob", "search", "find", "ls"]);
const EDIT_TOOLS = new Set(["edit", "edit_file", "write", "write_file", "multiedit", "apply_patch", "search_replace", "notebookedit", "replace_file_content"]);

const cleanSingleLine = (val: unknown, max: number): string | null => {
  if (typeof val !== "string") return null;
  const cleaned = val.replace(/[\u0000-\u001f\u007f]+/g, " ").replace(/\s+/g, " ").trim();
  if (!cleaned) return null;
  return cleaned.length > max ? `${cleaned.slice(0, max - 1)}…` : cleaned;
};

const cleanText = (val: unknown, max = LIVE_TEXT_MAX_CHARS): string | null => {
  if (typeof val !== "string") return null;
  const cleaned = val.replace(/\u0000/g, "").trim();
  if (!cleaned) return null;
  return cleaned.length > max ? `${cleaned.slice(0, max - 1)}…` : cleaned;
};

function normalizeAgent(raw: unknown): LiveAgent | null {
  if (typeof raw !== "string") return null;
  const s = raw.trim().toLowerCase();
  if (s === "claude" || s === "claude-code" || s === "claude code") return "claude-code";
  if (s === "grok" || s === "grok-cli" || s === "grok cli") return "grok";
  if (s === "agy" || s === "antigravity" || s === "gemini") return "antigravity";
  if (s === "codex") return "codex";
  if (s === "web:claude" || s === "web:chatgpt") return s;
  return null;
}

function normalizePlan(raw: unknown): LivePlan | null {
  if (!raw || typeof raw !== "object") return null;
  const obj = raw as { items?: unknown };
  if (!Array.isArray(obj.items)) return null;
  const items: LivePlanItem[] = [];
  for (const item of obj.items.slice(0, 50)) {
    if (!item || typeof item !== "object") continue;
    const rec = item as { text?: unknown; content?: unknown; state?: unknown; status?: unknown };
    const text = cleanSingleLine(rec.text ?? rec.content, 200);
    if (!text) continue;
    const rawState = String(rec.state ?? rec.status ?? "pending").toLowerCase();
    const state: LivePlanState =
      rawState === "completed" || rawState === "done"
        ? "done"
        : rawState === "in_progress" || rawState === "active"
          ? "in_progress"
          : "pending";
    items.push({ text, state });
  }
  return items.length > 0 ? { items } : null;
}

export function normalizeLiveEvent(input: unknown, nowMs = Date.now()): LiveEvent | null {
  if (!input || typeof input !== "object") return null;
  const raw = input as Record<string, unknown>;
  const agent = normalizeAgent(raw.agent);
  const session_id = cleanSingleLine(raw.session_id, 128);
  const kindRaw = typeof raw.kind === "string" ? raw.kind.trim().toLowerCase() : "";
  if (!agent || !session_id || !LIVE_KINDS.includes(kindRaw as LiveKind)) return null;
  const kind = kindRaw as LiveKind;
  const tsRaw = typeof raw.ts === "string" && Number.isFinite(Date.parse(raw.ts)) ? raw.ts : new Date(nowMs).toISOString();
  const statusRaw = raw.status === "ok" || raw.status === "failed" ? raw.status : null;
  const durationRaw = typeof raw.duration_ms === "number" && Number.isFinite(raw.duration_ms) && raw.duration_ms >= 0 ? Math.round(raw.duration_ms) : null;

  return {
    agent,
    session_id,
    model: cleanSingleLine(raw.model, 100),
    project: cleanSingleLine(raw.project, 100),
    ts: tsRaw,
    kind,
    tool: cleanSingleLine(raw.tool, 64),
    target: cleanSingleLine(raw.target, LIVE_TARGET_MAX_CHARS),
    status: statusRaw,
    duration_ms: durationRaw,
    plan: normalizePlan(raw.plan),
    // Memory-only text field (R7). Never written to SQLite.
    text: cleanText(raw.text),
  };
}

interface SessionBucket {
  events: LiveEvent[];
  lastSeenMs: number;
  seenPaths: Set<string>;
  editedPaths: Set<string>;
  plan: LivePlan | null;
  prompt: string | null;
  thinking: string | null;
  model: string | null;
  project: string | null;
  agent: LiveAgent;
  startedTs: string;
}

export class LiveEventHub {
  private sessions = new Map<string, SessionBucket>();
  private subscribers = new Set<(event: LiveEvent) => void>();

  constructor(
    private readonly maxEventsPerSession = LIVE_MAX_EVENTS_PER_SESSION,
    private readonly ttlMs = LIVE_SESSION_TTL_MS,
  ) {}

  prune(nowMs = Date.now()): number {
    let removed = 0;
    for (const [id, bucket] of this.sessions) {
      if (nowMs - bucket.lastSeenMs > this.ttlMs) {
        this.sessions.delete(id);
        removed++;
      }
    }
    return removed;
  }

  ingest(raw: unknown, opts?: { store?: Store | null; nowMs?: number }): LiveEvent | null {
    const nowMs = opts?.nowMs ?? Date.now();
    this.prune(nowMs);
    const event = normalizeLiveEvent(raw, nowMs);
    if (!event) return null;

    let bucket = this.sessions.get(event.session_id);
    if (!bucket) {
      bucket = {
        events: [],
        lastSeenMs: nowMs,
        seenPaths: new Set<string>(),
        editedPaths: new Set<string>(),
        plan: null,
        prompt: null,
        thinking: null,
        model: event.model,
        project: event.project,
        agent: event.agent,
        startedTs: event.ts,
      };
      this.sessions.set(event.session_id, bucket);
    }

    bucket.lastSeenMs = nowMs;
    bucket.agent = event.agent;
    if (event.project) bucket.project = event.project;
    if (event.model) bucket.model = event.model;
    if (event.plan) bucket.plan = event.plan;
    if (event.kind === "prompt" && event.text) bucket.prompt = event.text;
    if (event.kind === "thinking" && event.text) bucket.thinking = event.text;

    if (event.tool && event.target) {
      const toolKey = event.tool.toLowerCase();
      if (EDIT_TOOLS.has(toolKey)) {
        bucket.editedPaths.add(event.target);
        bucket.seenPaths.add(event.target);
      } else if (READ_TOOLS.has(toolKey)) {
        bucket.seenPaths.add(event.target);
      }
    }

    bucket.events.push(event);
    if (bucket.events.length > this.maxEventsPerSession) {
      bucket.events.splice(0, bucket.events.length - this.maxEventsPerSession);
    }

    // R7: Persist ONLY text-free lifecycle rows to SQLite when project is tracked.
    if (opts?.store && event.project && PERSISTED_KINDS.has(event.kind)) {
      const summary =
        event.kind === "waiting"
          ? `Waiting on you${event.tool ? `: ${event.tool}` : ""}`
          : event.kind === "session_start"
            ? "Live session started"
            : event.kind === "session_end"
              ? "Live session ended"
              : `Live session error${event.tool ? `: ${event.tool}` : ""}`;
      opts.store.appendEvent({
        project: event.project,
        actor: event.agent,
        type: event.kind === "error" ? "blocked" : event.kind === "session_end" ? "done" : "progress",
        summary,
        // Strictly omit `text` (R7). Only metadata is stored.
        payload: {
          live_kind: event.kind,
          session_id: event.session_id,
          model: event.model,
          tool: event.tool,
          target: event.target,
          status: event.status,
          duration_ms: event.duration_ms,
        },
      });
    }

    for (const fn of this.subscribers) {
      try {
        fn(event);
      } catch {
        // Subscriber failure never blocks ingest.
      }
    }
    return event;
  }

  subscribe(fn: (event: LiveEvent) => void): () => void {
    this.subscribers.add(fn);
    return () => {
      this.subscribers.delete(fn);
    };
  }

  snapshot(opts?: { project?: string; nowMs?: number }): LiveSessionSnapshot[] {
    this.prune(opts?.nowMs ?? Date.now());
    const projFilter = opts?.project?.toLowerCase();
    const out: LiveSessionSnapshot[] = [];
    for (const [session_id, bucket] of this.sessions) {
      if (projFilter && bucket.project?.toLowerCase() !== projFilter) continue;
      const last = bucket.events[bucket.events.length - 1];
      if (!last) continue;
      out.push({
        session_id,
        agent: bucket.agent,
        project: bucket.project,
        model: bucket.model,
        started_ts: bucket.startedTs,
        last_ts: last.ts,
        last_kind: last.kind,
        waiting: last.kind === "waiting",
        failed: last.kind === "error" || last.status === "failed",
        ended: last.kind === "session_end",
        tool: last.tool,
        target: last.target,
        plan: bucket.plan,
        prompt: bucket.prompt,
        thinking: bucket.thinking,
        seen_paths: [...bucket.seenPaths].slice(-100),
        edited_paths: [...bucket.editedPaths].slice(-100),
        events: [...bucket.events],
      });
    }
    // Waiting sessions sort first, then newest activity.
    return out.sort((a, b) => {
      if (a.waiting !== b.waiting) return a.waiting ? -1 : 1;
      return b.last_ts.localeCompare(a.last_ts);
    });
  }

  clear(): void {
    this.sessions.clear();
  }
}

export const globalLiveHub = new LiveEventHub();

/** Normalizes Claude Code / Grok CLI / Antigravity hook stdin JSON into a LiveEvent. */
export function hookPayloadToLiveEvent(agent: string, payload: unknown, cwd = process.cwd()): LiveEvent | null {
  if (!payload || typeof payload !== "object") return null;
  const p = payload as Record<string, unknown>;
  const normalizedAgent = normalizeAgent(agent);
  if (!normalizedAgent) return null;

  const eventName = String(p.hook_event_name ?? p.event ?? p.type ?? "").trim();
  const sessionId = String(p.session_id ?? p.sessionId ?? `${normalizedAgent}-${process.ppid}`);
  const toolName = typeof p.tool_name === "string" ? p.tool_name : (typeof p.tool === "string" ? p.tool : null);
  const toolInput = (p.tool_input && typeof p.tool_input === "object") ? (p.tool_input as Record<string, unknown>) : null;
  const target =
    (typeof toolInput?.file_path === "string" ? toolInput.file_path : null) ??
    (typeof toolInput?.path === "string" ? toolInput.path : null) ??
    (typeof toolInput?.command === "string" ? toolInput.command : null) ??
    (typeof p.target === "string" ? p.target : null);

  let kind: LiveKind = "step_start";
  let status: "ok" | "failed" | null = null;
  let plan: LivePlan | null = null;
  let text: string | null = null;

  switch (eventName) {
    case "SessionStart":
      kind = "session_start";
      break;
    case "UserPromptSubmit":
      kind = "prompt";
      text = cleanText(p.prompt ?? p.message);
      break;
    case "PreToolUse":
    case "PreInvocation":
      if (toolName === "TodoWrite" && toolInput && Array.isArray(toolInput.todos)) {
        kind = "plan";
        plan = normalizePlan({ items: toolInput.todos });
      } else {
        kind = "step_start";
      }
      break;
    case "PostToolUse":
    case "PostInvocation":
      kind = "step_end";
      status = "ok";
      break;
    case "PostToolUseFailure":
      kind = "error";
      status = "failed";
      break;
    case "PermissionDenied":
    case "Notification":
      kind = "waiting";
      text = cleanText(p.message ?? p.title);
      break;
    case "Stop":
    case "SessionEnd":
      kind = "session_end";
      break;
    default:
      kind = p.kind && LIVE_KINDS.includes(p.kind as LiveKind) ? (p.kind as LiveKind) : "idle";
      break;
  }

  const projectFromCwd = cleanSingleLine(
    typeof p.project === "string" ? p.project : (typeof p.cwd === "string" ? p.cwd : cwd).split("/").filter(Boolean).pop(),
    100,
  );

  return normalizeLiveEvent({
    agent: normalizedAgent,
    session_id: sessionId,
    model: typeof p.model === "string" ? p.model : null,
    project: projectFromCwd,
    ts: typeof p.ts === "string" ? p.ts : new Date().toISOString(),
    kind,
    tool: toolName,
    target,
    status,
    duration_ms: typeof p.duration_ms === "number" ? p.duration_ms : null,
    plan,
    text,
  });
}
