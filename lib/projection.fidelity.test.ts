import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { importVault } from "./importer.ts";
import { ISSUES_FILE, knownProjects, projectProject } from "./projection.ts";
import { closeStore, openStore } from "./store.ts";
import { addSnapshot, createHandoff, initProject, listProjects, logProgress, type ProjectSummary } from "./vault.ts";

const KEYS = ["NARADA_PROJECTION", "NARADA_DB_PATH", "NARADA_SKIP_VAULT_GIT", "NARADA_SKIP_STORE", "OBSIDIAN_VAULT_PATH"];
const saved: Record<string, string | undefined> = {};
let vault: string;
let projects: string;

function freshDb() {
  closeStore();
  process.env.NARADA_DB_PATH = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "narada-fid-db-")), "narada.db");
}

/** Writes with the pre-store markdown writers, recording nothing in the store: a pure legacy vault. */
function legacyMode() {
  process.env.NARADA_PROJECTION = "markdown";
  process.env.NARADA_SKIP_STORE = "1";
}
function storeMode() {
  delete process.env.NARADA_PROJECTION;
  delete process.env.NARADA_SKIP_STORE;
}

beforeEach(() => {
  for (const k of KEYS) saved[k] = process.env[k];
  process.env.NARADA_SKIP_VAULT_GIT = "1";
  vault = fs.mkdtempSync(path.join(os.tmpdir(), "narada-fid-vault-"));
  projects = path.join(vault, "My Projects");
  process.env.OBSIDIAN_VAULT_PATH = vault;
  freshDb();
});
afterEach(() => {
  closeStore();
  for (const [k, v] of Object.entries(saved)) {
    if (v === undefined) delete process.env[k];
    else process.env[k] = v;
  }
});

const PNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==";

function buildCorpus() {
  // 1. every status, multi-line and awkward text
  initProject({ projectName: "All-Statuses", goal: "Cover every status", agentName: "claude", vaultPath: vault });
  const seq: [string, string, string, Partial<Parameters<typeof logProgress>[0]>][] = [
    ["codex", "in_progress", "wire things", { focus: "Wiring", filesChanged: ["a.ts", "dir/b.ts"] }],
    ["grok", "blocked", "waiting on keys", { blockersOrRisks: "no API key\nsecond line of risk", pmSummary: "Stuck.\n\nSecond paragraph of the summary." }],
    ["cursor", "needs_review", "please review", { pmSummary: "Ready: see PR #1 (`code`) & <b>tags</b>" }],
    ["gemini", "completed", "all done", { focus: "Wrap up" }],
    ["pm", "planning", "reopened for v2", { blockersOrRisks: "None yet" }],
    ["harsha balakrishnan", "in_progress", "commit hook style entry", {}],
  ];
  for (const [agent, status, what, extra] of seq) {
    logProgress({ projectName: "All-Statuses", agentName: agent, status, milestoneOrTask: what, vaultPath: vault, ...extra });
  }

  // 2. many handoffs incl. non-canonical targets and multi-line steps
  initProject({ projectName: "Handoffs", goal: "Pass the baton", vaultPath: vault });
  createHandoff({ projectName: "Handoffs", fromAgent: "codex", toAgent: "claude", summary: "first", nextSteps: "1. a\n2. b\n\n3. c after blank", notes: "notes A", vaultPath: vault });
  createHandoff({ projectName: "Handoffs", fromAgent: "claude", toAgent: "Next Agent / Anyone", summary: "second", vaultPath: vault });
  createHandoff({ projectName: "Handoffs", fromAgent: "CodeQualityReviewer", toAgent: "Cursor-AI", summary: "third", notes: "multi\nline\nnotes", vaultPath: vault });
  createHandoff({ projectName: "Handoffs", fromAgent: "antigravity", toAgent: "User / Claude Code", summary: "fourth", nextSteps: "do it", vaultPath: vault });

  // 3. interleaved, ends on a handoff
  initProject({ projectName: "Interleaved", goal: "Mix", agentName: "cursor", vaultPath: vault });
  logProgress({ projectName: "Interleaved", agentName: "cursor", status: "blocked", milestoneOrTask: "b1", vaultPath: vault });
  createHandoff({ projectName: "Interleaved", fromAgent: "cursor", toAgent: "grok", summary: "h1", vaultPath: vault });
  logProgress({ projectName: "Interleaved", agentName: "grok", status: "needs_review", milestoneOrTask: "r1", focus: "Reviewing", vaultPath: vault });
  createHandoff({ projectName: "Interleaved", fromAgent: "grok", toAgent: "pm", summary: "h2", vaultPath: vault });

  // 4. project name with a space, only init
  initProject({ projectName: "Only Init", goal: "Nothing yet", agentName: "opencode", vaultPath: vault });

  // 5. completed with a handoff before, and files
  initProject({ projectName: "Done-Deal", goal: "Finish", vaultPath: vault });
  createHandoff({ projectName: "Done-Deal", fromAgent: "PM", toAgent: "codex", summary: "go", vaultPath: vault });
  logProgress({ projectName: "Done-Deal", agentName: "codex", status: "completed", milestoneOrTask: "shipped", filesChanged: ["x.ts"], vaultPath: vault });

  // 6. snapshots
  initProject({ projectName: "Shots", goal: "Screens", vaultPath: vault });
  addSnapshot({ projectName: "Shots", caption: "First look [v1]", agentName: "grok", imageBase64: PNG, vaultPath: vault });
  addSnapshot({ projectName: "Shots", caption: "Second look", agentName: "codex", imageBase64: PNG, vaultPath: vault });
  logProgress({ projectName: "Shots", agentName: "grok", status: "in_progress", milestoneOrTask: "after shots", vaultPath: vault });
}

const NAMES = ["All-Statuses", "Handoffs", "Interleaved", "Only Init", "Done-Deal", "Shots"];
const FILES = ["01-Dashboard.md", "02-Handoff.md", "03-Timeline.md", ISSUES_FILE];
const snapshotFiles = () =>
  Object.fromEntries(
    fs
      .readdirSync(projects, { withFileTypes: true })
      .filter((d) => d.isDirectory() && !d.name.startsWith("."))
      .flatMap((d) => fs.readdirSync(path.join(projects, d.name)).sort().map((f) => [`${d.name}/${f}`, fs.statSync(path.join(projects, d.name, f)).isFile() ? fs.readFileSync(path.join(projects, d.name, f), "utf-8") : ""])),
  ) as Record<string, string>;

const byName = (list: ProjectSummary[]) => Object.fromEntries(list.map((p) => [p.name, p]));

describe("fidelity: markdown written by the legacy writers survives import + projection", () => {
  test("listProjects is identical for every field; a second import + projection is a byte-for-byte no-op", () => {
    legacyMode();
    buildCorpus();
    const before = listProjects(vault);
    expect(before.map((p) => p.name).sort()).toEqual([...NAMES].sort());
    // sanity: the corpus really covers every status and several handoff targets
    const seen = new Set<string>();
    for (const n of ["All-Statuses"]) for (const m of fs.readFileSync(path.join(projects, n, "01-Dashboard.md"), "utf-8").matchAll(/\((planning|in_progress|blocked|needs_review|completed)\)/g)) seen.add(m[1]!);
    expect([...seen].sort()).toEqual(["blocked", "completed", "in_progress", "needs_review", "planning"]);
    expect(new Set(before.map((p) => p.handoffTarget).filter(Boolean)).size).toBeGreaterThanOrEqual(3);

    storeMode();
    freshDb();
    importVault({ vaultPath: vault });
    for (const n of knownProjects(openStore(), vault)) projectProject(n, vault);

    const after = listProjects(vault);
    expect(byName(after)).toEqual(byName(before));

    const first = snapshotFiles();
    const eventsFirst = openStore().maxEventId();
    importVault({ vaultPath: vault });
    for (const n of knownProjects(openStore(), vault)) expect(projectProject(n, vault).written).toEqual([]);
    expect(snapshotFiles()).toEqual(first);
    expect(openStore().maxEventId()).toBe(eventsFirst);
  });

  test("every handoff field survives: target, sender, next steps, notes, archived order", () => {
    legacyMode();
    buildCorpus();
    const src = fs.readFileSync(path.join(projects, "Handoffs", "02-Handoff.md"), "utf-8");
    storeMode();
    freshDb();
    projectProject("Handoffs", vault);
    const out = fs.readFileSync(path.join(projects, "Handoffs", "02-Handoff.md"), "utf-8");
    for (const needle of ["to_agent: \"Antigravity\"".replace("Antigravity", "User / Claude Code"), "**Handed off by:** Antigravity", "3. c after blank", "multi\nline\nnotes", "Next Agent / Anyone", "**Intended for:** Cursor  ", "notes A", "Initial Implementation Agent"]) {
      expect(out).toContain(needle);
      expect(src).toContain(needle);
    }
    const order = (t: string) => [...t.matchAll(/### What was accomplished\n(\w+)/g)].map((m) => m[1]);
    expect(order(out)).toEqual(order(src));
    expect(order(out)).toEqual(["fourth", "third", "second", "first", "Project"]);
  });

  test("statuses round-trip exactly, including planning", () => {
    legacyMode();
    buildCorpus();
    const feed = (t: string) => [...t.matchAll(/^### \[[^\]]+\] - (.*)$/gm)].map((m) => m[1]);
    const src = feed(fs.readFileSync(path.join(projects, "All-Statuses", "01-Dashboard.md"), "utf-8"));
    storeMode();
    freshDb();
    projectProject("All-Statuses", vault);
    expect(feed(fs.readFileSync(path.join(projects, "All-Statuses", "01-Dashboard.md"), "utf-8"))).toEqual(src);
  });

  test("timeline entries are preserved and reproduced from artifact events; images stay on disk", () => {
    legacyMode();
    buildCorpus();
    const tl = path.join(projects, "Shots", "03-Timeline.md");
    const src = fs.readFileSync(tl, "utf-8");
    const shots = fs.readdirSync(path.join(projects, "Shots", "screenshots"));
    storeMode();
    freshDb();
    projectProject("Shots", vault);
    const out = fs.readFileSync(tl, "utf-8");
    expect(out.replace(/<!-- generated by narada; edit via narada -->\n/, "").trimEnd()).toBe(src.trimEnd());
    expect(fs.readdirSync(path.join(projects, "Shots", "screenshots"))).toEqual(shots);
    expect(fs.readdirSync(path.join(projects, "Shots")).filter((f) => f.startsWith("03-Timeline.md.bak-"))).toHaveLength(1);
    expect(fs.readFileSync(path.join(projects, "Shots", fs.readdirSync(path.join(projects, "Shots")).find((f) => f.startsWith("03-Timeline.md.bak-"))!), "utf-8")).toBe(src);
  });

  test("new snapshots in store mode are events; the timeline is projected", () => {
    storeMode();
    initProject({ projectName: "Live", goal: "g", vaultPath: vault });
    addSnapshot({ projectName: "Live", caption: "shot one", agentName: "grok", imageBase64: PNG, vaultPath: vault });
    addSnapshot({ projectName: "Live", caption: "shot two", agentName: "codex", imageBase64: PNG, vaultPath: vault });
    const tl = fs.readFileSync(path.join(projects, "Live", "03-Timeline.md"), "utf-8");
    expect(tl.indexOf("shot two")).toBeLessThan(tl.indexOf("shot one"));
    expect(tl).toMatch(/!\[shot one\]\(screenshots\/[^)]+\.png\)/);
    expect(openStore().listEvents({ project: "Live", types: ["artifact"] })).toHaveLength(2);
    expect(projectProject("Live", vault).written).toEqual([]);
  });

  test("hostile legacy dashboards lose nothing: odd order, unparsable blocks, custom fields, block-only handoffs", () => {
    legacyMode();
    initProject({ projectName: "Odd", goal: "odd goal", vaultPath: vault });
    const dash = path.join(projects, "Odd", "01-Dashboard.md");
    const feedMarker = "*(Newest updates are logged at the top)*";
    let text = fs.readFileSync(dash, "utf-8");
    const extra = [
      "### [2026-01-05 10:00] - Alpha Agent (in_progress)",
      "- **Milestone/Task:** newest by position but OLDER by stamp",
      "- **Summary:** s1",
      "- **Blockers / Risks:** None",
      "- **Custom Field:** custom value must survive",
      "",
      "### [2026-01-09 10:00] - Beta Agent (done)",
      "- **Milestone/Task:** unknown status word",
      "- **Summary:** s2",
      "- **Blockers / Risks:** None",
      "",
      "### [garbage stamp] - somebody (blocked)",
      "- **Milestone/Task:** unparsable entry text stays",
      "",
      "### [2026-01-02 10:00] - Gamma (needs_review)",
      "- **Milestone/Task:** wait",
      "- **Summary:** multi",
      "line summary",
      "- **Blockers / Risks:** None",
    ].join("\n");
    text = text.replace(feedMarker, `${feedMarker}\n${extra}\n`);
    fs.writeFileSync(dash, text);

    storeMode();
    freshDb();
    projectProject("Odd", vault);
    const out = fs.readFileSync(dash, "utf-8");
    for (const line of extra.split("\n").filter(Boolean)) expect(out).toContain(line);
    const order = (t: string) => [...t.matchAll(/^### \[([^\]]+)\]/gm)].map((m) => m[1]);
    expect(order(out)).toEqual(order(text));
    // idempotent
    expect(projectProject("Odd", vault).written).toEqual([]);
  });

  test("a handoff that exists only in 02-Handoff.md is kept in the archive but not invented in the feed", () => {
    legacyMode();
    initProject({ projectName: "Blocky", goal: "g", vaultPath: vault });
    createHandoff({ projectName: "Blocky", fromAgent: "codex", toAgent: "claude", summary: "visible in both", vaultPath: vault });
    const dash = path.join(projects, "Blocky", "01-Dashboard.md");
    fs.writeFileSync(dash, fs.readFileSync(dash, "utf-8").replace(/\n### \[[^\]]+\] - 🤝 Handoff[^\n]*\n[^\n]*\n[^\n]*\n/, "\n"));
    expect(fs.readFileSync(dash, "utf-8")).not.toContain("Handoff from");
    storeMode();
    freshDb();
    projectProject("Blocky", vault);
    expect(fs.readFileSync(dash, "utf-8")).not.toContain("Handoff from");
    expect(fs.readFileSync(path.join(projects, "Blocky", "02-Handoff.md"), "utf-8")).toContain("visible in both");
    expect(listProjects(vault).find((p) => p.name === "Blocky")!.handoffTarget).toBe("Claude Code");
  });
});

describe("auto-import before the first projection", () => {
  test("a legacy project (markdown only, empty DB) is imported, never regenerated from empty history", () => {
    legacyMode();
    initProject({ projectName: "Legacy", goal: "old goal", vaultPath: vault });
    logProgress({ projectName: "Legacy", agentName: "codex", status: "blocked", milestoneOrTask: "old blocker", focus: "Old focus", vaultPath: vault });
    createHandoff({ projectName: "Legacy", fromAgent: "codex", toAgent: "claude", summary: "old handoff", vaultPath: vault });
    const before = listProjects(vault)[0]!;

    storeMode();
    freshDb();
    expect(openStore().countEvents("Legacy")).toBe(0);
    logProgress({ projectName: "Legacy", agentName: "grok", status: "in_progress", milestoneOrTask: "new work", vaultPath: vault });
    const dash = fs.readFileSync(path.join(projects, "Legacy", "01-Dashboard.md"), "utf-8");
    for (const s of ["new work", "old blocker", "old handoff", "Project Initialized"]) expect(dash).toContain(s);
    const after = listProjects(vault)[0]!;
    expect(after.activeFocus).toBe(before.activeFocus);
    expect(after.status).toBe("in_progress");
    expect(after.handoffTarget).toBe(before.handoffTarget);
  });

  test("an already-generated project (marker present) with an empty or purged store is imported, not blanked", () => {
    storeMode();
    freshDb();
    initProject({ projectName: "Gen", goal: "g", vaultPath: vault });
    logProgress({ projectName: "Gen", agentName: "codex", status: "blocked", milestoneOrTask: "was blocked", vaultPath: vault });
    createHandoff({ projectName: "Gen", fromAgent: "codex", toAgent: "claude", summary: "handing over", vaultPath: vault });
    const dashPath = path.join(projects, "Gen", "01-Dashboard.md");
    expect(fs.readFileSync(dashPath, "utf-8")).toContain("generated by narada");
    const before = listProjects(vault).find((p) => p.name === "Gen")!;

    // simulate the real-vault failure: the imported flag survives but the events are gone (deleted db, purgeProject)
    openStore().purgeProject("Gen");
    expect(openStore().countEvents("Gen")).toBe(0);
    expect(openStore().getMeta("imported:Gen")).toBeTruthy();

    projectProject("Gen", vault);
    const after = listProjects(vault).find((p) => p.name === "Gen")!;
    expect(after.status).toBe(before.status);
    expect(after.status).toBe("blocked");
    expect(after.lastAgent).toBe(before.lastAgent);
    expect(after.handoffTarget).toBe(before.handoffTarget);
    expect(fs.readFileSync(dashPath, "utf-8")).toContain("was blocked");
  });

  test("a direct store append (narada log, MCP, supervisor) on a legacy project also imports first", () => {
    legacyMode();
    initProject({ projectName: "Legacy2", goal: "g", vaultPath: vault });
    logProgress({ projectName: "Legacy2", agentName: "codex", status: "blocked", milestoneOrTask: "keep me", vaultPath: vault });
    storeMode();
    freshDb();
    openStore().appendEvent({ project: "Legacy2", actor: "Grok", type: "progress", summary: "via store append" });
    const dash = fs.readFileSync(path.join(projects, "Legacy2", "01-Dashboard.md"), "utf-8");
    expect(dash).toContain("keep me");
    expect(dash).toContain("via store append");
    expect(dash.indexOf("via store append")).toBeLessThan(dash.indexOf("keep me"));
  });

  test("markdown-mode users whose DB already logged the same entries do not get duplicates on import", () => {
    process.env.NARADA_PROJECTION = "markdown";
    delete process.env.NARADA_SKIP_STORE;
    initProject({ projectName: "Dual", goal: "g", vaultPath: vault });
    logProgress({ projectName: "Dual", agentName: "codex", status: "blocked", milestoneOrTask: "same entry", vaultPath: vault });
    createHandoff({ projectName: "Dual", fromAgent: "codex", toAgent: "claude", summary: "same handoff", vaultPath: vault });
    const src = fs.readFileSync(path.join(projects, "Dual", "01-Dashboard.md"), "utf-8");
    const count = (t: string) => (t.match(/^### \[/gm) ?? []).length;
    storeMode();
    projectProject("Dual", vault);
    const out = fs.readFileSync(path.join(projects, "Dual", "01-Dashboard.md"), "utf-8");
    expect(count(out)).toBe(count(src));
  });

  test("events for a project with no markdown directory are recorded but nothing is created", () => {
    storeMode();
    openStore().appendEvent({ project: "Ghost", actor: "Grok", type: "progress", summary: "no home" });
    expect(fs.existsSync(path.join(projects, "Ghost"))).toBe(false);
    expect(openStore().countEvents("Ghost")).toBe(1);
  });
});
