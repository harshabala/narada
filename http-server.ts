import * as fs from "node:fs";
import * as path from "node:path";
import {
  DEFAULT_VAULT_PATH,
  addSnapshot,
  adoptProject,
  archiveProject,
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

const textEncoder = new TextEncoder();
const PORT = Number(process.env.PORT) || 4040;

interface SSEClient {
  id: number;
  controller: ReadableStreamDefaultController<Uint8Array>;
}
const sseClients = new Set<SSEClient>();
let nextClientId = 1;

function broadcastSSE(eventType: string, data: unknown) {
  const payload = `event: ${eventType}\ndata: ${JSON.stringify(data)}\n\n`;
  const encoded = textEncoder.encode(payload);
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

setInterval(() => {
  broadcastSSE("ping", { timestamp: Date.now() });
}, 30000);

let debounceTimer: ReturnType<typeof setTimeout> | null = null;
let lastQmdReindex = 0;
const changedProjects = new Set<string>();

function setupWatcher() {
  try {
    const watchPath = getProjectsDir();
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

    watcher.on("error", (err) => {
      console.warn("Watcher encountered an error:", err);
    });

    console.log(`Watching for vault updates in: ${watchPath}`);
  } catch (err) {
    console.warn("Could not attach fs.watch to projects dir:", err);
  }
}

setupWatcher();

function json(data: unknown, status = 200, extra: Record<string, string> = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
      "Access-Control-Allow-Headers": "Content-Type",
      "Content-Type": "application/json",
      ...extra,
    },
  });
}

function statusFor(err: Error): number {
  const msg = err.message || "";
  if (msg.includes("Path traversal") || msg.includes("Invalid project") || msg.includes("cannot be empty")) {
    return 400;
  }
  if (msg.includes("does not exist") || msg.includes("No handoff")) return 404;
  return 500;
}

const server = Bun.serve({
  port: PORT,
  hostname: "127.0.0.1",
  async fetch(req) {
    const url = new URL(req.url);
    const pathname = url.pathname;
    const headers = {
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
      "Access-Control-Allow-Headers": "Content-Type",
      "Content-Type": "application/json",
    };

    if (req.method === "OPTIONS") {
      return new Response(null, { headers });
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
          controller.enqueue(textEncoder.encode(`event: connected\ndata: {"status":"listening"}\n\n`));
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
          "Access-Control-Allow-Origin": "*",
        },
      });
    }

    if (pathname === "/" || pathname === "/health") {
      return json({
        name: "narada-bridge",
        status: "active",
        port: PORT,
        vaultPath: DEFAULT_VAULT_PATH,
        connectedSSEClients: sseClients.size,
        endpoints: [
          "/api/projects (GET)",
          "/api/context?project=<name> (GET)",
          "/api/handoff?project=<name> (GET)",
          "/api/events (GET SSE)",
          "/api/progress (POST)",
          "/api/handoff (POST)",
          "/api/init (POST)",
          "/api/archive (POST)",
          "/api/search?q= (GET)",
          "/api/snapshot (POST)",
          "/api/adopt (POST)",
        ],
      });
    }

    try {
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
        const body = await req.json();
        const { projectName, goal } = body;
        if (!projectName) return json({ error: "Missing 'projectName'" }, 400);
        const result = initProject({ projectName, goal, agentName: "API" });
        return json({ success: true, project: projectName, path: result.path });
      }

      if (pathname === "/api/progress" && req.method === "POST") {
        const body = await req.json();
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
        const body = await req.json();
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
        const body = await req.json();
        const { projectName } = body;
        if (!projectName) return json({ error: "Missing 'projectName'" }, 400);
        const result = archiveProject(projectName);
        return json({ success: true, ...result });
      }

      if (pathname === "/api/adopt" && req.method === "POST") {
        const body = await req.json();
        const { repoPath, projectName } = body;
        if (!repoPath || !projectName) return json({ error: "Missing 'repoPath' or 'projectName'" }, 400);
        const result = adoptProject({ repoPath, projectName });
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
        const body = await req.json();
        const { projectName, caption, agentName, imageBase64, imagePath } = body;
        if (!projectName || !caption) return json({ error: "Missing projectName or caption" }, 400);
        if (!imageBase64 && !imagePath) return json({ error: "Missing imageBase64 or imagePath" }, 400);
        const result = addSnapshot({ projectName, caption, agentName, imageBase64, imagePath });
        return json({ success: true, ...result });
      }
    } catch (err: any) {
      return json({ error: err.message }, statusFor(err));
    }

    return json({ error: "Not found" }, 404);
  },
});

void server;

console.log(`Narada HTTP bridge running on http://127.0.0.1:${PORT}`);
