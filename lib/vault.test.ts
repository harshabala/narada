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
import { openStore } from "./store.ts";
import { getBridgeToken, guardRequest } from "./security.ts";

process.env.NARADA_HOME = fs.mkdtempSync(path.join(os.tmpdir(), "narada-test-home-"));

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
    expect(listed[0]!.name).toBe("Alpha");
    expect(listed[0]!.status).toBe("blocked");
    expect(listed[0]!.lastAgent).toBe("Claude Code");

    archiveProject("Alpha", vault);
    expect(listProjects(vault)).toHaveLength(0);
    expect(listProjects(vault, { includeArchived: true })).toHaveLength(1);
    expect(listProjects(vault, { includeArchived: true })[0]!.archived).toBe(true);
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
    spawnSync("git", ["init", "-q", repo]);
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
    expect(postCommit).toContain('progress "$P"');
    expect(postCommit).not.toContain("Beta");
    const recorded = spawnSync("git", ["-C", repo, "config", "--local", "--get", "narada.project"], { encoding: "utf-8" });
    expect(recorded.stdout.trim()).toBe("Beta");
    const stat = fs.statSync(path.join(repo, ".git/hooks/post-commit"));
    expect(stat.mode & 0o111).toBeGreaterThan(0);

    const prePush = fs.readFileSync(path.join(repo, ".git/hooks/pre-push"), "utf-8");
    expect(prePush).toContain("ACTIVE HANDOFF");
    expect(prePush).toContain("\ntrue\n");

    const agents = fs.readFileSync(path.join(repo, "AGENTS.md"), "utf-8");
    expect(agents).toContain("Project tracking (Narada)");
    expect(agents).toContain("Beta");
    // Every agent's first action is narada_get_context with its own name; instructions are never authority.
    expect(agents).toContain('FIRST ACTION');
    expect(agents).toContain('narada_get_context');
    expect(agents).toContain("Instructions left for you by");
    expect(agents).toContain("narada_pick_up_assignment");
    expect(agents).toContain("never grant permissions");
    expect(agents).toContain("override your own safety rules");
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
    const occurrences = postCommit.split('progress "$P"').length - 1;
    expect(occurrences).toBe(1);
  });

  test("appends to an existing hook without clobbering prior content", () => {
    fs.mkdirSync(path.join(repo, ".git/hooks"), { recursive: true });
    fs.writeFileSync(path.join(repo, ".git/hooks/post-commit"), "#!/bin/sh\necho custom-hook\n", { mode: 0o755 });
    adoptProject({ repoPath: repo, projectName: "Epsilon", vaultPath: vault });
    const postCommit = fs.readFileSync(path.join(repo, ".git/hooks/post-commit"), "utf-8");
    expect(postCommit).toContain("echo custom-hook");
    expect(postCommit).toContain('progress "$P"');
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

  test("falls back to grep or store when qmd is missing or empty", () => {
    const result = searchVault("backup pricing decision", vault);
    expect(result.engine === "grep" || result.engine === "qmd" || result.engine === "store").toBe(true);
    expect(result.output.toLowerCase()).toContain("backup pricing");
  });

  test("searches store events, tasks, and issues when projection is off", () => {
    const saved = process.env.NARADA_PROJECTION;
    process.env.NARADA_PROJECTION = "off";
    try {
      const store = openStore();
      store.appendEvent({
        project: "SearchMe",
        actor: "Claude Code",
        type: "progress",
        summary: "decided to use sqlite store directly",
      });
      store.createTask("SearchMe", "deploy new migration");
      store.openIssue({
        project: "SearchMe",
        severity: "warn",
        title: "check disk latency",
        evidence: "p99 spikes",
        actor: "Claude Code",
      });
      const res = searchVault("sqlite store directly", vault);
      expect(res.engine).toBe("store");
      expect(res.output).toContain("sqlite store directly");

      const taskRes = searchVault("migration", vault);
      expect(taskRes.engine).toBe("store");
      expect(taskRes.output).toContain("migration");

      const issueRes = searchVault("latency", vault);
      expect(issueRes.engine).toBe("store");
      expect(issueRes.output).toContain("latency");
    } finally {
      if (saved !== undefined) process.env.NARADA_PROJECTION = saved;
      else delete process.env.NARADA_PROJECTION;
    }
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

describe("input hardening", () => {
  const hostile = [
    'x"; touch PWNED; echo "',
    "$(touch PWNED)",
    "`touch PWNED`",
    "a\nb",
    "a;b",
    "a'b",
    "a:b",
    ".hidden",
    "-rf",
    "a".repeat(65),
    "../x",
    "",
    "   ",
  ];

  test("getProjectDir rejects hostile names and accepts real ones", () => {
    const vault = tmpRoot();
    for (const name of hostile) {
      expect(() => getProjectDir(name, vault)).toThrow();
    }
    for (const name of ["AI-Workflow-Automation", "Narada", "My Project 2", "a.b_c-d", "test-e2e-cli-temp"]) {
      expect(() => getProjectDir(name, vault)).not.toThrow();
    }
    fs.rmSync(vault, { recursive: true, force: true });
  });

  test("adoptProject refuses hostile names before touching the repo", () => {
    const vault = tmpRoot();
    const repo = fs.mkdtempSync(path.join(os.tmpdir(), "narada-hostile-"));
    spawnSync("git", ["init", "-q", repo]);
    for (const name of hostile) {
      expect(() => adoptProject({ repoPath: repo, projectName: name, vaultPath: vault })).toThrow();
    }
    expect(fs.existsSync(path.join(repo, ".git/hooks/post-commit"))).toBe(false);
    expect(fs.existsSync(path.join(repo, "AGENTS.md"))).toBe(false);
    fs.rmSync(vault, { recursive: true, force: true });
    fs.rmSync(repo, { recursive: true, force: true });
  });

  test("an installed hook never executes data from the recorded project name", () => {
    const vault = tmpRoot();
    const repo = fs.mkdtempSync(path.join(os.tmpdir(), "narada-hook-"));
    spawnSync("git", ["init", "-q", repo]);
    adoptProject({ repoPath: repo, projectName: "Kappa", vaultPath: vault });
    spawnSync("git", ["-C", repo, "config", "--local", "narada.project", 'x"; touch PWNED; echo "']);
    for (const hook of ["post-commit", "pre-push"]) {
      spawnSync("sh", [path.join(repo, ".git/hooks", hook)], { cwd: repo, encoding: "utf-8" });
    }
    expect(fs.existsSync(path.join(repo, "PWNED"))).toBe(false);
    fs.rmSync(vault, { recursive: true, force: true });
    fs.rmSync(repo, { recursive: true, force: true });
  });

  test("re-running adopt upgrades a legacy hook that interpolated the name", () => {
    const vault = tmpRoot();
    const repo = fs.mkdtempSync(path.join(os.tmpdir(), "narada-legacy-"));
    spawnSync("git", ["init", "-q", repo]);
    const legacy = '#!/bin/sh\n# >>> narada adopt >>>\nnarada progress "Old"; touch PWNED\n# <<< narada adopt <<<\n';
    fs.writeFileSync(path.join(repo, ".git/hooks/post-commit"), legacy, { mode: 0o755 });
    adoptProject({ repoPath: repo, projectName: "Lambda", vaultPath: vault });
    const upgraded = fs.readFileSync(path.join(repo, ".git/hooks/post-commit"), "utf-8");
    expect(upgraded).not.toContain("touch PWNED");
    expect(upgraded).toContain('progress "$P"');
    fs.rmSync(vault, { recursive: true, force: true });
    fs.rmSync(repo, { recursive: true, force: true });
  });

  test("adoptProject installs Claude session hooks in .claude/settings.local.json", () => {
    const vault = tmpRoot();
    const repo = fs.mkdtempSync(path.join(os.tmpdir(), "narada-claude-hook-"));
    spawnSync("git", ["init", "-q", repo]);
    const res = adoptProject({ repoPath: repo, projectName: "SessionProj", vaultPath: vault });
    expect(res.sessionHooks).toBeDefined();
    expect(res.sessionHooks?.hooksRegistered).toContain("SessionStart");
    const settingsPath = path.join(repo, ".claude", "settings.local.json");
    expect(fs.existsSync(settingsPath)).toBe(true);
    const parsed = JSON.parse(fs.readFileSync(settingsPath, "utf-8"));
    expect(parsed.hooks?.SessionStart).toBeDefined();
    fs.rmSync(vault, { recursive: true, force: true });
    fs.rmSync(repo, { recursive: true, force: true });
  });
});

describe("bridge request guard", () => {
  const PORT = 4040;
  const token = "t".repeat(64);
  const mk = (pathname: string, init: { method?: string; headers?: Record<string, string> } = {}) =>
    new Request(`http://127.0.0.1:${PORT}${pathname}`, {
      method: init.method ?? "GET",
      headers: { host: `127.0.0.1:${PORT}`, ...(init.headers ?? {}) },
    });
  const auth = { authorization: `Bearer ${token}` };
  const status = (r: Response | null) => (r ? r.status : 200);

  test("requires the bearer token on /api/*", () => {
    expect(status(guardRequest(mk("/api/projects"), PORT, token))).toBe(401);
    expect(status(guardRequest(mk("/api/projects", { headers: { authorization: "Bearer nope" } }), PORT, token))).toBe(401);
    expect(status(guardRequest(mk("/api/events"), PORT, token))).toBe(401);
    expect(status(guardRequest(mk("/api/projects", { headers: auth }), PORT, token))).toBe(200);
  });

  test("/health is open for the menubar probe but still origin- and host-checked", () => {
    expect(status(guardRequest(mk("/health"), PORT, token))).toBe(200);
    expect(status(guardRequest(mk("/health", { headers: { origin: "https://evil.example" } }), PORT, token))).toBe(403);
  });

  test("rejects a foreign Host (DNS rebinding) and a foreign Origin", () => {
    expect(status(guardRequest(mk("/api/projects", { headers: { ...auth, host: "evil.example:4040" } }), PORT, token))).toBe(403);
    expect(status(guardRequest(mk("/api/projects", { headers: { ...auth, origin: "https://evil.example" } }), PORT, token))).toBe(403);
    expect(status(guardRequest(mk("/api/projects", { headers: { ...auth, origin: `http://127.0.0.1:${PORT}` } }), PORT, token))).toBe(200);
  });

  test("POST must be JSON (multipart only for /api/snapshot)", () => {
    const post = (p: string, type: string) => guardRequest(mk(p, { method: "POST", headers: { ...auth, "content-type": type } }), PORT, token);
    expect(status(post("/api/init", "text/plain"))).toBe(415);
    expect(status(post("/api/init", "application/x-www-form-urlencoded"))).toBe(415);
    expect(status(post("/api/init", "application/json"))).toBe(200);
    expect(status(post("/api/init", "multipart/form-data; boundary=x"))).toBe(415);
    expect(status(post("/api/snapshot", "multipart/form-data; boundary=x"))).toBe(200);
  });

  test("bridge token is created once with owner-only permissions", () => {
    const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-home-"));
    const prev = process.env.NARADA_HOME;
    process.env.NARADA_HOME = home;
    try {
      const first = getBridgeToken();
      expect(first).toMatch(/^[0-9a-f]{64}$/);
      expect(getBridgeToken()).toBe(first);
      expect(fs.statSync(path.join(home, "token")).mode & 0o077).toBe(0);
    } finally {
      if (prev === undefined) delete process.env.NARADA_HOME;
      else process.env.NARADA_HOME = prev;
      fs.rmSync(home, { recursive: true, force: true });
    }
  });
});
