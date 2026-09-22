import { Server } from "@modelcontextprotocol/sdk/server/index.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import {
  CallToolRequestSchema,
  ListToolsRequestSchema,
} from "@modelcontextprotocol/sdk/types.js";
import * as fs from "node:fs";
import * as path from "node:path";

const DEFAULT_VAULT_PATH =
  process.env.OBSIDIAN_VAULT_PATH ||
  "/Users/harshabalakrishnan/Library/Mobile Documents/iCloud~md~obsidian/Documents";

const PROJECTS_DIR_NAME = "My Projects";

function getProjectsDir(): string {
  const dir = path.join(DEFAULT_VAULT_PATH, PROJECTS_DIR_NAME);
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
  return dir;
}

function getProjectDir(projectName: string): string {
  const sanitized = projectName.trim().replace(/[\/\\:]/g, "-");
  return path.join(getProjectsDir(), sanitized);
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

const server = new Server(
  {
    name: "obsidian-pm-mcp",
    version: "1.0.0",
  },
  {
    capabilities: {
      tools: {},
    },
  }
);

server.setRequestHandler(ListToolsRequestSchema, async () => {
  return {
    tools: [
      {
        name: "list_projects",
        description:
          "List all active projects tracked in the Obsidian vault with their current status, last active agent, and last update time.",
        inputSchema: {
          type: "object",
          properties: {},
        },
      },
      {
        name: "init_project",
        description:
          "Initialize a new project in Obsidian with 00-PRD.md, 01-Dashboard.md, and 02-Handoff.md.",
        inputSchema: {
          type: "object",
          properties: {
            projectName: {
              type: "string",
              description: "The name of the project (e.g., 'PaymentGatewayIntegration')",
            },
            goal: {
              type: "string",
              description: "High level goal / problem statement of the project",
            },
            requirements: {
              type: "string",
              description: "Initial user stories, scope, or acceptance criteria (markdown allowed)",
            },
          },
          required: ["projectName", "goal"],
        },
      },
      {
        name: "get_project_context",
        description:
          "Get complete context for a project: the PRD/spec, current PM status dashboard, and the active agent handoff card. Call this when starting work on a project.",
        inputSchema: {
          type: "object",
          properties: {
            projectName: {
              type: "string",
              description: "Name of the project",
            },
          },
          required: ["projectName"],
        },
      },
      {
        name: "log_progress",
        description:
          "Log a plain-English, PM-friendly progress update to the Obsidian dashboard. Updates status frontmatter and appends to the activity feed.",
        inputSchema: {
          type: "object",
          properties: {
            projectName: {
              type: "string",
              description: "Name of the project",
            },
            agentName: {
              type: "string",
              description: "Name of the reporting agent (e.g. 'Claude Code', 'Antigravity', 'OpenCode')",
            },
            status: {
              type: "string",
              enum: ["planning", "in_progress", "blocked", "needs_review", "completed"],
              description: "Overall project or phase status",
            },
            milestoneOrTask: {
              type: "string",
              description: "Milestone or task worked on (e.g. 'User Authentication Flow')",
            },
            pmSummary: {
              type: "string",
              description:
                "Plain-English summary of what was accomplished, written for a PM (avoid low-level code jargon; explain functionality, decisions, and outcomes)",
            },
            blockersOrRisks: {
              type: "string",
              description: "Any blockers, dependencies, or decisions requiring PM input (optional)",
            },
            filesChanged: {
              type: "array",
              items: { type: "string" },
              description: "Key files or components modified (optional)",
            },
          },
          required: ["projectName", "agentName", "status", "milestoneOrTask", "pmSummary"],
        },
      },
      {
        name: "create_handoff",
        description:
          "Create a structured handoff ticket in Obsidian so the next agent (or the PM) can pick up seamlessly without losing state.",
        inputSchema: {
          type: "object",
          properties: {
            projectName: {
              type: "string",
              description: "Name of the project",
            },
            fromAgent: {
              type: "string",
              description: "Agent handing off the work (e.g. 'Claude Code')",
            },
            toAgent: {
              type: "string",
              description: "Target agent or 'Next Agent / Anyone' (e.g. 'Antigravity IDE')",
            },
            workCompleted: {
              type: "string",
              description: "Summary of work completed up to this point",
            },
            nextSteps: {
              type: "string",
              description: "Explicit, ordered instructions for the next agent on what to tackle next",
            },
            technicalNotes: {
              type: "string",
              description: "Important code pointers, env variables, test commands, or caveats (optional)",
            },
          },
          required: ["projectName", "fromAgent", "toAgent", "workCompleted", "nextSteps"],
        },
      },
      {
        name: "get_latest_handoff",
        description:
          "Retrieve only the active handoff note for a project to quickly pick up work left by the previous agent.",
        inputSchema: {
          type: "object",
          properties: {
            projectName: {
              type: "string",
              description: "Name of the project",
            },
          },
          required: ["projectName"],
        },
      },
    ],
  };
});

server.setRequestHandler(CallToolRequestSchema, async (request) => {
  const { name, arguments: args } = request.params;

  try {
    if (name === "list_projects") {
      const projectsDir = getProjectsDir();
      const entries = fs.readdirSync(projectsDir, { withFileTypes: true });
      const projects = entries
        .filter((e) => e.isDirectory() && !e.name.startsWith("."))
        .map((e) => {
          const dir = path.join(projectsDir, e.name);
          const dashPath = path.join(dir, "01-Dashboard.md");
          let status = "Unknown";
          let lastUpdated = "Unknown";
          let lastAgent = "Unknown";

          if (fs.existsSync(dashPath)) {
            const content = fs.readFileSync(dashPath, "utf-8");
            const statusMatch = content.match(/status:\s*"?([^\n\r"]+)"?/);
            const updatedMatch = content.match(/last_updated:\s*"?([^\n\r"]+)"?/);
            const agentMatch = content.match(/last_agent:\s*"?([^\n\r"]+)"?/);
            if (statusMatch) status = statusMatch[1].trim();
            if (updatedMatch) lastUpdated = updatedMatch[1].trim();
            if (agentMatch) lastAgent = agentMatch[1].trim();
          }

          return {
            name: e.name,
            status,
            lastUpdated,
            lastAgent,
          };
        });

      return {
        content: [
          {
            type: "text",
            text: JSON.stringify({ count: projects.length, projects }, null, 2),
          },
        ],
      };
    }

    if (name === "init_project") {
      const { projectName, goal, requirements } = args as {
        projectName: string;
        goal: string;
        requirements?: string;
      };
      const projDir = getProjectDir(projectName);
      if (!fs.existsSync(projDir)) {
        fs.mkdirSync(projDir, { recursive: true });
      }

      const prdPath = path.join(projDir, "00-PRD.md");
      const dashPath = path.join(projDir, "01-Dashboard.md");
      const handoffPath = path.join(projDir, "02-Handoff.md");

      const timestamp = formatTimestamp();

      if (!fs.existsSync(prdPath)) {
        const prdContent = `---
type: project-prd
project: "${projectName}"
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
        fs.writeFileSync(prdPath, prdContent, "utf-8");
      }

      if (!fs.existsSync(dashPath)) {
        const dashContent = `---
type: project-dashboard
project: "${projectName}"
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
- **PM Summary:** Project requirements structure created. Ready for implementation planning.
- **Blockers / Risks:** None
`;
        fs.writeFileSync(dashPath, dashContent, "utf-8");
      }

      if (!fs.existsSync(handoffPath)) {
        const handoffContent = `---
type: agent-handoff
project: "${projectName}"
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
2. Break down the task into technical architecture / execution steps.
3. Log progress update when implementation begins.

### Technical Notes & Environment
- Reference repository files and setup instructions here.

---

## 📜 Handoff Archive
*(Previous handoffs are archived below)*
`;
        fs.writeFileSync(handoffPath, handoffContent, "utf-8");
      }

      return {
        content: [
          {
            type: "text",
            text: `Successfully initialized project "${projectName}" at: ${projDir}\nCreated 00-PRD.md, 01-Dashboard.md, and 02-Handoff.md`,
          },
        ],
      };
    }

    if (name === "get_project_context") {
      const { projectName } = args as { projectName: string };
      const projDir = getProjectDir(projectName);

      if (!fs.existsSync(projDir)) {
        return {
          isError: true,
          content: [
            {
              type: "text",
              text: `Project "${projectName}" does not exist in Obsidian at ${projDir}. Use init_project to create it.`,
            },
          ],
        };
      }

      const prdPath = path.join(projDir, "00-PRD.md");
      const dashPath = path.join(projDir, "01-Dashboard.md");
      const handoffPath = path.join(projDir, "02-Handoff.md");

      const prd = fs.existsSync(prdPath) ? fs.readFileSync(prdPath, "utf-8") : "(No 00-PRD.md found)";
      const dash = fs.existsSync(dashPath) ? fs.readFileSync(dashPath, "utf-8") : "(No 01-Dashboard.md found)";
      const handoff = fs.existsSync(handoffPath) ? fs.readFileSync(handoffPath, "utf-8") : "(No 02-Handoff.md found)";

      return {
        content: [
          {
            type: "text",
            text: `# Context for Project: ${projectName}\n\n=== 00-PRD.md ===\n${prd}\n\n=== 01-Dashboard.md ===\n${dash}\n\n=== 02-Handoff.md ===\n${handoff}`,
          },
        ],
      };
    }

    if (name === "log_progress") {
      const {
        projectName,
        agentName,
        status,
        milestoneOrTask,
        pmSummary,
        blockersOrRisks,
        filesChanged,
      } = args as {
        projectName: string;
        agentName: string;
        status: string;
        milestoneOrTask: string;
        pmSummary: string;
        blockersOrRisks?: string;
        filesChanged?: string[];
      };

      const projDir = getProjectDir(projectName);
      if (!fs.existsSync(projDir)) {
        fs.mkdirSync(projDir, { recursive: true });
      }

      const dashPath = path.join(projDir, "01-Dashboard.md");
      const timestamp = formatTimestamp();

      const statusBadgeMap: Record<string, string> = {
        planning: "🟡 **PLANNING**",
        in_progress: "🔵 **IN PROGRESS**",
        blocked: "🔴 **BLOCKED**",
        needs_review: "🟣 **NEEDS PM REVIEW**",
        completed: "🟢 **COMPLETED**",
      };
      const badge = statusBadgeMap[status] || `⚪ **${status.toUpperCase()}**`;

      const newEntry = `### [${timestamp}] - ${agentName} (${status})
- **Milestone/Task:** ${milestoneOrTask}
- **PM Summary:** ${pmSummary}
${blockersOrRisks ? `- **Blockers / Risks:** ⚠️ ${blockersOrRisks}` : "- **Blockers / Risks:** None"}
${filesChanged && filesChanged.length > 0 ? `- **Files Touched:** \`${filesChanged.join("`, `")}\`` : ""}
`;

      let currentContent = "";
      if (fs.existsSync(dashPath)) {
        currentContent = fs.readFileSync(dashPath, "utf-8");
      } else {
        currentContent = `---
type: project-dashboard
project: "${projectName}"
status: "${status}"
last_updated: "${timestamp}"
last_agent: "${agentName}"
---

# 🚦 Project Dashboard: ${projectName}

> **Overall Status:** ${badge}  
> **Last Updated:** \`${timestamp}\` by **${agentName}**

## 🎯 Active Focus
${milestoneOrTask}

---

## 📝 Activity & Progress Feed
*(Newest updates are logged at the top)*

`;
      }

      // Update frontmatter and header
      currentContent = currentContent.replace(
        /status:\s*"?[^"\n\r]*"?/,
        `status: "${status}"`
      );
      currentContent = currentContent.replace(
        /last_updated:\s*"?[^"\n\r]*"?/,
        `last_updated: "${timestamp}"`
      );
      currentContent = currentContent.replace(
        /last_agent:\s*"?[^"\n\r]*"?/,
        `last_agent: "${agentName}"`
      );
      currentContent = currentContent.replace(
        /> \*\*Overall Status:\*\* .*/,
        `> **Overall Status:** ${badge}`
      );
      currentContent = currentContent.replace(
        /> \*\*Last Updated:\*\* .*/,
        `> **Last Updated:** \`${timestamp}\` by **${agentName}**`
      );

      // Insert new entry right under "*(Newest updates are logged at the top)*"
      const feedMarker = "*(Newest updates are logged at the top)*";
      if (currentContent.includes(feedMarker)) {
        currentContent = currentContent.replace(
          feedMarker,
          `${feedMarker}\n\n${newEntry}`
        );
      } else {
        currentContent += `\n\n${newEntry}`;
      }

      fs.writeFileSync(dashPath, currentContent, "utf-8");

      return {
        content: [
          {
            type: "text",
            text: `Logged progress for "${projectName}" by ${agentName} (${status}). Dashboard updated at ${dashPath}`,
          },
        ],
      };
    }

    if (name === "create_handoff") {
      const {
        projectName,
        fromAgent,
        toAgent,
        workCompleted,
        nextSteps,
        technicalNotes,
      } = args as {
        projectName: string;
        fromAgent: string;
        toAgent: string;
        workCompleted: string;
        nextSteps: string;
        technicalNotes?: string;
      };

      const projDir = getProjectDir(projectName);
      if (!fs.existsSync(projDir)) {
        fs.mkdirSync(projDir, { recursive: true });
      }

      const handoffPath = path.join(projDir, "02-Handoff.md");
      const timestamp = formatTimestamp();

      let oldHandoffContent = "";
      let archiveSection = "";
      if (fs.existsSync(handoffPath)) {
        oldHandoffContent = fs.readFileSync(handoffPath, "utf-8");
        const archiveIndex = oldHandoffContent.indexOf("## 📜 Handoff Archive");
        if (archiveIndex !== -1) {
          archiveSection = oldHandoffContent.substring(archiveIndex);
        }
      }

      if (!archiveSection) {
        archiveSection = `## 📜 Handoff Archive\n*(Previous handoffs are archived below)*\n`;
      }

      // Extract current handoff to archive it if it was from a previous run
      const currentHandoffMatch = oldHandoffContent.match(
        /# 🤝 Active Agent Handoff([\s\S]*?)(?=## 📜 Handoff Archive|$)/
      );
      let archivedSnippet = "";
      if (currentHandoffMatch && currentHandoffMatch[1].trim().length > 0) {
        archivedSnippet = `\n<details>\n<summary>Archived Handoff (${timestamp})</summary>\n\n${currentHandoffMatch[1].trim()}\n\n</details>\n`;
      }

      const updatedArchive = archiveSection.replace(
        "*(Previous handoffs are archived below)*",
        `*(Previous handoffs are archived below)*\n${archivedSnippet}`
      );

      const newHandoffContent = `---
type: agent-handoff
project: "${projectName}"
last_updated: "${timestamp}"
from_agent: "${fromAgent}"
to_agent: "${toAgent}"
---

# 🤝 Active Agent Handoff

> **Status:** 🟢 **READY FOR PICKUP**  
> **Handed off by:** **${fromAgent}**  
> **Target Recipient:** **${toAgent}**  
> **Timestamp:** \`${timestamp}\`

### 🎯 What Was Accomplished
${workCompleted}

### 🚀 Next Actionable Steps for ${toAgent}
${nextSteps}

### 💡 Technical Notes, Files & Test Commands
${technicalNotes || "- No special technical caveats noted."}

---

${updatedArchive}
`;

      fs.writeFileSync(handoffPath, newHandoffContent, "utf-8");

      return {
        content: [
          {
            type: "text",
            text: `Created handoff ticket for "${projectName}" from ${fromAgent} to ${toAgent}. File updated at ${handoffPath}`,
          },
        ],
      };
    }

    if (name === "get_latest_handoff") {
      const { projectName } = args as { projectName: string };
      const projDir = getProjectDir(projectName);
      const handoffPath = path.join(projDir, "02-Handoff.md");

      if (!fs.existsSync(handoffPath)) {
        return {
          content: [
            {
              type: "text",
              text: `No handoff file found for project "${projectName}" at ${handoffPath}.`,
            },
          ],
        };
      }

      const content = fs.readFileSync(handoffPath, "utf-8");
      const archiveIndex = content.indexOf("## 📜 Handoff Archive");
      const activePart =
        archiveIndex !== -1 ? content.substring(0, archiveIndex).trim() : content;

      return {
        content: [
          {
            type: "text",
            text: activePart,
          },
        ],
      };
    }

    return {
      isError: true,
      content: [
        {
          type: "text",
          text: `Unknown tool: ${name}`,
        },
      ],
    };
  } catch (error: any) {
    return {
      isError: true,
      content: [
        {
          type: "text",
          text: `Error executing ${name}: ${error.message || String(error)}`,
        },
      ],
    };
  }
});

async function run() {
  const transport = new StdioServerTransport();
  await server.connect(transport);
  console.error("Obsidian PM MCP Server running on stdio");
}

run().catch((err) => {
  console.error("Fatal server error:", err);
  process.exit(1);
});
