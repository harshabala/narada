// Conformance of projected markdown with the menubar app's parsers.
//
// The Swift tests cannot run in this environment, so each parser the app uses on 01-Dashboard.md and 02-Handoff.md is ported
// here line for line from menubar/Sources/Narada/{Formatters,ProjectStore,Models}.swift and run against projected files.
// A port is only as good as the reading of the Swift source; the Swift code itself is never executed by this test.
import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { projectProject } from "./projection.ts";
import { closeStore } from "./store.ts";
import { createHandoff, initProject, listProjects, logProgress } from "./vault.ts";

// ---- ports of Formatters.swift ------------------------------------------------------------------------------------------

/** field(_:_:) — NSRegularExpression "\(key):\\s*\"?([^\\n\\r\"]+)\"?", first match anywhere, trimmed of spaces/tabs. */
function field(content: string, key: string): string | null {
  const m = new RegExp(`${key}:\\s*"?([^\\n\\r"]+)"?`).exec(content);
  return m ? m[1]!.replace(/^[ \t]+|[ \t]+$/g, "") : null;
}

/** focusLine(_:) — "## 🎯 Active Focus\\n([^\\n\\r]+)": NOTE \n only, so CRLF files would not match in Swift. */
function focusLine(content: string): string {
  const m = /## 🎯 Active Focus\n([^\n\r]+)/.exec(content);
  return m ? m[1]!.replace(/^[ \t]+|[ \t]+$/g, "") : "";
}

/** parseTimestamp(_:) — split on " " or "T", >=2 parts, date has 3 ints, time has >=2 ints. */
function parseTimestamp(stamp: string): Date | null {
  const parts = stamp.split(/[ T]/).filter(Boolean);
  if (parts.length < 2) return null;
  const date = parts[0]!.split("-").filter(Boolean).map((p) => Number.parseInt(p, 10)).filter((n) => !Number.isNaN(n));
  const time = parts[1]!.split(":").filter(Boolean).map((p) => Number.parseInt(p, 10)).filter((n) => !Number.isNaN(n));
  if (date.length !== 3 || time.length < 2) return null;
  return new Date(date[0]!, date[1]! - 1, date[2]!, time[0]!, time[1]!);
}

type SwiftStatus = "in_progress" | "completed" | "blocked" | "needs_review" | "planning" | "unknown";
const SWIFT_STATUSES = ["in_progress", "completed", "blocked", "needs_review", "planning"];

/** ProjectStore.refresh() per-project parsing. */
function swiftReadProject(dirPath: string) {
  const read = (f: string) => {
    try {
      return fs.readFileSync(path.join(dirPath, f), "utf-8");
    } catch {
      return "";
    }
  };
  const dash = read("01-Dashboard.md");
  const handoff = read("02-Handoff.md");
  const rawStatus = field(dash, "status") ?? "planning";
  const lastUpdated = field(dash, "last_updated") ?? "Unknown";
  const lastAgent = field(dash, "last_agent") ?? "PM";
  const focus = focusLine(dash);
  const handoffTarget = field(handoff, "to_agent");
  const handoffUpdated = field(handoff, "last_updated") ?? lastUpdated;
  const lower = rawStatus.toLowerCase();
  const status: SwiftStatus = (SWIFT_STATUSES.includes(lower) ? lower : "unknown") as SwiftStatus;
  return { status, lastAgent, lastUpdated, activeFocus: focus.length ? focus : "No active focus yet", handoffTarget, handoffUpdated, handoff };
}

/** copyHandoff(for:) — everything before "## 📜 Handoff Archive", trimmed. */
function swiftCopyHandoff(content: string): string {
  const i = content.indexOf("## 📜 Handoff Archive");
  return (i === -1 ? content : content.slice(0, i)).trim();
}

/** Project directories the app lists: not dot-prefixed. */
const swiftListsDir = (name: string) => !name.startsWith(".");

// ---- fixtures -----------------------------------------------------------------------------------------------------------

const KEYS = ["NARADA_PROJECTION", "NARADA_DB_PATH", "NARADA_SKIP_VAULT_GIT", "NARADA_SKIP_STORE", "OBSIDIAN_VAULT_PATH"];
const saved: Record<string, string | undefined> = {};
let vault: string;
let projects: string;

beforeEach(() => {
  for (const k of KEYS) saved[k] = process.env[k];
  delete process.env.NARADA_PROJECTION;
  delete process.env.NARADA_SKIP_STORE;
  process.env.NARADA_SKIP_VAULT_GIT = "1";
  vault = fs.mkdtempSync(path.join(os.tmpdir(), "narada-swift-vault-"));
  projects = path.join(vault, "My Projects");
  process.env.OBSIDIAN_VAULT_PATH = vault;
  process.env.NARADA_DB_PATH = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "narada-swift-db-")), "narada.db");
  closeStore();
});
afterEach(() => {
  closeStore();
  for (const [k, v] of Object.entries(saved)) {
    if (v === undefined) delete process.env[k];
    else process.env[k] = v;
  }
});

function build() {
  const names = ["Plan Only", "Busy", "Blocked-One", "Review", "Finished", "Handed-Off"];
  initProject({ projectName: "Plan Only", goal: "just planning", vaultPath: vault });
  initProject({ projectName: "Busy", goal: "busy goal", vaultPath: vault });
  logProgress({ projectName: "Busy", agentName: "claude", status: "in_progress", milestoneOrTask: "working", focus: "Busy focus \"quoted\"", vaultPath: vault });
  initProject({ projectName: "Blocked-One", goal: "g", vaultPath: vault });
  logProgress({ projectName: "Blocked-One", agentName: "grok", status: "blocked", milestoneOrTask: "stuck", vaultPath: vault });
  initProject({ projectName: "Review", goal: "g", vaultPath: vault });
  logProgress({ projectName: "Review", agentName: "cursor", status: "needs_review", milestoneOrTask: "look", vaultPath: vault });
  initProject({ projectName: "Finished", goal: "g", vaultPath: vault });
  logProgress({ projectName: "Finished", agentName: "codex", status: "completed", milestoneOrTask: "done", vaultPath: vault });
  initProject({ projectName: "Handed-Off", goal: "g", vaultPath: vault });
  createHandoff({ projectName: "Handed-Off", fromAgent: "codex", toAgent: "claude", summary: "over", vaultPath: vault });
  createHandoff({ projectName: "Handed-Off", fromAgent: "claude", toAgent: "Antigravity / Gemini", summary: "over again", vaultPath: vault });
  for (const n of names) projectProject(n, vault);
  return names;
}

describe("menubar parsers run against projected files", () => {
  test("ProjectStore.refresh(): status, last_agent, last_updated, focus, handoff target and updated", () => {
    const names = build();
    const ts = new Map(listProjects(vault).map((p) => [p.name, p]));
    const seenStatus = new Set<string>();
    for (const n of names) {
      const swift = swiftReadProject(path.join(projects, n));
      const expected = ts.get(n)!;
      seenStatus.add(swift.status);
      expect(SWIFT_STATUSES).toContain(swift.status); // never "unknown"/Idle
      expect(swift.status).toBe(expected.status as SwiftStatus);
      expect(swift.lastAgent).toBe(expected.lastAgent);
      expect(swift.lastUpdated).toBe(expected.lastUpdated);
      expect(swift.activeFocus).toBe(expected.activeFocus || "No active focus yet");
      expect(swift.handoffTarget).toBe(expected.handoffTarget);
      expect(swift.handoffUpdated).toBe(expected.handoffUpdated ?? expected.lastUpdated);
      expect(parseTimestamp(swift.lastUpdated)).not.toBeNull();
      expect(parseTimestamp(swift.handoffUpdated)).not.toBeNull();
    }
    expect([...seenStatus].sort()).toEqual(["blocked", "completed", "in_progress", "needs_review", "planning"]);
    expect(swiftReadProject(path.join(projects, "Handed-Off")).handoffTarget).toBe("Antigravity / Gemini");
    expect(swiftReadProject(path.join(projects, "Handed-Off")).lastAgent).toBe("Claude Code -> Antigravity / Gemini");
    expect(swiftReadProject(path.join(projects, "Plan Only")).handoffTarget).toBeNull();
  });

  test("field() reads the frontmatter value, not text that appears later in the file", () => {
    build();
    for (const file of ["01-Dashboard.md", "02-Handoff.md"]) {
      const text = fs.readFileSync(path.join(projects, "Busy", file), "utf-8");
      const frontmatterEnd = text.indexOf("\n---\n", 4);
      for (const key of ["status", "last_updated", "last_agent", "to_agent"]) {
        const m = new RegExp(`${key}:\\s*"?([^\\n\\r"]+)"?`).exec(text);
        if (m) expect(m.index).toBeLessThan(frontmatterEnd);
      }
    }
  });

  test("focusLine() matches with a bare \\n (the Swift regex has no \\r) and is not corrupted by the generated marker", () => {
    build();
    const text = fs.readFileSync(path.join(projects, "Busy", "01-Dashboard.md"), "utf-8");
    expect(text.includes("\r")).toBe(false);
    expect(focusLine(text)).toBe('Busy focus "quoted"');
  });

  test("copyHandoff(): the active section stops at the archive heading and is the current handoff", () => {
    build();
    const text = fs.readFileSync(path.join(projects, "Handed-Off", "02-Handoff.md"), "utf-8");
    const active = swiftCopyHandoff(text);
    expect(active).toContain("ACTIVE HANDOFF");
    expect(active).toContain("over again");
    expect(active).not.toContain("<details>");
    expect(active.startsWith("---\ntype: agent-handoff")).toBe(true);
    const fresh = swiftCopyHandoff(fs.readFileSync(path.join(projects, "Plan Only", "02-Handoff.md"), "utf-8"));
    expect(fresh).toContain("AWAITING INITIAL AGENT");
  });

  test("the app's directory scan sees project folders only; generated files and backups never make new entries", () => {
    build();
    fs.mkdirSync(path.join(projects, ".archive"), { recursive: true });
    const entries = fs.readdirSync(projects, { withFileTypes: true }).filter((d) => d.isDirectory() && swiftListsDir(d.name));
    expect(entries.map((d) => d.name).sort()).toEqual(["Blocked-One", "Busy", "Finished", "Handed-Off", "Plan Only", "Review"]);
  });

  test("timestamps in every generated stamp position parse with the app's parseTimestamp", () => {
    build();
    for (const n of ["Busy", "Handed-Off"]) {
      const text = fs.readFileSync(path.join(projects, n, "01-Dashboard.md"), "utf-8");
      for (const m of text.matchAll(/^### \[([^\]]+)\]/gm)) expect(parseTimestamp(m[1]!)).not.toBeNull();
    }
  });
});

/*
 * Checked by reading the Swift source only (not executed anywhere):
 *  - NaradaPaths.projects = "<vault>/My Projects": projection writes the same directory layout (lib/vault.ts getProjectDir).
 *  - ProjectStatus(rawValue:) mapping and the rank/needsAttention logic (Models.swift): only the raw status strings matter.
 *  - fieldRegexes/focusLineRegex compile as NSRegularExpression; the TS ports above assume ICU and JS agree on these simple
 *    classes and the 🎯 literal.
 *  - AttentionEngine, bridge attention merge and notifications do not read markdown at all.
 *  - No Swift code reads 03-Timeline.md or 04-Issues.md (grep of menubar/Sources found no reference).
 *  - copyContext concatenates the three files verbatim, so the generated marker comment is included in the copied prompt.
 */
