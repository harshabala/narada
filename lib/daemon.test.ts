import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as net from "node:net";
import * as os from "node:os";
import * as path from "node:path";
import {
  LAUNCH_AGENT_LABEL,
  SYSTEMD_UNIT_NAME,
  getDaemonStatus,
  installDaemon,
  readDaemonLogs,
  renderLaunchAgentPlist,
  renderSystemdUnit,
  resolveBunBin,
  resolveDaemonPaths,
  uninstallDaemon,
} from "./daemon.ts";
import { writeProjectToml } from "./project.ts";
import { Store } from "./store.ts";

const CLI = path.join(import.meta.dir, "..", "cli.ts");
let homeDir: string;
let naradaHomeDir: string;
let vaultDir: string;
let env: NodeJS.ProcessEnv;

function freePort(): Promise<number> {
  return new Promise((resolve, reject) => {
    const srv = net.createServer();
    srv.once("error", reject);
    srv.listen(0, "127.0.0.1", () => {
      const addr = srv.address();
      const port = typeof addr === "object" && addr ? addr.port : 0;
      srv.close(() => resolve(port));
    });
  });
}

beforeEach(() => {
  homeDir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-daemon-home-"));
  naradaHomeDir = path.join(homeDir, ".narada");
  vaultDir = path.join(homeDir, "vault");
  fs.mkdirSync(vaultDir, { recursive: true });
  env = {
    ...process.env,
    HOME: homeDir,
    NARADA_HOME: naradaHomeDir,
    OBSIDIAN_VAULT_PATH: vaultDir,
    NARADA_EXPORT_DIR: vaultDir,
    NARADA_SKIP_LAUNCHCTL: "1",
    NARADA_SKIP_VAULT_GIT: "1",
  };
  delete env.NARADA_DB_PATH;
});

afterEach(() => {
  fs.rmSync(homeDir, { recursive: true, force: true });
});

describe("daemon paths and templates", () => {
  test("resolves macOS LaunchAgent and Linux systemd paths under $HOME", () => {
    const mac = resolveDaemonPaths({ env, platform: "darwin" });
    expect(mac.unitPath).toBe(path.join(homeDir, "Library", "LaunchAgents", `${LAUNCH_AGENT_LABEL}.plist`));
    expect(mac.logPath).toBe(path.join(homeDir, "Library", "Logs", "Narada", "daemon.log"));
    expect(mac.statePath).toBe(path.join(naradaHomeDir, "daemon.json"));
    expect(mac.pidPath).toBe(path.join(naradaHomeDir, "daemon.pid"));

    const linux = resolveDaemonPaths({ env, platform: "linux" });
    expect(linux.unitPath).toBe(path.join(homeDir, ".config", "systemd", "user", SYSTEMD_UNIT_NAME));
    expect(linux.logPath).toBe(path.join(homeDir, ".local", "state", "narada", "daemon.log"));
  });

  test("resolves bun binary via NARADA_BUN_BIN override or PATH without hardcoded user home", () => {
    expect(resolveBunBin({ ...env, NARADA_BUN_BIN: "/opt/custom/bun" })).toBe("/opt/custom/bun");
    expect(resolveBunBin(env).length).toBeGreaterThan(0);
  });

  test("renders valid macOS LaunchAgent plist and Linux systemd unit", () => {
    const plist = renderLaunchAgentPlist({
      bunBin: "/usr/local/bin/bun",
      cliPath: "/repo/cli.ts",
      repoRoot: "/repo",
      logPath: "/logs/daemon.log",
      port: 4545,
      intervalMs: 15000,
      env,
    });
    expect(plist).toContain(`<string>${LAUNCH_AGENT_LABEL}</string>`);
    expect(plist).toContain("<string>/usr/local/bin/bun</string>");
    expect(plist).toContain("<string>run</string>");
    expect(plist).toContain("<string>/repo/cli.ts</string>");
    expect(plist).toContain("<string>daemon</string>");
    expect(plist).toContain("<string>run</string>");
    expect(plist).toContain("<key>KeepAlive</key>\n  <true/>");
    expect(plist).toContain("<key>RunAtLoad</key>\n  <true/>");
    expect(plist).toContain("<key>StandardOutPath</key>\n  <string>/logs/daemon.log</string>");
    expect(plist).toContain("<key>StandardErrorPath</key>\n  <string>/logs/daemon.log</string>");

    const unit = renderSystemdUnit({
      bunBin: "/usr/local/bin/bun",
      cliPath: "/repo/cli.ts",
      repoRoot: "/repo",
      logPath: "/logs/daemon.log",
      env,
    });
    expect(unit).toContain("Experimental systemd user unit");
    expect(unit).toContain('ExecStart="/usr/local/bin/bun" run "/repo/cli.ts" daemon run');
    expect(unit).toContain("Restart=always");
  });
});

describe("install, uninstall, status, logs", () => {
  test("dry-run returns rendered unit without writing files", () => {
    const res = installDaemon({ dryRun: true, env, platform: "darwin" });
    expect(res.dryRun).toBe(true);
    expect(res.installed).toBe(false);
    expect(fs.existsSync(res.unitPath)).toBe(false);
    expect(fs.existsSync(res.statePath)).toBe(false);
  });

  test("install writes plist, log dir, and daemon.json; uninstall removes them", async () => {
    const res = installDaemon({ env, platform: "darwin", port: 49123, intervalMs: 5000 });
    expect(res.installed).toBe(true);
    expect(fs.existsSync(res.unitPath)).toBe(true);
    expect(fs.existsSync(res.statePath)).toBe(true);
    expect(fs.existsSync(path.dirname(res.logPath))).toBe(true);

    const status = await getDaemonStatus({ env, platform: "darwin", port: 49123 });
    expect(status.installed).toBe(true);
    expect(status.unitExists).toBe(true);
    expect(status.healthy).toBe(false);

    fs.writeFileSync(res.logPath, "line1\nline2\nline3\nline4\n", "utf-8");
    const tail = readDaemonLogs({ env, platform: "darwin", lines: 2 });
    expect(tail.exists).toBe(true);
    expect(tail.output).toBe("line3\nline4");

    const un = uninstallDaemon({ env, platform: "darwin" });
    expect(un.uninstalled).toBe(true);
    expect(fs.existsSync(res.unitPath)).toBe(false);
    expect(fs.existsSync(res.statePath)).toBe(false);
  });

  test("linux install marks unit experimental and writes systemd user unit", () => {
    const res = installDaemon({ env, platform: "linux" });
    expect(res.experimental).toBe(true);
    expect(fs.existsSync(res.unitPath)).toBe(true);
    expect(fs.readFileSync(res.unitPath, "utf-8")).toContain("Experimental systemd user unit");
  });

  test("installDaemon creates backup on update, dry-run reports diff, and uninstallDaemon can restoreBackup", () => {
    // Initial install
    const first = installDaemon({ env, platform: "darwin", port: 4040 });
    expect(first.installed).toBe(true);
    const originalContent = fs.readFileSync(first.unitPath, "utf-8");

    // Dry-run with changed port shows diff and projected backup
    const dryRun = installDaemon({ env, platform: "darwin", port: 5050, dryRun: true });
    expect(dryRun.dryRun).toBe(true);
    expect(dryRun.backupPath).not.toBeNull();
    expect(dryRun.diff).toContain("5050");
    // Ensure dry-run did not modify the file
    expect(fs.readFileSync(first.unitPath, "utf-8")).toBe(originalContent);

    // Apply update with changed port: creates backup
    const updated = installDaemon({ env, platform: "darwin", port: 5050 });
    expect(updated.backupPath).not.toBeNull();
    expect(fs.existsSync(updated.backupPath!)).toBe(true);
    expect(fs.readFileSync(updated.backupPath!, "utf-8")).toBe(originalContent);

    // Uninstall with restoreBackup: restores original backup
    const un = uninstallDaemon({ env, platform: "darwin", restoreBackup: true });
    expect(un.uninstalled).toBe(true);
    expect(un.restoredBackupPath).toBe(updated.backupPath!);
    expect(fs.readFileSync(first.unitPath, "utf-8")).toBe(originalContent);

    // Clean up
    uninstallDaemon({ env, platform: "darwin" });
  });
});

describe("narada daemon CLI end-to-end", () => {
  test("daemon run starts HTTP bridge, writes daemon.pid, runs scheduler loop, and cleans up on SIGTERM", async () => {
    const port = await freePort();
    const projRoot = path.join(homeDir, "auto-repo");
    fs.mkdirSync(projRoot, { recursive: true });
    writeProjectToml(projRoot, {
      id: "auto-repo",
      name: "Auto Repo",
      goal: { description: "Run automatically" },
      supervisor: { autostart: true, max_cycles: 5 },
    });

    const store = new Store(path.join(naradaHomeDir, "narada.db"));
    store.registerProject("auto-repo", projRoot);
    store.createTask("auto-repo", "daemon scheduled task");
    store.close();

    const proc = Bun.spawn(["bun", "run", CLI, "daemon", "run", "--port", String(port), "--interval-ms", "150"], {
      env: env as Record<string, string>,
      stdout: "pipe",
      stderr: "pipe",
    });

    try {
      const deadline = Date.now() + 10_000;
      let statusJson: any = null;
      let taskDone = false;

      while (Date.now() < deadline) {
        const st = await getDaemonStatus({ env, port });
        if (st.healthy && st.pidAlive) {
          statusJson = st;
          const s = new Store(path.join(naradaHomeDir, "narada.db"));
          const tasks = s.listTasks("auto-repo");
          s.close();
          if (tasks[0]?.status === "done") {
            taskDone = true;
            break;
          }
        }
        await Bun.sleep(100);
      }

      expect(statusJson).not.toBeNull();
      expect(statusJson.healthy).toBe(true);
      expect(statusJson.pidAlive).toBe(true);
      expect(taskDone).toBe(true);

      const cliStatus = Bun.spawnSync(["bun", "run", CLI, "daemon", "status", "--json", "--port", String(port)], {
        env: env as Record<string, string>,
      });
      expect(cliStatus.exitCode).toBe(0);
      const parsedStatus = JSON.parse(cliStatus.stdout.toString());
      expect(parsedStatus.healthy).toBe(true);
      expect(parsedStatus.pidAlive).toBe(true);
    } finally {
      proc.kill("SIGTERM");
      await proc.exited;
    }

    const pidFile = path.join(naradaHomeDir, "daemon.pid");
    expect(fs.existsSync(pidFile)).toBe(false);
  }, 20_000);
});
