#!/usr/bin/env bun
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

function normalizeStatus(rawStatus?: string): ProjectStatus {
  if (!rawStatus) return "in_progress";
  const normalized = rawStatus.trim().toLowerCase().replace(/[-\s]+/g, "_");
  if (!VALID_STATUSES.includes(normalized as ProjectStatus)) {
    console.warn(`⚠️ Warning: Unknown status "${rawStatus}". Expected one of: ${VALID_STATUSES.join(", ")}`);
    return "in_progress";
  }
  return normalized as ProjectStatus;
}

function sanitizeYAML(val: string): string {
  return val.replace(/[\r\n]+/g, " ").replace(/"/g, '\\"').trim();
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

function parseFlags(rawArgs: string[]): { positional: string[]; flags: Record<string, string> } {
  const positional: string[] = [];
  const flags: Record<string, string> = {};

  for (let i = 0; i < rawArgs.length; i++) {
    const arg = rawArgs[i];
    if (arg === "--") {
      positional.push(...rawArgs.slice(i + 1));
      break;
    }
    if (arg.startsWith("--")) {
      const eqIdx = arg.indexOf("=");
      if (eqIdx !== -1) {
        const key = arg.slice(2, eqIdx).toLowerCase().replace(/_/g, "-");
        const val = arg.slice(eqIdx + 1);
        flags[key] = val;
      } else {
        const key = arg.slice(2).toLowerCase().replace(/_/g, "-");
        if (i + 1 < rawArgs.length && !rawArgs[i + 1].startsWith("--")) {
          flags[key] = rawArgs[i + 1];
          i++;
        } else {
          flags[key] = "true";
        }
      }
    } else {
      positional.push(arg);
    }
  }

  return { positional, flags };
}

// Handlers
function handleList(): void {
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

  console.log(`\n📁 Projects in Obsidian (${projects.length}):\n`);
  for (const p of projects) {
    console.log(`  • ${p.name}`);
    console.log(`    Status:       ${p.status}`);
    console.log(`    Last Agent:   ${p.lastAgent}`);
    console.log(`    Last Updated: ${p.lastUpdated}\n`);
  }
}

function handleInit(rawArgs: string[]): void {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const projectName = positional[0];
  const goal = flags["goal"] || positional.slice(1).join(" ") || "Project initialized by PM";

  if (!projectName) {
    console.error("Usage: obsidian-pm init <project-name> [goal]");
    process.exit(1);
  }

  const projDir = getProjectDir(projectName);
  fs.mkdirSync(projDir, { recursive: true });
  const timestamp = formatTimestamp();

  const prdPath = path.join(projDir, PRD_FILE);
  const dashPath = path.join(projDir, DASHBOARD_FILE);
  const handoffPath = path.join(projDir, HANDOFF_FILE);

  if (!fs.existsSync(prdPath)) {
    fs.writeFileSync(
      prdPath,
      `---
type: project-prd
project: "${sanitizeYAML(projectName)}"
created: "${timestamp}"
status: "planning"
---

# 📋 Product Requirements Document: ${projectName}

## 1. Objective & Goal
${goal}

## 2. Scope & Key User Stories
- Define initial user stories and acceptance criteria here.

## 3. Acceptance Criteria
- [ ] Requirements defined and reviewed
- [ ] Core implementation verified
- [ ] Automated tests passing
- [ ] Ready for user acceptance

## 4. Out of Scope / Non-Goals
- (List explicit non-goals here to prevent scope creep)
`,
      "utf-8"
    );
  }

  if (!fs.existsSync(dashPath)) {
    fs.writeFileSync(
      dashPath,
      `---
type: project-dashboard
project: "${sanitizeYAML(projectName)}"
status: "planning"
last_updated: "${timestamp}"
last_agent: "PM"
---

# 🚦 Project Dashboard: ${projectName}

> **Overall Status:** 🟡 **PLANNING**  
> **Last Updated:** \`${timestamp}\` by **PM**

## 🎯 Active Focus
${goal}

---

## 📝 Activity & Progress Feed
*(Newest updates are logged at the top)*

### [${timestamp}] - PM (planning)
- **Milestone/Task:** Project Initialized
- **PM Summary:** Project structure and PRD ready for execution.
- **Blockers / Risks:** None
`,
      "utf-8"
    );
  }

  if (!fs.existsSync(handoffPath)) {
    fs.writeFileSync(
      handoffPath,
      `---
type: agent-handoff
project: "${sanitizeYAML(projectName)}"
last_updated: "${timestamp}"
---

# 🤝 Active Agent Handoff

> **Status:** 🟡 **AWAITING INITIAL AGENT**  
> **Handed off by:** PM  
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
`,
      "utf-8"
    );
  }

  console.log(`✅ Project "${projectName}" initialized in Obsidian!`);
  console.log(`📂 Path: ${projDir}`);
}

function handleContext(rawArgs: string[]): void {
  const projectName = rawArgs[1];
  if (!projectName) {
    console.error("Usage: obsidian-pm context <project-name>");
    process.exit(1);
  }
  const projDir = getProjectDir(projectName);
  if (!fs.existsSync(projDir)) {
    console.error(`Error: Project "${projectName}" does not exist in ${DEFAULT_VAULT_PATH}/${PROJECTS_DIR_NAME}`);
    process.exit(1);
  }
  const prdPath = path.join(projDir, PRD_FILE);
  const dashPath = path.join(projDir, DASHBOARD_FILE);
  const handoffPath = path.join(projDir, HANDOFF_FILE);

  console.log(`\n========================================`);
  console.log(`Context for: ${projectName}`);
  console.log(`========================================\n`);

  if (fs.existsSync(prdPath)) {
    console.log(fs.readFileSync(prdPath, "utf-8"));
  }
  if (fs.existsSync(dashPath)) {
    console.log(fs.readFileSync(dashPath, "utf-8"));
  }
  if (fs.existsSync(handoffPath)) {
    console.log(fs.readFileSync(handoffPath, "utf-8"));
  }
}

function handleLatestHandoff(rawArgs: string[]): void {
  const projectName = rawArgs[1];
  if (!projectName) {
    console.error("Usage: obsidian-pm latest-handoff <project-name>");
    process.exit(1);
  }
  const projDir = getProjectDir(projectName);
  const handoffPath = path.join(projDir, HANDOFF_FILE);
  if (!fs.existsSync(handoffPath)) {
    console.error(`No handoff found for ${projectName}`);
    process.exit(1);
  }
  const content = fs.readFileSync(handoffPath, "utf-8");
  const archiveIndex = content.indexOf("## 📜 Handoff Archive");
  console.log(archiveIndex !== -1 ? content.substring(0, archiveIndex).trim() : content);
}

function handleProgress(rawArgs: string[]): void {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const projectName = positional[0];
  const rawStatus = flags["status"] || "in_progress";
  const status = normalizeStatus(rawStatus);
  const agent = flags["agent"] || "CLI-Agent";
  const summary = flags["summary"] || positional.slice(1).join(" ") || "Progress update logged via CLI";
  const focus = flags["focus"] || flags["active-focus"];
  const blockers = flags["blockers"] || flags["risks"] || "None";

  if (!projectName) {
    console.error("Usage: obsidian-pm progress <project-name> --status <status> --agent <name> --summary <text> [--focus <text>]");
    process.exit(1);
  }

  const projDir = getProjectDir(projectName);
  const dashPath = path.join(projDir, DASHBOARD_FILE);
  if (!fs.existsSync(dashPath)) {
    console.error(`Error: Project "${projectName}" does not exist in ${DEFAULT_VAULT_PATH}/${PROJECTS_DIR_NAME}`);
    process.exit(1);
  }

  const timestamp = formatTimestamp();
  let content = fs.readFileSync(dashPath, "utf-8");

  // Update frontmatter safely
  content = content.replace(/status:\s*"?([^\n\r"]+)"?/, () => `status: "${status}"`);
  content = content.replace(/last_updated:\s*"?([^\n\r"]+)"?/, () => `last_updated: "${timestamp}"`);
  content = content.replace(/last_agent:\s*"?([^\n\r"]+)"?/, () => `last_agent: "${sanitizeYAML(agent)}"`);

  // Update status header block
  const badge = statusBadgeMap[status] || `**${status.toUpperCase()}**`;
  content = content.replace(
    /> \*\*Overall Status:\*\* .*\r?\n> \*\*Last Updated:\*\* .*/,
    () => `> **Overall Status:** ${badge}  \n> **Last Updated:** \`${timestamp}\` by **${agent}**`
  );

  // Update active focus if provided
  if (focus) {
    content = content.replace(
      /## 🎯 Active Focus\r?\n[^\n\r]+/,
      () => `## 🎯 Active Focus\n${focus}`
    );
  }

  // Prepend entry to Activity Feed
  const feedHeaderPattern = /(## 📝 Activity & Progress Feed\r?\n\*\([^\n\r]+\)\*\r?\n)/;
  const newEntry = `\n### [${timestamp}] - ${agent} (${status})\n- **Milestone/Task:** ${summary}\n- **Blockers / Risks:** ${blockers}\n`;

  if (feedHeaderPattern.test(content)) {
    content = content.replace(feedHeaderPattern, (match) => `${match}${newEntry}`);
  } else {
    content += `\n## 📝 Activity & Progress Feed\n*(Newest updates are logged at the top)*\n${newEntry}`;
  }

  fs.writeFileSync(dashPath, content, "utf-8");
  console.log(`✅ Progress logged for "${projectName}"!`);
  console.log(`   Status:   ${status} (${badge})`);
  console.log(`   Agent:    ${agent}`);
  console.log(`   Summary:  ${summary}`);
}

function handleHandoff(rawArgs: string[]): void {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const projectName = positional[0];
  const toAgent = flags["to"] || flags["to-agent"] || flags["target"];
  const fromAgent = flags["from"] || flags["from-agent"] || "PM";
  const summary = flags["summary"] || positional.slice(1).join(" ") || "Completed phase handoff";
  const nextSteps = flags["next-steps"] || flags["next"] || "Review handoff notes and continue implementation.";
  const notes = flags["notes"] || flags["technical-notes"] || "None";

  if (!projectName || !toAgent) {
    console.error("Usage: obsidian-pm handoff <project-name> --to <targetAgent> --from <agent> --summary <text> --next-steps <steps>");
    process.exit(1);
  }

  const projDir = getProjectDir(projectName);
  const handoffPath = path.join(projDir, HANDOFF_FILE);
  const dashPath = path.join(projDir, DASHBOARD_FILE);
  const timestamp = formatTimestamp();

  if (!fs.existsSync(handoffPath)) {
    console.error(`Error: Project "${projectName}" does not exist in ${DEFAULT_VAULT_PATH}/${PROJECTS_DIR_NAME}`);
    process.exit(1);
  }

  let handoffContent = fs.readFileSync(handoffPath, "utf-8");

  // Archive current active handoff while preserving previous history
  const archiveIndex = handoffContent.indexOf("## 📜 Handoff Archive");
  let previousActive = "";
  let existingArchive = "";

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

  const newHandoff = `---
type: agent-handoff
project: "${sanitizeYAML(projectName)}"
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
${summary}

### Next Actionable Steps
${nextSteps}

### Technical Notes & Environment
${notes}

---

## 📜 Handoff Archive
*(Previous handoffs are archived below)*

${previousActive ? `<details>\n<summary>Archived Handoff (${timestamp}) - Handed off to ${toAgent}</summary>\n\n${previousActive}\n</details>\n\n` : ""}${existingArchive}
`;

  fs.writeFileSync(handoffPath, newHandoff, "utf-8");

  // Also record handoff in Dashboard
  if (fs.existsSync(dashPath)) {
    try {
      let dashContent = fs.readFileSync(dashPath, "utf-8");
      dashContent = dashContent.replace(/last_updated:\s*"?([^\n\r"]+)"?/, () => `last_updated: "${timestamp}"`);
      dashContent = dashContent.replace(/last_agent:\s*"?([^\n\r"]+)"?/, () => `last_agent: "${sanitizeYAML(fromAgent)} -> ${sanitizeYAML(toAgent)}"`);
      
      const feedHeaderPattern = /(## 📝 Activity & Progress Feed\r?\n\*\([^\n\r]+\)\*\r?\n)/;
      const handoffFeedEntry = `\n### [${timestamp}] - 🤝 Handoff from ${fromAgent} to ${toAgent}\n- **Milestone/Task:** ${summary}\n- **Next Steps:** ${nextSteps}\n`;

      if (feedHeaderPattern.test(dashContent)) {
        dashContent = dashContent.replace(feedHeaderPattern, (match) => `${match}${handoffFeedEntry}`);
      } else {
        dashContent += `\n## 📝 Activity & Progress Feed\n*(Newest updates are logged at the top)*\n${handoffFeedEntry}`;
      }
      fs.writeFileSync(dashPath, dashContent, "utf-8");
    } catch {}
  }

  console.log(`✅ Handoff recorded for "${projectName}"!`);
  console.log(`   From:       ${fromAgent}`);
  console.log(`   To:         ${toAgent}`);
  console.log(`   Summary:    ${summary}`);
}

async function main() {
  const rawArgs = process.argv.slice(2);
  const command = rawArgs[0];

  try {
    if (!command || command === "--mcp") {
      await import("./server.ts");
    } else if (command === "list") {
      handleList();
    } else if (command === "init") {
      handleInit(rawArgs);
    } else if (command === "context") {
      handleContext(rawArgs);
    } else if (command === "latest-handoff") {
      handleLatestHandoff(rawArgs);
    } else if (command === "progress") {
      handleProgress(rawArgs);
    } else if (command === "handoff") {
      handleHandoff(rawArgs);
    } else {
      console.log(`Obsidian PM CLI & MCP Bridge

Commands:
  obsidian-pm --mcp                                           Run as stdio MCP server
  obsidian-pm list                                            List all tracked projects in Obsidian
  obsidian-pm init <name> [goal]                              Create new project structure
  obsidian-pm context <name>                                  Print complete PRD + Dashboard + Handoff
  obsidian-pm latest-handoff <name>                           Print active handoff note
  obsidian-pm progress <name> --status <status> --agent <name> --summary <text> [--focus <text>]
                                                              Log milestone and update dashboard
  obsidian-pm handoff <name> --to <targetAgent> --from <agent> --summary <text> --next-steps <steps>
                                                              Archive and issue structured handoff
`);
    }
  } catch (err: any) {
    console.error(`❌ Error: ${err.message || err}`);
    process.exit(1);
  }
}

main();
