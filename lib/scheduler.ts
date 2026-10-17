import * as fs from "node:fs";
import * as path from "node:path";
import { createExecutor, type Executor } from "./executor.ts";
import "./executors/index.ts";
import { readGoal, runGoalCheck } from "./goal.ts";
import { DEFAULT_SUPERVISOR_CONFIG, type ProjectToml, readProjectToml, sanitizeProjectId } from "./project.ts";
import { PROJECT_NAME_RE } from "./security.ts";
import { openStore, type Store } from "./store.ts";
import { newInstanceId, type SupervisorSession, tick, type TickResult } from "./supervisor.ts";
import { createHandoff } from "./vault.ts";

export interface SupervisorRowResult {
  project: string;
  root: string;
  action: TickResult["action"] | "skipped" | "ran" | "error";
  ok?: boolean;
  reason?: string;
  taskId?: string;
  summary?: string;
  owner?: string;
  tickResult?: TickResult;
}

export interface SchedulerTickResult {
  ran: string[];
  skipped: Array<{ project: string; root: string; reason: string }>;
  results: SupervisorRowResult[];
}

export interface SchedulerOptions {
  store?: Store;
  env?: NodeJS.ProcessEnv;
  clock?: () => number;
  projectRoots?: Array<string | { id?: string; root: string }>;
  executor?: Executor | string;
  runProjectOnce?: (projectRoot: string, projectId: string) => Promise<Partial<SupervisorRowResult> | TickResult | void>;
  onTick?: (result: SchedulerTickResult) => void;
  onError?: (err: unknown) => void;
  runImmediately?: boolean;
}

const sessionRegistry = new WeakMap<Store, Map<string, SupervisorSession>>();

function getSessionMap(store: Store): Map<string, SupervisorSession> {
  let map = sessionRegistry.get(store);
  if (!map) {
    map = new Map();
    sessionRegistry.set(store, map);
  }
  return map;
}

function discoverConfiguredRoots(
  store: Store,
  opts?: SchedulerOptions,
): Array<{ id: string; root: string }> {
  const byId = new Map<string, string>();

  for (const row of store.listProjects()) {
    const root =
      row.rootPath ||
      store.getMeta(`repo_root:${row.name}`) ||
      store.getMeta(`project:${row.name}:repo_root`);
    if (root) byId.set(row.name, path.resolve(root));
  }

  try {
    const metaRows = store.db
      .query("SELECT key, value FROM meta WHERE key LIKE 'repo_root:%' OR key LIKE 'project:%:repo_root'")
      .all() as Array<{ key: string; value: string }>;
    for (const m of metaRows) {
      const id = m.key.startsWith("repo_root:")
        ? m.key.slice("repo_root:".length)
        : m.key.slice("project:".length, -":repo_root".length);
      if (PROJECT_NAME_RE.test(id) && m.value && !byId.has(id)) {
        byId.set(id, path.resolve(m.value));
      }
    }
  } catch {}

  const extraRoots: Array<string | { id?: string; root: string }> = [...(opts?.projectRoots ?? [])];
  const envRoots = (opts?.env ?? process.env).NARADA_PROJECT_ROOTS;
  if (envRoots) {
    for (const part of envRoots.split(path.delimiter).flatMap((p) => p.split(","))) {
      if (part.trim()) extraRoots.push(part.trim());
    }
  }

  for (const item of extraRoots) {
    const rawRoot = typeof item === "string" ? item : item.root;
    const explicitId = typeof item === "string" ? undefined : item.id;
    const resolved = path.resolve(rawRoot);
    if (!fs.existsSync(resolved)) continue;
    const tomlFile = path.join(resolved, ".narada", "project.toml");
    if (fs.existsSync(tomlFile)) {
      let id = explicitId || sanitizeProjectId(path.basename(resolved));
      try {
        const parsed = readProjectToml(resolved);
        if (parsed?.id) id = parsed.id;
      } catch {}
      if (!byId.has(id)) byId.set(id, resolved);
      continue;
    }
    try {
      for (const entry of fs.readdirSync(resolved, { withFileTypes: true })) {
        if (!entry.isDirectory() || entry.name.startsWith(".")) continue;
        const sub = path.join(resolved, entry.name);
        if (!fs.existsSync(path.join(sub, ".narada", "project.toml"))) continue;
        let id = sanitizeProjectId(entry.name);
        try {
          const parsed = readProjectToml(sub);
          if (parsed?.id) id = parsed.id;
        } catch {}
        if (!byId.has(id)) byId.set(id, sub);
      }
    } catch {}
  }

  return [...byId.entries()]
    .map(([id, root]) => ({ id, root }))
    .sort((a, b) => a.id.localeCompare(b.id));
}

async function runDefaultProjectOnce(
  store: Store,
  projectId: string,
  projectRoot: string,
  toml: ProjectToml,
  session: SupervisorSession,
  clock: () => number,
  opts?: SchedulerOptions,
): Promise<TickResult> {
  const env = opts?.env ?? process.env;
  const execSpec = opts?.executor ?? env.NARADA_EXECUTOR ?? "fake";
  const executor = typeof execSpec === "string" ? createExecutor(execSpec) : execSpec;
  if (!executor) throw new Error(`unknown executor "${String(execSpec)}"`);

  const baseGoal = readGoal(projectRoot);
  const goal = {
    ...baseGoal,
    description: toml.goal?.description ?? baseGoal.description,
    check: toml.goal?.check ?? baseGoal.check,
    maxCycles: toml.supervisor?.max_cycles ?? DEFAULT_SUPERVISOR_CONFIG.max_cycles,
    maxMinutes: toml.supervisor?.max_minutes ?? DEFAULT_SUPERVISOR_CONFIG.max_minutes,
    claimTtlS: toml.supervisor?.claim_ttl_s ?? DEFAULT_SUPERVISOR_CONFIG.claim_ttl_s,
  };

  return tick({
    store,
    project: projectId,
    root: projectRoot,
    executor,
    goal,
    runGoal: (cmd, cwd) => runGoalCheck(cmd, cwd),
    clock,
    session,
    instance: newInstanceId(),
    writeHandoff: (h) => {
      createHandoff({
        projectName: h.project,
        toAgent: h.to,
        fromAgent: h.from ?? "Supervisor",
        summary: h.summary,
        nextSteps: h.nextSteps,
        notes: h.packet,
      });
    },
  });
}

export async function runSchedulerTick(opts: SchedulerOptions = {}): Promise<SchedulerTickResult> {
  const store = opts.store ?? openStore();
  const clock = opts.clock ?? (() => store.clock());
  const candidates = discoverConfiguredRoots(store, opts);
  const sessions = getSessionMap(store);

  const ran: string[] = [];
  const skipped: Array<{ project: string; root: string; reason: string }> = [];
  const results: SupervisorRowResult[] = [];

  const recordSkip = (project: string, root: string, reason: string, extra: Partial<SupervisorRowResult> = {}) => {
    skipped.push({ project, root, reason });
    results.push({
      project,
      root,
      action: extra.action ?? "skipped",
      ok: false,
      reason,
      ...extra,
    });
  };

  for (const { id: projectId, root: projectRoot } of candidates) {
    if (!fs.existsSync(projectRoot) || !fs.statSync(projectRoot).isDirectory()) {
      recordSkip(projectId, projectRoot, "missing_root");
      continue;
    }

    let toml: ProjectToml | null;
    try {
      toml = readProjectToml(projectRoot);
    } catch (err: any) {
      recordSkip(projectId, projectRoot, `invalid_project_toml: ${err?.message || err}`);
      continue;
    }

    if (!toml) {
      recordSkip(projectId, projectRoot, "missing_project_toml");
      continue;
    }

    const autostart = toml.supervisor?.autostart ?? DEFAULT_SUPERVISOR_CONFIG.autostart;
    if (autostart !== true) {
      recordSkip(projectId, projectRoot, "autostart_disabled");
      continue;
    }

    store.sweepExpired(projectId);

    const attention = store.attention().find((a) => a.project === projectId);
    const blocking = (attention?.reasons ?? []).filter((r) => r === "blocked" || r === "needs_review");
    if (blocking.length > 0) {
      recordSkip(projectId, projectRoot, blocking[0]!, { action: "waiting_on_human" });
      continue;
    }

    const tasks = store.listTasks(projectId);
    const liveClaim = tasks.find((t) => t.status === "claimed");
    if (liveClaim) {
      recordSkip(projectId, projectRoot, "active_lease", {
        action: "busy",
        owner: liveClaim.claimOwner ?? "unknown",
      });
      continue;
    }

    const maxCycles = toml.supervisor?.max_cycles ?? DEFAULT_SUPERVISOR_CONFIG.max_cycles;
    const maxMinutes = toml.supervisor?.max_minutes ?? DEFAULT_SUPERVISOR_CONFIG.max_minutes;
    const lastDoneId = store.listEvents({ project: projectId, types: ["done"], limit: 1000 }).at(-1)?.id ?? 0;
    const cycleEvents = store.listEvents({
      project: projectId,
      sinceId: lastDoneId,
      types: ["cycle_started"],
      limit: 1000,
    });

    const nowMs = clock();
    let session = sessions.get(projectId);
    const earliestCycleMs = cycleEvents[0] ? Date.parse(cycleEvents[0].ts) : undefined;
    const projRow = store.getProject(projectId);
    const createdMs =
      toml.supervisor?.max_minutes !== undefined && projRow?.createdTs
        ? Date.parse(projRow.createdTs)
        : undefined;

    const candidateStarts = [session?.startedAtMs, earliestCycleMs, createdMs].filter(
      (v): v is number => typeof v === "number" && Number.isFinite(v),
    );
    const startedAtMs = candidateStarts.length > 0 ? Math.min(...candidateStarts) : nowMs;
    session = { startedAtMs, startEventId: lastDoneId };
    sessions.set(projectId, session);

    const capReason =
      cycleEvents.length >= maxCycles
        ? `max_cycles (${maxCycles}) reached`
        : nowMs - session.startedAtMs >= maxMinutes * 60_000
          ? `max_minutes (${maxMinutes}) reached`
          : null;

    if (capReason) {
      const actor = "supervisor:scheduler";
      store.appendEvent({
        project: projectId,
        actor,
        type: "needs_review",
        summary: `supervisor halted: ${capReason}`,
      });
      store.openIssue({
        project: projectId,
        severity: "error",
        title: `supervisor halted: ${capReason}`,
        evidence: `${cycleEvents.length} cycles run this session`,
        actor,
      });
      recordSkip(projectId, projectRoot, capReason, { action: "halted" });
      continue;
    }

    try {
      if (opts.runProjectOnce) {
        const customRes = await opts.runProjectOnce(projectRoot, projectId);
        ran.push(projectId);
        const row: SupervisorRowResult = {
          project: projectId,
          root: projectRoot,
          action: (customRes as any)?.action ?? "ran",
          ok: (customRes as any)?.ok ?? true,
          reason: (customRes as any)?.reason,
          taskId: (customRes as any)?.taskId,
          summary: (customRes as any)?.summary,
        };
        results.push(row);
      } else {
        const tickRes = await runDefaultProjectOnce(store, projectId, projectRoot, toml, session, clock, opts);
        ran.push(projectId);
        results.push({
          project: projectId,
          root: projectRoot,
          action: tickRes.action,
          ok: tickRes.action === "cycle" ? tickRes.ok : tickRes.action !== "halted",
          reason: tickRes.action === "halted" ? tickRes.reason : undefined,
          taskId: tickRes.action === "cycle" ? tickRes.taskId : undefined,
          summary: tickRes.action === "cycle" ? tickRes.summary : undefined,
          owner: tickRes.action === "busy" ? tickRes.owner : undefined,
          tickResult: tickRes,
        });
      }
    } catch (err: any) {
      results.push({
        project: projectId,
        root: projectRoot,
        action: "error",
        ok: false,
        reason: err?.message || String(err),
      });
      opts.onError?.(err);
    }
  }

  const out: SchedulerTickResult = { ran, skipped, results };
  opts.onTick?.(out);
  return out;
}

export function startSchedulerLoop(
  intervalMs: number,
  opts: SchedulerOptions = {},
): { stop: () => void } {
  const safeInterval = Math.max(50, Math.floor(intervalMs || 30_000));
  let stopped = false;
  let inFlight = false;

  const step = async () => {
    if (stopped || inFlight) return;
    inFlight = true;
    try {
      await runSchedulerTick(opts);
    } catch (err) {
      opts.onError?.(err);
    } finally {
      inFlight = false;
    }
  };

  if (opts.runImmediately !== false) {
    void step();
  }

  const timer = setInterval(() => {
    void step();
  }, safeInterval);

  return {
    stop() {
      if (stopped) return;
      stopped = true;
      clearInterval(timer);
    },
  };
}
