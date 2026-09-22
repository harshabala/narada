import * as fs from "node:fs";
import * as path from "node:path";
import * as os from "node:os";

const DEFAULT_VAULT_PATH =
  process.env.OBSIDIAN_VAULT_PATH ||
  path.join(os.homedir(), "Library/Mobile Documents/iCloud~md~obsidian/Documents");

const PROJECTS_DIR_NAME = "My Projects";
const PRD_FILE = "00-PRD.md";
const DASHBOARD_FILE = "01-Dashboard.md";
const HANDOFF_FILE = "02-Handoff.md";

const VALID_STATUSES = ["planning", "in_progress", "blocked", "needs_review", "completed"] as const;
type ProjectStatus = typeof VALID_STATUSES[number];

const statusBadgeMap: Record<ProjectStatus, string> = {
  planning: "🟡 **PLANNING**",
  in_progress: "🔵 **IN PROGRESS**",
  blocked: "🔴 **BLOCKED**",
  needs_review: "🟣 **NEEDS PM REVIEW**",
  completed: "🟢 **COMPLETED**",
};

const textEncoder = new TextEncoder();

function normalizeStatus(rawStatus?: string): ProjectStatus {
  if (!rawStatus) return "in_progress";
  const normalized = rawStatus.trim().toLowerCase().replace(/[-\s]+/g, "_");
  if (!VALID_STATUSES.includes(normalized as ProjectStatus)) {
    return "in_progress";
  }
  return normalized as ProjectStatus;
}

function sanitizeYAML(val: string): string {
  return val.replace(/[\r\n]+/g, " ").replace(/"/g, '\\"').trim();
}

function atomicWriteFileSync(filePath: string, content: string) {
  const dir = path.dirname(filePath);
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
  const tempPath = `${filePath}.${Date.now()}.${Math.random().toString(36).slice(2)}.tmp`;
  fs.writeFileSync(tempPath, content, "utf-8");
  fs.renameSync(tempPath, filePath);
}

function getProjectsDir(): string {
  const dir = path.join(DEFAULT_VAULT_PATH, PROJECTS_DIR_NAME);
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
  return dir;
}

function getProjectDir(projectName: string): string {
  if (!projectName || !projectName.trim()) {
    throw new Error("Project name cannot be empty.");
  }
  const sanitized = projectName.trim().replace(/[\/\\:]/g, "-").replace(/^\.+/, "");
  if (!sanitized || sanitized === "." || sanitized === "..") {
    throw new Error(`Invalid project name: "${projectName}"`);
  }
  const baseDir = path.resolve(getProjectsDir());
  const targetDir = path.resolve(baseDir, sanitized);
  if (!targetDir.startsWith(baseDir + path.sep)) {
    throw new Error(`Path traversal attempt detected in project name: "${projectName}"`);
  }
  return targetDir;
}

function formatTimestamp(): string {
  const now = new Date();
  const pad = (n: number) => n.toString().padStart(2, "0");
  const yyyy = now.getFullYear();
  const mm = pad(now.getMonth() + 1);
  const dd = pad(now.getDate());
  const hh = pad(now.getHours());
  const min = pad(now.getMinutes());
  return `${yyyy}-${mm}-${dd} ${hh}:${min}`;
}

const PORT = Number(process.env.PORT) || 4040;

// SSE Client Management
interface SSEClient {
  id: number;
  controller: ReadableStreamDefaultController<Uint8Array>;
}
const sseClients = new Set<SSEClient>();
let nextClientId = 1;

function broadcastSSE(eventType: string, data: any) {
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

// 30-second Heartbeat
setInterval(() => {
  broadcastSSE("ping", { timestamp: Date.now() });
}, 30000);

// File System Watcher with debounce & error resilience
let debounceTimer: ReturnType<typeof setTimeout> | null = null;
const changedProjects = new Set<string>();

function setupWatcher() {
  try {
    const watchPath = getProjectsDir();
    const watcher = fs.watch(watchPath, { recursive: true }, (eventType, filename) => {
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
        broadcastSSE("projects_changed", {
          projects: list,
          timestamp: Date.now(),
        });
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

    // SSE Stream Endpoint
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
      return new Response(
        JSON.stringify({
          name: "obsidian-pm-http-bridge",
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
          ],
        }),
        { headers }
      );
    }

    if (pathname === "/api/projects" && req.method === "GET") {
      try {
        const projectsDir = getProjectsDir();
        const entries = fs.readdirSync(projectsDir, { withFileTypes: true });
        const projects = entries
          .filter((e) => e.isDirectory() && !e.name.startsWith("."))
          .map((e) => {
            const dir = path.join(projectsDir, e.name);
            const dashPath = path.join(dir, DASHBOARD_FILE);
            let status = "Unknown";
            let lastUpdated = "Unknown";
            let lastAgent = "Unknown";

            if (fs.existsSync(dashPath)) {
              try {
                const content = fs.readFileSync(dashPath, "utf-8");
                const statusMatch = content.match(/status:\s*"?([^\n\r"]+)"?/);
                const updatedMatch = content.match(/last_updated:\s*"?([^\n\r"]+)"?/);
                const agentMatch = content.match(/last_agent:\s*"?([^\n\r"]+)"?/);
                if (statusMatch) status = statusMatch[1].trim();
                if (updatedMatch) lastUpdated = updatedMatch[1].trim();
                if (agentMatch) lastAgent = agentMatch[1].trim();
              } catch {}
            }

            return { name: e.name, status, lastUpdated, lastAgent };
          });

        return new Response(JSON.stringify({ count: projects.length, projects }), { headers });
      } catch (err: any) {
        return new Response(JSON.stringify({ error: err.message }), { status: 500, headers });
      }
    }

    if (pathname === "/api/context" && req.method === "GET") {
      const project = url.searchParams.get("project");
      if (!project) {
        return new Response(JSON.stringify({ error: "Missing 'project' query parameter" }), {
          status: 400,
          headers,
        });
      }

      try {
        const projDir = getProjectDir(project);
        if (!fs.existsSync(projDir)) {
          return new Response(JSON.stringify({ error: `Project '${project}' not found` }), {
            status: 404,
            headers,
          });
        }

        const prdPath = path.join(projDir, PRD_FILE);
        const dashPath = path.join(projDir, DASHBOARD_FILE);
        const handoffPath = path.join(projDir, HANDOFF_FILE);

        const prd = fs.existsSync(prdPath) ? fs.readFileSync(prdPath, "utf-8") : "";
        const dash = fs.existsSync(dashPath) ? fs.readFileSync(dashPath, "utf-8") : "";
        const handoff = fs.existsSync(handoffPath) ? fs.readFileSync(handoffPath, "utf-8") : "";

        if (url.searchParams.get("format") === "text") {
          return new Response(
            `# Context for Project: ${project}\n\n=== 00-PRD.md ===\n${prd}\n\n=== 01-Dashboard.md ===\n${dash}\n\n=== 02-Handoff.md ===\n${handoff}`,
            {
              headers: {
                ...headers,
                "Content-Type": "text/plain; charset=utf-8",
              },
            }
          );
        }

        return new Response(
          JSON.stringify({
            project,
            prd,
            dashboard: dash,
            handoff,
          }),
          { headers }
        );
      } catch (err: any) {
        const status = err.message.includes("Path traversal") || err.message.includes("Invalid project") ? 400 : 500;
        return new Response(JSON.stringify({ error: err.message }), { status, headers });
      }
    }

    if (pathname === "/api/handoff" && req.method === "GET") {
      const project = url.searchParams.get("project");
      if (!project) {
        return new Response(JSON.stringify({ error: "Missing 'project' query parameter" }), {
          status: 400,
          headers,
        });
      }

      try {
        const projDir = getProjectDir(project);
        const handoffPath = path.join(projDir, HANDOFF_FILE);
        if (!fs.existsSync(handoffPath)) {
          return new Response(JSON.stringify({ error: "No handoff found" }), {
            status: 404,
            headers,
          });
        }

        const content = fs.readFileSync(handoffPath, "utf-8");
        const archiveIndex = content.indexOf("## 📜 Handoff Archive");
        const activePart =
          archiveIndex !== -1 ? content.substring(0, archiveIndex).trim() : content;

        if (url.searchParams.get("format") === "text") {
          return new Response(activePart, {
            headers: { ...headers, "Content-Type": "text/plain; charset=utf-8" },
          });
        }

        return new Response(JSON.stringify({ project, activeHandoff: activePart }), { headers });
      } catch (err: any) {
        const status = err.message.includes("Path traversal") || err.message.includes("Invalid project") ? 400 : 500;
        return new Response(JSON.stringify({ error: err.message }), { status, headers });
      }
    }

    if (pathname === "/api/init" && req.method === "POST") {
      try {
        const body = await req.json();
        const { projectName, goal } = body;
        if (!projectName) {
          return new Response(JSON.stringify({ error: "Missing 'projectName'" }), {
            status: 400,
            headers,
          });
        }

        const projDir = getProjectDir(projectName);
        fs.mkdirSync(projDir, { recursive: true });
        const timestamp = formatTimestamp();

        const prdPath = path.join(projDir, PRD_FILE);
        const dashPath = path.join(projDir, DASHBOARD_FILE);
        const handoffPath = path.join(projDir, HANDOFF_FILE);

        if (!fs.existsSync(prdPath)) {
          atomicWriteFileSync(
            prdPath,
            `---
type: project-prd
project: "${sanitizeYAML(projectName)}"
created: "${timestamp}"
status: "planning"
---

# 📋 Product Requirements Document: ${projectName}

## 1. Objective & Goal
${goal || "Project initialized via HTTP API"}
`
          );
        }

        if (!fs.existsSync(dashPath)) {
          atomicWriteFileSync(
            dashPath,
            `---
type: project-dashboard
project: "${sanitizeYAML(projectName)}"
status: "planning"
last_updated: "${timestamp}"
last_agent: "API"
---

# 🚦 Project Dashboard: ${projectName}

> **Overall Status:** 🟡 **PLANNING**  
> **Last Updated:** \`${timestamp}\` by **API**

## 🎯 Active Focus
${goal || "Project initialized via HTTP API"}
`
          );
        }

        if (!fs.existsSync(handoffPath)) {
          atomicWriteFileSync(
            handoffPath,
            `---
type: agent-handoff
project: "${sanitizeYAML(projectName)}"
last_updated: "${timestamp}"
---

# 🤝 Active Agent Handoff

> **Status:** 🟡 **AWAITING INITIAL AGENT**  
> **Handed off by:** API  
> **Timestamp:** \`${timestamp}\`
`
          );
        }

        return new Response(JSON.stringify({ success: true, project: projectName, path: projDir }), {
          headers,
        });
      } catch (err: any) {
        return new Response(JSON.stringify({ error: err.message }), { status: 400, headers });
      }
    }

    if (pathname === "/api/progress" && req.method === "POST") {
      try {
        const body = await req.json();
        const {
          projectName,
          agentName,
          status: rawStatus,
          milestoneOrTask,
          pmSummary,
          blockersOrRisks,
          focus,
        } = body;

        if (!projectName || !agentName || !milestoneOrTask) {
          return new Response(JSON.stringify({ error: "Missing required fields" }), {
            status: 400,
            headers,
          });
        }

        const projDir = getProjectDir(projectName);
        const dashPath = path.join(projDir, DASHBOARD_FILE);
        const timestamp = formatTimestamp();
        const status = normalizeStatus(rawStatus);
        const badge = statusBadgeMap[status] || `**${status.toUpperCase()}**`;
        const summary = pmSummary || milestoneOrTask;

        const newEntry = `\n### [${timestamp}] - ${agentName} (${status})\n- **Milestone/Task:** ${milestoneOrTask}\n- **Summary:** ${summary}\n- **Blockers / Risks:** ${blockersOrRisks || "None"}\n`;

        let currentContent = "";
        if (fs.existsSync(dashPath)) {
          currentContent = fs.readFileSync(dashPath, "utf-8");
        } else {
          currentContent = `---
type: project-dashboard
project: "${sanitizeYAML(projectName)}"
status: "${status}"
last_updated: "${timestamp}"
last_agent: "${sanitizeYAML(agentName)}"
---

# 🚦 Project Dashboard: ${projectName}

> **Overall Status:** ${badge}  
> **Last Updated:** \`${timestamp}\` by **${agentName}**

## 🎯 Active Focus
${focus || milestoneOrTask}

---

## 📝 Activity & Progress Feed
*(Newest updates are logged at the top)*
`;
        }

        currentContent = currentContent.replace(/status:\s*"?[^"\n\r]*"?/, () => `status: "${status}"`);
        currentContent = currentContent.replace(/last_updated:\s*"?[^"\n\r]*"?/, () => `last_updated: "${timestamp}"`);
        currentContent = currentContent.replace(/last_agent:\s*"?[^"\n\r]*"?/, () => `last_agent: "${sanitizeYAML(agentName)}"`);
        currentContent = currentContent.replace(
          /> \*\*Overall Status:\*\* .*\r?\n> \*\*Last Updated:\*\* .*/,
          () => `> **Overall Status:** ${badge}  \n> **Last Updated:** \`${timestamp}\` by **${agentName}**`
        );

        if (focus) {
          currentContent = currentContent.replace(
            /## 🎯 Active Focus\r?\n[^\n\r]+/,
            () => `## 🎯 Active Focus\n${focus}`
          );
        }

        const feedMarker = "*(Newest updates are logged at the top)*";
        if (currentContent.includes(feedMarker)) {
          currentContent = currentContent.replace(feedMarker, (m) => `${m}${newEntry}`);
        } else {
          currentContent += `\n\n## 📝 Activity & Progress Feed\n*(Newest updates are logged at the top)*\n${newEntry}`;
        }

        atomicWriteFileSync(dashPath, currentContent);
        return new Response(JSON.stringify({ success: true, updated: dashPath }), { headers });
      } catch (err: any) {
        return new Response(JSON.stringify({ error: err.message }), { status: 400, headers });
      }
    }

    if (pathname === "/api/handoff" && req.method === "POST") {
      try {
        const body = await req.json();
        const { projectName, toAgent, fromAgent, summary, nextSteps, notes } = body;

        if (!projectName || !toAgent) {
          return new Response(JSON.stringify({ error: "Missing projectName or toAgent" }), {
            status: 400,
            headers,
          });
        }

        const projDir = getProjectDir(projectName);
        const handoffPath = path.join(projDir, HANDOFF_FILE);
        const dashPath = path.join(projDir, DASHBOARD_FILE);
        const timestamp = formatTimestamp();

        let handoffContent = "";
        let previousActive = "";
        let existingArchive = "";

        if (fs.existsSync(handoffPath)) {
          handoffContent = fs.readFileSync(handoffPath, "utf-8");
          const archiveIndex = handoffContent.indexOf("## 📜 Handoff Archive");
          if (archiveIndex !== -1) {
            const afterHeader = handoffContent.indexOf("# 🤝 Active Agent Handoff");
            if (afterHeader !== -1) {
              previousActive = handoffContent.substring(afterHeader, archiveIndex).trim();
            }
            const archiveBodyMarker = "*(Previous handoffs are archived below)*";
            const archiveBodyStart = handoffContent.indexOf(archiveBodyMarker);
            if (archiveBodyStart !== -1) {
              existingArchive = handoffContent.substring(archiveBodyStart + archiveBodyMarker.length).trim();
            }
          }
        }

        const newHandoff = `---
type: agent-handoff
project: "${sanitizeYAML(projectName)}"
last_updated: "${timestamp}"
to_agent: "${sanitizeYAML(toAgent)}"
from_agent: "${sanitizeYAML(fromAgent || "API")}"
---

# 🤝 Active Agent Handoff

> **Status:** 🔵 **ACTIVE HANDOFF**  
> **Handed off by:** ${fromAgent || "API"}  
> **Intended for:** ${toAgent}  
> **Timestamp:** \`${timestamp}\`

### What was accomplished
${summary || "Handoff triggered via HTTP API"}

### Next Actionable Steps
${nextSteps || "Review handoff notes and continue implementation."}

### Technical Notes & Environment
${notes || "None"}

---

## 📜 Handoff Archive
*(Previous handoffs are archived below)*

${previousActive ? `<details>\n<summary>Archived Handoff (${timestamp}) - Handed off to ${toAgent}</summary>\n\n${previousActive}\n</details>\n\n` : ""}${existingArchive}
`;

        atomicWriteFileSync(handoffPath, newHandoff);

        if (fs.existsSync(dashPath)) {
          try {
            let dashContent = fs.readFileSync(dashPath, "utf-8");
            dashContent = dashContent.replace(/last_updated:\s*"?([^\n\r"]+)"?/, () => `last_updated: "${timestamp}"`);
            dashContent = dashContent.replace(/last_agent:\s*"?([^\n\r"]+)"?/, () => `last_agent: "${sanitizeYAML(fromAgent || "API")} -> ${sanitizeYAML(toAgent)}"`);
            
            const feedMarker = "*(Newest updates are logged at the top)*";
            const handoffFeedEntry = `\n### [${timestamp}] - 🤝 Handoff from ${fromAgent || "API"} to ${toAgent}\n- **Milestone/Task:** ${summary || "API Handoff"}\n- **Next Steps:** ${nextSteps || "Continue"}\n`;

            if (dashContent.includes(feedMarker)) {
              dashContent = dashContent.replace(feedMarker, (m) => `${m}${handoffFeedEntry}`);
            }
            atomicWriteFileSync(dashPath, dashContent);
          } catch {}
        }

        return new Response(JSON.stringify({ success: true, updated: handoffPath }), { headers });
      } catch (err: any) {
        return new Response(JSON.stringify({ error: err.message }), { status: 400, headers });
      }
    }

    return new Response(JSON.stringify({ error: "Not found" }), { status: 404, headers });
  },
});

console.log(`Obsidian PM HTTP Bridge running on http://127.0.0.1:${PORT}`);
