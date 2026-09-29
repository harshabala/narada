import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { importVault, parseDashboardFeed } from "./importer.ts";
import { GENERATED_MARKER, ISSUES_FILE, knownProjects, projectProject, projectionMode, renderIssues } from "./projection.ts";
import { closeStore, openStore } from "./store.ts";
import { createHandoff, getLatestHandoff, initProject, listProjects, logProgress } from "./vault.ts";

const NAMES = ["Alpha", "Beta-2", "Gamma Project"];
const saved: Record<string, string | undefined> = {};
let vault: string;

function useEnv(mode: "store" | "markdown") {
  process.env.NARADA_PROJECTION = mode;
  process.env.NARADA_DB_PATH = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "narada-proj-db-")), "narada.db");
  process.env.NARADA_SKIP_VAULT_GIT = "1";
  vault = fs.mkdtempSync(path.join(os.tmpdir(), "narada-proj-vault-"));
}

beforeEach(() => {
  for (const k of ["NARADA_PROJECTION", "NARADA_DB_PATH", "NARADA_SKIP_VAULT_GIT", "NARADA_SKIP_STORE"]) saved[k] = process.env[k];
  delete process.env.NARADA_SKIP_STORE;
  closeStore();
});
afterEach(() => {
  closeStore();
  for (const [k, v] of Object.entries(saved)) {
    if (v === undefined) delete process.env[k];
    else process.env[k] = v;
  }
});

function buildFixtures() {
  initProject({ projectName: "Alpha", goal: "Ship the alpha", agentName: "claude", vaultPath: vault });
  logProgress({ projectName: "Alpha", agentName: "codex", status: "in_progress", milestoneOrTask: "wire the store", focus: "Wire the store", filesChanged: ["a.ts", "b.ts"], vaultPath: vault });
  logProgress({ projectName: "Alpha", agentName: "grok", status: "blocked", milestoneOrTask: "waiting on keys", blockersOrRisks: "no API key", pmSummary: "Stuck on credentials", vaultPath: vault });
  createHandoff({ projectName: "Alpha", fromAgent: "codex", toAgent: "claude", summary: "store wired", nextSteps: "1. test\n2. ship", notes: "see PR", vaultPath: vault });
  createHandoff({ projectName: "Alpha", fromAgent: "claude", toAgent: "gemini", summary: "second handoff", vaultPath: vault });

  initProject({ projectName: "Beta-2", goal: "Beta goal", vaultPath: vault });
  logProgress({ projectName: "Beta-2", agentName: "cursor", status: "needs_review", milestoneOrTask: "review please", vaultPath: vault });
  logProgress({ projectName: "Beta-2", agentName: "cursor", status: "completed", milestoneOrTask: "all done", focus: "Wrap up", vaultPath: vault });

  initProject({ projectName: "Gamma Project", goal: "Gamma goal", vaultPath: vault });
  logProgress({ projectName: "Gamma Project", agentName: "pm", status: "planning", milestoneOrTask: "scope it", vaultPath: vault });
  openStore().openIssue({ project: "Gamma Project", severity: "warn", title: "flaky test", evidence: "seen twice" });
}

const read = (name: string, file: string) => fs.readFileSync(path.join(vault, "My Projects", name, file), "utf-8");
const feedOf = (name: string) => parseDashboardFeed(read(name, "01-Dashboard.md"));
const coreFeed = (name: string) => feedOf(name).map(({ ts, actor, type, summary }) => ({ ts, actor, type, summary }));

describe("golden: projection is readable by the existing parsers", () => {
  test("regenerating from the store keeps listProjects and the feed identical", () => {
    useEnv("markdown");
    buildFixtures();
    for (const n of NAMES) fs.writeFileSync(path.join(vault, "My Projects", n, "00-PRD.md"), `# human ${n}\n`);
    const before = listProjects(vault);
    const feeds = Object.fromEntries(NAMES.map((n) => [n, feedOf(n)]));
    const handoffBefore = getLatestHandoff("Alpha", vault);

    for (const n of NAMES) projectProject(n, vault);

    expect(listProjects(vault)).toEqual(before);
    for (const n of NAMES) {
      expect(feedOf(n)).toEqual(feeds[n]!);
      expect(read(n, "00-PRD.md")).toBe(`# human ${n}\n`);
      expect(read(n, "01-Dashboard.md")).toContain(`---\n${GENERATED_MARKER}\n`);
    }
    expect(getLatestHandoff("Alpha", vault)).toContain("ACTIVE HANDOFF");
    expect(getLatestHandoff("Alpha", vault)).toContain("second handoff");
    expect(handoffBefore).toContain("second handoff");
    expect(read("Alpha", "02-Handoff.md")).toContain("store wired");
    expect(read("Alpha", "01-Dashboard.md")).toContain("- **Files Touched:** `a.ts`, `b.ts`");
    expect(read("Gamma Project", ISSUES_FILE)).toContain("flaky test");
  });

  test("legacy files are backed up once before the first regeneration", () => {
    useEnv("markdown");
    buildFixtures();
    projectProject("Alpha", vault);
    const dir = path.join(vault, "My Projects", "Alpha");
    const baks = () => fs.readdirSync(dir).filter((f) => f.includes(".bak-"));
    expect(baks().length).toBe(2);
    projectProject("Alpha", vault);
    expect(baks().length).toBe(2);
  });
});

describe("modes", () => {
  test("defaults to store; markdown is the escape hatch", () => {
    delete process.env.NARADA_PROJECTION;
    expect(projectionMode()).toBe("store");
    process.env.NARADA_PROJECTION = "markdown";
    expect(projectionMode()).toBe("markdown");
    process.env.NARADA_PROJECTION = "store";
    expect(projectionMode()).toBe("store");
    process.env.NARADA_SKIP_STORE = "1";
    expect(projectionMode()).toBe("markdown");
  });

  test("the same fixtures give equivalent results in both modes", () => {
    const run = (mode: "markdown" | "store") => {
      useEnv(mode);
      buildFixtures();
      if (mode === "markdown") for (const n of NAMES) projectProject(n, vault);
      const normalized = listProjects(vault).map(({ lastUpdated, handoffUpdated, ...rest }) => rest);
      const feeds = NAMES.map((n) => feedOf(n).map(({ actor, type, summary }) => ({ actor, type, summary })));
      return { normalized, feeds };
    };
    const md = run("markdown");
    closeStore();
    const st = run("store");
    expect(st.normalized).toEqual(md.normalized);
    expect(st.feeds).toEqual(md.feeds);
  });

  test("store mode writes generated files, leaves the PRD alone, and reflects every append", () => {
    useEnv("store");
    initProject({ projectName: "Alpha", goal: "Ship it", vaultPath: vault });
    const prd = path.join(vault, "My Projects", "Alpha", "00-PRD.md");
    fs.writeFileSync(prd, "# mine\n");
    logProgress({ projectName: "Alpha", agentName: "codex", status: "blocked", milestoneOrTask: "stuck", vaultPath: vault });
    expect(read("Alpha", "01-Dashboard.md")).toContain(`---\n${GENERATED_MARKER}\n`);
    expect(listProjects(vault)[0]).toMatchObject({ status: "blocked", lastAgent: "Codex", activeFocus: "Ship it" });
    createHandoff({ projectName: "Alpha", fromAgent: "codex", toAgent: "claude", summary: "over to you", vaultPath: vault });
    expect(listProjects(vault)[0]).toMatchObject({ handoffTarget: "Claude Code", lastAgent: "Codex -> Claude Code" });
    expect(fs.readFileSync(prd, "utf-8")).toBe("# mine\n");
    expect(parseDashboardFeed(read("Alpha", "01-Dashboard.md")).map((e) => e.type)).toEqual(["handoff", "blocked", "progress"]);
  });

  test("store mode still requires the project directory for logProgress", () => {
    useEnv("store");
    expect(() => logProgress({ projectName: "Nope", agentName: "x", milestoneOrTask: "m", vaultPath: vault })).toThrow(/does not exist/);
  });
});

describe("hand-edit safety", () => {
  test("an edited generated file is backed up and an info issue is recorded", () => {
    useEnv("store");
    initProject({ projectName: "Alpha", goal: "g", vaultPath: vault });
    const dash = path.join(vault, "My Projects", "Alpha", "01-Dashboard.md");
    fs.writeFileSync(dash, `${fs.readFileSync(dash, "utf-8")}\nMY NOTES\n`);
    logProgress({ projectName: "Alpha", agentName: "codex", milestoneOrTask: "next", vaultPath: vault });
    const dir = path.dirname(dash);
    const baks = fs.readdirSync(dir).filter((f) => f.startsWith("01-Dashboard.md.bak-"));
    expect(baks).toHaveLength(1);
    expect(fs.readFileSync(path.join(dir, baks[0]!), "utf-8")).toContain("MY NOTES");
    expect(fs.readFileSync(dash, "utf-8")).not.toContain("MY NOTES");
    const issues = openStore().listIssues({ project: "Alpha" });
    expect(issues.map((i) => i.severity)).toEqual(["info"]);
    expect(openStore().listEvents({ project: "Alpha", types: ["issue"] })).toHaveLength(1);
    expect(fs.readFileSync(path.join(dir, ISSUES_FILE), "utf-8")).toContain("Hand-edited 01-Dashboard.md");
    logProgress({ projectName: "Alpha", agentName: "codex", milestoneOrTask: "again", vaultPath: vault });
    expect(fs.readdirSync(dir).filter((f) => f.includes(".bak-"))).toHaveLength(1);
  });
});

describe("recovery", () => {
  test("deleting the generated markdown and rebuilding restores equivalent files", () => {
    useEnv("store");
    buildFixtures();
    const dir = (n: string) => path.join(vault, "My Projects", n);
    for (const n of NAMES) projectProject(n, vault);
    const files = ["01-Dashboard.md", "02-Handoff.md", ISSUES_FILE];
    const before = Object.fromEntries(NAMES.map((n) => [n, files.map((f) => read(n, f))]));
    const summary = listProjects(vault);
    for (const n of NAMES) for (const f of files) fs.rmSync(path.join(dir(n), f));
    for (const n of NAMES) projectProject(n, vault);
    for (const n of NAMES) expect(files.map((f) => read(n, f))).toEqual(before[n]!);
    expect(listProjects(vault)).toEqual(summary);
  });

  test("deleting the database, importing, then rebuilding restores the dashboard feed", () => {
    useEnv("store");
    buildFixtures();
    const feeds = Object.fromEntries(NAMES.map((n) => [n, coreFeed(n)]));
    closeStore();
    fs.rmSync(process.env.NARADA_DB_PATH!, { force: true });
    fs.rmSync(`${process.env.NARADA_DB_PATH}-wal`, { force: true });
    fs.rmSync(`${process.env.NARADA_DB_PATH}-shm`, { force: true });
    expect(importVault({ vaultPath: vault }).inserted).toBeGreaterThan(0);
    expect(knownProjects().sort()).toEqual([...NAMES].sort());
    for (const n of NAMES) projectProject(n, vault);
    for (const n of NAMES) expect(coreFeed(n)).toEqual(feeds[n]!);
    expect(listProjects(vault).map((p) => p.name).sort()).toEqual([...NAMES].sort());
  });
});

test("renderIssues lists open and closed issues", () => {
  useEnv("markdown");
  const s = openStore();
  const id = s.openIssue({ project: "Alpha", severity: "error", title: "boom" });
  s.openIssue({ project: "Alpha", severity: "warn", title: "meh" });
  s.closeIssue(id);
  const out = renderIssues("Alpha");
  expect(out).toContain("open: 1");
  expect(out.split("## Closed")[1]).toContain("boom");
});
