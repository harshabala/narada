import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import { spawn } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { importVault, parseDashboardFeed } from "./importer.ts";
import { ClaimConflictError, ClaimExpiredError, Store, closeStore } from "./store.ts";
import { createHandoff, initProject, logProgress } from "./vault.ts";

const tmp = (p: string) => fs.mkdtempSync(path.join(os.tmpdir(), p));

describe("store: events", () => {
  let dir: string;
  let store: Store;
  beforeEach(() => {
    dir = tmp("narada-store-");
    store = new Store(path.join(dir, "narada.db"));
  });
  afterEach(() => {
    store.close();
    fs.rmSync(dir, { recursive: true, force: true });
  });

  test("writes that differ only by case land in the existing project", () => {
    store.appendEvent({ project: "Narada", actor: "Grok", type: "progress", summary: "one" });
    store.appendEvent({ project: "Narada", actor: "Grok", type: "progress", summary: "two" });
    store.appendEvent({ project: "narada", actor: "Codex", type: "progress", summary: "three" });
    store.openIssue({ project: "NARADA", severity: "warn", title: "case" });
    store.createTask("narada", "a task");
    expect(store.db.query("SELECT DISTINCT project FROM events").all()).toEqual([{ project: "Narada" }]);
    expect(store.listIssues({ project: "Narada" })).toHaveLength(1);
    expect(store.listTasks("Narada")).toHaveLength(1);
  });

  test("a registered project's spelling wins over event history", () => {
    store.registerProject("Subsume", null);
    store.appendEvent({ project: "subsume", actor: "Grok", type: "progress", summary: "lowercase" });
    store.appendEvent({ project: "subsume", actor: "Grok", type: "progress", summary: "again" });
    expect(store.canonicalProject("SUBSUME")).toBe("Subsume");
    expect(store.registerProject("SUBSUME", null)).toBe(false);
    expect(store.canonicalProject("Other")).toBe("Other");
  });

  test("appends in order and filters by project and cursor", () => {
    store.appendEvent({ project: "A", actor: "Grok", type: "progress", summary: "one" });
    const two = store.appendEvent({ project: "B", actor: "Grok", type: "blocked", summary: "two" });
    store.appendEvent({ project: "A", actor: "Claude Code", type: "done", summary: "three" });
    expect(store.listEvents({ project: "A" }).map((e) => e.summary)).toEqual(["one", "three"]);
    expect(store.listEvents({ sinceId: two.id }).map((e) => e.summary)).toEqual(["three"]);
    expect(store.listEvents({ types: ["blocked"] })).toHaveLength(1);
  });

  test("client_event_id makes retries idempotent", () => {
    const a = store.appendEvent({ project: "A", actor: "x", type: "progress", clientEventId: "evt-1" });
    const b = store.appendEvent({ project: "A", actor: "x", type: "progress", clientEventId: "evt-1" });
    expect(a.deduped).toBe(false);
    expect(b).toEqual({ id: a.id, deduped: true });
    expect(store.listEvents()).toHaveLength(1);
  });

  test("rejects bad input", () => {
    expect(() => store.appendEvent({ project: 'x"; rm', actor: "a", type: "progress" })).toThrow(/Invalid project/);
    expect(() => store.appendEvent({ project: "A", actor: "a", type: "nope" as any })).toThrow(/Unknown event type/);
    expect(() => store.appendEvent({ project: "A", actor: "  ", type: "progress" })).toThrow(/actor/);
    expect(() => store.appendEvent({ project: "A", actor: "a", type: "progress", summary: "x".repeat(8001) })).toThrow(/too long/);
  });

  test("state survives a restart and passes integrity_check", () => {
    store.appendEvent({ project: "A", actor: "a", type: "progress", summary: "kept" });
    const t = store.createTask("A", "persist me");
    store.close();
    const again = new Store(path.join(dir, "narada.db"));
    expect(again.listEvents().map((e) => e.summary)).toEqual(["kept"]);
    expect(again.listTasks("A").map((x) => x.id)).toEqual([t]);
    expect(again.integrityCheck()).toBe("ok");
    again.close();
    store = new Store(path.join(dir, "narada.db"));
  });

  test("db file is owner-only", () => {
    expect(fs.statSync(path.join(dir, "narada.db")).mode & 0o077).toBe(0);
  });
});

describe("store: leases", () => {
  let dir: string;
  let store: Store;
  let now = Date.parse("2026-09-28T12:00:00Z");
  beforeEach(() => {
    dir = tmp("narada-lease-");
    store = new Store(path.join(dir, "narada.db"));
    now = Date.parse("2026-09-28T12:00:00Z");
    store.clock = () => now;
  });
  afterEach(() => {
    store.close();
    fs.rmSync(dir, { recursive: true, force: true });
  });

  test("a second agent cannot take a live claim; the owner can renew", () => {
    const t = store.createTask("P", "build it");
    const first = store.claimTask({ project: "P", taskId: t, agent: "Grok", ttlSeconds: 60 });
    expect(() => store.claimTask({ project: "P", taskId: t, agent: "Claude Code" })).toThrow(ClaimConflictError);
    const renewed = store.claimTask({ project: "P", taskId: t, agent: "Grok", ttlSeconds: 120 });
    expect(renewed.claimId).toBe(first.claimId);
    expect(renewed.expiresAt > first.expiresAt).toBe(true);
    expect(store.listEvents({ types: ["claimed"] })).toHaveLength(1);
  });

  test("an expired lease is reclaimable, leaves an audit trail, and raises one stale issue", () => {
    const t = store.createTask("P", "build it");
    const first = store.claimTask({ project: "P", taskId: t, agent: "Grok", ttlSeconds: 60 });
    now += 61_000;
    expect(() => store.heartbeat(first.claimId)).toThrow(ClaimExpiredError);
    const second = store.claimTask({ project: "P", taskId: t, agent: "Claude Code" });
    expect(second.claimId).not.toBe(first.claimId);
    const expired = store.listEvents({ types: ["unclaimed"] });
    expect(expired).toHaveLength(1);
    expect((expired[0]!.payload as any).reason).toBe("expired");
    expect(store.listIssues({ status: "open" }).filter((i) => i.title.startsWith("Claim expired"))).toHaveLength(1);
    store.sweepExpired();
    store.sweepExpired();
    expect(store.listIssues({ status: "open" })).toHaveLength(1);
  });

  test("heartbeat extends; release frees or completes; stale handle is recoverable", () => {
    const t = store.createTask("P", "build it");
    const c = store.claimTask({ project: "P", taskId: t, agent: "Grok", ttlSeconds: 60 });
    now += 30_000;
    const hb = store.heartbeat(c.claimId, 60);
    expect(hb.expiresAt > c.expiresAt).toBe(true);
    store.releaseClaim(c.claimId, { done: true });
    expect(store.listTasks("P")[0]!.status).toBe("done");
    expect(() => store.releaseClaim(c.claimId)).toThrow(ClaimExpiredError);
    expect(() => store.claimTask({ project: "P", taskId: t, agent: "Grok" })).toThrow(/already done/);
  });

  test("claiming a task from another project or an unknown task fails", () => {
    const t = store.createTask("P", "x");
    expect(() => store.claimTask({ project: "Q", taskId: t, agent: "a" })).toThrow(/does not exist/);
    expect(() => store.claimTask({ project: "P", taskId: "t_nope", agent: "a" })).toThrow(/does not exist/);
  });
});

describe("store: attention", () => {
  test("blocked clears on later progress; open warn/error issues are reported until closed", () => {
    const dir = tmp("narada-attn-");
    const store = new Store(path.join(dir, "narada.db"));
    store.appendEvent({ project: "P", actor: "a", type: "blocked", summary: "stuck" });
    expect(store.attention()).toEqual([{ project: "P", reasons: ["blocked"] }]);
    store.appendEvent({ project: "P", actor: "a", type: "progress", summary: "unstuck" });
    expect(store.attention()).toEqual([]);
    const id = store.openIssue({ project: "P", severity: "error", title: "tests red", actor: "a" });
    store.openIssue({ project: "P", severity: "info", title: "fyi", actor: "a" });
    expect(store.attention()).toEqual([{ project: "P", reasons: ["1 open error issue"] }]);
    store.closeIssue(id);
    expect(store.attention()).toEqual([]);
    store.close();
    fs.rmSync(dir, { recursive: true, force: true });
  });

  test("archiving a project clears it from attention()", () => {
    const dir = tmp("narada-attn-arch-");
    const store = new Store(path.join(dir, "narada.db"));
    store.appendEvent({ project: "Beta-2", actor: "agent", type: "blocked", summary: "stuck" });
    store.openIssue({ project: "Beta-2", severity: "error", title: "broken", actor: "agent" });
    expect(store.attention()).toHaveLength(1);
    expect(store.attention()[0]?.project).toBe("Beta-2");

    // Archive via meta key
    store.setMeta("archived:Beta-2", "1");
    expect(store.attention()).toEqual([]);
    store.close();
    fs.rmSync(dir, { recursive: true, force: true });
  });
});

describe("store: concurrent claimers in separate processes", () => {
  test("in 5 rounds of 6 simultaneous fresh-database claimers, exactly one wins each round and nobody crashes", async () => {
    const cli = path.join(import.meta.dir, "..", "cli.ts");
    for (let round = 0; round < 5; round++) {
      const home = tmp("narada-race-");
      // Pin the DB too: other test files leave NARADA_DB_PATH in process.env, which beats NARADA_HOME.
      const env = { ...process.env, NARADA_HOME: home, NARADA_DB_PATH: path.join(home, "narada.db"), NARADA_SKIP_VAULT_GIT: "1" };
      const run = (args: string[]) =>
        new Promise<{ code: number; out: string }>((resolve) => {
          const c = spawn("bun", ["run", cli, ...args], { env });
          let out = "";
          c.stdout.on("data", (d) => (out += d));
          c.stderr.on("data", (d) => (out += d));
          c.on("close", (code) => resolve({ code: code ?? -1, out }));
        });
      const task = (await run(["task", "add", "Race", "contested"])).out.trim();
      expect(task).toMatch(/^t_[0-9a-f]{8}$/);
      const results = await Promise.all(
        ["Grok", "Claude Code", "Codex", "Antigravity", "Cursor", "OpenCode"].map((agent) =>
          run(["claim", "Race", task, "--agent", agent]),
        ),
      );
      const unexpected = results.filter((r) => r.code !== 0 && r.code !== 2).map((r) => `exit ${r.code}: ${r.out.trim()}`);
      expect(unexpected).toEqual([]);
      expect(results.filter((r) => r.code === 0)).toHaveLength(1);
      expect(results.filter((r) => r.code === 2).every((r) => r.out.includes("claim_conflict"))).toBe(true);
      const events = (await run(["events", "Race"])).out;
      expect(events.split("\n").filter((l) => l.includes("\tclaimed\t"))).toHaveLength(1);
      fs.rmSync(home, { recursive: true, force: true });
    }
  });
});

describe("dual-write from vault operations", () => {
  let home: string;
  let vault: string;
  beforeEach(() => {
    home = tmp("narada-dw-home-");
    vault = tmp("narada-dw-vault-");
    process.env.NARADA_DB_PATH = path.join(home, "narada.db");
    process.env.NARADA_SKIP_VAULT_GIT = "1";
  });
  afterEach(() => {
    closeStore();
    delete process.env.NARADA_DB_PATH;
    delete process.env.NARADA_SKIP_VAULT_GIT;
    fs.rmSync(home, { recursive: true, force: true });
    fs.rmSync(vault, { recursive: true, force: true });
  });

  test("init, progress, and handoff append typed events", () => {
    initProject({ projectName: "Dual", goal: "g", vaultPath: vault });
    logProgress({ projectName: "Dual", agentName: "grok", status: "blocked", milestoneOrTask: "need key", vaultPath: vault });
    logProgress({ projectName: "Dual", agentName: "grok", status: "in_progress", milestoneOrTask: "got key", vaultPath: vault });
    logProgress({ projectName: "Dual", agentName: "grok", status: "completed", milestoneOrTask: "shipped", vaultPath: vault });
    createHandoff({ projectName: "Dual", fromAgent: "grok", toAgent: "claude", summary: "over to you", vaultPath: vault });
    const s = new Store(process.env.NARADA_DB_PATH!);
    expect(s.listEvents({ project: "Dual" }).map((e) => `${e.type}:${e.actor}`)).toEqual([
      "cycle_started:PM",
      "blocked:Grok",
      "progress:Grok",
      "done:Grok",
      "handoff:Grok",
    ]);
    s.close();
  });

  test("in markdown mode a store failure never breaks the markdown write", () => {
    process.env.NARADA_PROJECTION = "markdown";
    process.env.NARADA_DB_PATH = "/dev/null/not-a-dir/narada.db";
    initProject({ projectName: "Safe", goal: "g", vaultPath: vault });
    logProgress({ projectName: "Safe", agentName: "grok", status: "in_progress", milestoneOrTask: "still writes", vaultPath: vault });
    const dash = fs.readFileSync(path.join(vault, "My Projects", "Safe", "01-Dashboard.md"), "utf-8");
    expect(dash).toContain("still writes");
    delete process.env.NARADA_PROJECTION;
  });

  test("in store mode (the default) a store failure is loud: the store is the source of truth", () => {
    process.env.NARADA_DB_PATH = "/dev/null/not-a-dir/narada.db";
    expect(() => initProject({ projectName: "Loud", goal: "g", vaultPath: vault })).toThrow();
  });
});

describe("importer", () => {
  let home: string;
  let vault: string;
  beforeEach(() => {
    home = tmp("narada-imp-home-");
    vault = tmp("narada-imp-vault-");
    process.env.NARADA_DB_PATH = path.join(home, "narada.db");
    process.env.NARADA_SKIP_VAULT_GIT = "1";
    process.env.NARADA_SKIP_STORE = "1";
  });
  afterEach(() => {
    closeStore();
    delete process.env.NARADA_DB_PATH;
    delete process.env.NARADA_SKIP_VAULT_GIT;
    delete process.env.NARADA_SKIP_STORE;
    fs.rmSync(home, { recursive: true, force: true });
    fs.rmSync(vault, { recursive: true, force: true });
  });

  test("imports existing dashboard history once, idempotently, without touching markdown", () => {
    initProject({ projectName: "Old", goal: "g", vaultPath: vault });
    logProgress({ projectName: "Old", agentName: "claude", status: "blocked", milestoneOrTask: "was blocked", vaultPath: vault });
    createHandoff({ projectName: "Old", fromAgent: "claude", toAgent: "grok", summary: "handing over", vaultPath: vault });
    const dash = path.join(vault, "My Projects", "Old", "01-Dashboard.md");
    const before = fs.readFileSync(dash, "utf-8");

    const dry = importVault({ vaultPath: vault, dryRun: true });
    expect(dry.parsed).toBe(4); // init entry, blocked, handoff, plus the archived init-template handoff block
    expect(new Store(process.env.NARADA_DB_PATH!).listEvents()).toHaveLength(0);

    const first = importVault({ vaultPath: vault });
    expect(first).toMatchObject({ parsed: 4, inserted: 4, deduped: 0 });
    const second = importVault({ vaultPath: vault });
    expect(second).toMatchObject({ parsed: 4, inserted: 0, deduped: 4 });
    expect(fs.readFileSync(dash, "utf-8")).toBe(before);

    const s = new Store(process.env.NARADA_DB_PATH!);
    expect(s.listEvents({ project: "Old" }).map((e) => e.type).sort()).toEqual(["blocked", "cycle_started", "handoff", "handoff"]);
    s.close();
  });

  test("parses both current and legacy feed entries", () => {
    const md = [
      "*(Newest updates are logged at the top)*",
      "### [2026-09-22 22:13] - 🤝 Handoff from Claude Code to Next Agent / Anyone",
      "- **Milestone/Task:** did things",
      "### [2026-09-22 22:13] - PM (planning)",
      "- **Milestone/Task:** Project Initialized",
      "- **PM Summary:** ready",
      "### not a feed entry",
    ].join("\n");
    const rows = parseDashboardFeed(md);
    expect(rows.map((r) => [r.type, r.actor, r.summary])).toEqual([
      ["handoff", "Claude Code", "did things"],
      ["progress", "PM", "Project Initialized"],
    ]);
  });
});
