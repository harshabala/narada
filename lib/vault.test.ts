import { expect, test, describe, beforeEach, afterEach } from "bun:test";
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import {
  addSnapshot,
  adoptProject,
  assertLocalhostBind,
  searchVault,
  atomicWriteFileSync,
  canonicalizeAgent,
  formatTimestamp,
  getProjectDir,
  initProject,
  isStaleHandoff,
  listProjects,
  logProgress,
  archiveProject,
  vaultAutoCommit,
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

describe("adoptProject", () => {
  let vault: string;
  let repo: string;
  beforeEach(() => {
    vault = tmpRoot();
    repo = fs.mkdtempSync(path.join(os.tmpdir(), "narada-repo-"));
    fs.mkdirSync(path.join(repo, ".git"));
  });
  afterEach(() => {
    fs.rmSync(vault, { recursive: true, force: true });
    fs.rmSync(repo, { recursive: true, force: true });
  });

  test("rejects a non-git directory", () => {
    const notGit = fs.mkdtempSync(path.join(os.tmpdir(), "narada-notgit-"));
    expect(() => adoptProject({ repoPath: notGit, projectName: "Beta", vaultPath: vault })).toThrow(/git repository/);
    fs.rmSync(notGit, { recursive: true, force: true });
  });

  test("creates the project, installs hooks, and writes AGENTS.md", () => {
    const result = adoptProject({ repoPath: repo, projectName: "Beta", vaultPath: vault });
    expect(result.hookManager).toBe("git-hooks");
    expect(result.projectCreated).toBe(true);
    expect(listProjects(vault)).toHaveLength(1);

    const postCommit = fs.readFileSync(path.join(repo, ".git/hooks/post-commit"), "utf-8");
    expect(postCommit).toContain("progress \"Beta\"");
    expect(postCommit).toContain("Beta");
    const stat = fs.statSync(path.join(repo, ".git/hooks/post-commit"));
    expect(stat.mode & 0o111).toBeGreaterThan(0);

    const prePush = fs.readFileSync(path.join(repo, ".git/hooks/pre-push"), "utf-8");
    expect(prePush).toContain("ACTIVE HANDOFF");
    expect(prePush).toContain("\ntrue\n");

    const agents = fs.readFileSync(path.join(repo, "AGENTS.md"), "utf-8");
    expect(agents).toContain("Project tracking (Narada)");
    expect(agents).toContain("Beta");
  });

  test("uses .husky hooks when the repo already has Husky", () => {
    fs.mkdirSync(path.join(repo, ".husky"));
    const result = adoptProject({ repoPath: repo, projectName: "Gamma", vaultPath: vault });
    expect(result.hookManager).toBe("husky");
    expect(fs.existsSync(path.join(repo, ".husky/post-commit"))).toBe(true);
    expect(fs.existsSync(path.join(repo, ".git/hooks/post-commit"))).toBe(false);
  });

  test("is idempotent: re-running does not duplicate hook content or project", () => {
    adoptProject({ repoPath: repo, projectName: "Delta", vaultPath: vault });
    const second = adoptProject({ repoPath: repo, projectName: "Delta", vaultPath: vault });
    expect(second.projectCreated).toBe(false);
    expect(listProjects(vault)).toHaveLength(1);

    const postCommit = fs.readFileSync(path.join(repo, ".git/hooks/post-commit"), "utf-8");
    const occurrences = postCommit.split('progress "Delta"').length - 1;
    expect(occurrences).toBe(1);
  });

  test("appends to an existing hook without clobbering prior content", () => {
    fs.mkdirSync(path.join(repo, ".git/hooks"), { recursive: true });
    fs.writeFileSync(path.join(repo, ".git/hooks/post-commit"), "#!/bin/sh\necho custom-hook\n", { mode: 0o755 });
    adoptProject({ repoPath: repo, projectName: "Epsilon", vaultPath: vault });
    const postCommit = fs.readFileSync(path.join(repo, ".git/hooks/post-commit"), "utf-8");
    expect(postCommit).toContain("echo custom-hook");
    expect(postCommit).toContain('progress "Epsilon"');
  });

  test("appends to an existing AGENTS.md without clobbering prior content", () => {
    fs.writeFileSync(path.join(repo, "AGENTS.md"), "# Repo notes\n\nSome existing instructions.\n");
    adoptProject({ repoPath: repo, projectName: "Zeta", vaultPath: vault });
    const agents = fs.readFileSync(path.join(repo, "AGENTS.md"), "utf-8");
    expect(agents).toContain("Some existing instructions.");
    expect(agents).toContain("Project tracking (Narada)");
  });

  test("mirrors into CLAUDE.md and GEMINI.md only if they already exist, never overwriting", () => {
    fs.writeFileSync(path.join(repo, "CLAUDE.md"), "Existing Claude notes.\n");
    const result = adoptProject({ repoPath: repo, projectName: "Eta", vaultPath: vault });
    const claude = fs.readFileSync(path.join(repo, "CLAUDE.md"), "utf-8");
    expect(claude).toContain("Existing Claude notes.");
    expect(claude).toContain("Project tracking (Narada)");
    expect(fs.existsSync(path.join(repo, "GEMINI.md"))).toBe(false);
    expect(result.agentFiles.some((f) => f.file.endsWith("GEMINI.md"))).toBe(false);
  });
});

describe("vault git recovery", () => {
  let vault: string;
  beforeEach(() => {
    vault = tmpRoot();
  });
  afterEach(() => {
    fs.rmSync(vault, { recursive: true, force: true });
  });

  test("atomic writes create a recoverable git history", () => {
    initProject({ projectName: "Gitty", goal: "keep a recovery log", vaultPath: vault });
    const projectsDir = path.join(vault, "My Projects");
    expect(fs.existsSync(path.join(projectsDir, ".git"))).toBe(true);
    const dash = path.join(projectsDir, "Gitty", "01-Dashboard.md");
    const original = fs.readFileSync(dash, "utf-8");
    atomicWriteFileSync(dash, "CORRUPTED FRONTMATTER\n");
    expect(fs.readFileSync(dash, "utf-8")).toContain("CORRUPTED");
    const checkout = spawnSync("git", ["checkout", "HEAD~1", "--", "Gitty/01-Dashboard.md"], {
      cwd: projectsDir,
      encoding: "utf-8",
      env: {
        ...process.env,
        GIT_DIR: path.join(projectsDir, ".git"),
        GIT_WORK_TREE: projectsDir,
      },
    });
    expect(checkout.status).toBe(0);
    expect(fs.readFileSync(dash, "utf-8")).toBe(original);
  });
});

describe("searchVault", () => {
  let vault: string;
  beforeEach(() => {
    vault = tmpRoot();
    initProject({ projectName: "SearchMe", goal: "backup pricing decision lives here", vaultPath: vault });
  });
  afterEach(() => {
    fs.rmSync(vault, { recursive: true, force: true });
  });

  test("falls back to grep when qmd is missing or empty", () => {
    const result = searchVault("backup pricing decision", vault);
    expect(result.engine === "grep" || result.engine === "qmd").toBe(true);
    expect(result.output.toLowerCase()).toContain("backup pricing");
  });

  test("rejects empty queries", () => {
    expect(() => searchVault("  ", vault)).toThrow(/empty/);
  });
});

describe("addSnapshot", () => {
  let vault: string;
  beforeEach(() => {
    vault = tmpRoot();
    initProject({ projectName: "Pix", goal: "visual history", vaultPath: vault });
  });
  afterEach(() => {
    fs.rmSync(vault, { recursive: true, force: true });
  });

  test("writes a resized png and a timeline embed", () => {
    const src = path.join(vault, "src.png");
    fs.writeFileSync(
      src,
      Buffer.from(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==",
        "base64",
      ),
    );
    const result = addSnapshot({
      projectName: "Pix",
      imagePath: src,
      caption: "menubar popover after polish",
      agentName: "Grok",
      vaultPath: vault,
    });
    expect(fs.existsSync(result.image)).toBe(true);
    const timeline = fs.readFileSync(result.timeline, "utf-8");
    expect(timeline).toContain("menubar popover after polish");
    expect(timeline).toContain("](screenshots/");
    expect(timeline).toContain("Grok");
  });
});

describe("vaultAutoCommit inside a git hook environment", () => {
  const git = (cwd: string, args: string[], env: NodeJS.ProcessEnv = process.env) =>
    spawnSync("git", args, { cwd, encoding: "utf-8", env });

  test("does not stage vault files into the calling worktree's index", () => {
    const root = tmpRoot();
    const bystander = path.join(root, "bystander");
    const worktree = path.join(root, "bystander-wt");
    const vault = path.join(root, "vault");
    fs.mkdirSync(bystander);
    fs.mkdirSync(vault);
    git(bystander, ["init", "-q"]);
    git(bystander, ["config", "user.email", "t@example.com"]);
    git(bystander, ["config", "user.name", "t"]);
    fs.writeFileSync(path.join(bystander, "a.txt"), "a\n");
    git(bystander, ["add", "a.txt"]);
    git(bystander, ["commit", "-q", "-m", "init"]);
    git(bystander, ["worktree", "add", "-q", worktree, "-b", "wt"]);

    const worktreeIndex = git(worktree, ["rev-parse", "--path-format=absolute", "--git-path", "index"]).stdout.trim();
    fs.mkdirSync(path.join(vault, "Proj"));
    fs.writeFileSync(path.join(vault, "Proj", "01-Dashboard.md"), "# dash\n");

    const saved = { ...process.env };
    process.env.GIT_INDEX_FILE = worktreeIndex;
    process.env.GIT_DIR = path.join(bystander, ".git", "worktrees", "bystander-wt");
    process.env.GIT_PREFIX = "";
    delete process.env.NARADA_SKIP_VAULT_GIT;
    try {
      vaultAutoCommit(vault, "auto: Proj 01-Dashboard.md");
    } finally {
      for (const key of Object.keys(process.env)) if (!(key in saved)) delete process.env[key];
      Object.assign(process.env, saved);
    }

    const vaultLog = git(vault, ["log", "--oneline"]).stdout;
    expect(vaultLog).toContain("auto: Proj 01-Dashboard.md");
    const staged = git(worktree, ["diff", "--cached", "--name-only"]);
    expect(staged.status).toBe(0);
    expect(staged.stdout.trim()).toBe("");
    expect(git(worktree, ["status", "--short"]).stdout.trim()).toBe("");
    fs.rmSync(root, { recursive: true, force: true });
  });

  test("installed post-commit hook strips inherited git environment", () => {
    const repo = tmpRoot();
    git(repo, ["init", "-q"]);
    adoptProject({ repoPath: repo, projectName: "HookEnv", vaultPath: tmpRoot() });
    const hook = fs.readFileSync(path.join(repo, ".git/hooks/post-commit"), "utf-8");
    expect(hook).toContain("env -u GIT_INDEX_FILE");
    fs.rmSync(repo, { recursive: true, force: true });
  });
});
