import { describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { command as connectCliCommand } from "../cli-commands/connect.ts";
import { resolveDaemonPaths } from "./daemon.ts";
import {
  backupFileIfExists,
  createUnifiedDiff,
  findLatestBackup,
  resolveHookSettingsPath,
  restoreLatestBackup,
  runSetupChecklist,
  writeAtomic0600,
} from "./setup.ts";


function runCliCapture(args: string[], envOverrides: Record<string, string>): { stdout: string; parsed?: any } {
  const logs: string[] = [];
  const origLog = console.log;
  const savedEnv: Record<string, string | undefined> = {};
  for (const [k, v] of Object.entries(envOverrides)) {
    savedEnv[k] = process.env[k];
    process.env[k] = v;
  }

  console.log = (...items: unknown[]) => logs.push(items.map(String).join(" "));
  try {
    connectCliCommand.run(args);
  } finally {
    console.log = origLog;
    for (const k of Object.keys(envOverrides)) {
      if (savedEnv[k] === undefined) delete process.env[k];
      else process.env[k] = savedEnv[k];
    }
  }

  const stdout = logs.join("\n").trim();
  if (args.includes("--json") && stdout) {
    try {
      return { stdout, parsed: JSON.parse(stdout) };
    } catch {
      return { stdout };
    }
  }
  return { stdout };
}

describe("Setup Checklist Engine (F3 / R3)", () => {
  test("createUnifiedDiff generates clean unified diffs from null and existing content", () => {
    const filePath = "/tmp/test.json";
    const fromNull = createUnifiedDiff(filePath, null, '{\n  "key": "value"\n}');
    expect(fromNull).toContain("--- /dev/null");
    expect(fromNull).toContain(`+++ b/${filePath}`);
    expect(fromNull).toContain('+{\n+  "key": "value"\n+}');

    const fromExisting = createUnifiedDiff(
      filePath,
      '{\n  "key": "old"\n}',
      '{\n  "key": "new"\n}',
    );
    expect(fromExisting).toContain(`--- a/${filePath}`);
    expect(fromExisting).toContain(`+++ b/${filePath}`);
    expect(fromExisting).toContain('-  "key": "old"');
    expect(fromExisting).toContain('+  "key": "new"');

    const identical = createUnifiedDiff(filePath, "same", "same");
    expect(identical).toBe("");
  });

  test("dry-run makes zero writes to disk", () => {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-setup-dryrun-"));
    const tmpHome = path.join(tmpDir, "home");
    const tmpRepo = path.join(tmpDir, "repo");
    fs.mkdirSync(tmpHome, { recursive: true });
    fs.mkdirSync(tmpRepo, { recursive: true });

    const settingsPath = path.join(tmpRepo, ".claude", "settings.local.json");

    // Capture initial directory state
    const beforeListing = fs.readdirSync(tmpDir);

    const report = runSetupChecklist({
      mode: "dry-run",
      home: tmpHome,
      repoPath: tmpRepo,
      settingsPath,
      env: {
        HOME: tmpHome,
        NARADA_SKIP_LAUNCHCTL: "1",
        PATH: "",
      },
    });

    expect(report.dryRun).toBe(true);
    expect(report.mode).toBe("dry-run");
    expect(report.overallState).toBe("needs_setup");
    expect(report.buttonLabel).toBe("Set up");
    expect(report.items.length).toBe(4);

    // Verify zero writes
    expect(fs.existsSync(settingsPath)).toBe(false);
    expect(fs.readdirSync(tmpDir)).toEqual(beforeListing);

    // Also run through CLI dry-run
    const cliRes = runCliCapture(["--dry-run", "--json"], {
      HOME: tmpHome,
      NARADA_SKIP_LAUNCHCTL: "1",
    });
    expect(cliRes.parsed).toBeDefined();
    expect(cliRes.parsed.dryRun).toBe(true);
    expect(fs.existsSync(settingsPath)).toBe(false);

    fs.rmSync(tmpDir, { recursive: true, force: true });
  });

  test("apply is idempotent", () => {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-setup-idempotent-"));
    const tmpHome = path.join(tmpDir, "home");
    const tmpRepo = path.join(tmpDir, "repo");
    fs.mkdirSync(tmpHome, { recursive: true });
    fs.mkdirSync(tmpRepo, { recursive: true });

    const settingsPath = path.join(tmpRepo, ".claude", "settings.local.json");
    const env = {
      HOME: tmpHome,
      NARADA_SKIP_LAUNCHCTL: "1",
      PATH: "",
    };

    // First apply: hooks only
    const firstApply = runSetupChecklist({
      mode: "apply",
      step: "hooks",
      home: tmpHome,
      repoPath: tmpRepo,
      settingsPath,
      env,
    });

    const startItem = firstApply.items.find((i) => i.id === "session-start");
    const endItem = firstApply.items.find((i) => i.id === "session-end");
    expect(startItem?.status).toBe("registered now");
    expect(endItem?.status).toBe("registered now");
    expect(fs.existsSync(settingsPath)).toBe(true);

    const firstContent = fs.readFileSync(settingsPath, "utf-8");
    const firstStat = fs.statSync(settingsPath);

    // Second apply: must be idempotent, reporting "already registered (no change)"
    const secondApply = runSetupChecklist({
      mode: "apply",
      step: "hooks",
      home: tmpHome,
      repoPath: tmpRepo,
      settingsPath,
      env,
    });

    const secondStartItem = secondApply.items.find((i) => i.id === "session-start");
    const secondEndItem = secondApply.items.find((i) => i.id === "session-end");
    expect(secondStartItem?.status).toBe("already registered (no change)");
    expect(secondEndItem?.status).toBe("already registered (no change)");

    const secondContent = fs.readFileSync(settingsPath, "utf-8");
    expect(secondContent).toBe(firstContent);

    fs.rmSync(tmpDir, { recursive: true, force: true });
  });

  test("undo restores byte-identical files from latest backup", () => {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-setup-undo-"));
    const tmpHome = path.join(tmpDir, "home");
    const tmpRepo = path.join(tmpDir, "repo");
    fs.mkdirSync(tmpHome, { recursive: true });
    fs.mkdirSync(path.join(tmpRepo, ".claude"), { recursive: true });

    const settingsPath = path.join(tmpRepo, ".claude", "settings.local.json");
    const initialConfig = {
      permissions: { allow: ["Bash", "ReadFiles"] },
      userCustomKey: "keep-me-intact",
      hooks: {
        PreToolUse: [{ matcher: "", hooks: [{ type: "command", command: "echo pre" }] }],
      },
    };
    const originalBytes = Buffer.from(JSON.stringify(initialConfig, null, 2) + "\n", "utf-8");
    fs.writeFileSync(settingsPath, originalBytes);

    const env = {
      HOME: tmpHome,
      NARADA_SKIP_LAUNCHCTL: "1",
      PATH: "",
    };

    // Apply hooks
    const applyReport = runSetupChecklist({
      mode: "apply",
      step: "hooks",
      home: tmpHome,
      repoPath: tmpRepo,
      settingsPath,
      env,
    });
    expect(applyReport.items[0]?.status).toBe("registered now");

    // File has been modified
    const modifiedBytes = fs.readFileSync(settingsPath);
    expect(Buffer.compare(originalBytes, modifiedBytes)).not.toBe(0);

    // Verify backup exists
    const latestBak = findLatestBackup(settingsPath);
    expect(latestBak).not.toBeNull();
    expect(latestBak!).toContain(".narada.bak.");

    // Undo
    const undoReport = runSetupChecklist({
      mode: "undo",
      step: "hooks",
      home: tmpHome,
      repoPath: tmpRepo,
      settingsPath,
      env,
    });
    expect(undoReport.items[0]?.status).toContain("restored from");

    // File must be byte-identical to originalBytes
    const restoredBytes = fs.readFileSync(settingsPath);
    expect(Buffer.compare(originalBytes, restoredBytes)).toBe(0);

    fs.rmSync(tmpDir, { recursive: true, force: true });
  });

  test("undo cleans up newly created file when no file existed before apply", () => {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-setup-newfile-undo-"));
    const tmpHome = path.join(tmpDir, "home");
    const tmpRepo = path.join(tmpDir, "repo");
    fs.mkdirSync(tmpHome, { recursive: true });
    fs.mkdirSync(tmpRepo, { recursive: true });

    const settingsPath = path.join(tmpRepo, ".claude", "settings.local.json");
    expect(fs.existsSync(settingsPath)).toBe(false);

    const env = {
      HOME: tmpHome,
      NARADA_SKIP_LAUNCHCTL: "1",
      PATH: "",
    };

    // Apply creates file
    runSetupChecklist({
      mode: "apply",
      step: "hooks",
      home: tmpHome,
      repoPath: tmpRepo,
      settingsPath,
      env,
    });
    expect(fs.existsSync(settingsPath)).toBe(true);

    // Undo restores state (removes file)
    runSetupChecklist({
      mode: "undo",
      step: "hooks",
      home: tmpHome,
      repoPath: tmpRepo,
      settingsPath,
      env,
    });
    expect(fs.existsSync(settingsPath)).toBe(false);

    fs.rmSync(tmpDir, { recursive: true, force: true });
  });

  test("per-step apply and failure isolation", () => {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-setup-isolation-"));
    const tmpHome = path.join(tmpDir, "home");
    const tmpRepo = path.join(tmpDir, "repo");
    fs.mkdirSync(tmpHome, { recursive: true });
    fs.mkdirSync(tmpRepo, { recursive: true });

    const settingsPath = path.join(tmpRepo, ".claude", "settings.local.json");
    const env = {
      HOME: tmpHome,
      NARADA_SKIP_LAUNCHCTL: "1",
      PATH: "",
    };

    // 1. Apply ONLY hooks step
    const hooksOnly = runSetupChecklist({
      mode: "apply",
      step: "hooks",
      home: tmpHome,
      repoPath: tmpRepo,
      settingsPath,
      env,
    });
    expect(hooksOnly.items.length).toBe(2);
    expect(hooksOnly.items.map((i) => i.id)).toEqual(["session-start", "session-end"]);
    expect(fs.existsSync(settingsPath)).toBe(true);

    // Daemon plist was NOT created (check platform-specific path)
    const daemonUnit = resolveDaemonPaths({ home: tmpHome, env }).unitPath;
    expect(fs.existsSync(daemonUnit)).toBe(false);


    // 2. Apply ONLY daemon step
    const daemonOnly = runSetupChecklist({
      mode: "apply",
      step: "daemon",
      home: tmpHome,
      repoPath: tmpRepo,
      settingsPath,
      env,
    });
    expect(daemonOnly.items.length).toBe(1);
    expect(daemonOnly.items[0]?.id).toBe("daemon");
    expect(daemonOnly.items[0]?.status).toBe("registered now");
    expect(fs.existsSync(daemonUnit)).toBe(true);

    // 3. Failure isolation in MCP
    // Create an unreadable/unwritable file to cause claude config to fail
    const claudeConfig = path.join(tmpHome, ".claude.json");
    fs.writeFileSync(claudeConfig, "{ invalid json corrupt");

    const mcpReport = runSetupChecklist({
      mode: "apply",
      step: "mcp",
      home: tmpHome,
      repoPath: tmpRepo,
      settingsPath,
      env,
    });

    const mcpItem = mcpReport.items.find((i) => i.id === "mcp");
    expect(mcpItem).toBeDefined();
    expect(mcpItem?.agents).toBeDefined();

    // Verify Claude failed or handled error without throwing or blocking others
    const claudeAgent = mcpItem?.agents?.find((a) => a.agent === "claude");
    const codexAgent = mcpItem?.agents?.find((a) => a.agent === "codex");
    const grokAgent = mcpItem?.agents?.find((a) => a.agent === "grok");

    expect(claudeAgent).toBeDefined();
    expect(codexAgent).toBeDefined();
    expect(grokAgent).toBeDefined();

    // Even if Claude had corrupt JSON or issues, Codex and Grok were evaluated!
    expect(codexAgent?.status).not.toBeUndefined();
    expect(grokAgent?.status).not.toBeUndefined();

    fs.rmSync(tmpDir, { recursive: true, force: true });
  });

  test("CLI wiring: narada connect --step <step> [--yes|--undo|--dry-run] and --status [--json]", () => {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-setup-cli-"));
    const tmpHome = path.join(tmpDir, "home");
    fs.mkdirSync(tmpHome, { recursive: true });

    const env = {
      HOME: tmpHome,
      NARADA_SKIP_LAUNCHCTL: "1",
    };

    // 1. narada connect (default dry-run)
    const dryRunCli = runCliCapture([], env);
    expect(dryRunCli.stdout).toContain("Narada Setup Checklist (Mode: dry-run)");
    expect(dryRunCli.stdout).toContain("MCP registration");
    expect(dryRunCli.stdout).toContain("Session-start context hook");
    expect(dryRunCli.stdout).toContain("Background daemon");

    // 2. narada connect --step daemon --dry-run --json
    const daemonDryRun = runCliCapture(["--step", "daemon", "--dry-run", "--json"], env);
    expect(daemonDryRun.parsed).toBeDefined();
    expect(daemonDryRun.parsed.dryRun).toBe(true);
    expect(daemonDryRun.parsed.items[0].id).toBe("daemon");

    // 3. narada connect --step daemon --yes
    const daemonApply = runCliCapture(["--step", "daemon", "--yes"], env);
    expect(daemonApply.stdout).toContain("Background daemon");
    const daemonUnit = resolveDaemonPaths({ home: tmpHome, env }).unitPath;
    expect(fs.existsSync(daemonUnit)).toBe(true);


    // 4. narada connect --status --json
    const statusCli = runCliCapture(["--status", "--json"], env);
    expect(statusCli.parsed).toBeDefined();
    expect(statusCli.parsed.agents).toBeDefined();
    expect(statusCli.parsed.checklist).toBeDefined();
    expect(statusCli.parsed.checklist.items).toBeDefined();

    // 5. narada connect --step daemon --undo
    const daemonUndo = runCliCapture(["--step", "daemon", "--undo"], env);
    expect(daemonUndo.stdout).toContain("uninstalled");
    expect(fs.existsSync(daemonUnit)).toBe(false);

    fs.rmSync(tmpDir, { recursive: true, force: true });
  });
});
