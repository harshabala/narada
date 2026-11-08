import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { spawn, type ChildProcess } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

const ROOT = path.resolve(import.meta.dir, "..");
const PORT = 4622;
const BASE = `http://127.0.0.1:${PORT}`;
const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-hub-home-"));
const vault = fs.mkdtempSync(path.join(os.tmpdir(), "narada-hub-vault-"));
const dbPath = path.join(home, "narada.db");
const env = { ...process.env, NARADA_HOME: home, OBSIDIAN_VAULT_PATH: vault, NARADA_SKIP_VAULT_GIT: "1", PORT: String(PORT) } as Record<string, string>;
delete env.NARADA_DB_PATH;

const { Store } = await import("./store.ts");
const { getBridgeToken } = await import("./security.ts");
process.env.NARADA_HOME = home;
const token = getBridgeToken();
const auth = { Authorization: `Bearer ${token}` };

let bridge: ChildProcess;
let taskId = "";
beforeAll(async () => {
  const store = new Store(dbPath);
  taskId = store.createTask("hub-a", "first task");
  store.createTask("hub-b", "other project task");
  store.claimTask({ project: "hub-a", taskId, agent: "Grok", ttlSeconds: 600 });
  store.openIssue({ project: "hub-a", severity: "warn", title: "flaky", actor: "Grok" });
  const closed = store.openIssue({ project: "hub-a", severity: "error", title: "old", actor: "Grok" });
  store.closeIssue(closed);
  store.openIssue({ project: "hub-b", severity: "info", title: "elsewhere", actor: "Grok" });
  const row = { transport: "stdio", actor: "codex", durationMs: 3, bytesIn: 10, bytesOut: 20 };
  store.appendAudit({ ...row, ts: "2026-10-17T00:00:00Z", tool: "narada_claim", project: "hub-a", ok: true, errorCode: null });
  store.appendAudit({ ...row, ts: "2026-10-17T00:00:01Z", tool: "narada_heartbeat", project: "hub-a", ok: false, errorCode: "tool_error" });
  store.appendAudit({ ...row, ts: "2026-10-17T00:00:02Z", tool: "narada_post_event", project: "hub-b", ok: true, errorCode: null });
  store.close();
  bridge = spawn("bun", ["run", "http-server.ts"], { cwd: ROOT, env, stdio: "ignore" });
  for (let i = 0; i < 100; i++) {
    try {
      if ((await fetch(`${BASE}/health`)).ok) return;
    } catch {}
    await Bun.sleep(50);
  }
  throw new Error("bridge did not start");
});
afterAll(() => {
  bridge?.kill();
});

describe("GET /api/audit", () => {
  test("requires the bearer token", async () => {
    expect((await fetch(`${BASE}/api/audit`)).status).toBe(401);
  });
  test("is scoped to a project (case-insensitively) and newest first", async () => {
    const res = await fetch(`${BASE}/api/audit?project=HUB-A`, { headers: auth });
    const { entries } = (await res.json()) as { entries: any[] };
    const ours = entries.filter((e) => e.tool.startsWith("narada_"));
    expect(ours.map((e) => e.tool)).toEqual(["narada_heartbeat", "narada_claim"]);
    expect(ours[0]).toMatchObject({ ok: false, errorCode: "tool_error", actor: "codex" });
  });
  test("rejects bad parameters", async () => {
    expect((await fetch(`${BASE}/api/audit?limit=0`, { headers: auth })).status).toBe(400);
    expect((await fetch(`${BASE}/api/audit?project=../x`, { headers: auth })).status).toBe(400);
  });
});

describe("GET /api/tasks", () => {
  test("requires the bearer token", async () => {
    expect((await fetch(`${BASE}/api/tasks?project=hub-a`)).status).toBe(401);
  });
  test("lists tasks with claim fields for one project", async () => {
    const res = await fetch(`${BASE}/api/tasks?project=hub-a`, { headers: auth });
    expect(res.status).toBe(200);
    const body: any = await res.json();
    expect(body.tasks).toHaveLength(1);
    expect(body.tasks[0]).toMatchObject({ id: taskId, project: "hub-a", title: "first task", status: "claimed", claimOwner: "Grok" });
    expect(typeof body.tasks[0].claimUntil).toBe("string");
  });
  test("rejects missing or invalid project", async () => {
    expect((await fetch(`${BASE}/api/tasks`, { headers: auth })).status).toBe(400);
    expect((await fetch(`${BASE}/api/tasks?project=${encodeURIComponent('x"; rm')}`, { headers: auth })).status).toBe(400);
  });
});

describe("GET /api/issues", () => {
  test("requires the bearer token", async () => {
    expect((await fetch(`${BASE}/api/issues`)).status).toBe(401);
  });
  test("lists all issues, or filters by project and status", async () => {
    const all: any = await (await fetch(`${BASE}/api/issues`, { headers: auth })).json();
    expect(all.issues).toHaveLength(3);
    const open: any = await (await fetch(`${BASE}/api/issues?project=hub-a&status=open`, { headers: auth })).json();
    expect(open.issues.map((i: any) => i.title)).toEqual(["flaky"]);
    const closed: any = await (await fetch(`${BASE}/api/issues?project=hub-a&status=closed`, { headers: auth })).json();
    expect(closed.issues.map((i: any) => i.title)).toEqual(["old"]);
    expect(open.issues[0]).toMatchObject({ project: "hub-a", severity: "warn", status: "open" });
  });
  test("rejects a bad project or status", async () => {
    expect((await fetch(`${BASE}/api/issues?project=${encodeURIComponent("../x")}`, { headers: auth })).status).toBe(400);
    expect((await fetch(`${BASE}/api/issues?status=weird`, { headers: auth })).status).toBe(400);
  });
});

describe("POST /api/tasks & /api/tasks/complete", () => {
  test("creates a task and marks it done", async () => {
    const createRes = await fetch(`${BASE}/api/tasks`, {
      method: "POST",
      headers: { ...auth, "Content-Type": "application/json" },
      body: JSON.stringify({ project: "hub-a", title: "New inline task" }),
    });
    expect(createRes.status).toBe(200);
    const createBody: any = await createRes.json();
    expect(createBody.ok).toBe(true);
    expect(typeof createBody.taskId).toBe("string");

    const completeRes = await fetch(`${BASE}/api/tasks/complete`, {
      method: "POST",
      headers: { ...auth, "Content-Type": "application/json" },
      body: JSON.stringify({ project: "hub-a", taskId: createBody.taskId }),
    });
    expect(completeRes.status).toBe(200);
    const completeBody: any = await completeRes.json();
    expect(completeBody.ok).toBe(true);

    const listRes = await fetch(`${BASE}/api/tasks?project=hub-a`, { headers: auth });
    const listBody: any = await listRes.json();
    const found = listBody.tasks.find((t: any) => t.id === createBody.taskId);
    expect(found).toBeDefined();
    expect(found.status).toBe("done");
  });
});

describe("GET & POST /api/goal", () => {
  test("sets goal check and runs check", async () => {
    const projDir = path.join(home, "my-repo");
    fs.mkdirSync(path.join(projDir, ".narada"), { recursive: true });
    fs.writeFileSync(path.join(projDir, ".narada", "project.toml"), `id = "hub-goal-proj"\nname = "Hub Goal"\n`);
    const store = new Store(dbPath);
    store.registerProject("hub-goal-proj", projDir);
    store.close();

    const setRes = await fetch(`${BASE}/api/goal`, {
      method: "POST",
      headers: { ...auth, "Content-Type": "application/json" },
      body: JSON.stringify({ project: "hub-goal-proj", check: "echo PASS", description: "All tests pass", runNow: true }),
    });
    expect(setRes.status).toBe(200);
    const setBody: any = await setRes.json();
    expect(setBody.ok).toBe(true);
    expect(setBody.goal.check).toBe("echo PASS");
    expect(setBody.checkResult.passed).toBe(true);

    const getRes = await fetch(`${BASE}/api/goal?project=hub-goal-proj`, { headers: auth });
    expect(getRes.status).toBe(200);
    const getBody: any = await getRes.json();
    expect(getBody.ok).toBe(true);
    expect(getBody.goal.check).toBe("echo PASS");
  });
});

describe("GET /api/project/config & POST /api/project/supervisor", () => {
  test("requires bearer token and validates project param", async () => {
    expect((await fetch(`${BASE}/api/project/config`)).status).toBe(401);
    expect((await fetch(`${BASE}/api/project/config?project=`, { headers: auth })).status).toBe(400);
    expect((await fetch(`${BASE}/api/project/config?project=invalid/name`, { headers: auth })).status).toBe(400);

    const postNoAuth = await fetch(`${BASE}/api/project/supervisor`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ project: "hub-goal-proj" }),
    });
    expect(postNoAuth.status).toBe(401);

    const postBadProj = await fetch(`${BASE}/api/project/supervisor`, {
      method: "POST",
      headers: { ...auth, "Content-Type": "application/json" },
      body: JSON.stringify({ project: "invalid/name" }),
    });
    expect(postBadProj.status).toBe(400);
  });

  test("reads config and updates supervisor parameters", async () => {
    // Initial read for registered project hub-goal-proj
    const getInitial = await fetch(`${BASE}/api/project/config?project=hub-goal-proj`, { headers: auth });
    expect(getInitial.status).toBe(200);
    const initBody: any = await getInitial.json();
    expect(initBody.ok).toBe(true);
    expect(initBody.project).toBe("hub-goal-proj");
    expect(initBody.rootPath).toBeDefined();
    expect(initBody.supervisor.autostart).toBe(false);
    expect(initBody.supervisor.max_cycles).toBe(20);

    // Update supervisor config: enable autostart, set executor to claude, max_cycles to 50
    const postRes = await fetch(`${BASE}/api/project/supervisor`, {
      method: "POST",
      headers: { ...auth, "Content-Type": "application/json" },
      body: JSON.stringify({
        project: "hub-goal-proj",
        autostart: true,
        executor: "claude",
        max_cycles: 50,
      }),
    });
    expect(postRes.status).toBe(200);
    const postBody: any = await postRes.json();
    expect(postBody.ok).toBe(true);
    expect(postBody.supervisor.autostart).toBe(true);
    expect(postBody.supervisor.executor).toBe("claude");
    expect(postBody.supervisor.max_cycles).toBe(50);
    // Unchanged fields preserved
    expect(postBody.supervisor.max_minutes).toBe(240);
    expect(postBody.supervisor.claim_ttl_s).toBe(900);

    // Verify GET /api/project/config reflects the update
    const getUpdated = await fetch(`${BASE}/api/project/config?project=hub-goal-proj`, { headers: auth });
    expect(getUpdated.status).toBe(200);
    const updatedBody: any = await getUpdated.json();
    expect(updatedBody.supervisor.autostart).toBe(true);
    expect(updatedBody.supervisor.executor).toBe("claude");
    expect(updatedBody.supervisor.max_cycles).toBe(50);
  });
});

