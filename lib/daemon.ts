import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { startSchedulerLoop } from "./scheduler.ts";
import { getBridgeToken } from "./security.ts";
import { openStore } from "./store.ts";
import { checkExportFolderAccess, type ExportAccessStatus } from "./vault.ts";

// Daemon health issues get their own project so they never land in a user project named "Narada".
const DAEMON_PROJECT = "narada-daemon";

export const LAUNCH_AGENT_LABEL = "com.harshabalakrishnan.narada.daemon";
export const SYSTEMD_UNIT_NAME = "narada-daemon.service";
export const DEFAULT_DAEMON_PORT = 4040;
export const DEFAULT_DAEMON_INTERVAL_MS = 30_000;

export interface DaemonPaths {
  home: string;
  naradaHome: string;
  platform: NodeJS.Platform;
  unitPath: string;
  logPath: string;
  statePath: string;
  pidPath: string;
  repoRoot: string;
  cliPath: string;
  bunBin: string;
}

export interface DaemonStateFile {
  installed: boolean;
  installedAt: string;
  label: string;
  platform: NodeJS.Platform;
  experimental: boolean;
  unitPath: string;
  logPath: string;
  bunBin: string;
  cliPath: string;
  port: number;
  intervalMs: number;
  launchctlSkipped: boolean;
  crashTimestamps?: number[];
  crashLoopBreakerTripped?: boolean;
  lastExitCode?: number | null;
  runs?: number | null;
}

export interface DaemonInstallResult {
  dryRun: boolean;
  installed: boolean;
  platform: NodeJS.Platform;
  experimental: boolean;
  unitPath: string;
  logPath: string;
  statePath: string;
  content: string;
  launchctlSkipped: boolean;
  backupPath?: string | null;
  diff?: string;
}

export type BridgeOwner = "daemon" | "app" | "external" | "none";
export type { ExportAccessStatus };

export interface DaemonStatus {
  ok: boolean;
  installed: boolean;
  unitExists: boolean;
  unitPath: string;
  logPath: string;
  statePath: string;
  pidPath: string;
  pid: number | null;
  pidAlive: boolean;
  port: number;
  healthy: boolean;
  running: boolean;
  platform: NodeJS.Platform;
  experimental: boolean;
  launchctlLoaded?: boolean;
  launchctlState?: string | null;
  lastExitCode?: number | null;
  runs?: number | null;
  bridgeOwner: BridgeOwner;
  bridgeOwnerPid?: number | null;
  nonNaradaProcessOnPort?: boolean;
  exportAccess: ExportAccessStatus;
  exportDetail?: string;
  exportRepair?: string;
  crashLoopBreakerTripped?: boolean;
}

export function resolveBunBin(env: NodeJS.ProcessEnv = process.env): string {
  if (env.NARADA_BUN_BIN && env.NARADA_BUN_BIN.trim()) {
    return env.NARADA_BUN_BIN.trim();
  }
  const found = Bun.which("bun", env.PATH ? { PATH: env.PATH } : undefined) || Bun.which("bun");
  return found || process.execPath;
}

export function resolveDaemonPaths(opts: {
  env?: NodeJS.ProcessEnv;
  platform?: NodeJS.Platform;
  home?: string;
  naradaHome?: string;
} = {}): DaemonPaths {
  const env = opts.env ?? process.env;
  const platform = opts.platform ?? process.platform;
  const home = path.resolve(opts.home ?? env.HOME ?? os.homedir());
  const naradaHome = path.resolve(opts.naradaHome ?? env.NARADA_HOME ?? path.join(home, ".narada"));
  const repoRoot = path.resolve(import.meta.dir, "..");
  const cliPath = path.join(repoRoot, "cli.ts");
  const bunBin = resolveBunBin(env);

  const unitPath =
    platform === "darwin"
      ? path.join(home, "Library", "LaunchAgents", `${LAUNCH_AGENT_LABEL}.plist`)
      : path.join(home, ".config", "systemd", "user", SYSTEMD_UNIT_NAME);

  const logPath =
    platform === "darwin"
      ? path.join(home, "Library", "Logs", "Narada", "daemon.log")
      : path.join(home, ".local", "state", "narada", "daemon.log");

  const statePath = path.join(naradaHome, "daemon.json");
  const pidPath = path.join(naradaHome, "daemon.pid");

  return {
    home,
    naradaHome,
    platform,
    unitPath,
    logPath,
    statePath,
    pidPath,
    repoRoot,
    cliPath,
    bunBin,
  };
}

function escapeXml(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&apos;");
}

export function renderLaunchAgentPlist(opts: {
  bunBin?: string;
  cliPath?: string;
  repoRoot?: string;
  logPath?: string;
  port?: number;
  intervalMs?: number;
  env?: NodeJS.ProcessEnv;
} = {}): string {
  const paths = resolveDaemonPaths({ env: opts.env });
  const bunBin = opts.bunBin ?? paths.bunBin;
  const cliPath = opts.cliPath ?? paths.cliPath;
  const repoRoot = opts.repoRoot ?? paths.repoRoot;
  const logPath = opts.logPath ?? paths.logPath;

  const args = [bunBin, "run", cliPath, "daemon", "run"];
  if (opts.port !== undefined && opts.port !== DEFAULT_DAEMON_PORT) {
    args.push("--port", String(opts.port));
  }
  if (opts.intervalMs !== undefined && opts.intervalMs !== DEFAULT_DAEMON_INTERVAL_MS) {
    args.push("--interval-ms", String(opts.intervalMs));
  }

  const argLines = args.map((a) => `    <string>${escapeXml(a)}</string>`).join("\n");

  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${escapeXml(LAUNCH_AGENT_LABEL)}</string>
  <key>ProgramArguments</key>
  <array>
${argLines}
  </array>
  <key>WorkingDirectory</key>
  <string>${escapeXml(repoRoot)}</string>
  <key>KeepAlive</key>
  <dict>
    <key>SuccessfulExit</key>
    <false/>
  </dict>
  <key>ThrottleInterval</key>
  <integer>30</integer>
  <key>RunAtLoad</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${escapeXml(logPath)}</string>
  <key>StandardErrorPath</key>
  <string>${escapeXml(logPath)}</string>
</dict>
</plist>
`;
}

export function renderSystemdUnit(opts: {
  bunBin?: string;
  cliPath?: string;
  repoRoot?: string;
  logPath?: string;
  port?: number;
  intervalMs?: number;
  env?: NodeJS.ProcessEnv;
} = {}): string {
  const paths = resolveDaemonPaths({ env: opts.env, platform: "linux" });
  const bunBin = opts.bunBin ?? paths.bunBin;
  const cliPath = opts.cliPath ?? paths.cliPath;
  const repoRoot = opts.repoRoot ?? paths.repoRoot;
  const logPath = opts.logPath ?? paths.logPath;

  const extraArgs: string[] = [];
  if (opts.port !== undefined && opts.port !== DEFAULT_DAEMON_PORT) {
    extraArgs.push(`--port ${opts.port}`);
  }
  if (opts.intervalMs !== undefined && opts.intervalMs !== DEFAULT_DAEMON_INTERVAL_MS) {
    extraArgs.push(`--interval-ms ${opts.intervalMs}`);
  }
  const suffix = extraArgs.length ? ` ${extraArgs.join(" ")}` : "";

  return `# Experimental systemd user unit for Narada daemon
[Unit]
Description=Narada Local Agent Bus Daemon (experimental)
After=network.target

[Service]
Type=simple
WorkingDirectory=${repoRoot}
ExecStart="${bunBin}" run "${cliPath}" daemon run${suffix}
Restart=always
RestartSec=2
StandardOutput=append:${logPath}
StandardError=append:${logPath}

[Install]
WantedBy=default.target
`;
}

export function installDaemon(opts: {
  dryRun?: boolean;
  port?: number;
  intervalMs?: number;
  env?: NodeJS.ProcessEnv;
  platform?: NodeJS.Platform;
} = {}): DaemonInstallResult {
  const env = opts.env ?? process.env;
  const paths = resolveDaemonPaths({ env, platform: opts.platform });
  const port = opts.port ?? (Number(env.PORT) || DEFAULT_DAEMON_PORT);
  const intervalMs = opts.intervalMs ?? DEFAULT_DAEMON_INTERVAL_MS;
  const experimental = paths.platform !== "darwin";

  const content =
    paths.platform === "darwin"
      ? renderLaunchAgentPlist({
          bunBin: paths.bunBin,
          cliPath: paths.cliPath,
          repoRoot: paths.repoRoot,
          logPath: paths.logPath,
          port,
          intervalMs,
          env,
        })
      : renderSystemdUnit({
          bunBin: paths.bunBin,
          cliPath: paths.cliPath,
          repoRoot: paths.repoRoot,
          logPath: paths.logPath,
          port,
          intervalMs,
          env,
        });

  const skipLaunchctl = env.NARADA_SKIP_LAUNCHCTL === "1" || paths.platform !== "darwin";
  const unitExists = fs.existsSync(paths.unitPath);
  const existingContent = unitExists ? fs.readFileSync(paths.unitPath, "utf-8") : null;

  let diff = "";
  if (existingContent === null) {
    const lines = content.split(/\r?\n/);
    if (lines.length > 0 && lines.at(-1) === "") lines.pop();
    diff = `--- /dev/null\n+++ b/${paths.unitPath}\n@@ -0,0 +1,${lines.length} @@\n${lines.map((l) => `+${l}`).join("\n")}`;
  } else if (existingContent !== content) {
    const oldLines = existingContent.split(/\r?\n/);
    const newLines = content.split(/\r?\n/);
    if (oldLines.length > 0 && oldLines.at(-1) === "") oldLines.pop();
    if (newLines.length > 0 && newLines.at(-1) === "") newLines.pop();
    diff = `--- a/${paths.unitPath}\n+++ b/${paths.unitPath}\n@@ -1,${oldLines.length} +1,${newLines.length} @@\n${oldLines.map((l) => `-${l}`).join("\n")}\n${newLines.map((l) => `+${l}`).join("\n")}`;
  }

  if (opts.dryRun) {
    const projectedBackup = unitExists ? `${paths.unitPath}.narada.bak.${Date.now()}` : null;
    return {
      dryRun: true,
      installed: false,
      platform: paths.platform,
      experimental,
      unitPath: paths.unitPath,
      logPath: paths.logPath,
      statePath: paths.statePath,
      content,
      launchctlSkipped: skipLaunchctl,
      backupPath: projectedBackup,
      diff,
    };
  }

  let backupPath: string | null = null;
  if (unitExists && existingContent !== content) {
    const ts = Date.now();
    backupPath = `${paths.unitPath}.narada.bak.${ts}`;
    fs.mkdirSync(path.dirname(backupPath), { recursive: true });
    fs.copyFileSync(paths.unitPath, backupPath);
    try {
      fs.chmodSync(backupPath, 0o600);
    } catch {}
  }

  fs.mkdirSync(path.dirname(paths.unitPath), { recursive: true });
  fs.mkdirSync(path.dirname(paths.logPath), { recursive: true });
  fs.mkdirSync(paths.naradaHome, { recursive: true, mode: 0o700 });

  fs.writeFileSync(paths.unitPath, content, "utf-8");
  if (!fs.existsSync(paths.logPath)) {
    fs.writeFileSync(paths.logPath, "", "utf-8");
  }

  if (!skipLaunchctl && paths.platform === "darwin") {
    const uid = process.getuid?.() ?? 501;
    const domain = `gui/${uid}`;
    try {
      spawnSync("launchctl", ["bootout", domain, paths.unitPath], { stdio: "ignore" });
    } catch {}
    spawnSync("launchctl", ["bootstrap", domain, paths.unitPath], { stdio: "ignore" });
  }

  const state: DaemonStateFile = {
    installed: true,
    installedAt: new Date().toISOString(),
    label: LAUNCH_AGENT_LABEL,
    platform: paths.platform,
    experimental,
    unitPath: paths.unitPath,
    logPath: paths.logPath,
    bunBin: paths.bunBin,
    cliPath: paths.cliPath,
    port,
    intervalMs,
    launchctlSkipped: skipLaunchctl,
  };
  fs.writeFileSync(paths.statePath, `${JSON.stringify(state, null, 2)}\n`, { mode: 0o600 });

  return {
    dryRun: false,
    installed: true,
    platform: paths.platform,
    experimental,
    unitPath: paths.unitPath,
    logPath: paths.logPath,
    statePath: paths.statePath,
    content,
    launchctlSkipped: skipLaunchctl,
    backupPath,
    diff,
  };
}

export function uninstallDaemon(opts: {
  env?: NodeJS.ProcessEnv;
  platform?: NodeJS.Platform;
  restoreBackup?: boolean;
} = {}): { uninstalled: boolean; unitPath: string; statePath: string; restoredBackupPath?: string | null } {
  const env = opts.env ?? process.env;
  const paths = resolveDaemonPaths({ env, platform: opts.platform });
  const skipLaunchctl = env.NARADA_SKIP_LAUNCHCTL === "1" || paths.platform !== "darwin";

  if (!skipLaunchctl && paths.platform === "darwin" && fs.existsSync(paths.unitPath)) {
    const uid = process.getuid?.() ?? 501;
    try {
      spawnSync("launchctl", ["bootout", `gui/${uid}`, paths.unitPath], { stdio: "ignore" });
    } catch {}
  }

  const pid = readDaemonPid(paths.pidPath);
  if (pid !== null && isPidAlive(pid)) {
    try {
      process.kill(pid, "SIGTERM");
    } catch {}
  }

  let restoredBackupPath: string | null = null;
  if (opts.restoreBackup) {
    const dir = path.dirname(paths.unitPath);
    const base = path.basename(paths.unitPath);
    if (fs.existsSync(dir)) {
      const prefix = `${base}.narada.bak.`;
      const backups = fs.readdirSync(dir)
        .filter((e) => e.startsWith(prefix) && !e.includes(".tmp"))
        .map((e) => ({
          filename: e,
          fullPath: path.join(dir, e),
          ts: Number(e.slice(prefix.length)) || 0,
        }))
        .sort((a, b) => b.ts - a.ts);
      if (backups.length > 0 && backups[0]) {
        fs.copyFileSync(backups[0].fullPath, paths.unitPath);
        restoredBackupPath = backups[0].fullPath;
      }
    }
  }

  fs.rmSync(paths.pidPath, { force: true });
  if (!restoredBackupPath) {
    fs.rmSync(paths.unitPath, { force: true });
  }
  fs.rmSync(paths.statePath, { force: true });

  return {
    uninstalled: true,
    unitPath: paths.unitPath,
    statePath: paths.statePath,
    restoredBackupPath,
  };
}

export function readDaemonPid(pidPath: string): number | null {
  try {
    const raw = fs.readFileSync(pidPath, "utf-8").trim();
    const n = Number(raw);
    return Number.isInteger(n) && n > 0 ? n : null;
  } catch {
    return null;
  }
}

export function isPidAlive(pid: number): boolean {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
}

function readStateFile(statePath: string): Partial<DaemonStateFile> | null {
  try {
    return JSON.parse(fs.readFileSync(statePath, "utf-8")) as Partial<DaemonStateFile>;
  } catch {
    return null;
  }
}

export type LaunchctlExecutor = (args: string[]) => { exitCode: number; stdout: string; stderr: string };
export type LsofExecutor = (port: number) => number[];

export async function getDaemonStatus(opts: {
  port?: number;
  env?: NodeJS.ProcessEnv;
  platform?: NodeJS.Platform;
  launchctlExecutor?: LaunchctlExecutor;
  lsofExecutor?: LsofExecutor;
  fetchFn?: typeof fetch;
} = {}): Promise<DaemonStatus> {
  const env = opts.env ?? process.env;
  const platform = opts.platform ?? process.platform;
  const paths = resolveDaemonPaths({ env, platform });
  const state = readStateFile(paths.statePath);
  const unitExists = fs.existsSync(paths.unitPath);
  const installed = unitExists || Boolean(state?.installed);
  const pid = readDaemonPid(paths.pidPath);
  const pidAlive = pid !== null && isPidAlive(pid);
  const port = opts.port ?? state?.port ?? (Number(env.PORT) || DEFAULT_DAEMON_PORT);

  // 1. Check launchctl on macOS
  let launchctlLoaded: boolean | undefined;
  let launchctlState: string | null = null;
  let lastExitCode: number | null = state?.lastExitCode ?? null;
  let runs: number | null = state?.runs ?? null;

  if (platform === "darwin" && (opts.launchctlExecutor !== undefined || env.NARADA_SKIP_LAUNCHCTL !== "1")) {
    const uid = process.getuid?.() ?? 501;
    const domain = `gui/${uid}`;
    const execLaunchctl = opts.launchctlExecutor ?? ((args: string[]) => {
      const res = spawnSync("launchctl", args, { encoding: "utf-8" });
      return { exitCode: res.status ?? 1, stdout: res.stdout || "", stderr: res.stderr || "" };
    });

    const res = execLaunchctl(["print", `${domain}/${LAUNCH_AGENT_LABEL}`]);
    if (res.exitCode === 0) {
      launchctlLoaded = true;
      const stateMatch = /state\s*=\s*(.+)/.exec(res.stdout);
      if (stateMatch) launchctlState = stateMatch[1]!.trim();
      const exitMatch = /last exit code\s*=\s*([0-9-]+)/.exec(res.stdout);
      if (exitMatch) lastExitCode = Number(exitMatch[1]);
      const runsMatch = /runs\s*=\s*(\d+)/.exec(res.stdout);
      if (runsMatch) runs = Number(runsMatch[1]);
    } else {
      launchctlLoaded = false;
      launchctlState = null;
    }
  }

  // 2. Check bridge health and identify owner
  let healthy = false;
  let bridgePid: number | null = null;
  let exportAccess: ExportAccessStatus = "unknown";
  let exportDetail: string | undefined;
  let exportRepair: string | undefined;
  let nonNaradaProcessOnPort = false;

  const fetcher = opts.fetchFn ?? fetch;
  try {
    const res = await fetcher(`http://127.0.0.1:${port}/health`, {
      signal: AbortSignal.timeout(800),
    });
    let body: any = null;
    try {
      body = await res.json();
    } catch {}
    if (res.ok && body?.name === "narada-bridge") {
      healthy = true;
      if (typeof body?.pid === "number") {
        bridgePid = body.pid;
      }
      if (body?.exportAccess === "blocked" || body?.exportAccess === "ok" || body?.exportAccess === "missing") {
        exportAccess = body.exportAccess;
      }
    } else if (res.ok && body?.name !== "narada-bridge") {
      nonNaradaProcessOnPort = true;
    }
  } catch {}

  // If bridge responded but didn't supply pid, find listening pid on port
  if ((healthy || nonNaradaProcessOnPort) && bridgePid === null) {
    if (opts.lsofExecutor) {
      const pids = opts.lsofExecutor(port);
      if (pids.length > 0 && pids[0] !== undefined) bridgePid = pids[0];
    } else {
      try {
        const lsof = spawnSync("lsof", ["-ti", `tcp:${port}`], { encoding: "utf-8" });
        if (lsof.status === 0 && lsof.stdout.trim()) {
          const first = Number(lsof.stdout.trim().split("\n")[0]);
          if (Number.isInteger(first) && first > 0) bridgePid = first;
        }
      } catch {}
    }
  }

  let bridgeOwner: BridgeOwner = "none";
  let bridgeOwnerPid: number | null = null;

  if (healthy) {
    bridgeOwnerPid = bridgePid;
    if (pid !== null && pidAlive && bridgePid === pid) {
      bridgeOwner = "daemon";
    } else if (bridgePid !== null) {
      try {
        const ps = spawnSync("ps", ["-p", String(bridgePid), "-o", "command="], { encoding: "utf-8" });
        const cmd = ps.stdout || "";
        if (cmd.includes("Narada.app") || cmd.includes("/Narada") || cmd.includes("menubar")) {
          bridgeOwner = "app";
        } else {
          bridgeOwner = "external";
        }
      } catch {
        bridgeOwner = "external";
      }
    } else {
      bridgeOwner = "external";
    }
  } else if (nonNaradaProcessOnPort) {
    bridgeOwner = "external";
    bridgeOwnerPid = bridgePid;
  }

  // 3. Export folder access: read from running daemon's /health; if not running, report unknown
  if (healthy) {
    if (exportAccess === "blocked") {
      exportDetail = "Export folder access restricted (EPERM/EACCES)";
      exportRepair = "grant Full Disk Access to the bun binary, or move the export folder out of iCloud (narada export link <folder>)";
    } else if (exportAccess === "ok") {
      exportDetail = "ok (writable)";
    } else {
      exportDetail = "unknown";
    }
  } else {
    exportAccess = "unknown";
    exportDetail = "unknown (daemon not running)";
  }

  const crashLoopBreakerTripped = Boolean(state?.crashLoopBreakerTripped);
  const ok =
    !crashLoopBreakerTripped &&
    !nonNaradaProcessOnPort &&
    exportAccess !== "blocked";

  return {
    ok,
    installed,
    unitExists,
    unitPath: paths.unitPath,
    logPath: paths.logPath,
    statePath: paths.statePath,
    pidPath: paths.pidPath,
    pid,
    pidAlive,
    port,
    healthy,
    running: pidAlive || healthy,
    platform,
    experimental: platform !== "darwin",
    launchctlLoaded,
    launchctlState,
    lastExitCode,
    runs,
    bridgeOwner,
    bridgeOwnerPid,
    nonNaradaProcessOnPort,
    exportAccess,
    exportDetail,
    exportRepair,
    crashLoopBreakerTripped,
  };
}

export function readDaemonLogs(opts: {
  lines?: number;
  env?: NodeJS.ProcessEnv;
  platform?: NodeJS.Platform;
} = {}): { logPath: string; exists: boolean; output: string } {
  const paths = resolveDaemonPaths({ env: opts.env, platform: opts.platform });
  const maxLines = Math.max(1, Math.min(Math.floor(opts.lines ?? 50), 10_000));
  if (!fs.existsSync(paths.logPath)) {
    return { logPath: paths.logPath, exists: false, output: "" };
  }
  const raw = fs.readFileSync(paths.logPath, "utf-8");
  const allLines = raw.split(/\r?\n/);
  if (allLines.length > 0 && allLines.at(-1) === "") allLines.pop();
  const tail = allLines.slice(-maxLines).join("\n");
  return { logPath: paths.logPath, exists: true, output: tail };
}

export async function runDaemonForeground(opts: {
  port?: number;
  intervalMs?: number;
  env?: NodeJS.ProcessEnv;
  fetchFn?: typeof fetch;
} = {}): Promise<void> {
  const env = opts.env ?? process.env;
  const paths = resolveDaemonPaths({ env });
  const port = opts.port ?? (Number(env.PORT) || DEFAULT_DAEMON_PORT);
  const intervalMs = opts.intervalMs ?? DEFAULT_DAEMON_INTERVAL_MS;

  fs.mkdirSync(paths.naradaHome, { recursive: true, mode: 0o700 });
  fs.mkdirSync(path.dirname(paths.logPath), { recursive: true });

  // 1. Crash loop breaker check
  const now = Date.now();
  const state = (readStateFile(paths.statePath) ?? {}) as DaemonStateFile;
  const recentCrashes = (state.crashTimestamps ?? []).filter((ts) => now - ts < 120_000);

  if (recentCrashes.length >= 5) {
    const breakerMsg = `[daemon] Crash loop detected (${recentCrashes.length} failures within 120s). Breaker tripped. Exiting 0 to prevent launchd restart loop.`;
    console.error(breakerMsg);
    try {
      const store = openStore();
      store.openIssue({
        project: DAEMON_PROJECT,
        severity: "error",
        title: "Daemon crash loop breaker tripped",
        evidence: breakerMsg,
        actor: "Daemon",
      });
    } catch {}
    state.crashLoopBreakerTripped = true;
    state.lastExitCode = 0;
    fs.writeFileSync(paths.statePath, `${JSON.stringify(state, null, 2)}\n`, { mode: 0o600 });
    process.exit(0);
    return;
  }

  // 2. Check for an existing healthy bridge or foreign listener
  let existingBridge = false;
  let existingPid: number | null = null;
  let foreignProcessOnPort = false;
  const fetcher = opts.fetchFn ?? fetch;
  try {
    const res = await fetcher(`http://127.0.0.1:${port}/health`, {
      signal: AbortSignal.timeout(800),
    });
    let body: any = null;
    try {
      body = await res.json();
    } catch {}
    if (res.ok && body?.name === "narada-bridge") {
      existingBridge = true;
      if (typeof body?.pid === "number") existingPid = body.pid;
    } else if (res.ok && body?.name !== "narada-bridge") {
      foreignProcessOnPort = true;
    }
  } catch {}

  if (foreignProcessOnPort) {
    const errMsg = `[daemon] Port ${port} is in use by a non-Narada process. Narada bridge is unavailable.`;
    console.error(errMsg);
    try {
      const store = openStore();
      store.openIssue({
        project: DAEMON_PROJECT,
        severity: "error",
        title: `Port ${port} in use by non-Narada process`,
        evidence: `A non-Narada process is occupying port ${port}. The bridge cannot start and supervisor cannot attach.`,
        actor: "Daemon",
      });
    } catch {}
    process.exit(0);
    return;
  }

  fs.writeFileSync(paths.pidPath, `${process.pid}\n`, { mode: 0o600 });

  if (existingBridge) {
    console.log(
      `[daemon] Existing healthy Narada bridge detected on port ${port}${existingPid ? ` (pid=${existingPid})` : ""}; running supervisor scheduler attached to existing bridge.`,
    );
    const scheduler = startSchedulerLoop(intervalMs, { env });

    const cleanup = () => {
      scheduler.stop();
      try {
        const recorded = readDaemonPid(paths.pidPath);
        if (recorded === process.pid) {
          fs.rmSync(paths.pidPath, { force: true });
        }
      } catch {}
    };

    const onSignal = () => {
      cleanup();
      process.exit(0);
    };

    process.on("SIGTERM", onSignal);
    process.on("SIGINT", onSignal);
    process.on("exit", cleanup);
    return;
  }

  // 3. No existing bridge: daemon will own and start the bridge
  recentCrashes.push(now);
  state.crashTimestamps = recentCrashes;
  fs.writeFileSync(paths.statePath, `${JSON.stringify(state, null, 2)}\n`, { mode: 0o600 });

  process.env.PORT = String(port);
  getBridgeToken();

  try {
    await import("../http-server.ts");
  } catch (err: any) {
    const isAddrInUse = err?.code === "EADDRINUSE" || String(err?.message || "").includes("4040");
    if (isAddrInUse) {
      let isNarada = false;
      try {
        const probe = await fetcher(`http://127.0.0.1:${port}/health`, { signal: AbortSignal.timeout(800) });
        if (probe.ok) {
          const body = (await probe.json()) as any;
          if (body?.name === "narada-bridge") isNarada = true;
        }
      } catch {}

      if (isNarada) {
        console.warn(`[daemon] Port ${port} was in use; falling back to supervisor scheduler attached to existing bridge.`);
        const scheduler = startSchedulerLoop(intervalMs, { env });
        const cleanup = () => {
          scheduler.stop();
          try {
            const recorded = readDaemonPid(paths.pidPath);
            if (recorded === process.pid) fs.rmSync(paths.pidPath, { force: true });
          } catch {}
        };
        process.on("SIGTERM", () => { cleanup(); process.exit(0); });
        process.on("SIGINT", () => { cleanup(); process.exit(0); });
        process.on("exit", cleanup);
        return;
      } else {
        const errMsg = `[daemon] Port ${port} is in use by a non-Narada process. Narada bridge is unavailable.`;
        console.error(errMsg);
        try {
          const store = openStore();
          store.openIssue({
            project: DAEMON_PROJECT,
            severity: "error",
            title: `Port ${port} in use by non-Narada process`,
            evidence: `A non-Narada process is occupying port ${port}. The bridge cannot start.`,
            actor: "Daemon",
          });
        } catch {}
        process.exit(0);
        return;
      }
    }
    throw err;
  }

  const scheduler = startSchedulerLoop(intervalMs, { env });

  setTimeout(() => {
    try {
      const curState = readStateFile(paths.statePath) ?? {};
      curState.crashTimestamps = [];
      curState.crashLoopBreakerTripped = false;
      fs.writeFileSync(paths.statePath, `${JSON.stringify(curState, null, 2)}\n`, { mode: 0o600 });
    } catch {}
  }, 30_000).unref();

  const cleanup = () => {
    scheduler.stop();
    try {
      const recorded = readDaemonPid(paths.pidPath);
      if (recorded === process.pid) {
        fs.rmSync(paths.pidPath, { force: true });
      }
    } catch {}
  };

  const onSignal = () => {
    cleanup();
    process.exit(0);
  };

  process.on("SIGTERM", onSignal);
  process.on("SIGINT", onSignal);
  process.on("exit", cleanup);

  console.log(`Narada daemon running (pid=${process.pid}, port=${port}, intervalMs=${intervalMs})`);
}
