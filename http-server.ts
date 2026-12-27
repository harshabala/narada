import { capacityRequest, getCapacity } from "./lib/capacity.ts";
import { suggestRoute } from "./lib/route.ts";
import { readPlans, refreshEstimates } from "./lib/plans.ts";
import { scanSessions, tokenRowsNow } from "./lib/tokens.ts";
import { buildOwnerView } from "./lib/ownerview.ts";
import { globalLiveHub } from "./lib/live.ts";
import { getBrief } from "./lib/brief.ts";
import { activeLearnings } from "./lib/learnings.ts";
import { listAssignments, listRoster, postAssignment, updateRoster, type AssignmentState, type Tier } from "./lib/assignments.ts";
import { cacheSummaryNow, scanRecipes } from "./lib/cache-summary.ts";
import { CLAUDE_OTEL_SETTINGS_SNIPPET, countModelCalls, listModelCalls, startOtelServer } from "./lib/otel.ts";
import { createRecipeRun, listRecipeRuns, recipeSuccessStats } from "./lib/recipe-runs.ts";
import * as fs from "node:fs";
import * as path from "node:path";
import {
  DEFAULT_VAULT_PATH,
  addSnapshot,
  archiveProject,
  canonicalizeAgent,
  createHandoff,
  getContext,
  getLatestHandoff,
  getProjectsDir,
  initProject,
  listProjects,
  logProgress,
  reindexQmd,
  searchVault,
} from "./lib/vault.ts";
import { readGoal, runGoalCheck } from "./lib/goal.ts";
import { DEFAULT_SUPERVISOR_CONFIG, readProjectToml, writeProjectToml } from "./lib/project.ts";
import {
  HumanTokenVerifier,
  PROJECT_NAME_RE,
  RateLimiter,
  TokenVerifier,
  extractToken,
  getBridgeToken,
  guardHumanRequestDetailed,
  guardRequestDetailed,
  isPublicProbe,
  loadOrCreateHumanToken,
  rateLimitConfig,
} from "./lib/security.ts";
import { recordAudit, safeActor, safeProject } from "./lib/audit.ts";
import { eventToJson, listTools } from "./lib/tools.ts";
import { handleMcpRequest } from "./lib/mcp-http.ts";
import { resolvePort } from "./lib/paths.ts";
import { openStore, type ApprovalStatus } from "./lib/store.ts";
import { renderWebConsoleHtml, type WebConsoleOptions } from "./lib/web-console.ts";

const textEncoder = new TextEncoder();
const PORT = resolvePort();
getBridgeToken();
loadOrCreateHumanToken();
const verifier = new TokenVerifier();
const humanVerifier = new HumanTokenVerifier();
const RATE = rateLimitConfig();
for (const problem of RATE.problems) console.error(`narada: ${problem}`);
const limiter = new RateLimiter(RATE.windowMs);

interface SSEClient {
  id: number;
  controller: ReadableStreamDefaultController<Uint8Array>;
}
const sseClients = new Set<SSEClient>();
let nextClientId = 1;

function broadcastRaw(raw: string) {
  const encoded = textEncoder.encode(raw);
  for (const client of sseClients) {
    try {
      client.controller.enqueue(encoded);
    } catch {
      sseClients.delete(client);
      try {
        client.controller.close();
      } catch {}
    }
  }
}

function broadcastSSE(eventType: string, data: unknown) {
  const payload = `event: ${eventType}\ndata: ${JSON.stringify(data)}\n\n`;
  broadcastRaw(payload);
}

const rawKeepaliveMs = Number(process.env.NARADA_SSE_KEEPALIVE_MS);
const KEEPALIVE_MS = Number.isFinite(rawKeepaliveMs) && rawKeepaliveMs > 0 ? rawKeepaliveMs : 5000;
let heartbeatSeq = 1;

setInterval(() => {
  broadcastRaw(`: keepalive\n\n`);
  broadcastSSE("heartbeat", { seq: heartbeatSeq++, time: new Date().toISOString() });
}, KEEPALIVE_MS);

setInterval(() => {
  broadcastSSE("ping", { timestamp: Date.now() });
}, 30000);

setInterval(() => {
  try {
    const store = openStore();
    refreshEstimates(store, readPlans(), scanSessions(), Date.now());
    // The store is shared by the whole relay: never close it here.
  } catch {
    // A missing plans file or a locked store leaves the last estimate in place.
  }
}, 10 * 60 * 1000);

const EVENT_POLL_MS = 250;
const ATTENTION_REFRESH_MS = 5000;
let lastEventId = 0;
let lastAttention = "";
let lastAttentionAt = 0;

// Other processes (CLI, stdio MCP) write the shared DB, so poll max(id) instead of trusting in-process hooks.
function pollStore() {
  try {
    const store = openStore();
    const max = store.maxEventId();
    let changed = false;
    if (max > lastEventId) {
      for (;;) {
        const batch = store.listEvents({ sinceId: lastEventId, limit: 1000, parsePayload: false });
        if (!batch.length) break;
        for (const e of batch) {
          const { payload: _p, ...brief } = eventToJson(e);
          broadcastSSE("store_event", brief);
        }
        lastEventId = batch[batch.length - 1]!.id;
      }
      changed = true;
    }
    const now = Date.now();
    if (changed || now - lastAttentionAt >= ATTENTION_REFRESH_MS) {
      lastAttentionAt = now;
      const attention = store.attention();
      const key = JSON.stringify(attention);
      if (key !== lastAttention) {
        lastAttention = key;
        broadcastSSE("attention", { attention });
      }
    }
  } catch (err: any) {
    console.error(`narada: store poll failed (${err?.message || err})`);
  }
}

try {
  const store = openStore();
  lastEventId = store.maxEventId();
  lastAttention = JSON.stringify(store.attention());
  lastAttentionAt = Date.now();
} catch (err: any) {
  console.error(`narada: event log unavailable (${err?.message || err})`);
}
setInterval(pollStore, EVENT_POLL_MS);

let debounceTimer: ReturnType<typeof setTimeout> | null = null;
let lastQmdReindex = 0;
const changedProjects = new Set<string>();

export let exportFolderBlocked = false;

export function isExportFolderBlocked(): boolean {
  return exportFolderBlocked;
}

function markExportBlocked(err: any, watchPath?: string): boolean {
  if (err?.code !== "EPERM" && err?.code !== "EACCES") return false;
  exportFolderBlocked = true;
  const where = watchPath ? `: ${watchPath}` : "";
  console.warn(`[narada] Export folder access restricted (${err.code})${where}. Running in store-only mode.`);
  return true;
}

function setupWatcher() {
  try {
    const watchPath = getProjectsDir();
    if (!fs.existsSync(watchPath)) {
      try {
        fs.mkdirSync(watchPath, { recursive: true });
      } catch (err: any) {
        if (markExportBlocked(err, watchPath)) return;
      }
    }
    try {
      fs.readdirSync(watchPath);
    } catch (err: any) {
      if (markExportBlocked(err, watchPath)) return;
    }

    const watcher = fs.watch(watchPath, { recursive: true }, (_eventType, filename) => {
      if (!filename) return;
      const parts = filename.split(/[/\\]/);
      const projectName = parts[0];
      if (!projectName || projectName.startsWith(".")) return;

      try {
        const fullProjPath = path.join(watchPath, projectName);
        if (!fs.existsSync(fullProjPath) || !fs.statSync(fullProjPath).isDirectory()) return;
      } catch {
        return;
      }

      changedProjects.add(projectName);
      if (debounceTimer) clearTimeout(debounceTimer);
      debounceTimer = setTimeout(() => {
        const list = Array.from(changedProjects);
        changedProjects.clear();
        broadcastSSE("projects_changed", { projects: list, timestamp: Date.now() });
        const now = Date.now();
        if (now - lastQmdReindex > 30_000) {
          lastQmdReindex = now;
          try {
            reindexQmd();
          } catch {}
        }
      }, 250);
    });

    watcher.on("error", (err: any) => {
      if (!markExportBlocked(err, watchPath)) console.warn("Watcher encountered an error:", err);
    });

    console.log(`Watching for project updates in: ${watchPath}`);
  } catch (err: any) {
    if (!markExportBlocked(err)) console.warn("Could not attach fs.watch to projects dir:", err);
  }
}

setupWatcher();

function json(data: unknown, status = 200, extra: Record<string, string> = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "Content-Type": "application/json",
      ...extra,
    },
  });
}

function statusFor(err: Error): number {
  const msg = err.message || "";
  if (
    msg.includes("Path traversal") ||
    msg.includes("Invalid project") ||
    msg.includes("Invalid approval") ||
    msg.includes("cannot be empty") ||
    msg.includes("project.toml:")
  ) {
    return 400;
  }
  if (msg.includes("does not exist") || msg.includes("No handoff")) return 404;
  if (msg.includes("has expired") || msg.includes("is already")) return 409;
  return 500;
}

const WRITE_TOOLS = new Set(listTools("http").filter((t) => !t.annotations.readOnlyHint).map((t) => t.name));

/** Reads count against the read budget; anything that can mutate (REST writes, MCP tools/call of a non-read-only tool) against the write budget. */
async function isWrite(req: Request, pathname: string): Promise<boolean> {
  if (pathname === "/mcp") {
    if (req.method !== "POST") return false;
    try {
      const body = await req.clone().json();
      const calls = Array.isArray(body) ? body : [body];
      return calls.some((c) => c?.method === "tools/call" && (typeof c?.params?.name !== "string" || WRITE_TOOLS.has(c.params.name)));
    } catch {
      return false;
    }
  }
  return !(req.method === "GET" || req.method === "HEAD" || req.method === "OPTIONS");
}

function tooMany(retryAfter: number): Response {
  return new Response(JSON.stringify({ error: "rate_limited", retry_after: retryAfter }), {
    status: 429,
    headers: { "Content-Type": "application/json", "Retry-After": String(retryAfter) },
  });
}

const REST_ROUTES = new Set([
  "/api/init",
  "/api/capacity/claude",
  "/api/progress",
  "/api/handoff",
  "/api/archive",
  "/api/snapshot",
  "/api/approvals/request",
  "/api/approvals/resolve",
  "/api/project/supervisor",
  "/api/tasks",
  "/api/tasks/complete",
  "/api/tasks/unclaim",
  "/api/tasks/heartbeat",
  "/api/roster",
  "/api/assignments",
  "/api/recipes/runs",
  "/api/goal",
]);

async function restProject(req: Request): Promise<{ project: string | null; actor: string | null }> {
  try {
    if (!(req.headers.get("content-type") || "").toLowerCase().startsWith("application/json")) return { project: null, actor: null };
    const b: any = await req.clone().json();
    const actor = b?.agentName ?? b?.fromAgent ?? b?.agent ?? b?.resolvedBy ?? b?.resolved_by;
    return { project: safeProject(b?.projectName ?? b?.project), actor: typeof actor === "string" ? safeActor(actor) : null };
  } catch {
    return { project: null, actor: null };
  }
}

export function isProbe(url: URL): boolean {
  return isPublicProbe(url);
}

export async function handle(req: Request): Promise<Response> {
  const started = performance.now();
  const url = new URL(req.url);
  const isApprovalResolve =
    url.pathname === "/api/approvals/resolve" || /^\/api\/approvals\/[^/]+\/resolve$/.test(url.pathname);
  const { blocked, fingerprint } =
    isApprovalResolve
      ? guardHumanRequestDetailed(req, { port: PORT, humanToken: humanVerifier, token: verifier })
      : guardRequestDetailed(req, PORT, verifier, { humanToken: humanVerifier });
  const probe = isProbe(url);
  if (blocked) {
    if (blocked.status === 401 || blocked.status === 403) {
      // Failed auth attempts share one budget so a flood can neither hide real traffic nor grow the audit log without bound.
      const wait = limiter.check("anon", RATE.read);
      if (wait) return tooMany(wait);
      let code = "denied";
      try {
        code = ((await blocked.clone().json()) as { error: string }).error;
      } catch {}
      recordAudit({ transport: url.pathname === "/mcp" ? "http" : "rest", tool: "auth", ok: false, errorCode: code, durationMs: performance.now() - started });
    }
    return blocked;
  }

  const write = probe ? false : await isWrite(req, url.pathname);
  if (!probe && fingerprint) {
    const wait = limiter.check(`${write ? "w" : "r"}:${fingerprint}`, write ? RATE.write : RATE.read);
    if (wait) return tooMany(wait);
  }

  // High-frequency in-memory live hook events skip the audit log to keep audit entries readable.
  const auditRest = write && url.pathname !== "/mcp" && url.pathname !== "/api/live" && url.pathname.startsWith("/api/");
  const { project, actor } = auditRest ? await restProject(req) : { project: null, actor: null };
  const res = await route(req, url);

  if (auditRest) {
    const isApprovalPathResolve = /^\/api\/approvals\/[^/]+\/resolve$/.test(url.pathname);
    recordAudit({
      transport: "rest",
      tool: REST_ROUTES.has(url.pathname) || isApprovalPathResolve ? `${req.method} ${isApprovalPathResolve ? "/api/approvals/resolve" : url.pathname}` : "unknown",
      project,
      actor: actor ?? "rest",
      ok: res.status < 400,
      errorCode: res.status < 400 ? null : `http_${res.status}`,
      durationMs: performance.now() - started,
      bytesIn: Number(req.headers.get("content-length")) || 0,
      bytesOut: Number(res.headers.get("content-length")) || 0,
    });
  }
  return res;
}

function textPlain(body: string): Response {
  return new Response(body, { headers: { "Content-Type": "text/plain; charset=utf-8" } });
}

async function readJson(req: Request): Promise<Record<string, any>> {
  return (await req.json()) as Record<string, any>;
}

function approvalOk(approval: { approvalId: string }) {
  return json({ ok: true, approval, approval_id: approval.approvalId, approvalId: approval.approvalId });
}

type RouteFn = (req: Request, url: URL) => Response | Promise<Response>;

const GET_ROUTES: Record<string, RouteFn> = {
  "/api/attention": () => json({ attention: openStore().attention() }),
  "/api/tokens": () => json(tokenRowsNow()),
  "/api/capacity": () => {
    const now = Date.now();
    const store = openStore();
    const plans = readPlans();
    const rows = getCapacity(store, now).map((row) => ({ ...row, plan: plans[row.agent]?.plan ?? "" }));
    return json({
      rows,
      heavy: suggestRoute({ weight: "heavy", capacity: rows, plans, busyPaths: [], paths: [] }).agent,
      standard: suggestRoute({ weight: "standard", capacity: rows, plans, busyPaths: [], paths: [] }).agent,
    });
  },
  "/api/owner-view": (_req, url) => {
    const project = url.searchParams.get("project") || "";
    if (!PROJECT_NAME_RE.test(project)) return json({ error: "Invalid or missing 'project' query parameter" }, 400);
    return json(buildOwnerView(openStore(), project, tokenRowsNow()));
  },
  "/api/store-events": (_req, url) => {
    const project = url.searchParams.get("project") || undefined;
    const since = Number(url.searchParams.get("since") || 0);
    const limit = Number(url.searchParams.get("limit") || 100);
    if (!Number.isFinite(since) || !Number.isFinite(limit)) return json({ error: "since and limit must be numbers" }, 400);
    return json({ events: openStore().listEvents({ project, sinceId: since, limit }).map(eventToJson) });
  },
  "/api/tasks": (_req, url) => {
    const project = url.searchParams.get("project") || "";
    if (!PROJECT_NAME_RE.test(project)) return json({ error: "Invalid or missing 'project' query parameter" }, 400);
    const store = openStore();
    const claimByTask = new Map(
      store.listActiveClaims().filter((c) => c.project === project).map((c) => [c.taskId, c.claimId]),
    );
    const tasks = store.listTasks(project).map((t) => ({ ...t, claimId: claimByTask.get(t.id) ?? null }));
    return json({ tasks });
  },
  "/api/live": (_req, url) => {
    const project = url.searchParams.get("project") || undefined;
    if (project !== undefined && !PROJECT_NAME_RE.test(project)) return json({ error: "Invalid 'project' query parameter" }, 400);
    return json({ sessions: globalLiveHub.snapshot({ project }) });
  },
  "/api/brief": (_req, url) => {
    const project = url.searchParams.get("project") || "";
    if (!PROJECT_NAME_RE.test(project)) return json({ error: "Invalid or missing 'project' query parameter" }, 400);
    const rawBudget = url.searchParams.get("budget");
    const budget = rawBudget ? Number(rawBudget) : undefined;
    if (budget !== undefined && (!Number.isInteger(budget) || budget < 200 || budget > 16000)) {
      return json({ error: "budget must be an integer between 200 and 16000" }, 400);
    }
    return json(getBrief(project, openStore(), budget));
  },
  "/api/learnings": (_req, url) => {
    const project = url.searchParams.get("project") || "";
    if (!PROJECT_NAME_RE.test(project)) return json({ error: "Invalid or missing 'project' query parameter" }, 400);
    const store = openStore();
    const p = store.getProject(project);
    if (!p?.rootPath || !fs.existsSync(p.rootPath)) return json({ project, learnings: [] });
    return json({ project, learnings: activeLearnings(store, project, p.rootPath) });
  },
  "/api/roster": () => json({ roster: listRoster(openStore()) }),
  "/api/assignments": (_req, url) => {
    const project = url.searchParams.get("project") || "";
    if (!PROJECT_NAME_RE.test(project)) return json({ error: "Invalid or missing 'project' query parameter" }, 400);
    const to = url.searchParams.get("to") || undefined;
    const state = url.searchParams.get("state") || undefined;
    if (state !== undefined && !["pending", "picked_up", "done", "declined", "superseded"].includes(state)) {
      return json({ error: "Invalid 'state' query parameter" }, 400);
    }
    return json({ assignments: listAssignments(openStore(), { project, to, state: state as AssignmentState | undefined }) });
  },
  "/api/route": (_req, url) => {
    const rawWeight = url.searchParams.get("weight") || "standard";
    const weight = rawWeight === "heavy" || rawWeight === "light" ? rawWeight : "standard";
    const paths = (url.searchParams.get("paths") || "").split(",").map((s) => s.trim()).filter(Boolean);
    const store = openStore();
    const plans = readPlans();
    const rows = getCapacity(store, Date.now()).map((row) => ({ ...row, plan: plans[row.agent]?.plan ?? "" }));
    return json(suggestRoute({ weight, capacity: rows, plans, busyPaths: [], paths }));
  },
  "/api/recipes": (_req, url) => {
    const project = url.searchParams.get("project") || undefined;
    if (project !== undefined && !PROJECT_NAME_RE.test(project)) return json({ error: "Invalid 'project' query parameter" }, 400);
    const root = project ? openStore().getProject(project)?.rootPath : null;
    return json({ recipes: scanRecipes(root) });
  },
  "/api/recipes/runs": (_req, url) => {
    const project = url.searchParams.get("project") || undefined;
    if (project !== undefined && !PROJECT_NAME_RE.test(project)) return json({ error: "Invalid 'project' query parameter" }, 400);
    const recipe = url.searchParams.get("recipe") || undefined;
    const runs = listRecipeRuns(openStore(), { project, recipe });
    return json({ runs, stats: recipeSuccessStats(runs) });
  },
  "/api/otel/status": () => {
    const store = openStore();
    return json({
      listening: otelState.listening,
      port: otelState.port,
      error: otelState.error,
      calls: countModelCalls(store),
      snippet: CLAUDE_OTEL_SETTINGS_SNIPPET,
    });
  },
  "/api/otel/calls": (_req, url) => {
    const sessionId = url.searchParams.get("session_id") || undefined;
    const rawLimit = url.searchParams.get("limit");
    const limit = rawLimit ? Number(rawLimit) : 100;
    if (!Number.isInteger(limit) || limit < 1 || limit > 1000) {
      return json({ error: "limit must be an integer from 1 to 1000" }, 400);
    }
    return json({ calls: listModelCalls(openStore(), { sessionId, limit }) });
  },
  "/api/usage/cache": (_req, url) => {
    const project = url.searchParams.get("project") || null;
    if (project !== null && !PROJECT_NAME_RE.test(project)) return json({ error: "Invalid 'project' query parameter" }, 400);
    const rawDays = url.searchParams.get("days");
    const windowDays = rawDays ? Number(rawDays) : 7;
    if (!Number.isInteger(windowDays) || windowDays < 1 || windowDays > 90) {
      return json({ error: "days must be an integer between 1 and 90" }, 400);
    }
    const aliases: string[] = [];
    if (project) {
      const root = openStore().getProject(project)?.rootPath;
      if (root) aliases.push(path.basename(root));
    }
    return json(cacheSummaryNow({ project, projectAliases: aliases, windowDays }));
  },
  "/api/goal": (_req, url) => {
    const project = url.searchParams.get("project") || "";
    if (!PROJECT_NAME_RE.test(project)) return json({ error: "Invalid 'project' query parameter" }, 400);
    const store = openStore();
    const p = store.getProject(project);
    if (!p?.rootPath) return json({ ok: true, goal: null });
    return json({ ok: true, goal: readGoal(p.rootPath) });
  },
  "/api/project/config": (_req, url) => {
    const project = url.searchParams.get("project") || "";
    if (!PROJECT_NAME_RE.test(project)) return json({ error: "Invalid or missing 'project' query parameter" }, 400);
    const store = openStore();
    const p = store.getProject(project);
    const toml = p?.rootPath ? readProjectToml(p.rootPath) : null;
    return json({
      ok: true,
      project,
      rootPath: p?.rootPath,
      goal: toml?.goal,
      supervisor: toml?.supervisor ?? DEFAULT_SUPERVISOR_CONFIG,
    });
  },
  "/api/issues": (_req, url) => {
    const project = url.searchParams.get("project") || undefined;
    const status = url.searchParams.get("status") || undefined;
    if (project !== undefined && !PROJECT_NAME_RE.test(project)) return json({ error: "Invalid 'project' query parameter" }, 400);
    if (status !== undefined && status !== "open" && status !== "closed") return json({ error: "status must be 'open' or 'closed'" }, 400);
    return json({ issues: openStore().listIssues({ project, status }) });
  },
  "/api/audit": (_req, url) => {
    const project = url.searchParams.get("project") || undefined;
    if (project !== undefined && !PROJECT_NAME_RE.test(project)) return json({ error: "Invalid 'project' query parameter" }, 400);
    const limit = Number(url.searchParams.get("limit") ?? 200);
    if (!Number.isInteger(limit) || limit < 1 || limit > 1000) return json({ error: "limit must be an integer from 1 to 1000" }, 400);
    // Newest first for display; rows hold metadata only (never arguments or tokens).
    return json({ entries: openStore().listAudit({ project, limit }).reverse() });
  },
  "/api/approvals": (_req, url) => {
    const project = url.searchParams.get("project") || undefined;
    const status = url.searchParams.get("status") || undefined;
    if (project !== undefined && !PROJECT_NAME_RE.test(project)) return json({ error: "Invalid 'project' query parameter" }, 400);
    if (status !== undefined && !["pending", "approved", "denied", "expired", "all"].includes(status)) {
      return json({ error: "status must be 'pending', 'approved', 'denied', 'expired', or 'all'" }, 400);
    }
    return json({ approvals: openStore().listApprovals({ project, status: status as ApprovalStatus | "all" | undefined }) });
  },
  "/api/projects": (_req, url) => {
    const projects = listProjects(DEFAULT_VAULT_PATH, { includeArchived: url.searchParams.get("archived") === "true" });
    return json({ count: projects.length, projects });
  },
  "/api/context": (_req, url) => {
    const project = url.searchParams.get("project");
    if (!project) return json({ error: "Missing 'project' query parameter" }, 400);
    const ctx = getContext(project);
    if (url.searchParams.get("format") === "text") {
      return textPlain(
        `# Context for Project: ${project}\n\n=== 00-PRD.md ===\n${ctx.prd}\n\n=== 01-Dashboard.md ===\n${ctx.dashboard}\n\n=== 02-Handoff.md ===\n${ctx.handoff}`,
      );
    }
    return json(ctx);
  },
  "/api/handoff": (_req, url) => {
    const project = url.searchParams.get("project");
    if (!project) return json({ error: "Missing 'project' query parameter" }, 400);
    const activeHandoff = getLatestHandoff(project);
    if (url.searchParams.get("format") === "text") return textPlain(activeHandoff);
    return json({ project, activeHandoff });
  },
  "/api/search": (_req, url) => {
    const q = url.searchParams.get("q") || url.searchParams.get("query");
    if (!q) return json({ error: "Missing 'q' query parameter" }, 400);
    return json(searchVault(q));
  },
};

const POST_ROUTES: Record<string, RouteFn> = {
  "/api/capacity/claude": async (req) => {
    const result = capacityRequest(openStore(), await req.text(), Date.now());
    return json(result.body, result.status);
  },
  "/api/tasks": async (req) => {
    const body = await readJson(req);
    const project = String(body?.project ?? body?.projectName ?? "");
    const title = String(body?.title ?? body?.task ?? "");
    if (!PROJECT_NAME_RE.test(project) || !title.trim()) {
      return json({ error: "Missing or invalid 'project' or 'title'" }, 400);
    }
    const taskId = openStore().createTask(project, title.trim());
    return json({ ok: true, taskId, id: taskId });
  },
  "/api/live": async (req) => {
    const body = await readJson(req);
    const event = globalLiveHub.ingest(body, { store: openStore() });
    if (!event) return json({ error: "Invalid live event payload" }, 400);
    return json({ ok: true, session_id: event.session_id, kind: event.kind });
  },
  "/api/tasks/unclaim": async (req) => {
    const body = await readJson(req);
    const store = openStore();
    let claimId = typeof body?.claimId === "string" ? body.claimId : (typeof body?.claim_id === "string" ? body.claim_id : "");
    if (!claimId && body?.taskId) {
      const project = typeof body?.project === "string" ? body.project : undefined;
      const match = store.listActiveClaims().find((c) => c.taskId === String(body.taskId) && (!project || c.project === project));
      if (match) claimId = match.claimId;
    }
    if (!claimId) return json({ error: "Missing active claimId or claimed taskId" }, 400);
    const res = store.releaseClaim(claimId, {
      done: Boolean(body?.done),
      actor: typeof body?.actor === "string" ? body.actor : "human",
    });
    return json({ ok: true, taskId: res.taskId });
  },
  "/api/tasks/heartbeat": async (req) => {
    const body = await readJson(req);
    const store = openStore();
    let claimId = typeof body?.claimId === "string" ? body.claimId : (typeof body?.claim_id === "string" ? body.claim_id : "");
    if (!claimId && body?.taskId) {
      const project = typeof body?.project === "string" ? body.project : undefined;
      const match = store.listActiveClaims().find((c) => c.taskId === String(body.taskId) && (!project || c.project === project));
      if (match) claimId = match.claimId;
    }
    if (!claimId) return json({ error: "Missing active claimId or claimed taskId" }, 400);
    const ttlSeconds = body?.ttlSeconds !== undefined ? Number(body.ttlSeconds) : undefined;
    const res = store.heartbeat(claimId, ttlSeconds);
    return json({ ok: true, expiresAt: res.expiresAt });
  },
  "/api/roster": async (req) => {
    const body = await readJson(req);
    const name = String(body?.name ?? "").trim();
    if (!name) return json({ error: "Missing 'name'" }, 400);
    const entry = updateRoster(openStore(), {
      name,
      launch: typeof body?.launch === "string" ? body.launch : undefined,
      tier: typeof body?.tier === "string" ? (body.tier as Tier) : undefined,
      suitedTo: typeof body?.suitedTo === "string" ? body.suitedTo : (typeof body?.suited_to === "string" ? body.suited_to : undefined),
    });
    return json({ ok: true, entry });
  },
  "/api/assignments": async (req) => {
    const body = await readJson(req);
    const project = String(body?.project ?? "");
    const from = String(body?.from ?? "human");
    const to = String(body?.to ?? "");
    if (!PROJECT_NAME_RE.test(project) || !to.trim()) {
      return json({ error: "Missing or invalid 'project' or 'to'" }, 400);
    }
    const spec = body?.spec && typeof body.spec === "object" ? body.spec : { goal: String(body?.goal ?? "") };
    const assignment = postAssignment(openStore(), {
      project,
      from,
      to,
      spec,
      supersedes: typeof body?.supersedes === "string" ? body.supersedes : undefined,
    });
    return json({ ok: true, assignment });
  },
  "/api/recipes/runs": async (req) => {
    const body = await readJson(req);
    const recipe = String(body?.recipe ?? "").trim();
    const project = String(body?.project ?? "").trim();
    if (!recipe || !PROJECT_NAME_RE.test(project)) {
      return json({ error: "Missing or invalid 'recipe' or 'project'" }, 400);
    }
    const store = openStore();
    const plans = readPlans();
    const rows = getCapacity(store, Date.now()).map((row) => ({ ...row, plan: plans[row.agent]?.plan ?? "" }));
    const suggested = suggestRoute({ weight: "standard", capacity: rows, plans, busyPaths: [], paths: [] }).agent;
    const agent = String(body?.agent ?? suggested ?? "claude-code").trim();
    const run = createRecipeRun(store, { recipe, project, agent });
    return json({ ok: true, run, marker: `Narada-Run: ${run.id}` });
  },
  "/api/tasks/complete": async (req) => {
    const body = await readJson(req);
    const project = String(body?.project ?? "");
    const taskId = String(body?.taskId ?? body?.id ?? "");
    if (!PROJECT_NAME_RE.test(project) || !taskId) {
      return json({ error: "Missing or invalid 'project' or 'taskId'" }, 400);
    }
    openStore().completeTask(project, taskId);
    return json({ ok: true, taskId });
  },
  "/api/goal": async (req) => {
    const body = await readJson(req);
    const project = String(body?.project ?? "");
    const checkCmd = body?.check !== undefined ? String(body.check) : (body?.goalCmd !== undefined ? String(body.goalCmd) : undefined);
    const description = body?.description !== undefined ? String(body.description) : undefined;
    if (!PROJECT_NAME_RE.test(project)) return json({ error: "Invalid 'project'" }, 400);
    const store = openStore();
    const p = store.getProject(project);
    if (p?.rootPath) {
      const toml = readProjectToml(p.rootPath) ?? { id: project, name: project };
      toml.goal = {
        ...toml.goal,
        ...(checkCmd !== undefined ? { check: checkCmd } : {}),
        ...(description !== undefined ? { description } : {}),
      };
      writeProjectToml(p.rootPath, toml, { overwrite: true });
    }
    let checkResult: any = null;
    if (body?.runNow && checkCmd && p?.rootPath) {
      checkResult = await runGoalCheck(checkCmd, p.rootPath);
      store.appendEvent({
        project,
        actor: "human",
        type: "goal_check",
        summary: checkResult.passed ? "Goal check passed" : `Goal check failed: exit ${checkResult.exitCode}`,
        payload: { ...checkResult },
      });
    }
    return json({ ok: true, goal: { check: checkCmd, description }, checkResult });
  },
  "/api/project/supervisor": async (req) => {
    const body = await readJson(req);
    const project = String(body?.project ?? "");
    if (!PROJECT_NAME_RE.test(project)) return json({ error: "Invalid or missing 'project'" }, 400);
    const store = openStore();
    const p = store.getProject(project);
    if (!p?.rootPath) return json({ error: `Project "${project}" not found or has no root path` }, 404);
    const toml = readProjectToml(p.rootPath) ?? { id: project, name: project };
    toml.supervisor = {
      ...(toml.supervisor ?? DEFAULT_SUPERVISOR_CONFIG),
      ...(body.autostart !== undefined ? { autostart: Boolean(body.autostart) } : {}),
      ...(body.max_cycles !== undefined ? { max_cycles: Number(body.max_cycles) } : {}),
      ...(body.max_minutes !== undefined ? { max_minutes: Number(body.max_minutes) } : {}),
      ...(body.claim_ttl_s !== undefined ? { claim_ttl_s: Number(body.claim_ttl_s) } : {}),
      ...(body.executor !== undefined ? { executor: String(body.executor) } : {}),
    };
    writeProjectToml(p.rootPath, toml, { overwrite: true });
    return json({ ok: true, project, supervisor: toml.supervisor });
  },
  "/api/approvals/request": async (req) => {
    const body = await readJson(req);
    const project = String(body?.project ?? body?.projectName ?? "");
    const agent = String(body?.agent ?? body?.agentName ?? "");
    const actionSummary = String(body?.actionSummary ?? body?.action_summary ?? body?.summary ?? "");
    if (!project || !agent || !actionSummary) {
      return json({ error: "Missing required fields: project, agent, actionSummary" }, 400);
    }
    const approval = openStore().requestApproval({
      project,
      agent: canonicalizeAgent(agent),
      actionSummary,
      metadata: body?.metadata,
      ttlSeconds: body?.ttlSeconds ?? body?.ttl_seconds,
    });
    return approvalOk(approval);
  },
  "/api/approvals/resolve": async (req) => {
    const body = await readJson(req);
    const approvalId = String(body?.approvalId ?? body?.approval_id ?? body?.id ?? "");
    const rawDecision = body?.decision ?? (typeof body?.approved === "boolean" ? (body.approved ? "approved" : "denied") : "");
    if (!approvalId || (rawDecision !== "approved" && rawDecision !== "denied")) {
      return json({ error: "Missing or invalid approvalId / decision ('approved' | 'denied')" }, 400);
    }
    const approval = openStore().resolveApproval({
      approvalId,
      decision: rawDecision,
      resolvedBy: body?.resolvedBy ?? body?.resolved_by ?? "human",
      reason: body?.reason ?? body?.decisionReason ?? body?.decision_reason,
      allowForProject: body?.allowForProject ?? body?.allow_for_project ?? body?.scope === "project",
      transport: "rest",
    });
    return approvalOk(approval);
  },
  "/api/init": async (req) => {
    const body = await readJson(req);
    const { projectName, goal } = body;
    if (!projectName) return json({ error: "Missing 'projectName'" }, 400);
    const result = initProject({ projectName, goal, agentName: "API" });
    return json({ success: true, project: projectName, path: result.path });
  },
  "/api/progress": async (req) => {
    const body = await readJson(req);
    const { projectName, agentName, status, milestoneOrTask, pmSummary, blockersOrRisks, focus, filesChanged } = body;
    if (!projectName || !agentName || !milestoneOrTask) {
      return json({ error: "Missing required fields" }, 400);
    }
    const result = logProgress({
      projectName,
      agentName,
      status,
      milestoneOrTask,
      pmSummary,
      blockersOrRisks,
      filesChanged,
      focus,
    });
    return json({ success: true, updated: result.path });
  },
  "/api/handoff": async (req) => {
    const body = await readJson(req);
    const { projectName, toAgent, fromAgent, summary, nextSteps, notes } = body;
    if (!projectName || !toAgent) return json({ error: "Missing projectName or toAgent" }, 400);
    const result = createHandoff({
      projectName,
      toAgent,
      fromAgent: fromAgent || "API",
      summary: summary || "Handoff triggered via HTTP API",
      nextSteps,
      notes,
    });
    return json({ success: true, updated: result.path });
  },
  "/api/archive": async (req) => {
    const body = await readJson(req);
    const { projectName } = body;
    if (!projectName) return json({ error: "Missing 'projectName'" }, 400);
    const result = archiveProject(projectName);
    return json({ success: true, ...result });
  },
  "/api/snapshot": async (req) => {
    const contentType = req.headers.get("content-type") || "";
    if (contentType.includes("multipart/form-data")) {
      const form = await req.formData();
      const projectName = String(form.get("projectName") || "");
      const caption = String(form.get("caption") || "");
      const agentName = form.get("agentName") ? String(form.get("agentName")) : undefined;
      const file = form.get("image");
      if (!projectName || !caption) return json({ error: "Missing projectName or caption" }, 400);
      if (!(file instanceof File)) return json({ error: "Missing image file field" }, 400);
      const buf = Buffer.from(await file.arrayBuffer());
      const result = addSnapshot({
        projectName,
        caption,
        agentName,
        imageBase64: buf.toString("base64"),
      });
      return json({ success: true, ...result });
    }
    const body = await readJson(req);
    const { projectName, caption, agentName, imageBase64 } = body;
    if (!projectName || !caption) return json({ error: "Missing projectName or caption" }, 400);
    if (!imageBase64) return json({ error: "Missing imageBase64 (server-side file paths are not accepted over HTTP; use the CLI or MCP)" }, 400);
    const result = addSnapshot({ projectName, caption, agentName, imageBase64 });
    return json({ success: true, ...result });
  },
};

function sseResponse(req: Request): Response {
  let clientObj: SSEClient | null = null;
  const cleanup = () => {
    if (clientObj && sseClients.has(clientObj)) {
      sseClients.delete(clientObj);
      try {
        clientObj.controller.close();
      } catch {}
      clientObj = null;
    }
  };
  req.signal?.addEventListener("abort", cleanup);
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      clientObj = { id: nextClientId++, controller };
      sseClients.add(clientObj);
      controller.enqueue(textEncoder.encode(`: keepalive\n\nevent: connected\ndata: {"status":"listening"}\n\n`));
    },
    cancel() {
      cleanup();
    },
  });
  return new Response(stream, {
    headers: {
      "Content-Type": "text/event-stream",
      "Cache-Control": "no-cache",
      Connection: "keep-alive",
    },
  });
}

function liveSseResponse(req: Request, url: URL): Response {
  const projectFilter = url.searchParams.get("project")?.toLowerCase() || null;
  let unsubscribe: (() => void) | null = null;
  let keepalive: ReturnType<typeof setInterval> | null = null;
  let closed = false;

  const cleanup = () => {
    if (closed) return;
    closed = true;
    if (keepalive) {
      clearInterval(keepalive);
      keepalive = null;
    }
    if (unsubscribe) {
      unsubscribe();
      unsubscribe = null;
    }
  };
  req.signal?.addEventListener("abort", cleanup);

  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      const send = (chunk: string) => {
        if (closed) return;
        try {
          controller.enqueue(textEncoder.encode(chunk));
        } catch {
          cleanup();
        }
      };
      const snapshot = globalLiveHub.snapshot({ project: projectFilter ?? undefined });
      send(`: keepalive\n\nevent: snapshot\ndata: ${JSON.stringify({ sessions: snapshot })}\n\n`);
      unsubscribe = globalLiveHub.subscribe((ev) => {
        if (projectFilter && ev.project?.toLowerCase() !== projectFilter) return;
        send(`event: live\ndata: ${JSON.stringify(ev)}\n\n`);
      });
      keepalive = setInterval(() => send(`: keepalive\n\n`), KEEPALIVE_MS);
    },
    cancel() {
      cleanup();
    },
  });
  return new Response(stream, {
    headers: {
      "Content-Type": "text/event-stream",
      "Cache-Control": "no-cache",
      Connection: "keep-alive",
    },
  });
}

export async function route(req: Request, url: URL = new URL(req.url)): Promise<Response> {
  const pathname = url.pathname;
  if (pathname === "/mcp") return handleMcpRequest(req);
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: { "Content-Type": "application/json" } });
  }
  if (req.method === "GET" && pathname === "/console") {
    const consoleOpts: WebConsoleOptions = {
      project: url.searchParams.get("project") ?? undefined,
      token: extractToken(req) ?? undefined,
    };
    return new Response(
      renderWebConsoleHtml(consoleOpts),
      {
        status: 200,
        headers: {
          "Content-Type": "text/html; charset=utf-8",
          "Cache-Control": "no-store",
        },
      },
    );
  }
  if (pathname === "/api/events" && req.method === "GET") return sseResponse(req);
  if (pathname === "/api/live/stream" && req.method === "GET") return liveSseResponse(req, url);
  if (pathname === "/" || pathname === "/health") {
    if (req.method === "GET" && req.headers.get("accept")?.includes("text/html")) {
      const consoleOpts: WebConsoleOptions = {
        project: url.searchParams.get("project") ?? undefined,
        token: extractToken(req) ?? undefined,
      };
      return new Response(
        renderWebConsoleHtml(consoleOpts),
        {
          status: 200,
          headers: {
            "Content-Type": "text/html; charset=utf-8",
            "Cache-Control": "no-store",
          },
        },
      );
    }
    return json({
      name: "narada-bridge",
      status: "active",
      pid: process.pid,
      exportAccess: exportFolderBlocked ? "blocked" : "ok",
    });
  }
  try {
    const approvalResolveMatch = req.method === "POST" && /^\/api\/approvals\/([^/]+)\/resolve$/.exec(pathname);
    if (approvalResolveMatch) {
      const idFromPath = decodeURIComponent(approvalResolveMatch[1]!);
      const body = await readJson(req);
      const approvalId = idFromPath || String(body?.approvalId ?? body?.approval_id ?? body?.id ?? "");
      const rawDecision = body?.decision ?? (typeof body?.approved === "boolean" ? (body.approved ? "approved" : "denied") : "");
      if (!approvalId || (rawDecision !== "approved" && rawDecision !== "denied")) {
        return json({ error: "Missing or invalid approvalId / decision ('approved' | 'denied')" }, 400);
      }
      const approval = openStore().resolveApproval({
        approvalId,
        decision: rawDecision,
        resolvedBy: body?.resolvedBy ?? body?.resolved_by ?? "human",
        reason: body?.reason ?? body?.decisionReason ?? body?.decision_reason,
        allowForProject: body?.allowForProject ?? body?.allow_for_project ?? body?.scope === "project",
        transport: "rest",
      });
      return approvalOk(approval);
    }

    const handler = req.method === "GET" ? GET_ROUTES[pathname] : req.method === "POST" ? POST_ROUTES[pathname] : undefined;
    if (handler) return await handler(req, url);
  } catch (err: any) {
    return json({ error: err.message }, statusFor(err));
  }
  return json({ error: "Not found" }, 404);
}

const otelState = startOtelServer(() => openStore());

const server = Bun.serve({
  port: PORT,
  hostname: "127.0.0.1",
  idleTimeout: 0,
  fetch: handle,
});

void server;

console.log(`Narada HTTP bridge running on http://127.0.0.1:${PORT}`);
