import { randomBytes } from "node:crypto";
import type { Executor, ExecutorResult } from "./executor.ts";
import type { GoalCheckResult, GoalConfig } from "./goal.ts";
import { buildPacket } from "./packet.ts";
import { ClaimConflictError, ClaimExpiredError, type EventType, type Store, type TaskRow } from "./store.ts";

export type TickResult =
  | { action: "waiting_on_human"; reasons: string[] }
  | { action: "goal_passed" }
  | { action: "halted"; reason: string }
  | { action: "busy"; owner: string }
  | { action: "cycle"; taskId: string; ok: boolean; aborted: boolean; summary: string }
  | { action: "idle" };

export interface SupervisorSession {
  startedAtMs: number;
  startEventId: number;
}

export interface TickDeps {
  store: Store;
  project: string;
  root: string;
  executor: Executor;
  goal: GoalConfig;
  runGoal: (cmd: string, cwd: string) => Promise<GoalCheckResult>;
  clock: () => number;
  session: SupervisorSession;
  writeHandoff: (opts: { project: string; to: string; from?: string; summary: string; nextSteps: string; packet: string }) => void;
  instance?: string;
  heartbeatMs?: number;
  signal?: AbortSignal;
}

const BLOCKING = ["blocked", "needs_review"];

export function newInstanceId(): string {
  return randomBytes(3).toString("hex");
}

export async function tick(deps: TickDeps): Promise<TickResult> {
  const { store, project, goal, clock, session } = deps;
  const actor = `supervisor:${deps.executor.name}:${deps.instance ?? "0"}`;

  store.sweepExpired(project);

  const attention = store.attention().find((a) => a.project === project);
  const blocking = (attention?.reasons ?? []).filter((r) => BLOCKING.includes(r));
  if (blocking.length) return { action: "waiting_on_human", reasons: blocking };

  if (goal.check && (await goalDue(deps))) {
    const res = await deps.runGoal(goal.check, deps.root);
    store.appendEvent({
      project,
      actor,
      type: "goal_check",
      summary: res.passed ? "goal check passed" : `goal check failed (exit ${res.exitCode})`,
      payload: { passed: res.passed, exitCode: res.exitCode, tail: res.tail },
    });
    if (res.passed) {
      store.appendEvent({ project, actor, type: "done", summary: "goal check passed; project complete" });
      return { action: "goal_passed" };
    }
  }

  const cycles = store.listEvents({ project, sinceId: session.startEventId, types: ["cycle_started"], limit: 1000 }).length;
  const capReason =
    cycles >= goal.maxCycles
      ? `max_cycles (${goal.maxCycles}) reached`
      : clock() - session.startedAtMs >= goal.maxMinutes * 60_000
        ? `max_minutes (${goal.maxMinutes}) reached`
        : null;
  if (capReason) {
    store.appendEvent({ project, actor, type: "needs_review", summary: `supervisor halted: ${capReason}` });
    store.openIssue({ project, severity: "error", title: `supervisor halted: ${capReason}`, evidence: `${cycles} cycles run this session`, actor });
    return { action: "halted", reason: capReason };
  }

  const tasks = store.listTasks(project);
  const live = tasks.find((t) => t.status === "claimed");
  if (live) return { action: "busy", owner: live.claimOwner ?? "unknown" };
  let task = tasks.find((t) => t.status === "open");
  if (!task && goal.check && goal.description) task = createGoalTask(store, project, goal.description);
  if (!task) return { action: "idle" };

  return runCycle(deps, actor, task);
}

function createGoalTask(store: Store, project: string, description: string): TaskRow {
  const id = store.createTask(project, `Advance goal: ${description}`.slice(0, 500));
  return store.listTasks(project).find((t) => t.id === id)!;
}

async function goalDue(deps: TickDeps): Promise<boolean> {
  const { store, project, goal, clock } = deps;
  const last = store.listEvents({ project, types: ["goal_check"], limit: 1000 }).at(-1);
  if (!last) return true;
  const cycleSince = store.listEvents({ project, sinceId: last.id, types: ["cycle_started"], limit: 1 }).length > 0;
  if (cycleSince) return true;
  return clock() - Date.parse(last.ts) >= goal.goalCheckIntervalS * 1000;
}

async function runCycle(deps: TickDeps, actor: string, open: TaskRow): Promise<TickResult> {
  const { store, project, goal } = deps;
  let claim: { claimId: string; expiresAt: string; taskId: string };
  try {
    claim = store.claimTask({ project, taskId: open.id, agent: actor, ttlSeconds: goal.claimTtlS });
  } catch (err) {
    if (err instanceof ClaimConflictError) return { action: "busy", owner: err.owner };
    throw err;
  }

  const ctrl = new AbortController();
  let aborted = false;
  const onAbort = () => {
    aborted = true;
    ctrl.abort();
  };
  if (deps.signal?.aborted) onAbort();
  else deps.signal?.addEventListener("abort", onAbort, { once: true });

  const heartbeatMs = deps.heartbeatMs ?? Math.max(1000, (goal.claimTtlS * 1000) / 3);
  const hb = setInterval(() => {
    try {
      store.heartbeat(claim.claimId, goal.claimTtlS);
    } catch (err) {
      if (err instanceof ClaimExpiredError) ctrl.abort();
    }
  }, heartbeatMs);

  const emit = (type: EventType, summary: string, payload?: unknown) => {
    try {
      store.appendEvent({ project, actor, type, summary, payload });
    } catch {}
  };

  let result: ExecutorResult;
  try {
    const events = store.listEvents({ project, limit: 1000 });
    const packet = buildPacket({
      project,
      goal: { description: goal.description, check: goal.check },
      events,
      tasks: [{ ...open, status: "claimed" }],
      issues: store.listIssues({ project, status: "open" }),
    });
    try {
      deps.writeHandoff({
        project,
        to: deps.executor.name,
        summary: `Supervisor cycle: ${open.title}`,
        nextSteps: "Follow the packet below.",
        packet,
      });
    } catch (err: any) {
      emit("progress", `handoff not written: ${err?.message || err}`);
    }
    store.appendEvent({ project, actor, type: "cycle_started", summary: open.title, payload: { task_id: open.id, claim_id: claim.claimId } });
    result = await deps.executor.run(
      {
        project,
        taskId: open.id,
        taskTitle: open.title,
        claimId: claim.claimId,
        packet,
        cwd: deps.root,
        env: { NARADA_PROJECT: project, NARADA_TASK_ID: open.id, NARADA_CLAIM_ID: claim.claimId },
        signal: ctrl.signal,
      },
      emit,
    );
  } catch (err: any) {
    result = { ok: false, summary: `executor threw: ${err?.message || err}` };
  } finally {
    clearInterval(hb);
    deps.signal?.removeEventListener("abort", onAbort);
  }

  const ok = result.ok && !aborted;
  try {
    store.releaseClaim(claim.claimId, { done: ok, actor });
  } catch (err) {
    if (!(err instanceof ClaimExpiredError)) throw err;
    return { action: "cycle", taskId: open.id, ok: false, aborted, summary: "lease lost before the executor finished" };
  }
  if (!ok && !aborted) {
    store.openIssue({ project, severity: "warn", title: `Executor failed: ${open.title}`.slice(0, 500), evidence: result.summary.slice(0, 8000), actor });
  }
  // Close the loop: without this the active handoff stays "Supervisor -> <executor>: follow the packet"
  // and the agent's own account of what it did is never where the next reader looks.
  try {
    const name = deps.executor.name;
    deps.writeHandoff({
      project,
      from: name,
      to: "human",
      summary: `${name} ${ok ? "finished" : aborted ? "was stopped on" : "failed"}: ${open.title}`.slice(0, 500),
      nextSteps: ok
        ? "Review the result below and the changes in the repo, then queue the next task."
        : aborted
          ? "The cycle was stopped before it finished; check the repo state and re-queue the task if needed."
          : "See the open 'Executor failed' issue, fix the cause, then re-queue the task.",
      packet: result.summary,
    });
  } catch (err: any) {
    emit("progress", `closing handoff not written: ${err?.message || err}`);
  }
  return { action: "cycle", taskId: open.id, ok, aborted, summary: result.summary };
}
