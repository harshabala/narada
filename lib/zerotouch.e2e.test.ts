import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import { spawn, spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { command as connectCliCommand } from "../cli-commands/connect.ts";
import { waitForApproval } from "./approvals.ts";
import { connectAgents, getConnectStatus } from "./connect.ts";
import { installRepoSessionHooks, sessionEnd, sessionStart } from "./hooks.ts";
import { PACKET_MAX_LINES } from "./packet.ts";
import { resolveObsidianVault, resolveVault } from "./paths.ts";
import { initRepoProject, readProjectToml, writeProjectToml } from "./project.ts";
import { projectProject } from "./projection.ts";
import { runSchedulerTick } from "./scheduler.ts";
import { getBridgeToken, loadOrCreateHumanToken } from "./security.ts";
import { closeStore, openStore, type Store } from "./store.ts";
import { callTool } from "./tools.ts";
import { adoptProject, createHandoff, listProjects } from "./vault.ts";

const REPO_ROOT = path.resolve(import.meta.dir, "..");

const ENV_KEYS = [
  "HOME",
  "NARADA_HOME",
  "NARADA_DB_PATH",
  "NARADA_EXPORT_DIR",
  "OBSIDIAN_VAULT_PATH",
  "NARADA_SKIP_VAULT_GIT",
  "NARADA_EXECUTOR",
  "NARADA_EXECUTOR_PERMISSIONS",
  "NARADA_PROJECTION",
  "PATH",
] as const;

function cleanGitEnv(baseEnv: NodeJS.ProcessEnv = process.env): NodeJS.ProcessEnv {
  const env: NodeJS.ProcessEnv = {};
  for (const [k, v] of Object.entries(baseEnv)) {
    if (!k.startsWith("GIT_")) env[k] = v;
  }
  return env;
}

function initGitRepo(dir: string, env: NodeJS.ProcessEnv): void {
  fs.mkdirSync(dir, { recursive: true });
  const gEnv = cleanGitEnv(env);
  spawnSync("git", ["init"], { cwd: dir, env: gEnv, encoding: "utf-8" });
  spawnSync("git", ["config", "user.name", "ZeroTouch Test"], { cwd: dir, env: gEnv, encoding: "utf-8" });
  spawnSync("git", ["config", "user.email", "zerotouch@example.com"], { cwd: dir, env: gEnv, encoding: "utf-8" });
}

function gitCommitFile(dir: string, relFile: string, content: string, message: string, env: NodeJS.ProcessEnv): string {
  const full = path.join(dir, relFile);
  fs.mkdirSync(path.dirname(full), { recursive: true });
  fs.writeFileSync(full, content, "utf-8");
  const gEnv = cleanGitEnv(env);
  spawnSync("git", ["add", relFile], { cwd: dir, env: gEnv, encoding: "utf-8" });
  spawnSync("git", ["commit", "--no-gpg-sign", "-m", message], { cwd: dir, env: gEnv, encoding: "utf-8" });
  const rev = spawnSync("git", ["rev-parse", "HEAD"], { cwd: dir, env: gEnv, encoding: "utf-8" });
  return rev.stdout ? rev.stdout.trim() : "";
}

function installFakeVendorBins(binDir: string, invocationsLog: string, stdinCaptureFile: string): Record<string, string> {
  fs.mkdirSync(binDir, { recursive: true, mode: 0o700 });
  const bins: Record<string, string> = {};

  // Fake `claude` binary: handles both `claude mcp ...` registration and `claude -p --output-format stream-json ...` execution
  const claudePath = path.join(binDir, "claude");
  const claudeScript = `#!/bin/sh
echo "claude $*" >> "${invocationsLog}"
if [ "$1" = "-p" ]; then
  cat > "${stdinCaptureFile}"
  touch .done
  printf '%s\\n' '{"type":"assistant","message":{"content":[{"type":"text","text":"Implemented feature X and created .done artifact"}]}}'
  printf '%s\\n' '{"type":"result","subtype":"success","is_error":false,"result":"Implemented feature X and created .done artifact"}'
  exit 0
fi
exit 0
`;
  fs.writeFileSync(claudePath, claudeScript, { mode: 0o755 });
  fs.chmodSync(claudePath, 0o755);
  bins.claude = claudePath;

  for (const name of ["codex", "grok", "agy", "narada"]) {
    const p = path.join(binDir, name);
    const script = `#!/bin/sh
echo "${name} $*" >> "${invocationsLog}"
exit 0
`;
    fs.writeFileSync(p, script, { mode: 0o755 });
    fs.chmodSync(p, 0o755);
    bins[name] = p;
  }

  return bins;
}

function runConnect(
  args: string[],
  opts: { env: Record<string, string | undefined>; home: string; naradaHome: string },
): { stdout: string; parsed?: any } {
  const logs: string[] = [];
  const origLog = console.log;
  const prevHome = process.env.HOME;
  const prevNaradaHome = process.env.NARADA_HOME;
  const prevPath = process.env.PATH;

  process.env.HOME = opts.home;
  process.env.NARADA_HOME = opts.naradaHome;
  if (opts.env.PATH !== undefined) process.env.PATH = opts.env.PATH;

  console.log = (...items: unknown[]) => logs.push(items.map(String).join(" "));
  try {
    connectCliCommand.run(args);
  } finally {
    console.log = origLog;
    if (prevHome === undefined) delete process.env.HOME;
    else process.env.HOME = prevHome;
    if (prevNaradaHome === undefined) delete process.env.NARADA_HOME;
    else process.env.NARADA_HOME = prevNaradaHome;
    if (prevPath === undefined) delete process.env.PATH;
    else process.env.PATH = prevPath;
  }

  const stdout = logs.join("\n").trim();
  if (args.includes("--json") && stdout) {
    return { stdout, parsed: JSON.parse(stdout) };
  }
  return { stdout };
}

describe("§3.1 Zero-Touch & §3.2 Clean-Home E2E", () => {
  let savedEnv: Record<string, string | undefined>;
  let tmpRoot: string;
  let tmpHome: string;
  let tmpNaradaHome: string;
  let tmpBinDir: string;
  let exportDir: string;
  let repoDir: string;
  let invocationsLog: string;
  let stdinCaptureFile: string;
  let env: Record<string, string>;
  let store: Store;

  beforeEach(() => {
    savedEnv = Object.fromEntries(ENV_KEYS.map((k) => [k, process.env[k]]));
    closeStore();

    tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), "narada-zerotouch-e2e-"));
    tmpHome = path.join(tmpRoot, "home");
    tmpNaradaHome = path.join(tmpHome, ".narada");
    tmpBinDir = path.join(tmpRoot, "bin");
    repoDir = path.join(tmpRoot, "ZeroTouch");
    invocationsLog = path.join(tmpRoot, "vendor-invocations.log");
    stdinCaptureFile = path.join(tmpRoot, "claude-stdin-packet.txt");

    fs.mkdirSync(tmpHome, { recursive: true, mode: 0o700 });
    fs.mkdirSync(tmpNaradaHome, { recursive: true, mode: 0o700 });
    installFakeVendorBins(tmpBinDir, invocationsLog, stdinCaptureFile);

    // Complete clean-home isolation: no OBSIDIAN_VAULT_PATH, no NARADA_EXPORT_DIR, no iCloud folder
    delete process.env.OBSIDIAN_VAULT_PATH;
    delete process.env.NARADA_EXPORT_DIR;
    process.env.HOME = tmpHome;
    process.env.NARADA_HOME = tmpNaradaHome;
    process.env.NARADA_DB_PATH = path.join(tmpNaradaHome, "narada.db");
    process.env.NARADA_SKIP_VAULT_GIT = "1";
    process.env.PATH = `${tmpBinDir}${path.delimiter}${savedEnv.PATH || "/usr/bin:/bin"}`;

    const resolvedVault = resolveVault(process.env, tmpHome);
    exportDir = resolvedVault.path;

    env = {
      HOME: tmpHome,
      NARADA_HOME: tmpNaradaHome,
      NARADA_DB_PATH: path.join(tmpNaradaHome, "narada.db"),
      NARADA_SKIP_VAULT_GIT: "1",
      PATH: process.env.PATH,
    };

    store = openStore();
  });

  afterEach(() => {
    closeStore();
    for (const k of ENV_KEYS) {
      if (savedEnv[k] === undefined) delete process.env[k];
      else process.env[k] = savedEnv[k];
    }
    if (tmpRoot && fs.existsSync(tmpRoot)) {
      fs.rmSync(tmpRoot, { recursive: true, force: true });
    }
  });

  test("complete zero-touch loop from a clean HOME without Obsidian, iCloud, or clipboard plumbing", async () => {
    // =========================================================================
    // 0. Verify Clean-Home Isolation (§3.2, O-2, O-8)
    // =========================================================================
    expect(process.env.OBSIDIAN_VAULT_PATH).toBeUndefined();
    expect(process.env.NARADA_EXPORT_DIR).toBeUndefined();
    expect(fs.existsSync(path.join(tmpHome, "Library", "Mobile Documents"))).toBe(false);

    const vaultInfo = resolveVault(env, tmpHome);
    expect(vaultInfo).toEqual({
      path: path.join(tmpHome, ".narada", "export"),
      source: "default",
    });
    expect(resolveObsidianVault(env, tmpHome)).toBeNull();

    // =========================================================================
    // Step 1 — Clean-Home Init, Adopt & Connect (§3.2, Z-1)
    // =========================================================================
    initGitRepo(repoDir, env);
    const initialSha = gitCommitFile(
      repoDir,
      "README.md",
      "# ZeroTouch\n",
      "chore: initial repository commit",
      env,
    );
    expect(initialSha).toMatch(/^[0-9a-f]{40}$/);

    // Initialize repo project in clean home export dir and enable supervisor.autostart = true
    const initRes = initRepoProject(repoDir, {
      goal: "Ship zero-touch loop",
      vaultPath: exportDir,
    });
    expect(initRes.id).toBe("ZeroTouch");
    expect(initRes.tomlCreated).toBe(true);

    writeProjectToml(
      repoDir,
      {
        id: "ZeroTouch",
        name: "ZeroTouch",
        goal: {
          description: "Ship zero-touch loop",
          check: "test -f .done",
        },
        supervisor: {
          autostart: true,
          max_cycles: 5,
          max_minutes: 60,
          claim_ttl_s: 300,
        },
      },
      { overwrite: true },
    );

    const parsedToml = readProjectToml(repoDir);
    expect(parsedToml?.id).toBe("ZeroTouch");
    expect(parsedToml?.goal?.description).toBe("Ship zero-touch loop");
    expect(parsedToml?.goal?.check).toBe("test -f .done");
    expect(parsedToml?.supervisor?.autostart).toBe(true);

    // Adopt repo & install session hooks
    const adoptRes = adoptProject({
      repoPath: repoDir,
      projectName: "ZeroTouch",
      vaultPath: exportDir,
    });
    expect(adoptRes.projectName).toBe("ZeroTouch");
    const hookInstallRes = installRepoSessionHooks(repoDir, "ZeroTouch");
    expect(hookInstallRes.hooksRegistered).toEqual(["SessionStart", "Stop"]);
    expect(fs.existsSync(path.join(repoDir, ".claude", "settings.local.json"))).toBe(true);

    // Connect all 4 fake vendor CLIs in clean home
    const connectApply = runConnect(["--yes"], {
      env,
      home: tmpHome,
      naradaHome: tmpNaradaHome,
    });
    expect(connectApply.stdout).toContain("Narada connect (applied");

    const statusOut = runConnect(["--status", "--json"], {
      env,
      home: tmpHome,
      naradaHome: tmpNaradaHome,
    });
    expect(statusOut.parsed).toBeDefined();
    expect(
      statusOut.parsed.agents.map((a: any) => [a.agent, a.installed, a.registered, a.registrationState]),
    ).toEqual([
      ["claude", true, true, "registered"],
      ["codex", true, true, "registered"],
      ["grok", true, true, "registered"],
      ["agy", true, true, "registered"],
    ]);

    // Also verify programmatic getConnectStatus + connectAgents idempotency
    const statusDirect = getConnectStatus({ env, home: tmpHome, naradaHome: tmpNaradaHome });
    expect(statusDirect.agents.every((a) => a.installed && a.registered)).toBe(true);
    const secondConnect = connectAgents({ yes: true, env, home: tmpHome, naradaHome: tmpNaradaHome });
    expect(secondConnect.plans.map((p) => p.action)).toEqual(["noop", "noop", "noop", "noop"]);

    // =========================================================================
    // Step 2 — Automatic Context Injection at Session Start (§3.1a, Z-2)
    // =========================================================================
    createHandoff({
      projectName: "ZeroTouch",
      fromAgent: "Grok",
      toAgent: "Claude Code",
      summary: "Implement feature X and create .done",
      nextSteps: "Write src/feature-x.ts and create .done",
      notes: "Clean-home zero-touch verification",
      vaultPath: exportDir,
    });

    const startJsonRes = sessionStart({
      repo: repoDir,
      env,
      agent: "Claude Code",
      format: "claude-json",
      logStart: true,
      store,
    });
    expect(startJsonRes.ok).toBe(true);
    expect(startJsonRes.skipped).toBe(false);
    expect(startJsonRes.project).toBe("ZeroTouch");
    expect(startJsonRes.packet.split("\n").length).toBeLessThanOrEqual(PACKET_MAX_LINES);

    const claudeHookPayload = JSON.parse(startJsonRes.output);
    expect(claudeHookPayload.hookSpecificOutput.hookEventName).toBe("SessionStart");
    const injectedContext: string = claudeHookPayload.hookSpecificOutput.additionalContext;
    expect(injectedContext).toBe(startJsonRes.packet);
    expect(injectedContext.split("\n").length).toBeLessThanOrEqual(80);
    expect(injectedContext).toContain("Ship zero-touch loop");
    expect(injectedContext).toContain("Implement feature X and create .done");
    expect(injectedContext).toContain("Write src/feature-x.ts and create .done");

    const startPlainRes = sessionStart({
      repo: repoDir,
      env,
      agent: "Claude Code",
      format: "plain",
      store,
    });
    expect(startPlainRes.output).toBe(startPlainRes.packet);
    expect(startPlainRes.output).toContain("Implement feature X and create .done");

    const sessionStartFile = path.join(repoDir, ".git", "narada-session-start");
    expect(fs.existsSync(sessionStartFile)).toBe(true);
    const savedStartState = JSON.parse(fs.readFileSync(sessionStartFile, "utf-8"));
    expect(savedStartState.project).toBe("ZeroTouch");
    expect(savedStartState.agent).toBe("Claude Code");
    expect(savedStartState.headSha).toBe(initialSha);

    // =========================================================================
    // Step 3 — Agent Claims Task, Posts Events, Hits Approval Gate,
    //          Human Resolves in 1 Action (§3.1b, §3.1e, Z-5)
    // =========================================================================
    const task1Id = store.createTask("ZeroTouch", "Implement feature X module");
    const claim1 = store.claimTask({
      project: "ZeroTouch",
      taskId: task1Id,
      agent: "Claude Code",
      ttlSeconds: 300,
    });
    expect(claim1.taskId).toBe(task1Id);

    store.appendEvent({
      project: "ZeroTouch",
      actor: "Claude Code",
      type: "progress",
      summary: "Built feature X core logic; requesting permission for production migration",
    });

    const port = 4792;
    const base = `http://127.0.0.1:${port}`;
    const agentToken = getBridgeToken();
    const humanToken = loadOrCreateHumanToken();
    expect(humanToken).not.toBe(agentToken);

    const bridgeEnv = {
      ...env,
      PORT: String(port),
    };
    const bridge = spawn(process.execPath, ["run", "http-server.ts"], {
      cwd: REPO_ROOT,
      env: bridgeEnv,
      stdio: "ignore",
    });

    try {
      for (let i = 0; i < 100; i++) {
        try {
          if ((await fetch(`${base}/health`)).ok) break;
        } catch {}
        await Bun.sleep(40);
      }

      // Agent raises approval request via HTTP POST /api/approvals/request
      const reqRes = await fetch(`${base}/api/approvals/request`, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${agentToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          project: "ZeroTouch",
          agent: "Claude Code",
          actionSummary: "Execute schema migration for feature X",
          metadata: { kind: "execute", command: "bun run migrate" },
        }),
      });
      expect(reqRes.status).toBe(200);
      const reqBody = (await reqRes.json()) as any;
      const approvalId: string = reqBody.approval_id;
      expect(reqBody.approval.status).toBe("pending");

      // Executor waits in-flow on the approval
      const waitingApprovalPromise = waitForApproval(store, approvalId, {
        pollMs: 15,
        timeoutMs: 5000,
      });

      // Security invariant: Agent token MUST receive 403 Forbidden on HTTP POST /api/approvals/resolve
      const selfApproveHttp = await fetch(`${base}/api/approvals/resolve`, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${agentToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          approvalId,
          decision: "approved",
          reason: "self-approving as agent",
        }),
      });
      expect(selfApproveHttp.status).toBe(403);
      expect(((await selfApproveHttp.json()) as any).error).toContain("Forbidden");

      // Security invariant: Agent token MUST also be rejected on MCP narada_resolve_approval
      const selfApproveMcp = callTool(
        "narada_resolve_approval",
        {
          approval_id: approvalId,
          decision: "approved",
          human_token: agentToken,
        },
        { store, transport: "stdio" },
      );
      expect(selfApproveMcp.isError).toBe(true);
      expect(selfApproveMcp.content[0]!.text).toContain("403 Forbidden");

      // Human resolves in 1 action using human.token
      const humanApproveHttp = await fetch(`${base}/api/approvals/resolve`, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${humanToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          approvalId,
          decision: "approved",
          resolvedBy: "pm-human",
          reason: "approved migration in 1 click",
        }),
      });
      expect(humanApproveHttp.status).toBe(200);
      const resolvedBody = (await humanApproveHttp.json()) as any;
      expect(resolvedBody.approval.status).toBe("approved");

      // Waiting promise resolves immediately to approved
      const waited = await waitingApprovalPromise;
      expect(waited.status).toBe("approved");
      expect(waited.resolvedBy).toBe("pm-human");
    } finally {
      bridge.kill();
    }

    // Complete the claimed task
    store.releaseClaim(claim1.claimId, { done: true, actor: "Claude Code" });
    expect(store.listTasks("ZeroTouch").find((t) => t.id === task1Id)?.status).toBe("done");

    // =========================================================================
    // Step 4 — Automatic Deterministic Handoff at Session End (§3.1c, Z-3)
    // =========================================================================
    const commitSha = gitCommitFile(
      repoDir,
      "src/feature-x.ts",
      "export const featureX = () => 'ready';\n",
      "feat: implement feature X module",
      env,
    );
    expect(commitSha).not.toBe(initialSha);

    const endRes = sessionEnd({
      repo: repoDir,
      env,
      agent: "Claude Code",
      runGoal: true,
      store,
      vaultPath: exportDir,
    });
    expect(endRes.ok).toBe(true);
    expect(endRes.skipped).toBe(false);
    expect(endRes.draftWritten).toBe(true);
    expect(endRes.commits.some((c) => c.includes("feat: implement feature X module"))).toBe(true);
    expect(endRes.diffStat).toContain("src/feature-x.ts");
    expect(endRes.tasksTouched.some((t) => t.includes(task1Id))).toBe(true);
    // Goal check `test -f .done` has not passed yet because .done is created in the next session
    expect(endRes.goalResult?.passed).toBe(false);

    const handoffEvents = store.listEvents({ project: "ZeroTouch", types: ["handoff"] });
    const draftHandoff = handoffEvents.at(-1)!;
    expect(draftHandoff).toBeDefined();
    expect(draftHandoff.actor).toBe("Claude Code");
    expect((draftHandoff.payload as any).draft).toBe(true);
    expect(draftHandoff.summary).toContain("feat: implement feature X module");

    // =========================================================================
    // Step 5 — Unattended Supervisor Scheduler Dispatches Next Session (§3.1d, Z-4)
    // =========================================================================
    // Ensure initProject exists in default vault path as well so supervisor writeHandoff succeeds cleanly
    const schedulerEnv = {
      ...env,
      NARADA_EXECUTOR: "claude",
      NARADA_EXECUTOR_PERMISSIONS: "allow-all",
    };
    process.env.NARADA_EXECUTOR = "claude";
    process.env.NARADA_EXECUTOR_PERMISSIONS = "allow-all";

    // Tick 1: Scheduler discovers ZeroTouch (autostart = true), sees goal check fail,
    // auto-creates & claims the goal task, and dispatches fake `claude` binary which creates `.done`
    const tick1 = await runSchedulerTick({
      store,
      env: schedulerEnv,
      projectRoots: [repoDir],
    });
    expect(tick1.ran).toEqual(["ZeroTouch"]);
    expect(tick1.results[0]?.action).toBe("cycle");
    expect(tick1.results[0]?.ok).toBe(true);
    expect(fs.existsSync(path.join(repoDir, ".done"))).toBe(true);

    // Verify the fake `claude` executor received the automatically built context packet via stdin
    expect(fs.existsSync(stdinCaptureFile)).toBe(true);
    const executorStdin = fs.readFileSync(stdinCaptureFile, "utf-8");
    expect(executorStdin).toContain("## Goal");
    expect(executorStdin).toContain("Ship zero-touch loop");
    expect(executorStdin).toContain("feat: implement feature X module");

    // Tick 2: Scheduler re-runs goal check (`test -f .done`), sees it pass, and marks project completed
    const tick2 = await runSchedulerTick({
      store,
      env: schedulerEnv,
      projectRoots: [repoDir],
    });
    expect(tick2.ran).toEqual(["ZeroTouch"]);
    expect(tick2.results[0]?.action).toBe("goal_passed");
    expect(tick2.results[0]?.ok).toBe(true);

    const doneEvents = store.listEvents({ project: "ZeroTouch", types: ["done"] });
    expect(doneEvents.length).toBeGreaterThanOrEqual(1);
    expect(doneEvents.at(-1)?.summary).toContain("goal check passed; project complete");

    const goalCheckEvents = store.listEvents({ project: "ZeroTouch", types: ["goal_check"] });
    expect(goalCheckEvents.length).toBeGreaterThanOrEqual(2);
    expect((goalCheckEvents.at(-1)?.payload as any)?.passed).toBe(true);
    expect(store.listTasks("ZeroTouch").every((t) => t.status === "done")).toBe(true);

    // Project to clean-home export dir and verify exported files exist with zero iCloud/Obsidian dependency
    projectProject("ZeroTouch", exportDir, { store });
    const summaries = listProjects(exportDir);
    const zeroTouchSummary = summaries.find((p) => p.name === "ZeroTouch");
    expect(zeroTouchSummary).toBeDefined();
    expect(fs.existsSync(path.join(exportDir, "My Projects", "ZeroTouch", "01-Dashboard.md"))).toBe(true);
    expect(fs.existsSync(path.join(exportDir, "My Projects", "ZeroTouch", "02-Handoff.md"))).toBe(true);
  }, 30_000);
});
