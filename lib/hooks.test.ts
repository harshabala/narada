import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { hookMain } from "../cli-commands/hook.ts";
import {
  buildPostCommitHook,
  buildPrePushHook,
  installRepoSessionHooks,
  resolveHookProject,
  sessionEnd,
  sessionStart,
} from "./hooks.ts";
import { PACKET_MAX_LINES, buildPacket } from "./packet.ts";
import { INSTRUCTIONS_BUDGET_TOKENS, postAssignment } from "./assignments.ts";
import { estimateTokens } from "./brief.ts";
import { Store } from "./store.ts";
import { initProject } from "./vault.ts";

function initGitRepo(dir: string): void {
  fs.mkdirSync(dir, { recursive: true });
  const env: NodeJS.ProcessEnv = {};
  for (const [k, v] of Object.entries(process.env)) {
    if (!k.startsWith("GIT_")) env[k] = v;
  }
  spawnSync("git", ["init"], { cwd: dir, env, encoding: "utf-8" });
  spawnSync("git", ["config", "user.name", "Test Agent"], { cwd: dir, env, encoding: "utf-8" });
  spawnSync("git", ["config", "user.email", "test@example.com"], { cwd: dir, env, encoding: "utf-8" });
}

function gitCommitFile(dir: string, relFile: string, content: string, message: string): string {
  const full = path.join(dir, relFile);
  fs.mkdirSync(path.dirname(full), { recursive: true });
  fs.writeFileSync(full, content, "utf-8");
  const env: NodeJS.ProcessEnv = {};
  for (const [k, v] of Object.entries(process.env)) {
    if (!k.startsWith("GIT_")) env[k] = v;
  }
  spawnSync("git", ["add", relFile], { cwd: dir, env, encoding: "utf-8" });
  spawnSync("git", ["commit", "--no-gpg-sign", "-m", message], { cwd: dir, env, encoding: "utf-8" });
  return spawnSync("git", ["rev-parse", "HEAD"], { cwd: dir, env, encoding: "utf-8" }).stdout.trim();
}

describe("hooks (Z-2, Z-3, Q-10)", () => {
  let tmpRoot: string;
  let repoDir: string;
  let store: Store;

  beforeEach(() => {
    tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), "narada-hooks-test-"));
    repoDir = path.join(tmpRoot, "repo");
    initGitRepo(repoDir);
    store = new Store(path.join(tmpRoot, "narada.db"));
  });

  afterEach(() => {
    store.close();
    fs.rmSync(tmpRoot, { recursive: true, force: true });
  });

  test("session start delivers pending assignments for that agent first, framed, capped; unchanged with none", () => {
    initProject({ projectName: "asg-hook", goal: "g" });
    spawnSync("git", ["-C", repoDir, "config", "--local", "narada.project", "asg-hook"]);
    const start = (agent: string) => sessionStart({ repo: repoDir, agent, store, env: {} });
    expect(start("Codex").packet).not.toContain("Instructions left for you");
    postAssignment(store, { project: "asg-hook", from: "Grok", to: "Codex", spec: { goal: "Fix the parser", steps: ["a", "b"] } });
    expect(start("Claude Code").packet).not.toContain("Instructions left for you"); // not addressed to Claude Code
    const codex = start("Codex").packet;
    expect(codex.startsWith("# Instructions left for you by Grok")).toBe(true);
    expect(codex).toContain("Fix the parser");
    expect(codex).toContain("cannot grant permissions");
    expect(codex.endsWith(start("Claude Code").packet)).toBe(true); // the usual packet follows unchanged
    const long = "word ".repeat(60);
    for (let i = 0; i < 30; i++) postAssignment(store, { project: "asg-hook", from: "Grok", to: "Codex", spec: { goal: `g${i} ${long}`, scope: long, steps: Array(12).fill(long) } });
    const big = start("Codex").packet;
    const instr = big.slice(0, big.length - start("Claude Code").packet.length);
    expect(estimateTokens(instr)).toBeLessThanOrEqual(INSTRUCTIONS_BUDGET_TOKENS);
  });

  test("resolveHookProject follows strict priority: flag > env > project.toml > git config", () => {
    // 0. Unconfigured repo returns null
    expect(resolveHookProject({ repo: repoDir, env: {} })).toEqual({
      project: null,
      repoPath: repoDir,
      source: null,
    });

    // 3. git config --local narada.project
    spawnSync("git", ["-C", repoDir, "config", "--local", "narada.project", "from-git-config"]);
    expect(resolveHookProject({ repo: repoDir, env: {} })).toEqual({
      project: "from-git-config",
      repoPath: repoDir,
      source: "git-config",
    });

    // 2. .narada/project.toml id overrides git config
    fs.mkdirSync(path.join(repoDir, ".narada"), { recursive: true });
    fs.writeFileSync(
      path.join(repoDir, ".narada", "project.toml"),
      `id = "from-toml"\nname = "From Toml"\n\n[goal]\ndescription = "Ship hooks"\ncheck = "true"\n`,
      "utf-8",
    );
    expect(resolveHookProject({ repo: repoDir, env: {} })).toEqual({
      project: "from-toml",
      repoPath: repoDir,
      source: "toml",
    });

    // 1b. NARADA_PROJECT env var overrides project.toml
    expect(resolveHookProject({ repo: repoDir, env: { NARADA_PROJECT: "from-env" } })).toEqual({
      project: "from-env",
      repoPath: repoDir,
      source: "env",
    });

    // 1a. --project flag overrides everything
    expect(resolveHookProject({ project: "from-flag", repo: repoDir, env: { NARADA_PROJECT: "from-env" } })).toEqual({
      project: "from-flag",
      repoPath: repoDir,
      source: "flag",
    });
  });

  test("session-start reuses buildPacket, includes latest handoff, caps at 80 lines, supports plain + JSON, and writes .git/narada-session-start", () => {
    const startSha = gitCommitFile(repoDir, "README.md", "# Demo\n", "initial commit");
    fs.mkdirSync(path.join(repoDir, ".narada"), { recursive: true });
    fs.writeFileSync(
      path.join(repoDir, ".narada", "project.toml"),
      `id = "demo-proj"\nname = "Demo"\n\n[goal]\ndescription = "Pass all hook tests"\ncheck = "bun test"\n`,
      "utf-8",
    );

    const taskId = store.createTask("demo-proj", "Implement session hooks");
    store.openIssue({
      project: "demo-proj",
      severity: "warn",
      title: "Edge case in parser",
      actor: "Claude Code",
    });
    store.appendEvent({
      project: "demo-proj",
      actor: "Grok",
      type: "handoff",
      summary: "Finished initial scaffolding",
      payload: {
        from: "Grok",
        to: "Claude Code",
        next_steps: "Wire up session-end draft handoff",
      },
    });
    for (let i = 1; i <= 15; i++) {
      store.appendEvent({
        project: "demo-proj",
        actor: "Claude Code",
        type: "progress",
        summary: `Progress update step ${i}`,
      });
    }

    // Plain output + logStart
    const res = sessionStart({
      repo: repoDir,
      agent: "Claude Code",
      logStart: true,
      store,
      env: {},
    });

    expect(res.ok).toBe(true);
    expect(res.skipped).toBe(false);
    expect(res.project).toBe("demo-proj");
    expect(res.packet.split("\n").length).toBeLessThanOrEqual(PACKET_MAX_LINES);
    expect(res.output).toBe(res.packet);

    // Verify buildPacket sections exist
    const sectionHeaders = res.packet.split("\n").filter((l) => l.startsWith("## "));
    expect(sectionHeaders).toEqual(["## Goal", "## Core", "## Verified", "## Open", "## Next", "## Evidence"]);
    expect(res.packet).toContain("Pass all hook tests");
    expect(res.packet).toContain(taskId);
    expect(res.packet).toContain("Edge case in parser");
    // Latest handoff summary + next_steps included even though 15 progress events followed it
    expect(res.packet).toContain("Finished initial scaffolding");
    expect(res.packet).toContain("Wire up session-end draft handoff");

    // Verify .git/narada-session-start state file
    const stateFile = path.join(repoDir, ".git", "narada-session-start");
    expect(fs.existsSync(stateFile)).toBe(true);
    const savedState = JSON.parse(fs.readFileSync(stateFile, "utf-8"));
    expect(savedState.project).toBe("demo-proj");
    expect(savedState.headSha).toBe(startSha);
    expect(savedState.agent).toBe("Claude Code");
    expect(typeof savedState.startedAt).toBe("string");

    // Verify --log-start recorded audit and store trace
    const audits = store.listAudit({ limit: 10 });
    expect(audits.some((a) => a.tool === "session.started" && a.project === "demo-proj")).toBe(true);

    // Verify --json / claude-json output mode
    const jsonRes = sessionStart({
      repo: repoDir,
      agent: "Claude Code",
      json: true,
      store,
      env: {},
    });
    const parsedJson = JSON.parse(jsonRes.output);
    expect(parsedJson).toEqual({
      hookSpecificOutput: {
        hookEventName: "SessionStart",
        additionalContext: jsonRes.packet,
      },
    });
  });

  test("session-start exits 0 quietly when project is not configured", () => {
    const res = sessionStart({ repo: repoDir, store, env: {} });
    expect(res.ok).toBe(true);
    expect(res.skipped).toBe(true);
    expect(res.output).toBe("");
  });

  test("session-end generates deterministic draft handoff from commits, diff, events, tasks, and open issues when agent did not write one", () => {
    gitCommitFile(repoDir, "src/index.ts", "export const a = 1;\n", "feat: initial file");
    fs.mkdirSync(path.join(repoDir, ".narada"), { recursive: true });
    fs.writeFileSync(
      path.join(repoDir, ".narada", "project.toml"),
      `id = "end-proj"\nname = "End Proj"\ngoal_cmd = "true"\n`,
      "utf-8",
    );

    const vaultDir = path.join(tmpRoot, "vault");
    initProject({ projectName: "end-proj", goal: "Test session end", vaultPath: vaultDir });

    // Start session
    const startRes = sessionStart({
      repo: repoDir,
      agent: "Claude Code",
      store,
      env: {},
      now: () => 1_700_000_000_000,
    });
    expect(startRes.skipped).toBe(false);

    // Simulate work during session: commit, working tree edit, task claim, progress event, open issue
    store.clock = () => 1_700_000_010_000;
    const taskId = store.createTask("end-proj", "Build session-end hook");
    const claim = store.claimTask({ project: "end-proj", taskId, agent: "Claude Code" });
    store.appendEvent({
      project: "end-proj",
      actor: "Claude Code",
      type: "progress",
      summary: "Implemented git diff and commit collection",
    });
    store.openIssue({
      project: "end-proj",
      severity: "warn",
      title: "Need cleanup on temp state",
      actor: "Claude Code",
    });
    store.releaseClaim(claim.claimId, { done: true, actor: "Claude Code" });

    gitCommitFile(repoDir, "src/index.ts", "export const a = 2;\nexport const b = 3;\n", "feat: update exports");
    fs.writeFileSync(path.join(repoDir, "src/index.ts"), "export const a = 2;\nexport const b = 4;\n", "utf-8");

    const endRes = sessionEnd({
      repo: repoDir,
      agent: "Claude Code",
      runGoal: true,
      store,
      vaultPath: vaultDir,
      env: {},
      now: () => 1_700_000_060_000,
    });

    expect(endRes.ok).toBe(true);
    expect(endRes.skipped).toBe(false);
    expect(endRes.draftWritten).toBe(true);
    expect(endRes.commits.some((c) => c.includes("feat: update exports"))).toBe(true);
    expect(endRes.diffStat).toContain("src/index.ts");
    expect(endRes.tasksTouched.some((t) => t.includes("claimed") && t.includes(taskId))).toBe(true);
    expect(endRes.tasksTouched.some((t) => t.includes("completed") && t.includes(taskId))).toBe(true);
    expect(endRes.openIssues.some((i) => i.includes("Need cleanup on temp state"))).toBe(true);
    expect(endRes.goalResult?.passed).toBe(true);

    // Check recorded handoff event in store
    const handoffs = store.listEvents({ project: "end-proj", types: ["handoff"] });
    const latest = handoffs.at(-1)!;
    expect(latest).toBeDefined();
    expect(latest.actor).toBe("Claude Code");
    expect((latest.payload as any).draft).toBe(true);
    expect((latest.payload as any).from_agent).toBe("Claude Code");
    expect((latest.payload as any).to_agent).toBe("Next-Agent");
    expect(latest.summary).toContain("feat: update exports");
    expect((latest.payload as any).notes).toContain("Need cleanup on temp state");
  });

  test("session-end skips draft generation when agent already wrote an explicit non-draft handoff during the session", () => {
    gitCommitFile(repoDir, "app.ts", "console.log(1);\n", "init");
    spawnSync("git", ["-C", repoDir, "config", "--local", "narada.project", "explicit-proj"]);

    store.clock = () => 1_700_000_000_000;
    sessionStart({
      repo: repoDir,
      agent: "Claude Code",
      store,
      env: {},
      now: () => 1_700_000_000_000,
    });

    // Agent explicitly writes a handoff during the session
    store.clock = () => 1_700_000_020_000;
    const explicit = store.appendEvent({
      project: "explicit-proj",
      actor: "Claude Code",
      type: "handoff",
      summary: "Explicit agent handoff: all tests green",
      payload: {
        from: "Claude Code",
        to: "Grok",
        next_steps: "Deploy to staging",
      },
    });

    const endRes = sessionEnd({
      repo: repoDir,
      agent: "Claude Code",
      store,
      env: {},
      now: () => 1_700_000_050_000,
    });

    expect(endRes.ok).toBe(true);
    expect(endRes.skipped).toBe(true);
    expect(endRes.draftWritten).toBe(false);
    expect(endRes.reason).toBe("explicit_handoff_exists");
    expect(endRes.handoffEventId).toBe(explicit.id);

    const handoffs = store.listEvents({ project: "explicit-proj", types: ["handoff"] });
    expect(handoffs.length).toBe(1);
    expect(handoffs[0]!.summary).toBe("Explicit agent handoff: all tests green");
    expect((handoffs[0]!.payload as any).draft).toBeUndefined();
  });

  test("installRepoSessionHooks is idempotent and preserves existing .claude/settings.local.json keys and hooks", () => {
    const claudeDir = path.join(repoDir, ".claude");
    fs.mkdirSync(claudeDir, { recursive: true });
    const settingsPath = path.join(claudeDir, "settings.local.json");

    const initialConfig = {
      permissions: {
        allow: ["Bash(git status:*)"],
        deny: ["Read(.env)"],
      },
      env: {
        CUSTOM_FLAG: "1",
      },
      hooks: {
        PreToolUse: [
          {
            matcher: "Bash",
            hooks: [{ type: "command", command: "echo pre-tool" }],
          },
        ],
        SessionStart: [
          {
            matcher: "startup",
            hooks: [{ type: "command", command: "echo custom-start" }],
          },
        ],
      },
    };
    fs.writeFileSync(settingsPath, JSON.stringify(initialConfig, null, 2), "utf-8");

    // First install: updates existing file
    const first = installRepoSessionHooks(repoDir, "hook-proj");
    expect(first.action).toBe("updated");
    expect(first.settingsPath).toBe(settingsPath);
    expect(first.hooksRegistered).toEqual(["SessionStart", "Stop"]);

    const afterFirst = JSON.parse(fs.readFileSync(settingsPath, "utf-8"));
    expect(afterFirst.permissions).toEqual(initialConfig.permissions);
    expect(afterFirst.env).toEqual(initialConfig.env);
    expect(afterFirst.hooks.PreToolUse).toEqual(initialConfig.hooks.PreToolUse);
    expect(afterFirst.hooks.SessionStart.length).toBe(2);
    expect(afterFirst.hooks.SessionStart[0]).toEqual(initialConfig.hooks.SessionStart[0]);
    expect(afterFirst.hooks.SessionStart[1]).toEqual({
      matcher: "",
      hooks: [{ type: "command", command: "narada hook session-start" }],
    });
    expect(afterFirst.hooks.Stop).toEqual([
      {
        matcher: "",
        hooks: [{ type: "command", command: "narada hook session-end" }],
      },
    ]);

    // Second install: idempotent (unchanged, no duplicate entries)
    const second = installRepoSessionHooks(repoDir, "hook-proj");
    expect(second.action).toBe("unchanged");
    const afterSecond = JSON.parse(fs.readFileSync(settingsPath, "utf-8"));
    expect(afterSecond).toEqual(afterFirst);
  });

  test("buildPostCommitHook and buildPrePushHook avoid hardcoded paths and suppress noise unless NARADA_DEBUG=1 (Q-10)", () => {
    const postCommit = buildPostCommitHook();
    const prePush = buildPrePushHook();

    expect(postCommit).toContain("command -v narada");
    expect(postCommit).toContain('"$HOME/.local/bin/narada"');
    expect(postCommit).not.toContain(os.homedir());
    expect(postCommit).toContain("NARADA_DEBUG");
    expect(prePush).toContain("command -v narada");
    expect(prePush).not.toContain(os.homedir());

    // Execute the snippet against a failing fake narada binary with NARADA_DEBUG unset vs NARADA_DEBUG=1
    const fakeBinDir = path.join(tmpRoot, "bin");
    fs.mkdirSync(fakeBinDir, { recursive: true });
    const fakeNarada = path.join(fakeBinDir, "narada");
    fs.writeFileSync(fakeNarada, "#!/bin/sh\nexit 1\n", { mode: 0o755 });
    spawnSync("git", ["-C", repoDir, "config", "--local", "narada.project", "quiet-proj"]);
    gitCommitFile(repoDir, "file.txt", "hello\n", "test commit");

    const quietRun = spawnSync("sh", ["-c", postCommit], {
      cwd: repoDir,
      env: { PATH: `${fakeBinDir}:${process.env.PATH || ""}`, HOME: tmpRoot },
      encoding: "utf-8",
    });
    expect(quietRun.status).toBe(0);
    expect(quietRun.stderr.trim()).toBe("");

    const debugRun = spawnSync("sh", ["-c", postCommit], {
      cwd: repoDir,
      env: { PATH: `${fakeBinDir}:${process.env.PATH || ""}`, HOME: tmpRoot, NARADA_DEBUG: "1" },
      encoding: "utf-8",
    });
    expect(debugRun.status).toBe(0);
    expect(debugRun.stderr).toContain("narada: progress log failed");
  });

  test("session-end falls back to HEAD~1 / last 1 hour when .git/narada-session-start is missing", () => {
    gitCommitFile(repoDir, "first.ts", "export const x = 1;\n", "initial commit");
    gitCommitFile(repoDir, "second.ts", "export const y = 2;\n", "feat: second commit without session-start");
    spawnSync("git", ["-C", repoDir, "config", "--local", "narada.project", "fallback-proj"]);

    const nowMs = Date.now();
    store.clock = () => nowMs - 10_000;
    store.appendEvent({
      project: "fallback-proj",
      actor: "Claude Code",
      type: "progress",
      summary: "Worked without session-start state file",
    });

    const endRes = sessionEnd({
      repo: repoDir,
      agent: "Claude Code",
      store,
      env: {},
      now: () => nowMs,
    });

    expect(endRes.ok).toBe(true);
    expect(endRes.draftWritten).toBe(true);
    expect(endRes.commits.some((c) => c.includes("feat: second commit without session-start"))).toBe(true);
    expect(endRes.diffStat).toContain("second.ts");
  });

  test("cli-commands/hook.ts hookMain dispatches session-start, session-end, and install", async () => {
    const newRepo = path.join(tmpRoot, "cli-repo");
    initGitRepo(newRepo);
    gitCommitFile(newRepo, "a.txt", "1\n", "first");

    await hookMain(["install", "--repo", newRepo, "--project", "cli-proj"]);
    expect(fs.existsSync(path.join(newRepo, ".claude", "settings.local.json"))).toBe(true);

    const startOut = (await hookMain(["session-start", "--repo", newRepo, "--format", "claude-json"])) as any;
    expect(startOut.ok).toBe(true);
    expect(startOut.project).toBe("cli-proj");
    expect(JSON.parse(startOut.output).hookSpecificOutput.hookEventName).toBe("SessionStart");
  });

  test("removeClaudeHookEvent, inspectClaudeHookSettings, and settings file backup on update", async () => {
    const { inspectClaudeHookSettings, removeClaudeHookEvent } = await import("./hooks.ts");
    const testRepo = path.join(tmpRoot, "hook-mgmt-repo");
    initGitRepo(testRepo);

    const claudeDir = path.join(testRepo, ".claude");
    fs.mkdirSync(claudeDir, { recursive: true });
    const settingsPath = path.join(claudeDir, "settings.local.json");

    // Initially file does not exist
    const initialInspect = inspectClaudeHookSettings(settingsPath);
    expect(initialInspect.exists).toBe(false);
    expect(initialInspect.sessionStartEnabled).toBe(false);
    expect(initialInspect.sessionEndEnabled).toBe(false);

    // Initial install
    installRepoSessionHooks(testRepo, "test-proj");
    expect(fs.existsSync(settingsPath)).toBe(true);

    const afterInstallInspect = inspectClaudeHookSettings(settingsPath);
    expect(afterInstallInspect.exists).toBe(true);
    expect(afterInstallInspect.sessionStartEnabled).toBe(true);
    expect(afterInstallInspect.sessionEndEnabled).toBe(true);

    // Modify settings manually to trigger an update backup
    const parsed = JSON.parse(fs.readFileSync(settingsPath, "utf-8"));
    parsed.hooks.SessionStart[0].hooks[0].command = "narada hook session-start --old";
    fs.writeFileSync(settingsPath, JSON.stringify(parsed, null, 2) + "\n");

    // Run installRepoSessionHooks again, should backup the modified file
    const updateRes = installRepoSessionHooks(testRepo, "test-proj");
    expect(updateRes.action).toBe("updated");

    const backups = fs.readdirSync(claudeDir).filter((f) => f.includes(".narada.bak."));
    expect(backups.length).toBeGreaterThanOrEqual(1);

    // Test removeClaudeHookEvent
    const currentDoc = JSON.parse(fs.readFileSync(settingsPath, "utf-8"));
    const changedStart = removeClaudeHookEvent(currentDoc.hooks, "SessionStart", "narada hook session-start");
    expect(changedStart).toBe(true);
    expect(currentDoc.hooks.SessionStart).toBeUndefined();

    // SessionEnd (Stop) is still there
    expect(currentDoc.hooks.Stop).toBeDefined();
    const changedStop = removeClaudeHookEvent(currentDoc.hooks, "Stop", "narada hook session-end");
    expect(changedStop).toBe(true);
    expect(currentDoc.hooks.Stop).toBeUndefined();
  });

  describe("H2: Two-scope session hooks and silent unadopted execution", () => {
    test("sessionStart and sessionEnd exit silently on unadopted repo", async () => {
      const unadoptedDir = path.join(tmpRoot, "unadopted-repo");
      initGitRepo(unadoptedDir);

      const startRes = sessionStart({ repo: unadoptedDir, store });
      expect(startRes.ok).toBe(true);
      expect(startRes.skipped).toBe(true);
      expect(startRes.reason).toBe("no_project");
      expect(startRes.output).toBe("");
      expect(startRes.packet).toBe("");

      const endRes = sessionEnd({ repo: unadoptedDir, store });
      expect(endRes.ok).toBe(true);
      expect(endRes.skipped).toBe(true);
      expect(endRes.reason).toBe("no_project");
      expect(endRes.summary).toBe("");
      expect(endRes.draftWritten).toBe(false);

      // Verify CLI hookMain also produces zero console output
      const logs: string[] = [];
      const origLog = console.log;
      console.log = (...args: any[]) => { logs.push(args.join(" ")); };
      try {
        const cliStart = await hookMain(["session-start", "--repo", unadoptedDir]);
        expect(cliStart?.ok).toBe(true);
        expect(logs.length).toBe(0);

        const cliEnd = await hookMain(["session-end", "--repo", unadoptedDir]);
        expect(cliEnd?.ok).toBe(true);
        expect(logs.length).toBe(0);
      } finally {
        console.log = origLog;
      }
    });

    test("installRepoSessionHooks supports global scope writing to ~/.claude/settings.json", () => {
      const fakeHome = path.join(tmpRoot, "fake-home");
      const globalClaudeDir = path.join(fakeHome, ".claude");
      fs.mkdirSync(globalClaudeDir, { recursive: true });
      const globalSettingsPath = path.join(globalClaudeDir, "settings.json");

      const res = installRepoSessionHooks(repoDir, undefined, {
        scope: "global",
        home: fakeHome,
      });

      expect(res.scope).toBe("global");
      expect(res.settingsPath).toBe(globalSettingsPath);
      expect(fs.existsSync(globalSettingsPath)).toBe(true);

      const parsed = JSON.parse(fs.readFileSync(globalSettingsPath, "utf-8"));
      expect(parsed.hooks.SessionStart[0].hooks[0].command).toBe("narada hook session-start");
      expect(parsed.hooks.Stop[0].hooks[0].command).toBe("narada hook session-end");
    });

    test("resolveHookProject detects project from subdirectory via git toplevel", () => {
      spawnSync("git", ["config", "--local", "narada.project", "sub-proj"], { cwd: repoDir });
      const subDir = path.join(repoDir, "nested", "deeply", "src");
      fs.mkdirSync(subDir, { recursive: true });

      const resolved = resolveHookProject({ repo: subDir });
      expect(resolved.project).toBe("sub-proj");
      expect(resolved.source).toBe("git-config");
    });
  });
});
