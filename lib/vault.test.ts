import { expect, test, describe, beforeEach, afterEach } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import {
  assertLocalhostBind,
  atomicWriteFileSync,
  canonicalizeAgent,
  formatTimestamp,
  getProjectDir,
  initProject,
  isStaleHandoff,
  listProjects,
  logProgress,
  archiveProject,
  withFileLockSync,
} from "./vault.ts";

const tmpRoot = () => fs.mkdtempSync(path.join(os.tmpdir(), "narada-vault-"));

describe("getProjectDir", () => {
  let vault: string;
  beforeEach(() => {
    vault = tmpRoot();
  });
  afterEach(() => {
    fs.rmSync(vault, { recursive: true, force: true });
  });

  test("rejects empty names", () => {
    expect(() => getProjectDir("", vault)).toThrow(/empty/);
  });

  test("rejects traversal", () => {
    expect(() => getProjectDir("../../etc", vault)).toThrow(/traversal|Invalid/);
    expect(() => getProjectDir("..", vault)).toThrow();
    expect(() => getProjectDir(".", vault)).toThrow();
  });

  test("keeps resolved path inside the projects directory", () => {
    const dir = getProjectDir("Good-Project", vault);
    expect(dir.startsWith(path.join(vault, "My Projects") + path.sep)).toBe(true);
  });
});

describe("timestamps and staleness", () => {
  test("formatTimestamp is YYYY-MM-DD HH:mm", () => {
    expect(formatTimestamp(new Date(2026, 8, 22, 10, 38))).toBe("2026-09-22 10:38");
  });

  test("handoff older than 48h is stale", () => {
    const now = new Date("2026-09-22T12:00:00");
    expect(isStaleHandoff("2026-09-19 10:00", "in_progress", now)).toBe(true);
    expect(isStaleHandoff("2026-09-22 10:00", "in_progress", now)).toBe(false);
    expect(isStaleHandoff("2026-09-19 10:00", "completed", now)).toBe(false);
  });
});

describe("canonicalizeAgent", () => {
  test("maps known aliases and keeps unknown names", () => {
    expect(canonicalizeAgent("claude-code")).toBe("Claude Code");
    expect(canonicalizeAgent("Gemini")).toBe("Antigravity / Gemini");
    expect(canonicalizeAgent("SSE-Tester")).toBe("SSE-Tester");
  });
});

describe("atomic write", () => {
  test("replaces the target and leaves no tmp sibling", () => {
    const dir = tmpRoot();
    const file = path.join(dir, "note.md");
    atomicWriteFileSync(file, "one");
    atomicWriteFileSync(file, "two");
    expect(fs.readFileSync(file, "utf-8")).toBe("two");
    const leftovers = fs.readdirSync(dir).filter((n) => n.endsWith(".tmp"));
    expect(leftovers).toEqual([]);
    fs.rmSync(dir, { recursive: true, force: true });
  });
});

describe("file lock", () => {
  test("serializes overlapping writers", () => {
    const dir = tmpRoot();
    const file = path.join(dir, "count.txt");
    fs.writeFileSync(file, "0");
    const n = 8;
    const tasks = Array.from({ length: n }, () =>
      Promise.resolve().then(() =>
        withFileLockSync(dir, () => {
          const cur = Number(fs.readFileSync(file, "utf-8"));
          Bun.sleepSync(5);
          fs.writeFileSync(file, String(cur + 1));
        }),
      ),
    );
    return Promise.all(tasks).then(() => {
      expect(fs.readFileSync(file, "utf-8")).toBe(String(n));
      expect(fs.existsSync(path.join(dir, ".narada.lock"))).toBe(false);
      fs.rmSync(dir, { recursive: true, force: true });
    });
  });
});

describe("project lifecycle", () => {
  let vault: string;
  beforeEach(() => {
    vault = tmpRoot();
  });
  afterEach(() => {
    fs.rmSync(vault, { recursive: true, force: true });
  });

  test("init, progress, list, archive", () => {
    initProject({ projectName: "Alpha", goal: "Ship it", vaultPath: vault });
    logProgress({
      projectName: "Alpha",
      agentName: "claude",
      status: "blocked",
      milestoneOrTask: "Waiting on copy",
      vaultPath: vault,
    });
    const listed = listProjects(vault);
    expect(listed).toHaveLength(1);
    expect(listed[0].name).toBe("Alpha");
    expect(listed[0].status).toBe("blocked");
    expect(listed[0].lastAgent).toBe("Claude Code");

    archiveProject("Alpha", vault);
    expect(listProjects(vault)).toHaveLength(0);
    expect(listProjects(vault, { includeArchived: true })).toHaveLength(1);
    expect(listProjects(vault, { includeArchived: true })[0].archived).toBe(true);
  });
});

describe("localhost bind guard", () => {
  test("fails if hostname 127.0.0.1 is missing", () => {
    expect(() => assertLocalhostBind("Bun.serve({ port: 4040 })")).toThrow(/127\.0\.0\.1/);
  });

  test("passes when hostname is explicit", () => {
    const httpPath = path.join(import.meta.dir, "..", "http-server.ts");
    const src = fs.readFileSync(httpPath, "utf-8");
    expect(() => assertLocalhostBind(src)).not.toThrow();
  });
});
