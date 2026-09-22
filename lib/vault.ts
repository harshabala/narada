import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

export const DEFAULT_VAULT_PATH =
  process.env.OBSIDIAN_VAULT_PATH ||
  path.join(os.homedir(), "Library/Mobile Documents/iCloud~md~obsidian/Documents");

export const PROJECTS_DIR_NAME = "My Projects";
export const ARCHIVE_DIR_NAME = ".archive";
export const PRD_FILE = "00-PRD.md";
export const DASHBOARD_FILE = "01-Dashboard.md";
export const HANDOFF_FILE = "02-Handoff.md";
export const LOCK_FILE = ".narada.lock";

export const STALE_HANDOFF_HOURS = 48;

export const VALID_STATUSES = [
  "planning",
  "in_progress",
  "blocked",
  "needs_review",
  "completed",
] as const;

export type ProjectStatus = (typeof VALID_STATUSES)[number];

export const STATUS_BADGE: Record<ProjectStatus, string> = {
  planning: "🟡 **PLANNING**",
  in_progress: "🔵 **IN PROGRESS**",
  blocked: "🔴 **BLOCKED**",
  needs_review: "🟣 **NEEDS PM REVIEW**",
  completed: "🟢 **COMPLETED**",
};

const STATUS_RANK: Record<string, number> = {
  blocked: 0,
  needs_review: 1,
  in_progress: 2,
  planning: 3,
  unknown: 4,
  completed: 5,
};

const AGENT_ALIASES: Record<string, string> = {
  pm: "PM",
  api: "API",
  "cli-agent": "CLI-Agent",
  claude: "Claude Code",
  "claude-code": "Claude Code",
  "claude code": "Claude Code",
  antigravity: "Antigravity",
  gemini: "Antigravity / Gemini",
  "antigravity / gemini": "Antigravity / Gemini",
  cursor: "Cursor",
  "cursor-ai": "Cursor",
  "cursor ai": "Cursor",
  grok: "Grok",
  "grok-code": "Grok",
  codex: "Codex",
  opencode: "OpenCode",
};

export interface ProjectSummary {
  name: string;
  status: string;
  lastUpdated: string;
  lastAgent: string;
  activeFocus: string;
  handoffTarget: string | null;
  handoffUpdated: string | null;
  staleHandoff: boolean;
  archived: boolean;
}

export function sanitizeYAML(val: string): string {
  return val.replace(/[\r\n]+/g, " ").replace(/"/g, '\\"').trim();
}

export function normalizeStatus(rawStatus?: string): ProjectStatus {
  if (!rawStatus) return "in_progress";
  const normalized = rawStatus.trim().toLowerCase().replace(/[-\s]+/g, "_");
  if (!VALID_STATUSES.includes(normalized as ProjectStatus)) {
    return "in_progress";
  }
  return normalized as ProjectStatus;
}

export function canonicalizeAgent(name: string): string {
  const trimmed = name.trim();
  if (!trimmed) return "PM";
  const key = trimmed.toLowerCase().replace(/[_]+/g, " ").replace(/\s+/g, " ");
  return AGENT_ALIASES[key] ?? trimmed;
}

export function formatTimestamp(date: Date = new Date()): string {
  const pad = (n: number) => n.toString().padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

export function parseTimestamp(raw: string): Date | null {
  const m = raw.trim().match(/^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})/);
  if (!m) return null;
  const d = new Date(
    Number(m[1]),
    Number(m[2]) - 1,
    Number(m[3]),
    Number(m[4]),
    Number(m[5]),
  );
  return Number.isNaN(d.getTime()) ? null : d;
}

export function hoursSince(raw: string, now: Date = new Date()): number | null {
  const parsed = parseTimestamp(raw);
  if (!parsed) return null;
  return (now.getTime() - parsed.getTime()) / 3_600_000;
}

export function isStaleHandoff(
  lastUpdated: string | null | undefined,
  status: string,
  now: Date = new Date(),
): boolean {
  if (!lastUpdated) return false;
  if (status === "completed") return false;
  const hours = hoursSince(lastUpdated, now);
  if (hours === null) return false;
  return hours >= STALE_HANDOFF_HOURS;
}

export function atomicWriteFileSync(filePath: string, content: string): void {
  const dir = path.dirname(filePath);
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
  const tempPath = `${filePath}.${Date.now()}.${Math.random().toString(36).slice(2)}.tmp`;
  fs.writeFileSync(tempPath, content, "utf-8");
  fs.renameSync(tempPath, filePath);
}

export function withFileLockSync<T>(projectDir: string, fn: () => T): T {
  if (!fs.existsSync(projectDir)) {
    fs.mkdirSync(projectDir, { recursive: true });
  }
  const lockPath = path.join(projectDir, LOCK_FILE);
  const started = Date.now();
  while (true) {
    try {
      const fd = fs.openSync(lockPath, "wx");
      try {
        fs.writeFileSync(fd, `${process.pid}\n${Date.now()}\n`);
      } finally {
        fs.closeSync(fd);
      }
      break;
    } catch (err: any) {
      if (err?.code !== "EEXIST") throw err;
      try {
        const stat = fs.statSync(lockPath);
        if (Date.now() - stat.mtimeMs > 30_000) {
          fs.unlinkSync(lockPath);
          continue;
        }
      } catch {
        // raced; retry
      }
      if (Date.now() - started > 5_000) {
        throw new Error(`Could not acquire lock for ${projectDir}`);
      }
      Bun.sleepSync(40);
    }
  }
  try {
    return fn();
  } finally {
    try {
      fs.unlinkSync(lockPath);
    } catch {}
  }
}

export function getProjectsDir(vaultPath: string = DEFAULT_VAULT_PATH): string {
  const dir = path.join(vaultPath, PROJECTS_DIR_NAME);
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
  return dir;
}

export function getArchiveDir(vaultPath: string = DEFAULT_VAULT_PATH): string {
  const dir = path.join(getProjectsDir(vaultPath), ARCHIVE_DIR_NAME);
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
  return dir;
}

export function getProjectDir(
  projectName: string,
  vaultPath: string = DEFAULT_VAULT_PATH,
  opts: { archived?: boolean } = {},
): string {
  if (!projectName || !projectName.trim()) {
    throw new Error("Project name cannot be empty.");
  }
  if (/[/\\]|\.\./.test(projectName)) {
    throw new Error(`Path traversal attempt detected in project name: "${projectName}"`);
  }
  const sanitized = projectName.trim().replace(/[/\\:]/g, "-").replace(/^\.+/, "");
  if (!sanitized || sanitized === "." || sanitized === ".." || sanitized === ARCHIVE_DIR_NAME) {
    throw new Error(`Invalid project name: "${projectName}"`);
  }
  const baseDir = path.resolve(
    opts.archived ? getArchiveDir(vaultPath) : getProjectsDir(vaultPath),
  );
  const targetDir = path.resolve(baseDir, sanitized);
  if (!targetDir.startsWith(baseDir + path.sep)) {
    throw new Error(`Path traversal attempt detected in project name: "${projectName}"`);
  }
  return targetDir;
}

export function readField(content: string, key: string): string | null {
  const re = new RegExp(`${key}:\\s*"?([^\\n\\r"]+)"?`);
  const match = content.match(re);
  return match ? match[1].trim() : null;
}

export function patchField(content: string, key: string, value: string): string {
  const re = new RegExp(`${key}:\\s*"?[^"\\n\\r]*"?`);
  if (re.test(content)) {
    return content.replace(re, `${key}: "${value}"`);
  }
  return content;
}

function readActiveFocus(content: string): string {
  const match = content.match(/## 🎯 Active Focus\r?\n([^\n\r]+)/);
  return match ? match[1].trim() : "";
}

export function prdTemplate(projectName: string, goal: string, timestamp: string, requirements?: string): string {
  return `---
type: project-prd
project: "${sanitizeYAML(projectName)}"
created: "${timestamp}"
status: "planning"
---

# 📋 Product Requirements Document: ${projectName}

## 1. Objective & Goal
${goal}

## 2. Scope & Key User Stories
${requirements || "- Define initial user stories and acceptance criteria here."}

## 3. Acceptance Criteria
- [ ] Requirements defined and reviewed
- [ ] Core implementation verified
- [ ] Automated tests passing
- [ ] Ready for user acceptance

## 4. Out of Scope / Non-Goals
- (List explicit non-goals here to prevent scope creep)
`;
}

export function dashboardTemplate(
  projectName: string,
  goal: string,
  timestamp: string,
  agentName = "PM",
): string {
  return `---
type: project-dashboard
project: "${sanitizeYAML(projectName)}"
status: "planning"
last_updated: "${timestamp}"
last_agent: "${sanitizeYAML(agentName)}"
---

# 🚦 Project Dashboard: ${projectName}

> **Overall Status:** 🟡 **PLANNING**  
> **Last Updated:** \`${timestamp}\` by **${agentName}**

## 🎯 Active Focus
${goal}

---

## 📝 Activity & Progress Feed
*(Newest updates are logged at the top)*

### [${timestamp}] - ${agentName} (planning)
- **Milestone/Task:** Project Initialized
- **PM Summary:** Project structure and PRD ready for execution.
- **Blockers / Risks:** None
`;
}

export function handoffTemplate(projectName: string, timestamp: string, agentName = "PM"): string {
  return `---
type: agent-handoff
project: "${sanitizeYAML(projectName)}"
last_updated: "${timestamp}"
---

# 🤝 Active Agent Handoff

> **Status:** 🟡 **AWAITING INITIAL AGENT**  
> **Handed off by:** ${agentName}  
> **Intended for:** Initial Implementation Agent  
> **Timestamp:** \`${timestamp}\`

### What was accomplished
Project structure and initial PRD initialized.

### Next Actionable Steps
1. Review \`00-PRD.md\`.
2. Break down into technical architecture / execution steps.
3. Log progress update when implementation begins.

### Technical Notes & Environment
- Reference repository files and setup instructions here.

---

## 📜 Handoff Archive
*(Previous handoffs are archived below)*
`;
}

function summarizeDir(name: string, dir: string, archived: boolean, now: Date): ProjectSummary {
  const dashPath = path.join(dir, DASHBOARD_FILE);
  const handoffPath = path.join(dir, HANDOFF_FILE);
  let status = "Unknown";
  let lastUpdated = "Unknown";
  let lastAgent = "Unknown";
  let activeFocus = "";
  let handoffTarget: string | null = null;
  let handoffUpdated: string | null = null;

  if (fs.existsSync(dashPath)) {
    try {
      const content = fs.readFileSync(dashPath, "utf-8");
      status = readField(content, "status") ?? status;
      lastUpdated = readField(content, "last_updated") ?? lastUpdated;
      lastAgent = readField(content, "last_agent") ?? lastAgent;
      activeFocus = readActiveFocus(content);
    } catch {}
  }

  if (fs.existsSync(handoffPath)) {
    try {
      const content = fs.readFileSync(handoffPath, "utf-8");
      handoffTarget = readField(content, "to_agent");
      handoffUpdated = readField(content, "last_updated");
    } catch {}
  }

  return {
    name,
    status,
    lastUpdated,
    lastAgent,
    activeFocus,
    handoffTarget,
    handoffUpdated,
    staleHandoff: isStaleHandoff(handoffUpdated ?? lastUpdated, status, now),
    archived,
  };
}

export function listProjects(
  vaultPath: string = DEFAULT_VAULT_PATH,
  opts: { includeArchived?: boolean } = {},
): ProjectSummary[] {
  const now = new Date();
  const projectsDir = getProjectsDir(vaultPath);
  const entries = fs.readdirSync(projectsDir, { withFileTypes: true });
  const projects: ProjectSummary[] = [];

  for (const entry of entries) {
    if (!entry.isDirectory() || entry.name.startsWith(".")) continue;
    projects.push(summarizeDir(entry.name, path.join(projectsDir, entry.name), false, now));
  }

  if (opts.includeArchived) {
    const archiveDir = getArchiveDir(vaultPath);
    const archived = fs.readdirSync(archiveDir, { withFileTypes: true });
    for (const entry of archived) {
      if (!entry.isDirectory() || entry.name.startsWith(".")) continue;
      projects.push(summarizeDir(entry.name, path.join(archiveDir, entry.name), true, now));
    }
  }

  return projects.sort((a, b) => {
    if (a.archived !== b.archived) return a.archived ? 1 : -1;
    if (a.staleHandoff !== b.staleHandoff) return a.staleHandoff ? -1 : 1;
    const ra = STATUS_RANK[a.status] ?? 4;
    const rb = STATUS_RANK[b.status] ?? 4;
    if (ra !== rb) return ra - rb;
    return a.name.toLowerCase().localeCompare(b.name.toLowerCase());
  });
}

export function initProject(opts: {
  projectName: string;
  goal?: string;
  requirements?: string;
  agentName?: string;
  vaultPath?: string;
}): { path: string; created: boolean } {
  const vaultPath = opts.vaultPath ?? DEFAULT_VAULT_PATH;
  const projDir = getProjectDir(opts.projectName, vaultPath);
  fs.mkdirSync(projDir, { recursive: true });

  return withFileLockSync(projDir, () => {
    const timestamp = formatTimestamp();
    const goal = opts.goal || "Project initialized by PM";
    const agent = canonicalizeAgent(opts.agentName || "PM");
    const prdPath = path.join(projDir, PRD_FILE);
    const dashPath = path.join(projDir, DASHBOARD_FILE);
    const handoffPath = path.join(projDir, HANDOFF_FILE);
    let created = false;

    if (!fs.existsSync(prdPath)) {
      atomicWriteFileSync(prdPath, prdTemplate(opts.projectName, goal, timestamp, opts.requirements));
      created = true;
    }
    if (!fs.existsSync(dashPath)) {
      atomicWriteFileSync(dashPath, dashboardTemplate(opts.projectName, goal, timestamp, agent));
      created = true;
    }
    if (!fs.existsSync(handoffPath)) {
      atomicWriteFileSync(handoffPath, handoffTemplate(opts.projectName, timestamp, agent));
      created = true;
    }
    return { path: projDir, created };
  });
}

export function getContext(
  projectName: string,
  vaultPath: string = DEFAULT_VAULT_PATH,
): { project: string; path: string; prd: string; dashboard: string; handoff: string } {
  const projDir = getProjectDir(projectName, vaultPath);
  if (!fs.existsSync(projDir)) {
    throw new Error(`Project "${projectName}" does not exist.`);
  }
  const read = (file: string) => {
    const p = path.join(projDir, file);
    return fs.existsSync(p) ? fs.readFileSync(p, "utf-8") : "";
  };
  return {
    project: projectName,
    path: projDir,
    prd: read(PRD_FILE),
    dashboard: read(DASHBOARD_FILE),
    handoff: read(HANDOFF_FILE),
  };
}

export function getLatestHandoff(projectName: string, vaultPath: string = DEFAULT_VAULT_PATH): string {
  const projDir = getProjectDir(projectName, vaultPath);
  const handoffPath = path.join(projDir, HANDOFF_FILE);
  if (!fs.existsSync(handoffPath)) {
    throw new Error(`No handoff found for ${projectName}`);
  }
  const content = fs.readFileSync(handoffPath, "utf-8");
  const archiveIndex = content.indexOf("## 📜 Handoff Archive");
  return archiveIndex !== -1 ? content.substring(0, archiveIndex).trim() : content;
}

export function logProgress(opts: {
  projectName: string;
  agentName: string;
  status?: string;
  milestoneOrTask: string;
  pmSummary?: string;
  blockersOrRisks?: string;
  filesChanged?: string[];
  focus?: string;
  vaultPath?: string;
}): { path: string } {
  const vaultPath = opts.vaultPath ?? DEFAULT_VAULT_PATH;
  const projDir = getProjectDir(opts.projectName, vaultPath);
  if (!fs.existsSync(projDir)) {
    throw new Error(`Project "${opts.projectName}" does not exist.`);
  }

  return withFileLockSync(projDir, () => {
    const dashPath = path.join(projDir, DASHBOARD_FILE);
    const timestamp = formatTimestamp();
    const status = normalizeStatus(opts.status);
    const agent = canonicalizeAgent(opts.agentName);
    const badge = STATUS_BADGE[status];
    const summary = opts.pmSummary || opts.milestoneOrTask;
    const blockers = opts.blockersOrRisks || "None";

    let currentContent = "";
    if (fs.existsSync(dashPath)) {
      currentContent = fs.readFileSync(dashPath, "utf-8");
    } else {
      currentContent = dashboardTemplate(opts.projectName, opts.focus || opts.milestoneOrTask, timestamp, agent);
    }

    currentContent = patchField(currentContent, "status", status);
    currentContent = patchField(currentContent, "last_updated", timestamp);
    currentContent = patchField(currentContent, "last_agent", sanitizeYAML(agent));
    currentContent = currentContent.replace(
      /> \*\*Overall Status:\*\* .*\r?\n> \*\*Last Updated:\*\* .*/,
      `> **Overall Status:** ${badge}  \n> **Last Updated:** \`${timestamp}\` by **${agent}**`,
    );

    if (opts.focus) {
      currentContent = currentContent.replace(
        /## 🎯 Active Focus\r?\n[^\n\r]+/,
        `## 🎯 Active Focus\n${opts.focus}`,
      );
    }

    const filesLine =
      opts.filesChanged && opts.filesChanged.length > 0
        ? `- **Files Touched:** \`${opts.filesChanged.join("`, `")}\`\n`
        : "";
    const newEntry = `\n### [${timestamp}] - ${agent} (${status})\n- **Milestone/Task:** ${opts.milestoneOrTask}\n- **Summary:** ${summary}\n- **Blockers / Risks:** ${blockers}\n${filesLine}`;

    const feedMarker = "*(Newest updates are logged at the top)*";
    if (currentContent.includes(feedMarker)) {
      currentContent = currentContent.replace(feedMarker, `${feedMarker}${newEntry}`);
    } else {
      currentContent += `\n\n## 📝 Activity & Progress Feed\n${feedMarker}\n${newEntry}`;
    }

    atomicWriteFileSync(dashPath, currentContent);
    return { path: dashPath };
  });
}

export function createHandoff(opts: {
  projectName: string;
  toAgent: string;
  fromAgent?: string;
  summary: string;
  nextSteps?: string;
  notes?: string;
  vaultPath?: string;
}): { path: string } {
  const vaultPath = opts.vaultPath ?? DEFAULT_VAULT_PATH;
  const projDir = getProjectDir(opts.projectName, vaultPath);
  if (!fs.existsSync(projDir)) {
    throw new Error(`Project "${opts.projectName}" does not exist.`);
  }

  return withFileLockSync(projDir, () => {
    const handoffPath = path.join(projDir, HANDOFF_FILE);
    const dashPath = path.join(projDir, DASHBOARD_FILE);
    const timestamp = formatTimestamp();
    const fromAgent = canonicalizeAgent(opts.fromAgent || "PM");
    const toAgent = canonicalizeAgent(opts.toAgent);
    const nextSteps = opts.nextSteps || "Review handoff notes and continue implementation.";
    const notes = opts.notes || "None";

    let previousActive = "";
    let existingArchive = "";
    if (fs.existsSync(handoffPath)) {
      const handoffContent = fs.readFileSync(handoffPath, "utf-8");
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
project: "${sanitizeYAML(opts.projectName)}"
last_updated: "${timestamp}"
to_agent: "${sanitizeYAML(toAgent)}"
from_agent: "${sanitizeYAML(fromAgent)}"
---

# 🤝 Active Agent Handoff

> **Status:** 🔵 **ACTIVE HANDOFF**  
> **Handed off by:** ${fromAgent}  
> **Intended for:** ${toAgent}  
> **Timestamp:** \`${timestamp}\`

### What was accomplished
${opts.summary}

### Next Actionable Steps
${nextSteps}

### Technical Notes & Environment
${notes}

---

## 📜 Handoff Archive
*(Previous handoffs are archived below)*

${previousActive ? `<details>\n<summary>Archived Handoff (${timestamp}) - Handed off to ${toAgent}</summary>\n\n${previousActive}\n</details>\n\n` : ""}${existingArchive}
`;

    atomicWriteFileSync(handoffPath, newHandoff);

    if (fs.existsSync(dashPath)) {
      try {
        let dashContent = fs.readFileSync(dashPath, "utf-8");
        dashContent = patchField(dashContent, "last_updated", timestamp);
        dashContent = patchField(
          dashContent,
          "last_agent",
          `${sanitizeYAML(fromAgent)} -> ${sanitizeYAML(toAgent)}`,
        );
        const feedMarker = "*(Newest updates are logged at the top)*";
        const handoffFeedEntry = `\n### [${timestamp}] - 🤝 Handoff from ${fromAgent} to ${toAgent}\n- **Milestone/Task:** ${opts.summary}\n- **Next Steps:** ${nextSteps}\n`;
        if (dashContent.includes(feedMarker)) {
          dashContent = dashContent.replace(feedMarker, `${feedMarker}${handoffFeedEntry}`);
        }
        atomicWriteFileSync(dashPath, dashContent);
      } catch {}
    }

    return { path: handoffPath };
  });
}

export function archiveProject(
  projectName: string,
  vaultPath: string = DEFAULT_VAULT_PATH,
): { from: string; to: string } {
  const from = getProjectDir(projectName, vaultPath);
  if (!fs.existsSync(from)) {
    throw new Error(`Project "${projectName}" does not exist.`);
  }
  const to = getProjectDir(projectName, vaultPath, { archived: true });
  if (fs.existsSync(to)) {
    throw new Error(`An archived project named "${projectName}" already exists.`);
  }
  fs.renameSync(from, to);
  return { from, to };
}

export interface DoctorCheck {
  name: string;
  ok: boolean;
  detail: string;
}

export async function runDoctor(opts: {
  bunPath?: string;
  port?: number;
  vaultPath?: string;
  httpServerSource?: string;
}): Promise<{ ok: boolean; checks: DoctorCheck[] }> {
  const checks: DoctorCheck[] = [];
  const vaultPath = opts.vaultPath ?? DEFAULT_VAULT_PATH;
  const port = opts.port ?? (Number(process.env.PORT) || 4040);
  const bunPath = opts.bunPath ?? path.join(os.homedir(), ".bun/bin/bun");

  const projectsDir = path.join(vaultPath, PROJECTS_DIR_NAME);
  try {
    fs.mkdirSync(projectsDir, { recursive: true });
    fs.accessSync(projectsDir, fs.constants.W_OK);
    checks.push({ name: "vault", ok: true, detail: `writable at ${projectsDir}` });
  } catch (err: any) {
    checks.push({ name: "vault", ok: false, detail: err.message || String(err) });
  }

  checks.push({
    name: "bun",
    ok: fs.existsSync(bunPath),
    detail: fs.existsSync(bunPath) ? bunPath : `bun not found at ${bunPath}`,
  });

  if (opts.httpServerSource && fs.existsSync(opts.httpServerSource)) {
    const src = fs.readFileSync(opts.httpServerSource, "utf-8");
    const boundLocal = /hostname:\s*["']127\.0\.0\.1["']/.test(src);
    checks.push({
      name: "bind-source",
      ok: boundLocal,
      detail: boundLocal
        ? "HTTP bridge source binds to 127.0.0.1"
        : "HTTP bridge source is missing hostname: \"127.0.0.1\"",
    });
  }

  try {
    const res = await fetch(`http://127.0.0.1:${port}/health`);
    const body = (await res.json()) as { name?: string; status?: string };
    const ok = res.ok && body.status === "active";
    checks.push({
      name: "bridge-local",
      ok,
      detail: ok
        ? `reachable on 127.0.0.1:${port} as ${body.name ?? "unknown"}`
        : `unexpected health response (${res.status})`,
    });
  } catch (err: any) {
    checks.push({
      name: "bridge-local",
      ok: false,
      detail: `not reachable on 127.0.0.1:${port} (${err.message || err})`,
    });
  }

  const lanIp = lanIPv4();
  if (lanIp) {
    try {
      const ac = new AbortController();
      const t = setTimeout(() => ac.abort(), 800);
      const res = await fetch(`http://${lanIp}:${port}/health`, { signal: ac.signal });
      clearTimeout(t);
      checks.push({
        name: "bridge-lan",
        ok: false,
        detail: `reachable on LAN ${lanIp}:${port} (status ${res.status}) — must bind 127.0.0.1 only`,
      });
    } catch {
      checks.push({
        name: "bridge-lan",
        ok: true,
        detail: `not reachable on LAN ${lanIp}:${port}`,
      });
    }
  } else {
    checks.push({
      name: "bridge-lan",
      ok: true,
      detail: "no LAN IPv4 interface to probe",
    });
  }

  return { ok: checks.every((c) => c.ok), checks };
}

export function lanIPv4(): string | null {
  const ifaces = os.networkInterfaces();
  for (const addrs of Object.values(ifaces)) {
    if (!addrs) continue;
    for (const addr of addrs) {
      if (addr.family === "IPv4" && !addr.internal) return addr.address;
    }
  }
  return null;
}

export function assertLocalhostBind(source: string): void {
  if (!/hostname:\s*["']127\.0\.0\.1["']/.test(source)) {
    throw new Error('HTTP bridge must call Bun.serve with hostname: "127.0.0.1"');
  }
}
