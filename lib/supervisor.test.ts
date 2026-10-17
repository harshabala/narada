import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import type { Executor } from "./executor.ts";
import type { GoalConfig } from "./goal.ts";
import { Store } from "./store.ts";
import { tick, type TickDeps } from "./supervisor.ts";

const P = "demo";
let dir: string;
let store: Store;
let now: number;
let goalPasses: boolean;
let goalRuns: number;
let runs: string[];
let handoffs: string[];
let handoffMeta: { from?: string; to: string; summary: string }[];

const baseGoal = (over: Partial<GoalConfig> = {}): GoalConfig => ({
  description: "make it work",
  check: "true",
  maxCycles: 20,
  maxMinutes: 240,
  claimTtlS: 900,
  goalCheckIntervalS: 60,
  ...over,
});

const exec = (name: string, ok = true, hook?: () => Promise<void>): Executor => ({
  name,
  async run(input, emit) {
    runs.push(`${name}:${input.taskId}`);
    emit("progress", `${name} working`);
    await hook?.();
    return { ok, summary: ok ? "done it" : "exploded" };
  },
});

const deps = (executor: Executor, goal: GoalConfig, over: Partial<TickDeps> = {}): TickDeps => ({
  store,
  project: P,
  root: dir,
  executor,
  goal,
  runGoal: async () => {
    goalRuns++;
    return { passed: goalPasses, exitCode: goalPasses ? 0 : 1, tail: goalPasses ? "ok" : "fail" };
  },
  clock: () => now,
  session: { startedAtMs: now, startEventId: 0 },
  instance: "a",
  heartbeatMs: 1_000_000,
  writeHandoff: (h) => {
    handoffs.push(h.packet);
    handoffMeta.push({ from: h.from, to: h.to, summary: h.summary });
  },
  ...over,
});

beforeEach(() => {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-sup-"));
  now = Date.parse("2026-01-01T00:00:00Z");
  store = new Store(path.join(dir, "narada.db"));
  store.clock = () => now;
  goalPasses = false;
  goalRuns = 0;
  runs = [];
  handoffs = [];
  handoffMeta = [];
});
afterEach(() => {
  store.close();
  fs.rmSync(dir, { recursive: true, force: true });
});

const types = () => store.listEvents({ project: P }).map((e) => e.type);

describe("supervisor tick", () => {
  test("goal passes -> done, executor never runs", async () => {
    store.createTask(P, "unused");
    goalPasses = true;
    expect(await tick(deps(exec("x"), baseGoal()))).toEqual({ action: "goal_passed" });
    expect(types()).toEqual(["goal_check", "done"]);
    expect(runs).toEqual([]);
    const gc = store.listEvents({ project: P, types: ["goal_check"] })[0];
    expect(gc?.payload).toEqual({ passed: true, exitCode: 0, tail: "ok" });
  });

  test("no goal check: never auto-completes and never runs a check", async () => {
    const r = await tick(deps(exec("x"), baseGoal({ check: undefined })));
    expect(r).toEqual({ action: "idle" });
    expect(goalRuns).toBe(0);
  });

  test("goal fails -> executor runs -> retries until max_cycles -> halted", async () => {
    store.createTask(P, "the task");
    const d = deps(exec("x", false), baseGoal({ maxCycles: 3 }));
    for (let i = 0; i < 3; i++) {
      const r = await tick(d);
      expect(r).toMatchObject({ action: "cycle", ok: false });
      now += 1000;
    }
    expect(await tick(d)).toEqual({ action: "halted", reason: "max_cycles (3) reached" });
    expect(runs).toHaveLength(3);
    expect(types()).toContain("needs_review");
    expect(store.listIssues({ project: P }).some((i) => i.severity === "error" && i.title === "supervisor halted: max_cycles (3) reached")).toBe(true);
    expect(await tick(d)).toMatchObject({ action: "waiting_on_human" });
    expect(runs).toHaveLength(3);
  });

  test("max_minutes halts", async () => {
    store.createTask(P, "t");
    const d = deps(exec("x"), baseGoal({ maxMinutes: 10 }));
    now += 11 * 60_000;
    expect(await tick(d)).toMatchObject({ action: "halted", reason: "max_minutes (10) reached" });
    expect(runs).toEqual([]);
  });

  test("goal check is rate limited unless a cycle ran since", async () => {
    const d = deps(exec("x"), baseGoal({ description: "" }));
    await tick(d);
    now += 10_000;
    await tick(d);
    expect(goalRuns).toBe(1);
    now += 60_000;
    await tick(d);
    expect(goalRuns).toBe(2);
    store.createTask(P, "t");
    await tick(d);
    await tick(d);
    expect(goalRuns).toBe(3);
  });

  test("blocked project -> waiting_on_human, executor not run, nothing recorded", async () => {
    store.createTask(P, "t");
    store.appendEvent({ project: P, actor: "human", type: "blocked", summary: "need creds" });
    const before = store.listEvents({ project: P }).length;
    expect(await tick(deps(exec("x"), baseGoal()))).toEqual({ action: "waiting_on_human", reasons: ["blocked"] });
    expect(runs).toEqual([]);
    expect(goalRuns).toBe(0);
    expect(store.listEvents({ project: P })).toHaveLength(before);
  });

  test("executor failure opens an issue and releases the claim", async () => {
    const id = store.createTask(P, "flaky");
    const r = await tick(deps(exec("x", false), baseGoal({ check: undefined })));
    expect(r).toMatchObject({ action: "cycle", ok: false });
    expect(store.listTasks(P).find((t) => t.id === id)).toMatchObject({ status: "open", claimOwner: null });
    const issue = store.listIssues({ project: P })[0];
    expect(issue).toMatchObject({ severity: "warn", evidence: "exploded" });
    expect(types()).toEqual(["claimed", "cycle_started", "progress", "unclaimed", "issue"]);
    expect(handoffMeta.at(-1)).toEqual({ from: "x", to: "human", summary: "x failed: flaky" });
    expect(handoffs.at(-1)).toBe("exploded");
  });

  test("success marks the task done and writes the packet", async () => {
    const id = store.createTask(P, "good");
    await tick(deps(exec("x"), baseGoal({ check: undefined })));
    expect(store.listTasks(P).find((t) => t.id === id)?.status).toBe("done");
    expect(handoffs[0]).toContain("## Goal");
    expect(handoffs[0]).toContain("good");
    expect(types()).toContain("done");
    // the run is closed with the agent's own result, so the active handoff is never the stale packet
    expect(handoffs).toHaveLength(2);
    expect(handoffMeta[1]).toEqual({ from: "x", to: "human", summary: "x finished: good" });
    expect(handoffs[1]).toBe("done it");
  });

  test("goal failing with no open task creates a follow-up task", async () => {
    const r = await tick(deps(exec("x"), baseGoal()));
    expect(r).toMatchObject({ action: "cycle", ok: true });
    expect(store.listTasks(P)[0]!.title).toBe("Advance goal: make it work");
  });

  test("crash recovery: expired claim is swept and a second executor resumes", async () => {
    const id = store.createTask(P, "long job");
    const ctrl = new AbortController();
    const hung = tick(deps(exec("first", true, () => new Promise<void>((res) => ctrl.signal.addEventListener("abort", () => res()))), baseGoal({ check: undefined, claimTtlS: 60 }), { signal: ctrl.signal }));
    await Bun.sleep(20);
    expect(store.listTasks(P)[0]!.status).toBe("claimed");
    now += 61_000;
    const second = await tick(deps(exec("second"), baseGoal({ check: undefined, claimTtlS: 60 }), { instance: "b" }));
    expect(second).toMatchObject({ action: "cycle", ok: true, taskId: id });
    expect(runs).toEqual([`first:${id}`, `second:${id}`]);
    expect(store.listIssues({ project: P }).some((i) => i.title === "Claim expired: long job")).toBe(true);
    expect(store.listTasks(P)[0]!.status).toBe("done");
    ctrl.abort();
    expect(await hung).toMatchObject({ action: "cycle", ok: false });
    expect(store.listTasks(P)[0]!.status).toBe("done");
  });

  test("a live claim by another agent yields busy", async () => {
    const id = store.createTask(P, "t");
    store.claimTask({ project: P, taskId: id, agent: "someone", ttlSeconds: 900 });
    expect(await tick(deps(exec("x"), baseGoal({ check: undefined })))).toEqual({ action: "busy", owner: "someone" });
    expect(runs).toEqual([]);
  });
});
