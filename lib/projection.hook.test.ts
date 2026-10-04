import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import { spawn } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { GENERATED_MARKER, ISSUES_FILE, projectProject, projectionTestHooks } from "./projection.ts";
import { closeStore, openStore } from "./store.ts";
import { initProject, listProjects, logProgress } from "./vault.ts";
import { parseDashboard } from "./importer.ts";

const KEYS = ["NARADA_PROJECTION", "NARADA_DB_PATH", "NARADA_SKIP_VAULT_GIT", "NARADA_SKIP_STORE", "OBSIDIAN_VAULT_PATH", "NARADA_HOME"];
const saved: Record<string, string | undefined> = {};
let vault: string;
let projects: string;
let db: string;

beforeEach(() => {
  for (const k of KEYS) saved[k] = process.env[k];
  delete process.env.NARADA_PROJECTION;
  delete process.env.NARADA_SKIP_STORE;
  process.env.NARADA_SKIP_VAULT_GIT = "1";
  vault = fs.mkdtempSync(path.join(os.tmpdir(), "narada-hook-vault-"));
  projects = path.join(vault, "My Projects");
  process.env.OBSIDIAN_VAULT_PATH = vault;
  db = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "narada-hook-db-")), "narada.db");
  process.env.NARADA_DB_PATH = db;
  closeStore();
});
afterEach(() => {
  projectionTestHooks.beforeWrite = undefined;
  closeStore();
  for (const [k, v] of Object.entries(saved)) {
    if (v === undefined) delete process.env[k];
    else process.env[k] = v;
  }
});

const read = (project: string, file: string) => fs.readFileSync(path.join(projects, project, file), "utf-8");
const dir = (project: string) => path.join(projects, project);

describe("every append path projects (store-level hook)", () => {
  beforeEach(() => {
    initProject({ projectName: "Hook", goal: "g", vaultPath: vault });
  });

  test("direct appendEvent (narada log, ingest, supervisor)", () => {
    openStore().appendEvent({ project: "Hook", actor: "Grok", type: "blocked", summary: "direct append", payload: { blockers: "stuck" } });
    expect(read("Hook", "01-Dashboard.md")).toContain("direct append");
    expect(listProjects(vault)[0]).toMatchObject({ status: "blocked", lastAgent: "Grok" });
  });

  test("claim, unclaim and issue changes", () => {
    const s = openStore();
    const task = s.createTask("Hook", "do a thing");
    const claim = s.claimTask({ project: "Hook", taskId: task, agent: "Codex" });
    s.releaseClaim(claim.claimId, { actor: "Codex" });
    const id = s.openIssue({ project: "Hook", severity: "warn", title: "something odd", actor: "Codex" });
    expect(read("Hook", ISSUES_FILE)).toContain("something odd");
    expect(read("Hook", ISSUES_FILE)).toContain(`#${id}`);
    s.closeIssue(id);
    const issues = read("Hook", ISSUES_FILE);
    expect(issues.split("## Closed")[1]).toContain("something odd");
    expect(issues).toContain("open: 0");
  });

  test("a claimed-task event through the claim path", () => {
    const s = openStore();
    const task = s.createTask("Hook", "t");
    const claim = s.claimTask({ project: "Hook", taskId: task, agent: "Codex" });
    s.postEventWithClaim(claim.claimId, { project: "Hook", actor: "Codex", type: "needs_review", summary: "claimed progress" });
    expect(read("Hook", "01-Dashboard.md")).toContain("claimed progress");
    expect(listProjects(vault)[0]!.status).toBe("needs_review");
  });

  test("a scratch Store on another file never writes into the live vault", async () => {
    const { Store } = await import("./store.ts");
    const other = new Store(path.join(fs.mkdtempSync(path.join(os.tmpdir(), "narada-hook-other-")), "x.db"));
    other.appendEvent({ project: "Hook", actor: "Grok", type: "progress", summary: "should not project" });
    other.close();
    expect(read("Hook", "01-Dashboard.md")).not.toContain("should not project");
  });

  test("markdown mode does not project from the hook", () => {
    process.env.NARADA_PROJECTION = "markdown";
    openStore().appendEvent({ project: "Hook", actor: "Grok", type: "progress", summary: "markdown mode append" });
    expect(read("Hook", "01-Dashboard.md")).not.toContain("markdown mode append");
  });
});

describe("projection never fails the append", () => {
  test("a projection error becomes a stderr line and an info issue; the event is kept", () => {
    initProject({ projectName: "Broken", goal: "g", vaultPath: vault });
    fs.rmSync(path.join(dir("Broken"), "01-Dashboard.md"));
    fs.mkdirSync(path.join(dir("Broken"), "01-Dashboard.md")); // a directory where the file should be: every write fails
    const errs: string[] = [];
    const orig = console.error;
    console.error = (...a: unknown[]) => void errs.push(a.join(" "));
    let res: { id: number };
    try {
      res = openStore().appendEvent({ project: "Broken", actor: "Grok", type: "progress", summary: "still recorded" });
    } finally {
      console.error = orig;
    }
    expect(res.id).toBeGreaterThan(0);
    expect(openStore().listEvents({ project: "Broken" }).map((e) => e.summary)).toContain("still recorded");
    expect(errs.join("\n")).toMatch(/projecting Broken failed/);
    expect(errs).toHaveLength(1);
    const issues = openStore().listIssues({ project: "Broken" }).filter((i) => i.title.startsWith("Projection failed"));
    expect(issues).toHaveLength(1);
    expect(issues[0]!.severity).toBe("info");
    // fixing the cause and rebuilding recovers
    fs.rmSync(path.join(dir("Broken"), "01-Dashboard.md"), { recursive: true });
    projectProject("Broken", vault);
    expect(read("Broken", "01-Dashboard.md")).toContain("still recorded");
    expect(openStore().listIssues({ project: "Broken", status: "open" }).filter((i) => i.title.startsWith("Projection failed"))).toEqual([]);
    expect(read("Broken", ISSUES_FILE)).toContain("Projection failed");
  });

  test("an EPERM/EACCES projection error opens a warn issue with clear repair guidance", () => {
    initProject({ projectName: "PermBlocked", goal: "g", vaultPath: vault });
    const pDir = dir("PermBlocked");
    // Make directory read-only so write fails with EACCES / EPERM
    fs.chmodSync(pDir, 0o555);
    try {
      openStore().appendEvent({ project: "PermBlocked", actor: "Daemon", type: "progress", summary: "daemon write" });
      const issues = openStore().listIssues({ project: "PermBlocked" });
      const permIssue = issues.find((i) => i.title.includes("Projection") || i.title.includes("cannot write"));
      expect(permIssue).toBeDefined();
      expect(permIssue!.severity).toBe("warn");
      expect(permIssue!.evidence).toContain("Full Disk Access");
    } finally {
      fs.chmodSync(pDir, 0o755);
    }
  });
});

describe("concurrent writers", () => {
  test("200 events from 5 processes give correct files and no torn or interleaved writes", async () => {
    initProject({ projectName: "Burst", goal: "burst goal", vaultPath: vault });
    const worker = path.join(import.meta.dir, "projection.worker.ts");
    const env = { ...process.env, NARADA_DB_PATH: db, OBSIDIAN_VAULT_PATH: vault, NARADA_SKIP_VAULT_GIT: "1", TZ: process.env.TZ ?? "UTC", NARADA_HOME: process.env.NARADA_HOME ?? os.tmpdir() };
    delete (env as any).NARADA_PROJECTION;
    const runs = ["a", "b", "c", "d", "e"].map(
      (tag) =>
        new Promise<{ code: number | null; err: string }>((resolve) => {
          const p = spawn("bun", ["run", worker, "Burst", tag, "40"], { env, stdio: ["ignore", "ignore", "pipe"] });
          let err = "";
          p.stderr.on("data", (d) => (err += d));
          p.on("close", (code) => resolve({ code, err }));
        }),
    );
    const results = await Promise.all(runs);
    expect(results.map((r) => r.code)).toEqual([0, 0, 0, 0, 0]);
    expect(results.map((r) => r.err).join("")).toBe("");

    const dash = read("Burst", "01-Dashboard.md");
    expect(dash.startsWith("---\ntype: project-dashboard")).toBe(true);
    expect(dash).toContain(GENERATED_MARKER);
    const entries = parseDashboard(dash).entries;
    expect(entries).toHaveLength(201); // 200 events + the init entry
    const summaries = entries.map((e) => e.milestone);
    for (const tag of ["a", "b", "c", "d", "e"]) for (let i = 0; i < 40; i++) expect(summaries.filter((s) => s === `${tag}-event-${i}`)).toHaveLength(1);
    // each entry is whole: every one has the full field set, none interleaved with another
    for (const e of entries) {
      expect(e.raw.split("\n").filter((l) => l.startsWith("### [")).length).toBe(1);
      expect(e.raw).toContain("**Blockers / Risks:**");
    }
    expect(fs.readdirSync(dir("Burst")).filter((f) => f.endsWith(".tmp") || f.includes(".bak-") || f === ".narada.lock")).toEqual([]);
    // the files equal what a clean re-projection of the same store produces, and nothing was flagged as hand-edited
    expect(projectProject("Burst", vault).written).toEqual([]);
    expect(openStore().listIssues({ project: "Burst" })).toEqual([]);
  }, 60_000);
});

describe("hand-edit safety", () => {
  test("hand-edit then rebuild: backup + info issue, then regenerated", () => {
    initProject({ projectName: "Edit", goal: "g", vaultPath: vault });
    const dash = path.join(dir("Edit"), "01-Dashboard.md");
    fs.appendFileSync(dash, "\nMY HAND NOTES\n");
    const { written } = projectProject("Edit", vault);
    expect(written).toContain("01-Dashboard.md");
    const bak = fs.readdirSync(dir("Edit")).filter((f) => f.startsWith("01-Dashboard.md.bak-"));
    expect(bak).toHaveLength(1);
    expect(fs.readFileSync(path.join(dir("Edit"), bak[0]!), "utf-8")).toContain("MY HAND NOTES");
    expect(fs.readFileSync(dash, "utf-8")).not.toContain("MY HAND NOTES");
    expect(openStore().listIssues({ project: "Edit" }).some((i) => i.severity === "info" && i.title.includes("Hand-edited 01-Dashboard.md"))).toBe(true);
  });

  test("an edit that lands while projecting is backed up, not silently overwritten", () => {
    initProject({ projectName: "Race", goal: "g", vaultPath: vault });
    const dash = path.join(dir("Race"), "01-Dashboard.md");
    let fired = 0;
    projectionTestHooks.beforeWrite = (file, target) => {
      if (file === "01-Dashboard.md" && fired++ === 0) fs.appendFileSync(target, "\nEDIT DURING PROJECTION\n");
    };
    logProgress({ projectName: "Race", agentName: "codex", milestoneOrTask: "trigger", vaultPath: vault });
    projectionTestHooks.beforeWrite = undefined;
    expect(fired).toBeGreaterThan(0);
    const bak = fs.readdirSync(dir("Race")).filter((f) => f.startsWith("01-Dashboard.md.bak-"));
    expect(bak).toHaveLength(1);
    expect(fs.readFileSync(path.join(dir("Race"), bak[0]!), "utf-8")).toContain("EDIT DURING PROJECTION");
    expect(fs.readFileSync(dash, "utf-8")).toContain("trigger");
    expect(fs.readFileSync(dash, "utf-8")).not.toContain("EDIT DURING PROJECTION");
  });

  test("files narada does not generate are never touched; edits inside generated files are not merged (documented limitation)", () => {
    initProject({ projectName: "Own", goal: "g", vaultPath: vault });
    const notes = path.join(dir("Own"), "notes.md");
    fs.writeFileSync(notes, "# my notes\n");
    fs.writeFileSync(path.join(dir("Own"), "00-PRD.md"), "# my prd\n");
    logProgress({ projectName: "Own", agentName: "codex", milestoneOrTask: "x", vaultPath: vault });
    expect(fs.readFileSync(notes, "utf-8")).toBe("# my notes\n");
    expect(fs.readFileSync(path.join(dir("Own"), "00-PRD.md"), "utf-8")).toBe("# my prd\n");
  });
});
