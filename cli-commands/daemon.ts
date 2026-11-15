import {
  type BridgeOwner,
  DEFAULT_DAEMON_INTERVAL_MS,
  DEFAULT_DAEMON_PORT,
  getDaemonStatus,
  installDaemon,
  readDaemonLogs,
  runDaemonForeground,
  uninstallDaemon,
} from "../lib/daemon.ts";
import { resolvePort } from "../lib/paths.ts";

function parseArgs(args: string[]): { subcommand?: string; flags: Record<string, string> } {
  const flags: Record<string, string> = {};
  let subcommand: string | undefined;

  for (let i = 0; i < args.length; i++) {
    const a = args[i]!;
    if (a.startsWith("--")) {
      const eq = a.indexOf("=");
      if (eq !== -1) {
        flags[a.slice(2, eq).toLowerCase().replace(/_/g, "-")] = a.slice(eq + 1);
      } else {
        const key = a.slice(2).toLowerCase().replace(/_/g, "-");
        if (i + 1 < args.length && !args[i + 1]!.startsWith("--")) {
          flags[key] = args[++i]!;
        } else {
          flags[key] = "true";
        }
      }
    } else if (subcommand === undefined) {
      subcommand = a;
    }
  }

  return { subcommand, flags };
}

function parsePort(raw: string | undefined): number | undefined {
  if (raw === undefined) return undefined;
  const n = Number(raw);
  if (!Number.isInteger(n) || n < 1 || n > 65535) {
    throw new Error("--port must be an integer between 1 and 65535");
  }
  return n;
}

function parsePositiveInt(raw: string | undefined, label: string): number | undefined {
  if (raw === undefined) return undefined;
  const n = Number(raw);
  if (!Number.isInteger(n) || n < 1) {
    throw new Error(`${label} must be a positive integer`);
  }
  return n;
}

export async function daemonMain(args: string[]): Promise<void> {
  const { subcommand, flags } = parseArgs(args);
  const port = parsePort(flags["port"]);
  const intervalMs = parsePositiveInt(flags["interval-ms"], "--interval-ms");

  switch (subcommand) {
    case "install": {
      const res = installDaemon({
        dryRun: flags["dry-run"] === "true",
        port,
        intervalMs,
      });
      if (res.experimental) {
        console.log("Note: Linux systemd user unit support is experimental.");
      }
      if (res.dryRun) {
        console.log(`Dry run: would write ${res.unitPath} (logs at ${res.logPath})\n`);
        if (res.backupPath) {
          console.log(`Backup: would backup existing unit to ${res.backupPath}\n`);
        }
        console.log(res.content);
        return;
      }
      console.log(`Installed Narada daemon unit: ${res.unitPath}`);
      if (res.backupPath) {
        console.log(`Backup: ${res.backupPath}`);
      }
      console.log(`Logs: ${res.logPath}`);
      console.log(`State: ${res.statePath}`);
      return;
    }

    case "uninstall": {
      const restoreBackup = flags["restore"] === "true" || flags["undo"] === "true";
      const res = uninstallDaemon({ restoreBackup });
      console.log(`Uninstalled Narada daemon (${res.unitPath}).`);
      if (res.restoredBackupPath) {
        console.log(`Restored previous unit file from: ${res.restoredBackupPath}`);
      }
      return;
    }

    case "status": {
      const status = await getDaemonStatus({ port });
      if (flags["json"] === "true") {
        console.log(JSON.stringify(status, null, 2));
        if (!status.ok || status.exportAccess === "blocked" || status.nonNaradaProcessOnPort) {
          process.exitCode = 1;
        }
        return;
      }
      if (status.experimental) {
        console.log("Platform:    linux (experimental systemd user unit)");
      }
      console.log(`Installed:   ${status.installed ? "yes" : "no"} (${status.unitPath})`);
      if (status.platform === "darwin" && status.launchctlLoaded !== undefined) {
        const details: string[] = [];
        if (status.launchctlState) details.push(`state: ${status.launchctlState}`);
        if (typeof status.runs === "number") details.push(`runs: ${status.runs}`);
        if (typeof status.lastExitCode === "number") details.push(`last exit: ${status.lastExitCode}`);
        const suffix = details.length ? ` (${details.join(", ")})` : "";
        console.log(`LaunchAgent: ${status.launchctlLoaded ? "loaded" : "not loaded"}${suffix}`);
      }
      console.log(`Daemon PID:  ${status.pid ? `${status.pid} (${status.pidAlive ? "alive" : "stale"})` : "none"}`);
      if (status.crashLoopBreakerTripped) {
        console.log(`Breaker:     ⚠️ TRIPPED (stopped after crash loop)`);
      }
      let ownerDesc = "none";
      if (status.bridgeOwner === "daemon") {
        ownerDesc = `hosted by daemon PID ${status.bridgeOwnerPid ?? status.pid}`;
      } else if (status.bridgeOwner === "app") {
        ownerDesc = `hosted by app PID ${status.bridgeOwnerPid}`;
      } else if (status.bridgeOwner === "external") {
        ownerDesc = `hosted by external PID ${status.bridgeOwnerPid}`;
      }
      if (status.nonNaradaProcessOnPort) {
        console.log(`Bridge:      UNAVAILABLE (port ${status.port} is occupied by a non-Narada process${status.bridgeOwnerPid ? ` PID ${status.bridgeOwnerPid}` : ""})`);
      } else {
        console.log(`Bridge:      ${status.healthy ? "healthy" : "unreachable"} (${ownerDesc}) (http://127.0.0.1:${status.port}/health)`);
      }
      if (status.exportAccess === "blocked") {
        console.log(`Export dir:  ⚠️ BLOCKED (${status.exportDetail})`);
        if (status.exportRepair) {
          console.log(`Repair:      ${status.exportRepair}`);
        }
      } else if (status.exportAccess === "ok") {
        console.log(`Export dir:  ok (${status.exportDetail})`);
      } else {
        console.log(`Export dir:  ${status.exportDetail || "unknown"}`);
      }
      console.log(`Logs:        ${status.logPath}`);
      if (!status.ok || status.exportAccess === "blocked" || status.nonNaradaProcessOnPort) {
        process.exitCode = 1;
      }
      return;
    }

    case "logs": {
      const lines = parsePositiveInt(flags["lines"], "--lines") ?? 50;
      const res = readDaemonLogs({ lines });
      if (!res.exists) {
        console.log(`No daemon log file yet at ${res.logPath}.`);
        return;
      }
      if (res.output) console.log(res.output);
      return;
    }

    case "run": {
      await runDaemonForeground({
        port: port ?? resolvePort(),
        intervalMs: intervalMs ?? DEFAULT_DAEMON_INTERVAL_MS,
      });
      // Keep the foreground daemon alive until SIGTERM/SIGINT.
      await new Promise<void>(() => {});
      return;
    }

    default:
      throw new Error(
        "usage: narada daemon <install|uninstall|status|logs|run> [--dry-run] [--json] [--lines <n>] [--interval-ms <n>] [--port <n>]",
      );
  }
}

export const command = {
  name: "daemon",
  help: "narada daemon <install|uninstall|status|logs|run> [--interval-ms <n>] [--port <n>]   Manage the background bridge and supervisor scheduler",
  async run(args: string[]): Promise<void> {
    await daemonMain(args);
  },
};
