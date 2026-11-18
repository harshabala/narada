import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { readGoal, type GoalCheckResult } from "./goal.ts";
import { PACKET_MAX_LINES, buildPacket } from "./packet.ts";
import { renderPendingInstructions } from "./assignments.ts";
import { captureCommitDecisions } from "./learnings.ts";
import { withoutProjectionHook } from "./projection.ts";
import { PROJECT_NAME_RE } from "./security.ts";
import { openStore, type EventRow, type Store } from "./store.ts";
import { canonicalizeAgent, createHandoff, formatTimestamp, getProjectDir } from "./vault.ts";

export const HOOK_MARKER_START = "# >>> narada adopt >>>";
export const HOOK_MARKER_END = "# <<< narada adopt <<<";
export const SESSION_START_STATE_REL = path.join(".git", "narada-session-start");

export interface SessionStartState {
  startedAt: string;
  headSha: string;
  agent: string;
  project: string;
  startEventId?: number;
}

export interface ResolvedHookProject {
  project: string | null;
  repoPath: string;
  source: "flag" | "env" | "toml" | "git-config" | null;
}

export interface SessionStartOptions {
  project?: string;
  repo?: string;
  agent?: string;
  json?: boolean;
  format?: "plain" | "json" | "claude-json" | string;
  logStart?: boolean;
  maxEvents?: number;
  maxLines?: number;
  store?: Store;
  env?: NodeJS.ProcessEnv;
  now?: () => number;
}

export interface SessionStartResult {
  ok: boolean;
  skipped: boolean;
  reason?: string;
  project: string | null;
  packet: string;
  output: string;
  statePath: string | null;
  state: SessionStartState | null;
}

export interface SessionEndOptions {
  project?: string;
  repo?: string;
  agent?: string;
  toAgent?: string;
  runGoal?: boolean;
  goalTimeoutMs?: number;
  store?: Store;
  vaultPath?: string;
  env?: NodeJS.ProcessEnv;
  now?: () => number;
}

export interface SessionEndResult {
  ok: boolean;
  skipped: boolean;
  reason?: string;
  project: string | null;
  draftWritten: boolean;
  handoffEventId: number | null;
  summary: string;
  nextSteps: string;
  notes: string;
  commits: string[];
  diffStat: string;
  tasksTouched: string[];
  openIssues: string[];
  goalResult: GoalCheckResult | null;
}

export interface InstallSessionHooksOptions {
  settingsFile?: "settings.local.json" | "settings.json";
  settingsPath?: string;
  scope?: "repo" | "global";
  home?: string;
  sessionStartCommand?: string;
  sessionEndCommand?: string;
}

export interface InstallSessionHooksResult {
  settingsPath: string;
  scope: "repo" | "global";
  action: "created" | "updated" | "unchanged";
  hooksRegistered: ("SessionStart" | "Stop")[];
}

function cleanGitEnv(baseEnv: NodeJS.ProcessEnv = process.env): NodeJS.ProcessEnv {
  const env: NodeJS.ProcessEnv = {};
  for (const [k, v] of Object.entries(baseEnv)) {
    if (!k.startsWith("GIT_")) env[k] = v;
  }
  return env;
}

function gitExec(repoPath: string, args: string[], env?: NodeJS.ProcessEnv): { ok: boolean; stdout: string; stderr: string } {
  const res = spawnSync("git", ["-C", repoPath, ...args], {
    encoding: "utf-8",
    env: cleanGitEnv(env),
  });
  return {
    ok: res.status === 0,
    stdout: (res.stdout || "").trim(),
    stderr: (res.stderr || "").trim(),
  };
}

function readRepoTomlRaw(repoPath: string): {
  id?: string;
  name?: string;
  goalDescription: string;
  goalCheck?: string;
} {
  const goal = readGoal(repoPath);
  const tomlPath = path.join(repoPath, ".narada", "project.toml");
  let extraGoalCmd: string | undefined;
  let rawId = goal.id;
  try {
    if (fs.existsSync(tomlPath)) {
      const parsed = Bun.TOML.parse(fs.readFileSync(tomlPath, "utf-8")) as Record<string, any>;
      if (typeof parsed?.id === "string" && parsed.id.trim()) {
        rawId = parsed.id.trim();
      }
      if (typeof parsed?.goal_cmd === "string" && parsed.goal_cmd.trim()) {
        extraGoalCmd = parsed.goal_cmd.trim();
      } else if (typeof parsed?.goal?.goal_cmd === "string" && parsed.goal.goal_cmd.trim()) {
        extraGoalCmd = parsed.goal.goal_cmd.trim();
      }
    }
  } catch {
    // Ignore parse errors; readGoal already handles defaults safely.
  }
  return {
    id: rawId && PROJECT_NAME_RE.test(rawId) ? rawId : undefined,
    name: goal.name,
    goalDescription: goal.description,
    goalCheck: goal.check ?? extraGoalCmd,
  };
}

/**
 * Resolves the project name safely using the strict priority order:
 * 1. `--project <name>` flag or `NARADA_PROJECT` env var
 * 2. `.narada/project.toml` `id` in current repo / `--repo <dir>`
 * 3. `git config --local narada.project` in current repo
 */
export function resolveHookProject(opts: { project?: string; repo?: string; env?: NodeJS.ProcessEnv; store?: Store } = {}): ResolvedHookProject {
  const env = opts.env ?? process.env;
  const repoPath = path.resolve(opts.repo || process.cwd());

  const flagCandidate = opts.project?.trim();
  if (flagCandidate && PROJECT_NAME_RE.test(flagCandidate)) {
    return { project: flagCandidate, repoPath, source: "flag" };
  }

  const envCandidate = env.NARADA_PROJECT?.trim();
  if (envCandidate && PROJECT_NAME_RE.test(envCandidate)) {
    return { project: envCandidate, repoPath, source: "env" };
  }

  // 1. Direct path check
  const toml = readRepoTomlRaw(repoPath);
  if (toml.id && PROJECT_NAME_RE.test(toml.id)) {
    return { project: toml.id, repoPath, source: "toml" };
  }

  if (fs.existsSync(path.join(repoPath, ".git"))) {
    const cfg = gitExec(repoPath, ["config", "--local", "--get", "narada.project"], env);
    if (cfg.ok && cfg.stdout && PROJECT_NAME_RE.test(cfg.stdout)) {
      return { project: cfg.stdout, repoPath, source: "git-config" };
    }
  }

  // 2. If in a subdirectory, check git root
  let gitRoot: string | null = null;
  const topRes = gitExec(repoPath, ["rev-parse", "--show-toplevel"], env);
  if (topRes.ok && topRes.stdout && path.resolve(topRes.stdout) !== repoPath) {
    gitRoot = path.resolve(topRes.stdout);
    const rootToml = readRepoTomlRaw(gitRoot);
    if (rootToml.id && PROJECT_NAME_RE.test(rootToml.id)) {
      return { project: rootToml.id, repoPath: gitRoot, source: "toml" };
    }
    const rootCfg = gitExec(gitRoot, ["config", "--local", "--get", "narada.project"], env);
    if (rootCfg.ok && rootCfg.stdout && PROJECT_NAME_RE.test(rootCfg.stdout)) {
      return { project: rootCfg.stdout, repoPath: gitRoot, source: "git-config" };
    }
  }

  // 3. Check store registered projects
  try {
    const st = opts.store ?? openStore();
    const targetPath = gitRoot ?? repoPath;
    const projects = st.listProjects();
    const matched = projects.find((p) => typeof p.rootPath === "string" && path.resolve(p.rootPath) === targetPath);
    if (matched && PROJECT_NAME_RE.test(matched.name)) {
      return { project: matched.name, repoPath: targetPath, source: "git-config" };
    }
  } catch {}

  return { project: null, repoPath, source: null };
}

const oneLine = (s: string, max = 160): string => {
  const t = s.replace(/\s+/g, " ").trim();
  return t.length > max ? `${t.slice(0, max - 1)}…` : t;
};

/**
 * Builds the session context packet using `buildPacket` from `lib/packet.ts` (single source of truth),
 * including the latest handoff summary and capping output to `maxLines` (default 80).
 */
export function buildSessionPacket(
  store: Store,
  project: string,
  opts: {
    agent?: string;
    repoPath?: string;
    maxEvents?: number;
    maxLines?: number;
  } = {},
): string {
  const maxEvents = Math.max(1, opts.maxEvents ?? 10);
  const maxLines = Math.max(10, Math.min(opts.maxLines ?? PACKET_MAX_LINES, PACKET_MAX_LINES));
  const repoConfig = opts.repoPath ? readRepoTomlRaw(opts.repoPath) : { goalDescription: "", goalCheck: undefined };

  const allEvents = store.listEvents({ project, limit: 1000 });
  const recentEvents = allEvents.slice(-maxEvents);
  const handoffEvents = store.listEvents({ project, types: ["handoff"], limit: 1000 });
  const latestHandoff = handoffEvents.at(-1);

  // Ensure the latest handoff event is represented in the events passed to buildPacket,
  // with next_steps included in its summary if present.
  const enrichedEvents: EventRow[] = recentEvents.map((e) => {
    if (latestHandoff && e.id === latestHandoff.id) {
      const p = (e.payload ?? {}) as Record<string, any>;
      const next = typeof p.next_steps === "string" && p.next_steps.trim() ? ` | Next: ${oneLine(p.next_steps, 80)}` : "";
      const draftTag = p.draft === true ? "[draft] " : "";
      return {
        ...e,
        summary: `${draftTag}${e.summary}${next}`,
      };
    }
    return e;
  });

  if (latestHandoff && !enrichedEvents.some((e) => e.id === latestHandoff.id)) {
    const p = (latestHandoff.payload ?? {}) as Record<string, any>;
    const next = typeof p.next_steps === "string" && p.next_steps.trim() ? ` | Next: ${oneLine(p.next_steps, 80)}` : "";
    const draftTag = p.draft === true ? "[draft] " : "";
    enrichedEvents.unshift({
      ...latestHandoff,
      summary: `${draftTag}${latestHandoff.summary}${next}`,
    });
  }

  let goalDescription = repoConfig.goalDescription;
  if (!goalDescription) {
    const initEv = allEvents.find((e) => e.type === "cycle_started" && (e.payload as any)?.init === true);
    if (initEv && typeof (initEv.payload as any)?.goal === "string") {
      goalDescription = (initEv.payload as any).goal;
    }
  }

  const tasks = store.listTasks(project);
  const issues = store.listIssues({ project, status: "open" });

  const packet = buildPacket({
    project,
    goal: { description: goalDescription, check: repoConfig.goalCheck },
    events: enrichedEvents,
    tasks,
    issues,
  });

  const lines = packet.split("\n");
  if (lines.length > maxLines) {
    return [...lines.slice(0, maxLines - 1), `(${allEvents.length} events in log; output capped at ${maxLines} lines)`].join("\n");
  }
  return packet;
}

function resolveSessionStatePaths(repoPath: string, env?: NodeJS.ProcessEnv): string[] {
  const paths: string[] = [];
  const dotGit = path.join(repoPath, ".git");
  if (fs.existsSync(dotGit)) {
    try {
      if (fs.statSync(dotGit).isDirectory()) {
        paths.push(path.join(dotGit, "narada-session-start"));
      } else {
        const gitDirRes = gitExec(repoPath, ["rev-parse", "--git-dir"], env);
        if (gitDirRes.ok && gitDirRes.stdout) {
          paths.push(path.resolve(repoPath, gitDirRes.stdout, "narada-session-start"));
        }
      }
    } catch {}
  }
  return paths;
}

/**
 * Runs `narada hook session-start` (Z-2).
 * Never throws or exits non-zero when project is unconfigured.
 */
export function sessionStart(opts: SessionStartOptions = {}): SessionStartResult {
  const env = opts.env ?? process.env;
  const debug = env.NARADA_DEBUG === "1";

  try {
    const resolved = resolveHookProject({ project: opts.project, repo: opts.repo, env });
    if (!resolved.project) {
      if (debug) {
        console.error(`narada hook session-start: no project configured for ${resolved.repoPath}; skipping.`);
      }
      return {
        ok: true,
        skipped: true,
        reason: "no_project",
        project: null,
        packet: "",
        output: "",
        statePath: null,
        state: null,
      };
    }

    const store = opts.store ?? openStore();
    const project = resolved.project;
    const agent = canonicalizeAgent(opts.agent || env.NARADA_AGENT || "Claude Code");
    const startedAt = new Date(opts.now ? opts.now() : Date.now()).toISOString();

    // Instructions another agent left for this one come first, same framing and caps as narada_get_context.
    const instructions = renderPendingInstructions(store, project, agent);
    const basePacket = buildSessionPacket(store, project, {
      agent,
      repoPath: resolved.repoPath,
      maxEvents: opts.maxEvents ?? 10,
      maxLines: opts.maxLines ?? PACKET_MAX_LINES,
    });
    const packet = instructions ? `${instructions}\n${basePacket}` : basePacket;

    if (opts.logStart) {
      withoutProjectionHook(() =>
        store.appendEvent({
          project,
          actor: agent,
          type: "progress",
          summary: `Session started by ${agent}`,
          payload: { event: "session.started", agent, startedAt },
          ts: startedAt,
        }),
      );
      store.appendAudit({
        ts: startedAt,
        transport: "cli",
        tool: "session.started",
        project,
        actor: agent,
        ok: true,
        errorCode: null,
        durationMs: 0,
        bytesIn: 0,
        bytesOut: Buffer.byteLength(packet, "utf-8"),
      });
    }

    const headRes = gitExec(resolved.repoPath, ["rev-parse", "--verify", "HEAD"], env);
    const headSha = headRes.ok ? headRes.stdout : "";
    const startEventId = store.maxEventId();
    const state: SessionStartState = {
      startedAt,
      headSha,
      agent,
      project,
      startEventId,
    };

    let statePath: string | null = null;
    for (const candidatePath of resolveSessionStatePaths(resolved.repoPath, env)) {
      try {
        fs.mkdirSync(path.dirname(candidatePath), { recursive: true });
        fs.writeFileSync(candidatePath, `${JSON.stringify(state, null, 2)}\n`, "utf-8");
        statePath = candidatePath;
      } catch (err: any) {
        if (debug) console.error(`narada hook session-start: failed writing state file: ${err?.message || err}`);
      }
    }

    const wantJson = opts.json === true || opts.format === "claude-json" || opts.format === "json";
    const output = wantJson
      ? JSON.stringify({
          hookSpecificOutput: {
            hookEventName: "SessionStart",
            additionalContext: packet,
          },
        })
      : packet;

    return {
      ok: true,
      skipped: false,
      project,
      packet,
      output,
      statePath,
      state,
    };
  } catch (err: any) {
    if (debug) {
      console.error(`narada hook session-start failed: ${err?.message || err}`);
    }
    return {
      ok: true,
      skipped: true,
      reason: "error",
      project: null,
      packet: "",
      output: "",
      statePath: null,
      state: null,
    };
  }
}

export const runSessionStart = sessionStart;

function readSessionStartState(repoPath: string, env?: NodeJS.ProcessEnv): SessionStartState | null {
  for (const p of resolveSessionStatePaths(repoPath, env)) {
    try {
      if (!fs.existsSync(p)) continue;
      const parsed = JSON.parse(fs.readFileSync(p, "utf-8")) as Partial<SessionStartState>;
      if (typeof parsed?.startedAt === "string") {
        return {
          startedAt: parsed.startedAt,
          headSha: typeof parsed.headSha === "string" ? parsed.headSha : "",
          agent: typeof parsed.agent === "string" ? parsed.agent : "Claude Code",
          project: typeof parsed.project === "string" ? parsed.project : "",
          startEventId: typeof parsed.startEventId === "number" ? parsed.startEventId : undefined,
        };
      }
    } catch {}
  }
  return null;
}

function runSyncGoalCheck(cmd: string, cwd: string, timeoutMs: number, env?: NodeJS.ProcessEnv): GoalCheckResult {
  const res = spawnSync("sh", ["-c", cmd], {
    cwd,
    timeout: timeoutMs,
    encoding: "utf-8",
    env: cleanGitEnv(env),
  });
  const combined = `${res.stdout || ""}${res.stderr || ""}`.trim();
  const tail = combined.length > 4096 ? combined.slice(-4096) : combined;
  const timedOut = (res.error as any)?.code === "ETIMEDOUT" || res.signal === "SIGTERM";
  return {
    passed: !timedOut && res.status === 0,
    exitCode: res.status ?? null,
    tail,
    timedOut: timedOut || undefined,
  };
}

/**
 * Runs `narada hook session-end` (Z-3).
 * Deterministically drafts a handoff if no explicit handoff was written during the session.
 */
export function sessionEnd(opts: SessionEndOptions = {}): SessionEndResult {
  const env = opts.env ?? process.env;
  const debug = env.NARADA_DEBUG === "1";
  const nowMs = opts.now ? opts.now() : Date.now();

  const emptyResult = (reason: string, project: string | null = null): SessionEndResult => ({
    ok: true,
    skipped: true,
    reason,
    project,
    draftWritten: false,
    handoffEventId: null,
    summary: "",
    nextSteps: "",
    notes: "",
    commits: [],
    diffStat: "",
    tasksTouched: [],
    openIssues: [],
    goalResult: null,
  });

  try {
    const repoPath = path.resolve(opts.repo || process.cwd());
    const state = readSessionStartState(repoPath, env);
    const resolved = resolveHookProject({ project: opts.project, repo: repoPath, env });
    const project = resolved.project ?? (state?.project && PROJECT_NAME_RE.test(state.project) ? state.project : null);

    if (!project) {
      if (debug) console.error(`narada hook session-end: no project configured for ${repoPath}; skipping.`);
      return emptyResult("no_project");
    }

    const store = opts.store ?? openStore();
    const agent = canonicalizeAgent(opts.agent || env.NARADA_AGENT || state?.agent || "Claude Code");
    const toAgent = canonicalizeAgent(opts.toAgent || "Next-Agent");
    const startedAt = state?.startedAt ?? new Date(nowMs - 3600_000).toISOString();
    const startedAtMs = Date.parse(startedAt);

    let startSha = state?.headSha ?? "";
    if (!state && fs.existsSync(path.join(repoPath, ".git"))) {
      const fallbackSha = gitExec(repoPath, ["rev-parse", "--verify", "HEAD~1"], env);
      if (fallbackSha.ok) startSha = fallbackSha.stdout;
    }

    const allEvents = store.listEvents({ project, limit: 1000 });
    const sessionEvents = allEvents.filter((e) => {
      if ((e.payload as any)?.init === true) return false;
      if (state?.startEventId !== undefined) {
        return e.id > state.startEventId;
      }
      const tsMs = Date.parse(e.ts);
      return Number.isFinite(tsMs) && tsMs >= startedAtMs;
    });

    // Check if the agent already wrote an explicit (non-draft) handoff during this session.
    const explicitHandoff = [...sessionEvents]
      .reverse()
      .find((e) => e.type === "handoff" && (e.payload as any)?.draft !== true);

    if (explicitHandoff) {
      return {
        ...emptyResult("explicit_handoff_exists", project),
        handoffEventId: explicitHandoff.id,
        summary: explicitHandoff.summary,
      };
    }

    // Gather git commits and diff --stat since session start.
    let commits: string[] = [];
    let diffStat = "";
    if (fs.existsSync(path.join(repoPath, ".git"))) {
      if (startSha) {
        const logRes = gitExec(repoPath, ["log", `${startSha}..HEAD`, "--oneline"], env);
        if (logRes.ok && logRes.stdout) {
          commits = logRes.stdout.split("\n").map((l) => l.trim()).filter(Boolean);
        }
        const diffRes = gitExec(repoPath, ["diff", "--stat", startSha], env);
        if (diffRes.ok && diffRes.stdout) {
          diffStat = diffRes.stdout;
        }
      } else {
        const hasHead = gitExec(repoPath, ["rev-parse", "--verify", "HEAD"], env);
        if (hasHead.ok) {
          const logArgs = state ? ["log", "--oneline"] : ["log", `-n`, "5", `--since=${startedAt}`, "--oneline"];
          const logRes = gitExec(repoPath, logArgs, env);
          if (logRes.ok && logRes.stdout) {
            commits = logRes.stdout.split("\n").map((l) => l.trim()).filter(Boolean);
          } else if (!state) {
            const singleLog = gitExec(repoPath, ["log", "-1", "--oneline"], env);
            if (singleLog.ok && singleLog.stdout) commits = [singleLog.stdout];
          }
          const wtDiff = gitExec(repoPath, ["diff", "--stat", "HEAD"], env);
          if (wtDiff.ok && wtDiff.stdout) {
            diffStat = wtDiff.stdout;
          } else {
            const showDiff = gitExec(repoPath, ["show", "--stat", "--format=", "HEAD"], env);
            if (showDiff.ok && showDiff.stdout) diffStat = showDiff.stdout;
          }
        }
      }
    }

    if (startSha) captureCommitDecisions({ repo: repoPath, store, project, sinceSha: startSha });

    const recentSessionEvents = sessionEvents.slice(-20);

    // Tasks touched during session
    const tasksTouched: string[] = [];
    for (const e of sessionEvents) {
      const p = (e.payload ?? {}) as Record<string, any>;
      const taskId = typeof p.task_id === "string" ? p.task_id : undefined;
      if (e.type === "claimed" || p.event === "task.claimed") {
        tasksTouched.push(`claimed ${taskId ? `${taskId}: ` : ""}${oneLine(e.summary, 80)}`);
      } else if (e.type === "done" || p.event === "task.completed") {
        tasksTouched.push(`completed ${taskId ? `${taskId}: ` : ""}${oneLine(e.summary, 80)}`);
      } else if (e.type === "unclaimed" || p.event === "task.released") {
        tasksTouched.push(`released ${taskId ? `${taskId}: ` : ""}${oneLine(e.summary, 80)}`);
      }
    }

    const allTasks = store.listTasks(project);
    const openTasks = allTasks.filter((t) => t.status !== "done");
    const openIssuesRows = store.listIssues({ project, status: "open" });
    const openIssues = openIssuesRows.map((i) => `#${i.id} [${i.severity}] ${oneLine(i.title, 120)}`);

    // Goal check
    const repoConfig = readRepoTomlRaw(repoPath);
    let goalResult: GoalCheckResult | null = null;
    if (opts.runGoal && repoConfig.goalCheck) {
      goalResult = runSyncGoalCheck(repoConfig.goalCheck, repoPath, opts.goalTimeoutMs ?? 15_000, env);
      withoutProjectionHook(() =>
        store.appendEvent({
          project,
          actor: agent,
          type: "goal_check",
          summary: goalResult!.passed ? "goal check passed" : `goal check failed (exit ${goalResult!.exitCode})`,
          payload: {
            passed: goalResult!.passed,
            exitCode: goalResult!.exitCode,
            tail: goalResult!.tail,
            timedOut: goalResult!.timedOut,
          },
        }),
      );
    } else {
      const lastGoalEv = [...allEvents].reverse().find((e) => e.type === "goal_check");
      if (lastGoalEv) {
        const gp = (lastGoalEv.payload ?? {}) as Record<string, any>;
        goalResult = {
          passed: gp.passed === true,
          exitCode: typeof gp.exitCode === "number" ? gp.exitCode : null,
          tail: typeof gp.tail === "string" ? gp.tail : lastGoalEv.summary,
        };
      }
    }

    // Build deterministic summary, nextSteps, and notes
    const summaryParts: string[] = [];
    if (commits.length > 0) {
      summaryParts.push(`Commits (${commits.length}): ${commits.slice(0, 3).join("; ")}`);
    }
    if (tasksTouched.length > 0) {
      summaryParts.push(`Tasks: ${tasksTouched.slice(0, 3).join(", ")}`);
    }
    const progressEvents = recentSessionEvents.filter((e) => e.type === "progress" || e.type === "artifact" || e.type === "blocked" || e.type === "needs_review");
    if (progressEvents.length > 0) {
      summaryParts.push(`Events (${progressEvents.length}): ${progressEvents.slice(-2).map((e) => oneLine(e.summary, 80)).join("; ")}`);
    }
    if (diffStat) {
      const statSummaryLine = diffStat.split("\n").map((l) => l.trim()).filter(Boolean).at(-1);
      if (statSummaryLine) summaryParts.push(`Diff: ${statSummaryLine}`);
    }
    const summary = `[Draft] ${summaryParts.length > 0 ? summaryParts.join(" | ") : "Session ended with no recorded commits or progress events."}`.slice(0, 4000);

    const nextStepParts: string[] = [];
    if (goalResult && !goalResult.passed) {
      nextStepParts.push(`Fix failing goal check${repoConfig.goalCheck ? ` (\`${oneLine(repoConfig.goalCheck, 80)}\`)` : ""}.`);
    }
    if (openTasks.length > 0) {
      nextStepParts.push(`Continue open task ${openTasks[0]!.id}: ${oneLine(openTasks[0]!.title, 120)}`);
    }
    if (openIssues.length > 0) {
      nextStepParts.push(`Resolve open issues (${openIssues.length}): ${openIssues.slice(0, 3).join("; ")}`);
    }
    if (nextStepParts.length === 0) {
      nextStepParts.push("Review session changes and pick up the next task.");
    }
    const nextSteps = nextStepParts.join("\n");

    const notesLines: string[] = [
      `Draft handoff generated automatically at session end (started ${startedAt}).`,
      `- Commits: ${commits.length ? commits.join(" | ") : "none"}`,
      `- Diff stat: ${diffStat ? diffStat.replace(/\s+/g, " ").trim() : "clean"}`,
      `- Tasks touched: ${tasksTouched.length ? tasksTouched.join("; ") : "none"}`,
      `- Session events: ${recentSessionEvents.length ? recentSessionEvents.map((e) => `#${e.id} ${e.type}: ${oneLine(e.summary, 60)}`).join("; ") : "none"}`,
      `- Open issues: ${openIssues.length ? openIssues.join("; ") : "none"}`,
      `- Goal check: ${goalResult ? (goalResult.passed ? "passed" : `failed (exit ${goalResult.exitCode ?? "unknown"})`) : "not run"}`,
    ];
    const notes = notesLines.join("\n").slice(0, 7500);

    const stamp = formatTimestamp(new Date(nowMs));
    const draftPayload = {
      to: toAgent,
      from: agent,
      from_agent: agent,
      to_agent: toAgent,
      summary,
      next_steps: nextSteps,
      notes,
      stamp,
      draft: true,
      commits,
      diff_stat: diffStat,
      tasks_touched: tasksTouched,
      open_issues: openIssues,
      goal_check: goalResult,
    };

    // If vault project dir exists and we are using the default store, call createHandoff so markdown files are updated too.
    let handoffEventId: number | null = null;
    let usedCreateHandoff = false;
    try {
      const projDir = getProjectDir(project, opts.vaultPath);
      if (fs.existsSync(projDir) && (!opts.store || opts.store === openStore())) {
        createHandoff({
          projectName: project,
          fromAgent: agent,
          toAgent,
          summary,
          nextSteps,
          notes,
          vaultPath: opts.vaultPath,
        });
        usedCreateHandoff = true;
        const latest = store.listEvents({ project, types: ["handoff"], limit: 1000 }).at(-1);
        if (latest) {
          handoffEventId = latest.id;
          store.db.query("UPDATE events SET payload = ? WHERE id = ?").run(JSON.stringify(draftPayload), latest.id);
        }
      }
    } catch {
      // Fall back to direct store append below if vault dir is absent or locked.
    }

    if (!usedCreateHandoff || handoffEventId === null) {
      const appended = withoutProjectionHook(() =>
        store.appendEvent({
          project,
          actor: agent,
          type: "handoff",
          summary,
          payload: draftPayload,
        }),
      );
      handoffEventId = appended.id;
    }

    return {
      ok: true,
      skipped: false,
      project,
      draftWritten: true,
      handoffEventId,
      summary,
      nextSteps,
      notes,
      commits,
      diffStat,
      tasksTouched,
      openIssues,
      goalResult,
    };
  } catch (err: any) {
    if (debug) {
      console.error(`narada hook session-end failed: ${err?.message || err}`);
    }
    return emptyResult("error");
  }
}

export const runSessionEnd = sessionEnd;

function upsertClaudeHookEvent(
  hooksObj: Record<string, unknown>,
  eventName: "SessionStart" | "Stop",
  commandStr: string,
  subcommandMarker: string,
): boolean {
  const existing = hooksObj[eventName];
  const list: any[] = Array.isArray(existing) ? [...existing] : [];

  let found = false;
  let changed = !Array.isArray(existing);

  for (let i = 0; i < list.length; i++) {
    const item = list[i];
    if (!item || typeof item !== "object") continue;

    if (Array.isArray(item.hooks)) {
      for (let j = 0; j < item.hooks.length; j++) {
        const h = item.hooks[j];
        if (h && typeof h === "object" && typeof h.command === "string" && h.command.includes(subcommandMarker)) {
          found = true;
          if (h.command !== commandStr || h.type !== "command") {
            item.hooks[j] = { ...h, type: "command", command: commandStr };
            changed = true;
          }
        }
      }
    } else if (typeof item.command === "string" && item.command.includes(subcommandMarker)) {
      found = true;
      const upgraded = { matcher: "", hooks: [{ type: "command", command: commandStr }] };
      list[i] = upgraded;
      changed = true;
    }
  }

  if (!found) {
    list.push({
      matcher: "",
      hooks: [
        {
          type: "command",
          command: commandStr,
        },
      ],
    });
    changed = true;
  }

  hooksObj[eventName] = list;
  return changed;
}

/**
 * Idempotently installs or updates `.claude/settings.local.json` (or `.claude/settings.json`)
 * in `repoPath` to register `SessionStart` (`narada hook session-start`) and `Stop` (`narada hook session-end`)
 * hooks without clobbering existing hooks, permissions, or other keys.
 */
export function installRepoSessionHooks(
  repoPath: string,
  projectName?: string,
  opts: InstallSessionHooksOptions = {},
): InstallSessionHooksResult {
  const scope = opts.scope ?? "repo";
  if (projectName && !PROJECT_NAME_RE.test(projectName)) {
    throw new Error(`Invalid project name: ${JSON.stringify(projectName)}`);
  }

  const resolvedRepo = path.resolve(repoPath);
  if (projectName && fs.existsSync(path.join(resolvedRepo, ".git"))) {
    gitExec(resolvedRepo, ["config", "--local", "narada.project", projectName]);
  }

  let settingsPath: string;
  if (opts.settingsPath) {
    settingsPath = path.resolve(opts.settingsPath);
  } else if (scope === "global") {
    const home = opts.home ?? os.homedir();
    settingsPath = path.join(home, ".claude", "settings.json");
  } else {
    const settingsFileName = opts.settingsFile ?? "settings.local.json";
    const claudeDir = path.join(resolvedRepo, ".claude");
    settingsPath = path.join(claudeDir, settingsFileName);
  }

  const sessionStartCmd = opts.sessionStartCommand ?? "narada hook session-start";
  const sessionEndCmd = opts.sessionEndCommand ?? "narada hook session-end";

  let existed = false;
  let rawText = "";
  let doc: Record<string, unknown> = {};

  if (fs.existsSync(settingsPath)) {
    existed = true;
    rawText = fs.readFileSync(settingsPath, "utf-8");
    if (rawText.trim()) {
      const parsed = JSON.parse(rawText);
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
        doc = { ...(parsed as Record<string, unknown>) };
      }
    }
  }

  const hooksObj: Record<string, unknown> =
    doc.hooks && typeof doc.hooks === "object" && !Array.isArray(doc.hooks)
      ? { ...(doc.hooks as Record<string, unknown>) }
      : {};

  const changedStart = upsertClaudeHookEvent(hooksObj, "SessionStart", sessionStartCmd, "narada hook session-start");
  const changedStop = upsertClaudeHookEvent(hooksObj, "Stop", sessionEndCmd, "narada hook session-end");

  doc.hooks = hooksObj;
  const serialized = `${JSON.stringify(doc, null, 2)}\n`;

  if (!existed) {
    fs.mkdirSync(path.dirname(settingsPath), { recursive: true });
    fs.writeFileSync(settingsPath, serialized, "utf-8");
    return {
      settingsPath,
      scope,
      action: "created",
      hooksRegistered: ["SessionStart", "Stop"],
    };
  }

  if (!changedStart && !changedStop && serialized === rawText) {
    return {
      settingsPath,
      scope,
      action: "unchanged",
      hooksRegistered: ["SessionStart", "Stop"],
    };
  }

  const ts = Date.now();
  const bak = `${settingsPath}.narada.bak.${ts}`;
  fs.copyFileSync(settingsPath, bak);
  try {
    fs.chmodSync(bak, 0o600);
  } catch {}

  fs.writeFileSync(settingsPath, serialized, "utf-8");
  return {
    settingsPath,
    scope,
    action: serialized === rawText ? "unchanged" : "updated",
    hooksRegistered: ["SessionStart", "Stop"],
  };
}

export function removeClaudeHookEvent(
  hooksObj: Record<string, unknown>,
  eventName: "SessionStart" | "Stop",
  subcommandMarker: string,
): boolean {
  const existing = hooksObj[eventName];
  if (!Array.isArray(existing)) return false;

  let changed = false;
  const filtered: any[] = [];

  for (const item of existing) {
    if (!item || typeof item !== "object") {
      filtered.push(item);
      continue;
    }

    if (Array.isArray(item.hooks)) {
      const remainingHooks = item.hooks.filter(
        (h: any) => !(h && typeof h === "object" && typeof h.command === "string" && h.command.includes(subcommandMarker)),
      );
      if (remainingHooks.length !== item.hooks.length) {
        changed = true;
        if (remainingHooks.length > 0) {
          filtered.push({ ...item, hooks: remainingHooks });
        }
      } else {
        filtered.push(item);
      }
    } else if (typeof item.command === "string" && item.command.includes(subcommandMarker)) {
      changed = true;
    } else {
      filtered.push(item);
    }
  }

  if (filtered.length > 0) {
    hooksObj[eventName] = filtered;
  } else {
    delete hooksObj[eventName];
  }

  return changed;
}

export interface ClaudeHookSettingsStatus {
  exists: boolean;
  sessionStartEnabled: boolean;
  sessionEndEnabled: boolean;
  settingsPath: string;
}

export function inspectClaudeHookSettings(settingsPath: string): ClaudeHookSettingsStatus {
  if (!fs.existsSync(settingsPath)) {
    return {
      exists: false,
      sessionStartEnabled: false,
      sessionEndEnabled: false,
      settingsPath,
    };
  }

  try {
    const raw = fs.readFileSync(settingsPath, "utf-8");
    const doc = JSON.parse(raw);
    const hooks = doc?.hooks;
    if (!hooks || typeof hooks !== "object") {
      return { exists: true, sessionStartEnabled: false, sessionEndEnabled: false, settingsPath };
    }

    const hasHook = (list: any, marker: string): boolean => {
      if (!Array.isArray(list)) return false;
      return list.some((item: any) => {
        if (!item || typeof item !== "object") return false;
        if (Array.isArray(item.hooks)) {
          return item.hooks.some((h: any) => typeof h?.command === "string" && h.command.includes(marker));
        }
        return typeof item.command === "string" && item.command.includes(marker);
      });
    };

    return {
      exists: true,
      sessionStartEnabled: hasHook(hooks.SessionStart, "narada hook session-start"),
      sessionEndEnabled: hasHook(hooks.Stop, "narada hook session-end"),
      settingsPath,
    };
  } catch {
    return { exists: true, sessionStartEnabled: false, sessionEndEnabled: false, settingsPath };
  }
}

/**
 * Safe post-commit git hook snippet builder:
 * - Resolves project via `git config --local --get narada.project` (never interpolates user strings)
 * - Resolves binary via `command -v narada || "$HOME/.local/bin/narada"` (no hardcoded user path)
 * - Suppresses `"progress log failed"` noise unless `NARADA_DEBUG=1` (fixes Q-10)
 */
export function buildPostCommitHook(): string {
  return `${HOOK_MARKER_START}
P="$(git config --local --get narada.project 2>/dev/null)"
NARADA_BIN="$(command -v narada 2>/dev/null || echo "$HOME/.local/bin/narada")"
if [ -n "$P" ] && [ -x "$NARADA_BIN" ]; then
  env -u GIT_INDEX_FILE -u GIT_DIR -u GIT_WORK_TREE -u GIT_PREFIX -u GIT_COMMON_DIR \\
    -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES \\
    "$NARADA_BIN" progress "$P" \\
    --agent="$(git config user.name || echo unknown)" \\
    --status=in_progress \\
    --summary="$(git log -1 --pretty=%s)" \\
    --focus="$(git log -1 --pretty=%s)" \\
    >/dev/null 2>&1 || { [ "\${NARADA_DEBUG:-0}" = "1" ] && echo "narada: progress log failed (bridge/binary unavailable)" >&2 || true; }
fi
${HOOK_MARKER_END}
`;
}

export const postCommitHookBody = buildPostCommitHook;

/**
 * Safe pre-push git hook snippet builder using `command -v narada || "$HOME/.local/bin/narada"`.
 */
export function buildPrePushHook(): string {
  return `${HOOK_MARKER_START}
P="$(git config --local --get narada.project 2>/dev/null)"
NARADA_BIN="$(command -v narada 2>/dev/null || echo "$HOME/.local/bin/narada")"
if [ -n "$P" ] && [ -x "$NARADA_BIN" ]; then
  if ! "$NARADA_BIN" latest-handoff "$P" 2>/dev/null | grep -q "ACTIVE HANDOFF"; then
    echo "⚠️  Narada handoff for $P hasn't been updated. Consider narada handoff before pushing." >&2
  fi
fi
true
${HOOK_MARKER_END}
`;
}

export const prePushHookBody = buildPrePushHook;
