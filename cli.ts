#!/usr/bin/env bun
import * as fs from "node:fs";
import * as path from "node:path";
import { getBrief } from "./lib/brief.ts";
import { getCapacity } from "./lib/capacity.ts";
import { readPlans } from "./lib/plans.ts";
import { suggestRoute } from "./lib/route.ts";
import { buildStory } from "./lib/why.ts";
import { readRecipes } from "./lib/recipes.ts";
import { postAssignment } from "./lib/assignments.ts";
import { resolveBunBin } from "./lib/config.ts";
import { importVault } from "./lib/importer.ts";
import { initRepoProject, looksLikePath, readProjectToml, writeProjectToml } from "./lib/project.ts";
import { readGoal, runGoalCheck } from "./lib/goal.ts";
import { ClaimConflictError, EVENT_TYPES, type EventType, openStore } from "./lib/store.ts";
import {
  DEFAULT_VAULT_PATH,
  PROJECTS_DIR_NAME,
  addSnapshot,
  adoptProject,
  archiveProject,
  canonicalizeAgent,
  createHandoff,
  getContext,
  getLatestHandoff,
  getProjectsDir,
  initProject,
  listProjects,
  logProgress,
  runDoctor,
  searchVault,
} from "./lib/vault.ts";

function parseFlags(rawArgs: string[]): { positional: string[]; flags: Record<string, string> } {
  const positional: string[] = [];
  const flags: Record<string, string> = {};

  for (let i = 0; i < rawArgs.length; i++) {
    const arg = rawArgs[i]!;
    if (arg === "--") {
      positional.push(...rawArgs.slice(i + 1));
      break;
    }
    if (arg.startsWith("--")) {
      const eqIdx = arg.indexOf("=");
      if (eqIdx !== -1) {
        flags[arg.slice(2, eqIdx).toLowerCase().replace(/_/g, "-")] = arg.slice(eqIdx + 1);
      } else {
        const key = arg.slice(2).toLowerCase().replace(/_/g, "-");
        if (i + 1 < rawArgs.length && !rawArgs[i + 1]!.startsWith("--")) {
          flags[key] = rawArgs[i + 1]!;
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

export interface ExtensionCommand {
  name: string;
  help: string;
  run(args: string[]): Promise<void> | void;
}

async function loadExtensionCommands(): Promise<ExtensionCommand[]> {
  const dir = path.join(import.meta.dir, "cli-commands");
  if (!fs.existsSync(dir)) return [];
  const out: ExtensionCommand[] = [];
  for (const file of fs.readdirSync(dir).sort()) {
    if (!file.endsWith(".ts") || file.startsWith("_") || file.endsWith(".test.ts")) continue;
    const mod = await import(path.join(dir, file));
    const commands = Array.isArray(mod.commands) ? mod.commands : mod.command ? [mod.command] : [];
    out.push(...commands);
  }
  return out;
}

async function printHelp(): Promise<void> {
  const extensions = await loadExtensionCommands();
  const extra = extensions.map((c) => `  ${c.help}`).join("\n");
  console.log(`Narada CLI & MCP Bridge

Commands:
  narada --mcp                                              Run as stdio MCP server
  narada list [--archived]                                  List tracked projects
  narada init <name> [goal]                                 Create new project structure
  narada context <name> [--full]                            Print the project brief (or the full files with --full)
  narada route <task> --project <name> [--weight] [--paths] [--yes]
                                                            Suggest an agent. --yes creates the assignment
  narada capacity                                           Print plan headroom and who should take work now
  narada why <file|commit|feature>                          Tell the story behind a change
  narada recipe list                                        List recipe files without copying them
  narada latest-handoff <name>                              Print active handoff note
  narada progress <name> --status <status> --agent <name> --summary <text> [--focus <text>]
                                                            Log milestone and update dashboard
  narada handoff <name> [targetAgent] [--dispatch]
  narada handoff <name> --to <targetAgent> [--from <agent>] [--summary <text>] [--next-steps <steps>] [--dispatch]
                                                            Archive and issue structured handoff
  narada archive <name>                                     Move a project to My Projects/.archive
  narada adopt <repo-path> <project-name>                   Install git and session hooks for a repo
  narada search <query>                                     Search project history (store, QMD, or grep)
  narada snapshot <name> --image <path> --caption <text>    Append a screenshot to 03-Timeline.md
  narada doctor                                             Check export dir, bun, and local bridge bind
${extra}
`);
}

function handleList(rawArgs: string[]): void {
  const { flags } = parseFlags(rawArgs.slice(1));
  const projects = listProjects(DEFAULT_VAULT_PATH, { includeArchived: flags["archived"] === "true" });
  console.log(`\nProjects in Narada (${projects.length}):\n`);
  for (const p of projects) {
    const stale = p.staleHandoff ? "  stale handoff" : "";
    const archived = p.archived ? "  archived" : "";
    console.log(`  • ${p.name}${archived}${stale}`);
    console.log(`    Status:       ${p.status}`);
    console.log(`    Last Agent:   ${p.lastAgent}`);
    console.log(`    Last Updated: ${p.lastUpdated}`);
    if (p.handoffTarget) console.log(`    Waiting on:   ${p.handoffTarget}`);
    console.log("");
  }
}

function handleInit(rawArgs: string[]): void {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const projectName = positional[0];
  const goal = flags["goal"] || positional.slice(1).join(" ") || "Project initialized by PM";
  if (!projectName) {
    console.error("Usage: narada init <project-name|dir> [goal]");
    process.exit(1);
  }
  if (looksLikePath(projectName)) {
    const repo = initRepoProject(projectName, { goal: flags["goal"] || positional.slice(1).join(" ") || undefined });
    console.log(`Project "${repo.id}" initialized for ${repo.root}.`);
    console.log(`${repo.tomlCreated ? "Created" : "Kept existing"} ${path.join(repo.root, ".narada", "project.toml")}`);
    console.log(`Project files: ${repo.projectPath}`);
    console.log(`Next: narada adopt ${repo.root} ${repo.id}`);
    return;
  }
  const result = initProject({ projectName, goal });
  console.log(`Project "${projectName}" initialized.`);
  console.log(`Path: ${result.path}`);
  console.log(`Next: narada adopt <repo-path> ${projectName}`);
}

export function formatCapacityLines(
  rows: Array<{
    agent: string;
    window: string;
    usedPct: number | null;
    source: string;
    stale: boolean;
    note: string;
    plan?: string;
    resetsAt?: string | null;
    ageMinutes?: number | null;
  }>,
  suggestions?: { heavy: string | null; standard: string | null },
  now = Date.now(),
): string {
  if (rows.length === 0 && !suggestions) return "No capacity readings.";
  const lines: string[] = [];
  if (suggestions) {
    const missing = rows.some((row) => row.note.includes("Add your plan to ~/.narada/plans.toml"))
      ? "Add your plan to ~/.narada/plans.toml"
      : "none";
    lines.push(`Best for heavy work now: ${suggestions.heavy ?? missing}`);
    lines.push(`Best for standard work now: ${suggestions.standard ?? missing}`);
  }
  const agents: string[] = [];
  for (const row of rows) if (!agents.includes(row.agent)) agents.push(row.agent);
  for (const agent of agents) {
    const group = rows.filter((row) => row.agent === agent);
    const plan = group.find((row) => row.plan)?.plan;
    lines.push(plan ? `${agent} ${plan}` : agent);
    for (const row of group) {
      const value = capacityValue(row);
      const source = row.source === "live" || row.source === "estimated" ? row.source : "";
      const note = row.note && row.note !== "Reading is stale" && !value.includes(row.note) ? row.note : "";
      lines.push([row.window, value, source, note].filter(Boolean).join(" "));
      const reset = capacityResetLine(row.resetsAt, now);
      if (reset) lines.push(reset);
    }
  }
  return lines.join("\n");
}

function capacityValue(row: { usedPct: number | null; source: string; stale: boolean; ageMinutes?: number | null }): string {
  if (row.source !== "unknown" && row.stale && typeof row.ageMinutes === "number") return `stale, ${row.ageMinutes} min old`;
  if (row.usedPct == null || row.source === "unknown") return "unknown";
  return `${row.usedPct}%`;
}

function capacityResetLine(resetsAt: string | null | undefined, now: number): string | null {
  if (!resetsAt) return null;
  const at = Date.parse(resetsAt);
  if (!Number.isFinite(at)) return null;
  const delta = at - now;
  if (delta <= 0) return "reset passed";
  const minutes = Math.round(delta / 60_000);
  const hours = Math.floor(minutes / 60);
  const rest = minutes % 60;
  return hours > 0 ? `resets in ${hours} h ${rest} m` : `resets in ${rest} m`;
}

function handleCapacity(): void {
  const store = openStore();
  try {
    const now = Date.now();
    const plans = readPlans();
    const rows = getCapacity(store, now).map((row) => ({ ...row, plan: plans[row.agent]?.plan ?? "" }));
    const heavy = suggestRoute({ weight: "heavy", capacity: rows, plans, busyPaths: [], paths: [] });
    const standard = suggestRoute({ weight: "standard", capacity: rows, plans, busyPaths: [], paths: [] });
    console.log(formatCapacityLines(rows, { heavy: heavy.agent, standard: standard.agent }, now));
  } finally {
    store.close();
  }
}

function handleWhy(rawArgs: string[]): void {
  const target = rawArgs[1];
  if (!target) {
    console.error("Usage: narada why <file|commit|feature>");
    process.exitCode = 1;
    return;
  }
  const story = buildStory(null, { root: process.cwd(), target });
  console.log(`# Why ${story.target}`);
  console.log("## Commits");
  console.log("## Sessions");
  console.log("## Asked by");
  console.log("## Decisions");
  console.log("## Dead ends");
  console.log("## Cost");
  if (story.gaps.length) console.log(story.gaps.join("\n"));
}

function handleRoute(rawArgs: string[]): void {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const task = positional[0];
  const project = flags.project;
  if (!task || !project) {
    console.error("Usage: narada route <task> --project <name> [--weight light|standard|heavy] [--paths a,b] [--yes]");
    process.exitCode = 1;
    return;
  }
  const weight = flags.weight === "heavy" || flags.weight === "light" ? flags.weight : "standard";
  const paths = flags.paths ? flags.paths.split(",").filter(Boolean) : [];
  const store = openStore();
  try {
    const suggestion = suggestRoute({
      weight,
      capacity: getCapacity(store),
      plans: readPlans(),
      busyPaths: [],
      paths,
    });
    console.log(suggestion.agent ?? "no agent");
    console.log(suggestion.reason);
    for (const warning of suggestion.warnings) console.log(warning);
    if (!rawArgs.includes("--yes") || !suggestion.agent) return;
    postAssignment(store, {
      project,
      from: "Narada",
      to: suggestion.agent,
      spec: {
        goal: task,
        scope: paths.join(", ") || "No file scope given",
        steps: [suggestion.reason],
        done_when: "The assigned agent reports back.",
        constraints: suggestion.warnings,
        report_back: "Report what changed and what remains.",
      },
    });
    console.log(`Narada-Assignment: ${project} → ${suggestion.agent}: ${task}`);
  } finally {
    store.close();
  }
}

function handleContext(rawArgs: string[]): void {
  const full = rawArgs.includes("--full");
  const projectName = rawArgs.slice(1).find((arg) => !arg.startsWith("--"));
  if (!projectName) {
    console.error("Usage: narada context <project-name> [--full]");
    process.exit(1);
  }
  if (full) {
    const ctx = getContext(projectName);
    console.log(`\n========================================`);
    console.log(`Context for: ${projectName}`);
    console.log(`========================================\n`);
    if (ctx.prd) console.log(ctx.prd);
    if (ctx.dashboard) console.log(ctx.dashboard);
    if (ctx.handoff) console.log(ctx.handoff);
    return;
  }
  const store = openStore();
  try {
    let text = getBrief(projectName, store).brief;
    if (!text.includes("brief-id:")) text = `${text.trimEnd()}\nbrief-id: pending\n`;
    process.stdout.write(text.endsWith("\n") ? text : `${text}\n`);
  } finally {
    store.close();
  }
}

function handleLatestHandoff(rawArgs: string[]): void {
  const projectName = rawArgs[1];
  if (!projectName) {
    console.error("Usage: narada latest-handoff <project-name>");
    process.exit(1);
  }
  console.log(getLatestHandoff(projectName));
}

function handleProgress(rawArgs: string[]): void {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const projectName = positional[0];
  if (!projectName) {
    console.error("Usage: narada progress <project-name> --status <status> --agent <name> --summary <text> [--focus <text>]");
    process.exit(1);
  }
  const summary = flags["summary"] || positional.slice(1).join(" ") || "Progress update logged via CLI";
  const result = logProgress({
    projectName,
    agentName: flags["agent"] || "CLI-Agent",
    status: flags["status"] || "in_progress",
    milestoneOrTask: summary,
    pmSummary: summary,
    blockersOrRisks: flags["blockers"] || flags["risks"],
    focus: flags["focus"] || flags["active-focus"],
  });
  console.log(`Progress logged for "${projectName}".`);
  console.log(`Updated: ${result.path}`);
}

export const VALID_TARGET_AGENTS = ["codex", "claude", "grok", "agy"] as const;

export function normalizeTargetAgent(raw: string): string | null {
  const norm = raw.trim().toLowerCase();
  if (norm === "codex" || norm === "openai-codex") return "codex";
  if (norm === "claude" || norm === "claude code" || norm === "claude-code") return "claude";
  if (norm === "grok" || norm === "xai-grok") return "grok";
  if (norm === "agy" || norm === "antigravity") return "agy";
  const isTest = process.env.NODE_ENV === "test" || process.env.NARADA_TEST === "1" || !!process.env.NARADA_FAKE_EXECUTOR_MODE || process.env.NARADA_ALLOW_FAKE === "1";
  if (isTest && norm === "fake") return "fake";
  return null;
}

export async function handleHandoff(rawArgs: string[]): Promise<void> {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const projectName = positional[0];
  const positionalTarget = positional[1];
  const flagTarget = flags["to"] || flags["to-agent"] || flags["target"];
  const rawTarget = positionalTarget || flagTarget;

  if (!projectName || !rawTarget) {
    console.error("Usage: narada handoff <project-name> [targetAgent] [--dispatch] or --to <targetAgent>");
    process.exit(1);
  }

  const hasPositionalTarget = !!positionalTarget;
  const hasDispatchFlag = flags["dispatch"] !== undefined && flags["dispatch"] !== "false";
  const isDirectOrDispatch = hasPositionalTarget || hasDispatchFlag;

  if (isDirectOrDispatch) {
    const targetAgent = normalizeTargetAgent(rawTarget);
    if (!targetAgent) {
      console.error(`Invalid target agent "${rawTarget}". Valid target agents: codex, claude, grok, agy`);
      process.exit(1);
    }

    const shouldDispatch = hasDispatchFlag || (hasPositionalTarget && flags["dispatch"] !== "false" && !flags["no-dispatch"]);

    const summary = flags["summary"] || (positional.length > 2 ? positional.slice(2).join(" ") : `Handoff to ${targetAgent}`);
    const fromAgent = flags["from"] || flags["from-agent"] || "PM";
    const nextSteps = flags["next-steps"] || flags["next"];
    const notes = flags["notes"] || flags["technical-notes"];

    createHandoff({
      projectName,
      toAgent: targetAgent,
      fromAgent,
      summary,
      nextSteps,
      notes,
    });

    if (shouldDispatch) {
      console.log(`Handoff recorded. Dispatching ${targetAgent}...`);
      const { superviseMain } = await import("./cli-commands/supervise.ts");
      const code = await superviseMain([
        projectName,
        "--executor",
        targetAgent,
        "--once",
        ...(flags["root"] ? ["--root", flags["root"]] : []),
      ]);
      if (code !== 0) {
        console.error(`✗ Dispatching ${targetAgent} failed for "${projectName}" (exit code ${code}).`);
        process.exit(code);
      }
      console.log(`✓ Handoff recorded. Dispatched ${targetAgent} on project "${projectName}".`);
    } else {
      console.log(`Handoff recorded for "${projectName}".`);
      console.log(`To: ${targetAgent}`);
    }
  } else {
    createHandoff({
      projectName,
      toAgent: rawTarget,
      fromAgent: flags["from"] || flags["from-agent"] || "PM",
      summary: flags["summary"] || positional.slice(1).join(" ") || "Completed phase handoff",
      nextSteps: flags["next-steps"] || flags["next"],
      notes: flags["notes"] || flags["technical-notes"],
    });
    console.log(`Handoff recorded for "${projectName}".`);
    console.log(`To: ${rawTarget}`);
  }
}

function handleArchive(rawArgs: string[]): void {
  const projectName = rawArgs[1];
  if (!projectName) {
    console.error("Usage: narada archive <project-name>");
    process.exit(1);
  }
  const result = archiveProject(projectName);
  console.log(`Archived "${projectName}".`);
  console.log(`Moved to: ${result.to}`);
}

function handleAdopt(rawArgs: string[]): void {
  const { positional } = parseFlags(rawArgs.slice(1));
  const repoPath = positional[0];
  const projectName = positional[1];
  if (!repoPath || !projectName) {
    console.error("Usage: narada adopt <repo-path> <project-name>");
    process.exit(1);
  }
  const result = adoptProject({ repoPath, projectName });
  console.log(`Adopted "${result.projectName}" at ${result.repoPath}`);
  console.log(`Project ${result.projectCreated ? "created" : "already existed"}.`);
  console.log(`Hook manager: ${result.hookManager}`);
  for (const hook of result.hooksInstalled) console.log(`  installed: ${hook}`);
  for (const f of result.agentFiles) console.log(`  ${f.action}: ${f.file}`);
}

function handleSearch(rawArgs: string[]): void {
  const query = rawArgs.slice(1).join(" ").trim();
  if (!query) {
    console.error("Usage: narada search <query>");
    process.exit(1);
  }
  const result = searchVault(query);
  console.log(`Narada search (${result.engine})\n`);
  console.log(result.output);
}

function handleSnapshot(rawArgs: string[]): void {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const projectName = positional[0];
  const image = flags["image"];
  const caption = flags["caption"] || positional.slice(1).join(" ");
  if (!projectName || !image || !caption) {
    console.error("Usage: narada snapshot <project-name> --image <path> --caption <text> [--agent <name>]");
    process.exit(1);
  }
  const result = addSnapshot({
    projectName,
    imagePath: image,
    caption,
    agentName: flags["agent"],
  });
  console.log(`Snapshot saved for "${projectName}".`);
  console.log(`Image:    ${result.image}`);
  console.log(`Timeline: ${result.timeline}`);
}

function need(value: string | undefined, usage: string): string {
  if (!value) {
    console.error(`Usage: ${usage}`);
    process.exit(1);
  }
  return value;
}

function handleLog(rawArgs: string[]): void {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const project = need(positional[0], "narada log <name> --type <type> --summary <text>");
  const type = need(flags["type"], "narada log <name> --type <type> --summary <text>") as EventType;
  if (!EVENT_TYPES.includes(type)) {
    console.error(`Unknown event type "${type}". Valid: ${EVENT_TYPES.join(", ")}`);
    process.exit(1);
  }
  const res = openStore().appendEvent({
    project,
    actor: canonicalizeAgent(flags["agent"] || "CLI-Agent"),
    type,
    summary: flags["summary"] || positional.slice(1).join(" "),
    clientEventId: flags["event-id"],
  });
  console.log(res.deduped ? `Event ${res.id} already recorded (deduplicated).` : `Event ${res.id} recorded.`);
}

function handleEvents(rawArgs: string[]): void {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const project = need(positional[0], "narada events <name> [--since <id>] [--limit <n>]");
  const rows = openStore().listEvents({
    project,
    sinceId: flags["since"] ? Number(flags["since"]) : 0,
    limit: flags["limit"] ? Number(flags["limit"]) : 50,
  });
  if (!rows.length) console.log("No events.");
  for (const e of rows) console.log(`${e.id}\t${e.ts}\t${e.type}\t${e.actor}\t${e.summary}`);
}

function handleTask(rawArgs: string[]): void {
  const { positional } = parseFlags(rawArgs.slice(1));
  const sub = positional[0];
  if (sub === "add") {
    const project = need(positional[1], "narada task add <name> <title>");
    const title = need(positional.slice(2).join(" "), "narada task add <name> <title>");
    console.log(openStore().createTask(project, title));
    return;
  }
  if (sub === "complete" || sub === "done") {
    const project = need(positional[1], "narada task complete <name> <task-id>");
    const taskId = need(positional[2], "narada task complete <name> <task-id>");
    openStore().completeTask(project, taskId);
    console.log(`Task ${taskId} marked done.`);
    return;
  }
  console.error("Usage: narada task <add|complete> <name> [args]");
  process.exit(1);
}

async function handleGoal(rawArgs: string[]): Promise<void> {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const sub = positional[0];
  if (sub === "set") {
    const project = need(positional[1], "narada goal set <name> <check-command>");
    const check = need(positional.slice(2).join(" "), "narada goal set <name> <check-command>");
    const store = openStore();
    const p = store.getProject(project);
    if (!p?.rootPath) {
      console.error(`Project "${project}" is not registered or has no repo root.`);
      process.exit(1);
    }
    const toml = readProjectToml(p.rootPath) ?? { id: project, name: project };
    const desc = flags.description ? String(flags.description) : toml.goal?.description;
    toml.goal = { ...toml.goal, check, ...(desc ? { description: desc } : {}) };
    writeProjectToml(p.rootPath, toml, { overwrite: true });
    console.log(`Goal check command updated for "${project}": ${check}`);
    return;
  }
  if (sub === "check" || sub === "run") {
    const project = need(positional[1], "narada goal check <name>");
    const store = openStore();
    const p = store.getProject(project);
    if (!p?.rootPath) {
      console.error(`Project "${project}" is not registered or has no repo root.`);
      process.exit(1);
    }
    const goalCfg = readGoal(p.rootPath);
    if (!goalCfg.check) {
      console.error(`No goal check command configured for "${project}".`);
      process.exit(1);
    }
    const res = await runGoalCheck(goalCfg.check, p.rootPath);
    store.appendEvent({
      project,
      actor: "human",
      type: "goal_check",
      summary: res.passed ? "Goal check passed" : `Goal check failed: exit ${res.exitCode}`,
      payload: { ...res },
    });
    if (res.passed) {
      console.log(`✓ Goal check passed`);
    } else {
      console.error(`✗ Goal check failed (exit code ${res.exitCode}):`);
      if (res.tail) console.error(res.tail);
      process.exit(1);
    }
    return;
  }
  console.error("Usage: narada goal <set|check> <name> [args]");
  process.exit(1);
}

function handleTasks(rawArgs: string[]): void {
  const project = need(rawArgs[1], "narada tasks <name>");
  const rows = openStore().listTasks(project);
  if (!rows.length) console.log("No tasks.");
  for (const t of rows) {
    const holder = t.claimOwner ? `  held by ${t.claimOwner} until ${t.claimUntil}` : "";
    console.log(`${t.id}\t${t.status}\t${t.title}${holder}`);
  }
}

function handleClaim(rawArgs: string[]): void {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const project = need(positional[0], "narada claim <name> <task-id> --agent <n> [--ttl <sec>]");
  const taskId = need(positional[1], "narada claim <name> <task-id> --agent <n> [--ttl <sec>]");
  try {
    const res = openStore().claimTask({
      project,
      taskId,
      agent: canonicalizeAgent(need(flags["agent"], "narada claim <name> <task-id> --agent <n> [--ttl <sec>]")),
      ttlSeconds: flags["ttl"] ? Number(flags["ttl"]) : undefined,
    });
    console.log(`claim_id=${res.claimId}`);
    console.log(`expires_at=${res.expiresAt}`);
  } catch (err) {
    if (err instanceof ClaimConflictError) {
      console.error(err.message);
      process.exit(2);
    }
    throw err;
  }
}

function handleHeartbeat(rawArgs: string[]): void {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const res = openStore().heartbeat(
    need(positional[0], "narada heartbeat <claim-id> [--ttl <sec>]"),
    flags["ttl"] ? Number(flags["ttl"]) : undefined,
  );
  console.log(`expires_at=${res.expiresAt}`);
}

function handleUnclaim(rawArgs: string[]): void {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const res = openStore().releaseClaim(need(positional[0], "narada unclaim <claim-id> [--done]"), {
    done: flags["done"] === "true",
  });
  console.log(`${flags["done"] === "true" ? "Completed" : "Released"} task ${res.taskId}.`);
}

function handleIssue(rawArgs: string[]): void {
  const { positional, flags } = parseFlags(rawArgs.slice(1));
  const project = need(positional[0], "narada issue <name> --title <t> [--severity info|warn|error]");
  const id = openStore().openIssue({
    project,
    severity: (flags["severity"] || "warn") as "info" | "warn" | "error",
    title: need(flags["title"] || positional.slice(1).join(" "), "narada issue <name> --title <t>"),
    evidence: flags["evidence"],
    actor: canonicalizeAgent(flags["agent"] || "CLI-Agent"),
  });
  console.log(`Issue ${id} opened.`);
}

function handleAttention(): void {
  const rows = openStore().attention();
  if (!rows.length) console.log("Nothing needs attention.");
  for (const r of rows) console.log(`${r.project}: ${r.reasons.join(", ")}`);
}

function handleImport(rawArgs: string[]): void {
  const { flags } = parseFlags(rawArgs.slice(1));
  const res = importVault({ dryRun: flags["dry-run"] === "true" });
  console.log(
    flags["dry-run"] === "true"
      ? `Dry run: ${res.parsed} events found across ${res.projects} projects (nothing written).`
      : `Imported ${res.inserted} new events (${res.deduped} already present) from ${res.projects} projects.`,
  );
}

async function handleDoctor(rawArgs: string[]): Promise<void> {
  const { flags } = parseFlags(rawArgs.slice(1));
  if (flags.fix === "true") {
    openStore().registerProject("Narada", import.meta.dir);
  }
  const root = import.meta.dir;
  const result = await runDoctor({
    bunPath: resolveBunBin(),
    httpServerSource: path.join(root, "http-server.ts"),
  });
  console.log("Narada doctor\n");
  for (const check of result.checks) {
    console.log(`  ${check.ok ? "ok  " : "FAIL"}  ${check.name} — ${check.detail}`);
  }
  console.log("");
  if (!result.ok) process.exit(1);
  console.log(`Vault root: ${getProjectsDir()}`);
  console.log(`Default vault: ${DEFAULT_VAULT_PATH}/${PROJECTS_DIR_NAME}`);
}

async function main() {
  const rawArgs = process.argv.slice(2);
  const command = rawArgs[0];

  try {
    if (!command || command === "--mcp") {
      await import("./server.ts");
    } else if (command === "list") {
      handleList(rawArgs);
    } else if (command === "init") {
      handleInit(rawArgs);
    } else if (command === "context") {
      handleContext(rawArgs);
    } else if (command === "route") {
      handleRoute(rawArgs);
    } else if (command === "capacity") {
      handleCapacity();
    } else if (command === "why") {
      handleWhy(rawArgs);
    } else if (command === "recipe" && rawArgs[1] === "list") {
      for (const recipe of readRecipes()) console.log(`${recipe.name} [${recipe.tier}] ${recipe.purpose}`);
    } else if (command === "latest-handoff") {
      handleLatestHandoff(rawArgs);
    } else if (command === "progress") {
      handleProgress(rawArgs);
    } else if (command === "handoff") {
      await handleHandoff(rawArgs);
    } else if (command === "archive") {
      handleArchive(rawArgs);
    } else if (command === "adopt") {
      handleAdopt(rawArgs);
    } else if (command === "search") {
      handleSearch(rawArgs);
    } else if (command === "snapshot") {
      handleSnapshot(rawArgs);
    } else if (command === "log") {
      handleLog(rawArgs);
    } else if (command === "events") {
      handleEvents(rawArgs);
    } else if (command === "task") {
      handleTask(rawArgs);
    } else if (command === "tasks") {
      handleTasks(rawArgs);
    } else if (command === "goal") {
      await handleGoal(rawArgs);
    } else if (command === "claim") {
      handleClaim(rawArgs);
    } else if (command === "heartbeat") {
      handleHeartbeat(rawArgs);
    } else if (command === "unclaim") {
      handleUnclaim(rawArgs);
    } else if (command === "issue") {
      handleIssue(rawArgs);
    } else if (command === "attention") {
      handleAttention();
    } else if (command === "import") {
      handleImport(rawArgs);
    } else if (command === "doctor") {
      await handleDoctor(rawArgs);
    } else if (command === "approve") {
      const { approveCommand } = await import("./cli-commands/approve.ts");
      await approveCommand.run(rawArgs.slice(1));
    } else if (command === "deny") {
      const { denyCommand } = await import("./cli-commands/approve.ts");
      await denyCommand.run(rawArgs.slice(1));
    } else if (command === "approval" || command === "approvals") {
      const { approvalCommand, approvalsCommand } = await import("./cli-commands/approve.ts");
      if (command === "approval") await approvalCommand.run(rawArgs.slice(1));
      else approvalsCommand.run(rawArgs.slice(1));
    } else if (command === "status") {
      const { statusCommand } = await import("./cli-commands/status.ts");
      await statusCommand.run(rawArgs.slice(1));
    } else if (command === "watch") {
      const { watchCommand } = await import("./cli-commands/status.ts");
      await watchCommand.run(rawArgs.slice(1));
    } else {
      const ext = (await loadExtensionCommands()).find((c) => c.name === command);
      if (ext) await ext.run(rawArgs.slice(1));
      else await printHelp();
    }
  } catch (err: any) {
    console.error(`narada: ${err.message || err}`);
    console.error("Try `narada --help` for commands, or `narada doctor` if the bridge looks down.");
    process.exit(1);
  }
}

main();
