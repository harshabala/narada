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
import { readProjectToml, writeProjectToml } from "./lib/project.ts";
import {
  HumanTokenVerifier,
  PROJECT_NAME_RE,
  RateLimiter,
  TokenVerifier,
  getBridgeToken,
  guardHumanRequestDetailed,
  guardRequestDetailed,
  loadOrCreateHumanToken,
  rateLimitConfig,
} from "./lib/security.ts";
import { recordAudit, safeActor, safeProject } from "./lib/audit.ts";
import { listTools } from "./lib/tools.ts";
import { handleMcpRequest } from "./lib/mcp-http.ts";
import { resolvePort } from "./lib/paths.ts";
import { openStore, type ApprovalStatus } from "./lib/store.ts";
import { eventToJson } from "./lib/tools.ts";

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
        const batch = store.listEvents({ sinceId: lastEventId, limit: 1000 });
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

function setupWatcher() {
  try {
    const watchPath = getProjectsDir();
    if (!fs.existsSync(watchPath)) {
      try {
        fs.mkdirSync(watchPath, { recursive: true });
      } catch (err: any) {
        if (err?.code === "EPERM" || err?.code === "EACCES") {
          exportFolderBlocked = true;
          console.warn(`[narada] Export folder access restricted (${err.code}): ${watchPath}. Running in store-only mode.`);
          return;
        }
      }
    }
    try {
      fs.readdirSync(watchPath);
    } catch (err: any) {
      if (err?.code === "EPERM" || err?.code === "EACCES") {
        exportFolderBlocked = true;
        console.warn(`[narada] Export folder access restricted (${err.code}): ${watchPath}. Running in store-only mode.`);
        return;
      }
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
      if (err?.code === "EPERM" || err?.code === "EACCES") {
        exportFolderBlocked = true;
        console.warn(`[narada] Export folder access restricted (${err.code}): ${watchPath}. Running in store-only mode.`);
      } else {
        console.warn("Watcher encountered an error:", err);
      }
    });

    console.log(`Watching for project updates in: ${watchPath}`);
  } catch (err: any) {
    if (err?.code === "EPERM" || err?.code === "EACCES") {
      exportFolderBlocked = true;
      console.warn(`[narada] Export folder access restricted (${err.code}). Running in store-only mode.`);
    } else {
      console.warn("Could not attach fs.watch to projects dir:", err);
    }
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
    msg.includes("cannot be empty")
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
  "/api/progress",
  "/api/handoff",
  "/api/archive",
  "/api/snapshot",
  "/api/approvals/request",
  "/api/approvals/resolve",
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

async function handle(req: Request): Promise<Response> {
  const started = performance.now();
  const url = new URL(req.url);
  const { blocked, fingerprint } =
    url.pathname === "/api/approvals/resolve"
      ? guardHumanRequestDetailed(req, { port: PORT, humanToken: humanVerifier, token: verifier })
      : guardRequestDetailed(req, PORT, verifier, { humanToken: humanVerifier });
  const isProbe = url.pathname === "/" || url.pathname === "/health";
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

  const write = isProbe ? false : await isWrite(req, url.pathname);
  if (!isProbe && fingerprint) {
    const wait = limiter.check(`${write ? "w" : "r"}:${fingerprint}`, write ? RATE.write : RATE.read);
    if (wait) return tooMany(wait);
  }

  const auditRest = write && url.pathname !== "/mcp" && url.pathname.startsWith("/api/");
  const { project, actor } = auditRest ? await restProject(req) : { project: null, actor: null };
  const res = await route(req);

  if (auditRest) {
    recordAudit({
      transport: "rest",
      tool: REST_ROUTES.has(url.pathname) ? `${req.method} ${url.pathname}` : "unknown",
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

async function route(req: Request): Promise<Response> {
  {
    const url = new URL(req.url);
    const pathname = url.pathname;
    const headers = {
      "Content-Type": "application/json",
    };

    if (pathname === "/mcp") return handleMcpRequest(req);

    if (req.method === "OPTIONS") {
      return new Response(null, { status: 204, headers });
    }

    if (pathname === "/api/events" && req.method === "GET") {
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

    if (pathname === "/" || pathname === "/health") {
      return json({
        name: "narada-bridge",
        status: "active",
        pid: process.pid,
        exportAccess: exportFolderBlocked ? "blocked" : "ok",
      });
    }

    try {
      if (pathname === "/api/attention" && req.method === "GET") {
        return json({ attention: openStore().attention() });
      }

      if (pathname === "/api/store-events" && req.method === "GET") {
        const project = url.searchParams.get("project") || undefined;
        const since = Number(url.searchParams.get("since") || 0);
        const limit = Number(url.searchParams.get("limit") || 100);
        if (!Number.isFinite(since) || !Number.isFinite(limit)) return json({ error: "since and limit must be numbers" }, 400);
        return json({ events: openStore().listEvents({ project, sinceId: since, limit }).map(eventToJson) });
      }

      if (pathname === "/api/tasks" && req.method === "GET") {
        const project = url.searchParams.get("project") || "";
        if (!PROJECT_NAME_RE.test(project)) return json({ error: "Invalid or missing 'project' query parameter" }, 400);
        return json({ tasks: openStore().listTasks(project) });
      }

      if (pathname === "/api/tasks" && req.method === "POST") {
        const body = (await req.json()) as Record<string, any>;
        const project = String(body?.project ?? body?.projectName ?? "");
        const title = String(body?.title ?? body?.task ?? "");
        if (!PROJECT_NAME_RE.test(project) || !title.trim()) {
          return json({ error: "Missing or invalid 'project' or 'title'" }, 400);
        }
        const taskId = openStore().createTask(project, title.trim());
        return json({ ok: true, taskId, id: taskId });
      }

      if (pathname === "/api/tasks/complete" && req.method === "POST") {
        const body = (await req.json()) as Record<string, any>;
        const project = String(body?.project ?? "");
        const taskId = String(body?.taskId ?? body?.id ?? "");
        if (!PROJECT_NAME_RE.test(project) || !taskId) {
          return json({ error: "Missing or invalid 'project' or 'taskId'" }, 400);
        }
        openStore().completeTask(project, taskId);
        return json({ ok: true, taskId });
      }

      if (pathname === "/api/goal" && req.method === "GET") {
        const project = url.searchParams.get("project") || "";
        if (!PROJECT_NAME_RE.test(project)) return json({ error: "Invalid 'project' query parameter" }, 400);
        const store = openStore();
        const p = store.getProject(project);
        if (!p?.rootPath) return json({ ok: true, goal: null });
        const goal = readGoal(p.rootPath);
        return json({ ok: true, goal });
      }

      if (pathname === "/api/goal" && req.method === "POST") {
        const body = (await req.json()) as Record<string, any>;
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
      }

      if (pathname === "/api/issues" && req.method === "GET") {
        const project = url.searchParams.get("project") || undefined;
        const status = url.searchParams.get("status") || undefined;
        if (project !== undefined && !PROJECT_NAME_RE.test(project)) return json({ error: "Invalid 'project' query parameter" }, 400);
        if (status !== undefined && status !== "open" && status !== "closed") return json({ error: "status must be 'open' or 'closed'" }, 400);
        return json({ issues: openStore().listIssues({ project, status }) });
      }

      if (pathname === "/api/approvals" && req.method === "GET") {
        const project = url.searchParams.get("project") || undefined;
        const status = url.searchParams.get("status") || undefined;
        if (project !== undefined && !PROJECT_NAME_RE.test(project)) return json({ error: "Invalid 'project' query parameter" }, 400);
        if (status !== undefined && !["pending", "approved", "denied", "expired", "all"].includes(status)) {
          return json({ error: "status must be 'pending', 'approved', 'denied', 'expired', or 'all'" }, 400);
        }
        return json({ approvals: openStore().listApprovals({ project, status: status as ApprovalStatus | "all" | undefined }) });
      }

      if (pathname === "/api/approvals/request" && req.method === "POST") {
        const body = (await req.json()) as Record<string, any>;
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
        return json({ ok: true, approval, approval_id: approval.approvalId, approvalId: approval.approvalId });
      }

      if (pathname === "/api/approvals/resolve" && req.method === "POST") {
        const body = (await req.json()) as Record<string, any>;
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
        return json({ ok: true, approval, approval_id: approval.approvalId, approvalId: approval.approvalId });
      }

      if (pathname === "/api/projects" && req.method === "GET") {
        const projects = listProjects(DEFAULT_VAULT_PATH, {
          includeArchived: url.searchParams.get("archived") === "true",
        });
        return json({ count: projects.length, projects });
      }

      if (pathname === "/api/context" && req.method === "GET") {
        const project = url.searchParams.get("project");
        if (!project) return json({ error: "Missing 'project' query parameter" }, 400);
        const ctx = getContext(project);
        if (url.searchParams.get("format") === "text") {
          return new Response(
            `# Context for Project: ${project}\n\n=== 00-PRD.md ===\n${ctx.prd}\n\n=== 01-Dashboard.md ===\n${ctx.dashboard}\n\n=== 02-Handoff.md ===\n${ctx.handoff}`,
            { headers: { ...headers, "Content-Type": "text/plain; charset=utf-8" } },
          );
        }
        return json(ctx);
      }

      if (pathname === "/api/handoff" && req.method === "GET") {
        const project = url.searchParams.get("project");
        if (!project) return json({ error: "Missing 'project' query parameter" }, 400);
        const activeHandoff = getLatestHandoff(project);
        if (url.searchParams.get("format") === "text") {
          return new Response(activeHandoff, {
            headers: { ...headers, "Content-Type": "text/plain; charset=utf-8" },
          });
        }
        return json({ project, activeHandoff });
      }

      if (pathname === "/api/init" && req.method === "POST") {
        const body = (await req.json()) as Record<string, any>;
        const { projectName, goal } = body;
        if (!projectName) return json({ error: "Missing 'projectName'" }, 400);
        const result = initProject({ projectName, goal, agentName: "API" });
        return json({ success: true, project: projectName, path: result.path });
      }

      if (pathname === "/api/progress" && req.method === "POST") {
        const body = (await req.json()) as Record<string, any>;
        const { projectName, agentName, status, milestoneOrTask, pmSummary, blockersOrRisks, focus, filesChanged } =
          body;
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
      }

      if (pathname === "/api/handoff" && req.method === "POST") {
        const body = (await req.json()) as Record<string, any>;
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
      }

      if (pathname === "/api/archive" && req.method === "POST") {
        const body = (await req.json()) as Record<string, any>;
        const { projectName } = body;
        if (!projectName) return json({ error: "Missing 'projectName'" }, 400);
        const result = archiveProject(projectName);
        return json({ success: true, ...result });
      }

      if (pathname === "/api/search" && req.method === "GET") {
        const q = url.searchParams.get("q") || url.searchParams.get("query");
        if (!q) return json({ error: "Missing 'q' query parameter" }, 400);
        return json(searchVault(q));
      }

      if (pathname === "/api/snapshot" && req.method === "POST") {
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
        const body = (await req.json()) as Record<string, any>;
        const { projectName, caption, agentName, imageBase64 } = body;
        if (!projectName || !caption) return json({ error: "Missing projectName or caption" }, 400);
        if (!imageBase64) return json({ error: "Missing imageBase64 (server-side file paths are not accepted over HTTP; use the CLI or MCP)" }, 400);
        const result = addSnapshot({ projectName, caption, agentName, imageBase64 });
        return json({ success: true, ...result });
      }
    } catch (err: any) {
      return json({ error: err.message }, statusFor(err));
    }

    return json({ error: "Not found" }, 404);
  }
}

const server = Bun.serve({
  port: PORT,
  hostname: "127.0.0.1",
  idleTimeout: 0,
  fetch: handle,
});

void server;

console.log(`Narada HTTP bridge running on http://127.0.0.1:${PORT}`);
