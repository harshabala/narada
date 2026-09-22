import { Server } from "@modelcontextprotocol/sdk/server/index.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import {
  CallToolRequestSchema,
  ListToolsRequestSchema,
} from "@modelcontextprotocol/sdk/types.js";
import {
  addSnapshot,
  adoptProject,
  archiveProject,
  createHandoff,
  getContext,
  getLatestHandoff,
  initProject,
  listProjects,
  logProgress,
  searchVault,
} from "./lib/vault.ts";

const server = new Server(
  {
    name: "narada",
    version: "1.0.0",
  },
  {
    capabilities: {
      tools: {},
    },
  },
);

server.setRequestHandler(ListToolsRequestSchema, async () => {
  return {
    tools: [
      {
        name: "list_projects",
        description:
          "List all active projects tracked in the Obsidian vault with their current status, last active agent, last update time, and whether the handoff is stale.",
        inputSchema: { type: "object", properties: {} },
      },
      {
        name: "init_project",
        description:
          "Initialize a new project in Obsidian with 00-PRD.md, 01-Dashboard.md, and 02-Handoff.md.",
        inputSchema: {
          type: "object",
          properties: {
            projectName: { type: "string", description: "The name of the project" },
            goal: { type: "string", description: "High level goal / problem statement of the project" },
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
            projectName: { type: "string", description: "Name of the project" },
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
            projectName: { type: "string" },
            agentName: {
              type: "string",
              description: "Name of the reporting agent (e.g. 'Claude Code', 'Antigravity', 'Grok')",
            },
            status: {
              type: "string",
              enum: ["planning", "in_progress", "blocked", "needs_review", "completed"],
            },
            milestoneOrTask: { type: "string" },
            pmSummary: {
              type: "string",
              description:
                "Plain-English summary of what was accomplished, written for a PM (avoid low-level code jargon)",
            },
            blockersOrRisks: { type: "string" },
            filesChanged: { type: "array", items: { type: "string" } },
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
            projectName: { type: "string" },
            fromAgent: { type: "string" },
            toAgent: { type: "string" },
            workCompleted: { type: "string" },
            nextSteps: { type: "string" },
            technicalNotes: { type: "string" },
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
            projectName: { type: "string" },
          },
          required: ["projectName"],
        },
      },
      {
        name: "archive_project",
        description:
          "Move a finished project into My Projects/.archive so it no longer appears in the active list.",
        inputSchema: {
          type: "object",
          properties: {
            projectName: { type: "string" },
          },
          required: ["projectName"],
        },
      },
      {
        name: "adopt_project",
        description:
          "Enforce Narada tracking on a git repo: installs a post-commit hook that auto-logs every commit (no agent involvement required), a pre-push hook that warns on a stale handoff, and injects a short Narada section into AGENTS.md/CLAUDE.md/GEMINI.md. Idempotent — safe to re-run. Call this once per repo, right after init_project.",
        inputSchema: {
          type: "object",
          properties: {
            repoPath: { type: "string", description: "Absolute path to the git repository to adopt" },
            projectName: { type: "string", description: "Narada project name to track commits under" },
          },
          required: ["repoPath", "projectName"],
        },
      },
      {
        name: "search_vault",
        description:
          "Search historical project notes in the Obsidian vault (QMD if installed, otherwise grep). Use this for decisions and archived handoffs, not just current status.",
        inputSchema: {
          type: "object",
          properties: {
            query: { type: "string" },
          },
          required: ["query"],
        },
      },
      {
        name: "add_snapshot",
        description:
          "Copy a local screenshot into the project vault and append it to 03-Timeline.md so the PM can see UI changes.",
        inputSchema: {
          type: "object",
          properties: {
            projectName: { type: "string" },
            caption: { type: "string" },
            imagePath: { type: "string", description: "Absolute path to a local image file" },
            imageBase64: { type: "string", description: "Base64-encoded image if no path is available" },
            agentName: { type: "string" },
          },
          required: ["projectName", "caption"],
        },
      },
    ],
  };
});

server.setRequestHandler(CallToolRequestSchema, async (request) => {
  const { name, arguments: args } = request.params;

  try {
    if (name === "list_projects") {
      const projects = listProjects();
      return {
        content: [{ type: "text", text: JSON.stringify({ count: projects.length, projects }, null, 2) }],
      };
    }

    if (name === "init_project") {
      const { projectName, goal, requirements } = args as {
        projectName: string;
        goal: string;
        requirements?: string;
      };
      const result = initProject({ projectName, goal, requirements });
      return {
        content: [
          {
            type: "text",
            text: `Successfully initialized project "${projectName}" at: ${result.path}\nCreated 00-PRD.md, 01-Dashboard.md, and 02-Handoff.md`,
          },
        ],
      };
    }

    if (name === "get_project_context") {
      const { projectName } = args as { projectName: string };
      try {
        const ctx = getContext(projectName);
        return {
          content: [
            {
              type: "text",
              text: `# Context for Project: ${projectName}\n\n=== 00-PRD.md ===\n${ctx.prd || "(No 00-PRD.md found)"}\n\n=== 01-Dashboard.md ===\n${ctx.dashboard || "(No 01-Dashboard.md found)"}\n\n=== 02-Handoff.md ===\n${ctx.handoff || "(No 02-Handoff.md found)"}`,
            },
          ],
        };
      } catch (err: any) {
        return {
          isError: true,
          content: [
            {
              type: "text",
              text: `Project "${projectName}" does not exist in Obsidian. Use init_project to create it. (${err.message})`,
            },
          ],
        };
      }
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
      const result = logProgress({
        projectName,
        agentName,
        status,
        milestoneOrTask,
        pmSummary,
        blockersOrRisks,
        filesChanged,
      });
      return {
        content: [
          {
            type: "text",
            text: `Logged progress for "${projectName}" by ${agentName} (${status}). Dashboard updated at ${result.path}`,
          },
        ],
      };
    }

    if (name === "create_handoff") {
      const { projectName, fromAgent, toAgent, workCompleted, nextSteps, technicalNotes } = args as {
        projectName: string;
        fromAgent: string;
        toAgent: string;
        workCompleted: string;
        nextSteps: string;
        technicalNotes?: string;
      };
      const result = createHandoff({
        projectName,
        fromAgent,
        toAgent,
        summary: workCompleted,
        nextSteps,
        notes: technicalNotes,
      });
      return {
        content: [
          {
            type: "text",
            text: `Created handoff ticket for "${projectName}" from ${fromAgent} to ${toAgent}. File updated at ${result.path}`,
          },
        ],
      };
    }

    if (name === "get_latest_handoff") {
      const { projectName } = args as { projectName: string };
      try {
        const activePart = getLatestHandoff(projectName);
        return { content: [{ type: "text", text: activePart }] };
      } catch (err: any) {
        return { content: [{ type: "text", text: err.message }] };
      }
    }

    if (name === "archive_project") {
      const { projectName } = args as { projectName: string };
      const result = archiveProject(projectName);
      return {
        content: [{ type: "text", text: `Archived "${projectName}" to ${result.to}` }],
      };
    }

    if (name === "adopt_project") {
      const { repoPath, projectName } = args as { repoPath: string; projectName: string };
      const result = adoptProject({ repoPath, projectName });
      return {
        content: [
          {
            type: "text",
            text: `Adopted "${projectName}" at ${result.repoPath} (${result.hookManager} hooks). Installed: ${result.hooksInstalled.join(", ")}. Agent files: ${result.agentFiles.map((f) => `${f.file} (${f.action})`).join(", ") || "none"}.`,
          },
        ],
      };
    }

    if (name === "search_vault") {
      const { query } = args as { query: string };
      const result = searchVault(query);
      return {
        content: [{ type: "text", text: `engine=${result.engine}\n\n${result.output}` }],
      };
    }

    if (name === "add_snapshot") {
      const { projectName, caption, imagePath, imageBase64, agentName } = args as {
        projectName: string;
        caption: string;
        imagePath?: string;
        imageBase64?: string;
        agentName?: string;
      };
      const result = addSnapshot({ projectName, caption, imagePath, imageBase64, agentName });
      return {
        content: [{ type: "text", text: `Saved snapshot to ${result.relative} and updated ${result.timeline}` }],
      };
    }

    return {
      isError: true,
      content: [{ type: "text", text: `Unknown tool: ${name}` }],
    };
  } catch (error: any) {
    return {
      isError: true,
      content: [{ type: "text", text: `Error executing ${name}: ${error.message || String(error)}` }],
    };
  }
});

async function run() {
  const transport = new StdioServerTransport();
  await server.connect(transport);
  console.error("Narada MCP server running on stdio");
}

run().catch((err) => {
  console.error("Fatal server error:", err);
  process.exit(1);
});
