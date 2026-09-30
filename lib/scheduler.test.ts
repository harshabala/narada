import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { writeProjectToml } from "./project.ts";
import { runSchedulerTick, startSchedulerLoop } from "./scheduler.ts";
import { Store } from "./store.ts";

let tmpDir: string;
let store: Store;
let now: number;

function makeRepo(name: string, supervisor?: { autostart?: boolean; max_cycles?: number; max_minutes?: number; claim_ttl_s?: number }): string {
  const root = path.join(tmpDir, name);
  fs.mkdirSync(root, { recursive: true });
  writeProjectToml(root, {
    id: name,
    name,
    goal: { description: `Goal for ${name}` },
    supervisor,
  });
  store.registerProject(name, root);
  return root;
}

beforeEach(() => {
  tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-sched-"));
  now = Date.parse("2026-09-30T00:00:00Z");
  store = new Store(path.join(tmpDir, "narada.db"));
  store.clock = () => now;
});

afterEach(() => {
  store.close();
  fs.rmSync(tmpDir, { recursive: true, force: true });
});

describe("runSchedulerTick", () => {
  test("only runs projects where supervisor.autostart === true", async () => {
    makeRepo("proj-off-default");
    makeRepo("proj-off-explicit", { autostart: false });
    const rootOn = makeRepo("proj-on", { autostart: true });

    const called: Array<{ root: string; id: string }> = [];
    const res = await runSchedulerTick({
      store,
      runProjectOnce: async (projectRoot, projectId) => {
        called.push({ root: projectRoot, id: projectId });
        return { project: projectId, root: projectRoot, action: "ran", ok: true };
      },
    });

    expect(called).toEqual([{ root: rootOn, id: "proj-on" }]);
    expect(res.ran).toEqual(["proj-on"]);
    expect(res.skipped.map((s) => `${s.project}:${s.reason}`).sort()).toEqual([
      "proj-off-default:autostart_disabled",
      "proj-off-explicit:autostart_disabled",
    ]);
  });

  test("skips projects in blocked or needs_review state", async () => {
    makeRepo("proj-blocked", { autostart: true });
    makeRepo("proj-review", { autostart: true });
    makeRepo("proj-ready", { autostart: true });

    store.appendEvent({ project: "proj-blocked", actor: "agent", type: "blocked", summary: "missing credentials" });
    store.appendEvent({ project: "proj-review", actor: "agent", type: "needs_review", summary: "awaiting human sign-off" });

    const ran: string[] = [];
    const res = await runSchedulerTick({
      store,
      runProjectOnce: async (root, id) => {
        ran.push(id);
        return { project: id, root, action: "ran", ok: true };
      },
    });

    expect(ran).toEqual(["proj-ready"]);
    expect(res.skipped.find((s) => s.project === "proj-blocked")?.reason).toBe("blocked");
    expect(res.skipped.find((s) => s.project === "proj-review")?.reason).toBe("needs_review");
  });

  test("skips projects with active non-expired lease, but sweeps and runs expired lease", async () => {
    makeRepo("proj-live", { autostart: true, claim_ttl_s: 300 });
    makeRepo("proj-expired", { autostart: true, claim_ttl_s: 60 });

    const t1 = store.createTask("proj-live", "live task");
    store.claimTask({ project: "proj-live", taskId: t1, agent: "worker-1", ttlSeconds: 300 });

    const t2 = store.createTask("proj-expired", "stale task");
    store.claimTask({ project: "proj-expired", taskId: t2, agent: "worker-2", ttlSeconds: 60 });

    // Advance clock by 90s so proj-expired lease is expired while proj-live lease is still valid
    now += 90_000;

    const ran: string[] = [];
    const res = await runSchedulerTick({
      store,
      runProjectOnce: async (root, id) => {
        ran.push(id);
        return { project: id, root, action: "ran", ok: true };
      },
    });

    expect(ran).toEqual(["proj-expired"]);
    expect(res.skipped).toEqual([
      {
        project: "proj-live",
        root: path.join(tmpDir, "proj-live"),
        reason: "active_lease",
      },
    ]);
    expect(store.listTasks("proj-expired")[0]?.status).toBe("open");
  });

  test("respects max_cycles and max_minutes caps", async () => {
    makeRepo("proj-cycles", { autostart: true, max_cycles: 2 });
    makeRepo("proj-minutes", { autostart: true, max_minutes: 5 });

    store.appendEvent({ project: "proj-cycles", actor: "supervisor:fake:1", type: "cycle_started", summary: "c1" });
    store.appendEvent({ project: "proj-cycles", actor: "supervisor:fake:1", type: "cycle_started", summary: "c2" });

    now += 6 * 60_000;

    const ran: string[] = [];
    const res = await runSchedulerTick({
      store,
      runProjectOnce: async (root, id) => {
        ran.push(id);
        return { project: id, root, action: "ran", ok: true };
      },
    });

    expect(ran).toEqual([]);
    expect(res.skipped.find((s) => s.project === "proj-cycles")?.reason).toBe("max_cycles (2) reached");
    expect(res.skipped.find((s) => s.project === "proj-minutes")?.reason).toBe("max_minutes (5) reached");
    expect(store.listIssues({ project: "proj-cycles" })[0]?.title).toContain("max_cycles (2) reached");
    expect(store.listIssues({ project: "proj-minutes" })[0]?.title).toContain("max_minutes (5) reached");
  });

  test("default supervisor execution runs one cycle per tick", async () => {
    makeRepo("proj-auto", { autostart: true, max_cycles: 5 });
    store.createTask("proj-auto", "task one");
    store.createTask("proj-auto", "task two");

    const res1 = await runSchedulerTick({ store, executor: "fake" });
    expect(res1.ran).toEqual(["proj-auto"]);
    expect(res1.results[0]?.action).toBe("cycle");
    expect(store.listTasks("proj-auto").map((t) => t.status)).toEqual(["done", "open"]);

    const res2 = await runSchedulerTick({ store, executor: "fake" });
    expect(res2.ran).toEqual(["proj-auto"]);
    expect(store.listTasks("proj-auto").map((t) => t.status)).toEqual(["done", "done"]);
  });

  test("startSchedulerLoop ticks periodically and stops cleanly", async () => {
    makeRepo("proj-loop", { autostart: true });
    let ticks = 0;
    const loop = startSchedulerLoop(60, {
      store,
      runProjectOnce: async (root, id) => {
        ticks++;
        return { project: id, root, action: "ran", ok: true };
      },
    });

    await Bun.sleep(160);
    loop.stop();
    const afterStop = ticks;
    expect(afterStop).toBeGreaterThanOrEqual(2);
    await Bun.sleep(100);
    expect(ticks).toBe(afterStop);
  });
});
