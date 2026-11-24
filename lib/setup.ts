import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import {
  AGENTS,
  type AgentId,
  type AgentPlan,
  type ConnectAction,
  type ConnectOptions,
  type ConnectTransport,
  type RegistrationState,
  configPathForAgent,
  connectAgents,
  resolveNaradaBin,
} from "./connect.ts";
import { resolvePort } from "./paths.ts";
import { openStore } from "./store.ts";
import {
  DEFAULT_DAEMON_INTERVAL_MS,
  getDaemonStatus,
  installDaemon,
  resolveDaemonPaths,
  uninstallDaemon,
} from "./daemon.ts";
import {
  inspectClaudeHookSettings,
  removeClaudeHookEvent,
} from "./hooks.ts";

export type SetupStep = "mcp" | "hooks" | "daemon";
export type SetupMode = "dry-run" | "apply" | "undo" | "status";
export type HookScope = "repo" | "global";

export interface McpAgentSetupResult {
  agent: AgentId;
  installed: boolean;
  binaryPath: string | null;
  status: string; // "already registered (no change)" | "registered now" | "pending registration" | `failed: ${string}` | "not installed"
  registrationState: RegistrationState;
  action: ConnectAction;
  configPath: string;
  backupPath: string | null;
  diff: string;
  applied: boolean;
  error?: string;
}

export interface SetupChecklistItem {
  id: "mcp" | "session-start" | "session-end" | "daemon";
  step: SetupStep;
  title: string;
  description: string;
  state: "all_set" | "needs_setup" | "repair" | "enabled" | "disabled" | "installed" | "not_installed";
  status: string;
  file?: string;
  diff?: string;
  backupPath?: string | null;
  agents?: McpAgentSetupResult[];
  actionsAvailable: ("apply" | "undo" | "dry-run")[];
}

export interface SetupChecklistReport {
  dryRun: boolean;
  mode: SetupMode;
  step?: SetupStep | "all";
  overallState: "all_set" | "needs_setup" | "repair";
  buttonLabel: "All set" | "Repair" | "Set up";
  items: SetupChecklistItem[];
  timestamp: string;
}

export interface SetupOptions {
  mode?: SetupMode;
  step?: SetupStep | "all";
  scope?: HookScope;
  yes?: boolean;
  undo?: boolean;
  transport?: ConnectTransport;
  port?: number;
  home?: string;
  naradaHome?: string;
  repoPath?: string;
  settingsPath?: string;
  env?: Record<string, string | undefined>;
  which?: (name: string) => string | null;
  spawn?: any;
  now?: () => number;
}

export function createUnifiedDiff(
  filePath: string,
  oldContent: string | null,
  newContent: string,
): string {
  if (oldContent === newContent) return "";
  const oldLines = oldContent === null ? [] : oldContent.split(/\r?\n/);
  const newLines = newContent.split(/\r?\n/);
  if (oldLines.length > 0 && oldLines.at(-1) === "") oldLines.pop();
  if (newLines.length > 0 && newLines.at(-1) === "") newLines.pop();

  const lines: string[] = [];
  if (oldContent === null) {
    lines.push(`--- /dev/null`);
    lines.push(`+++ b/${filePath}`);
    lines.push(`@@ -0,0 +1,${newLines.length} @@`);
    for (const l of newLines) lines.push(`+${l}`);
  } else {
    lines.push(`--- a/${filePath}`);
    lines.push(`+++ b/${filePath}`);
    lines.push(`@@ -1,${oldLines.length} +1,${newLines.length} @@`);
    let i = 0;
    let j = 0;
    while (i < oldLines.length || j < newLines.length) {
      if (i < oldLines.length && j < newLines.length && oldLines[i] === newLines[j]) {
        lines.push(` ${oldLines[i]}`);
        i++;
        j++;
      } else {
        if (i < oldLines.length) {
          lines.push(`-${oldLines[i]}`);
          i++;
        }
        if (j < newLines.length) {
          lines.push(`+${newLines[j]}`);
          j++;
        }
      }
    }
  }
  return lines.join("\n");
}

export function createBackupPath(filePath: string, ts: number): string {
  return `${filePath}.narada.bak.${ts}`;
}

export function backupFileIfExists(filePath: string, ts: number): string | null {
  if (!fs.existsSync(filePath)) {
    const bakMarker = `${filePath}.narada.bak.${ts}.nonexistent`;
    fs.mkdirSync(path.dirname(filePath), { recursive: true, mode: 0o700 });
    fs.writeFileSync(bakMarker, "", { mode: 0o600 });
    return bakMarker;
  }
  const bak = createBackupPath(filePath, ts);
  fs.mkdirSync(path.dirname(bak), { recursive: true, mode: 0o700 });
  fs.copyFileSync(filePath, bak);
  try {
    fs.chmodSync(bak, 0o600);
  } catch {}
  return bak;
}

export function writeAtomic0600(filePath: string, content: string): void {
  const dir = path.dirname(filePath);
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  const tempPath = path.join(
    dir,
    `.tmp.${path.basename(filePath)}.${Date.now()}.${Math.random().toString(36).slice(2)}`,
  );
  fs.writeFileSync(tempPath, content, { mode: 0o600 });
  try {
    fs.chmodSync(tempPath, 0o600);
  } catch {}
  fs.renameSync(tempPath, filePath);
}

export function findLatestBackup(filePath: string): string | null {
  const dir = path.dirname(filePath);
  const base = path.basename(filePath);
  if (!fs.existsSync(dir)) return null;
  const prefix = `${base}.narada.bak.`;
  const entries = fs.readdirSync(dir);
  const backups = entries
    .filter((e) => e.startsWith(prefix) && !e.includes(".tmp"))
    .map((e) => {
      const rest = e.slice(prefix.length);
      const isNonExistent = rest.endsWith(".nonexistent");
      const tsStr = isNonExistent ? rest.slice(0, -".nonexistent".length) : rest;
      const ts = Number(tsStr);
      return {
        filename: e,
        fullPath: path.join(dir, e),
        ts: Number.isFinite(ts) ? ts : 0,
        isNonExistent,
      };
    })
    .sort((a, b) => b.ts - a.ts);

  return backups[0]?.fullPath ?? null;
}

export function restoreLatestBackup(filePath: string): { restored: boolean; backupPath: string | null } {
  const latest = findLatestBackup(filePath);
  if (!latest) return { restored: false, backupPath: null };

  if (latest.endsWith(".nonexistent")) {
    if (fs.existsSync(filePath)) {
      fs.rmSync(filePath, { force: true });
    }
    return { restored: true, backupPath: latest };
  }

  const dir = path.dirname(filePath);
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  const tempPath = path.join(dir, `.tmp.${path.basename(filePath)}.${Date.now()}`);
  fs.copyFileSync(latest, tempPath);
  fs.renameSync(tempPath, filePath);
  try {
    fs.chmodSync(filePath, 0o600);
  } catch {}
  return { restored: true, backupPath: latest };
}

export function resolveHookSettingsPath(opts: {
  repoPath?: string;
  settingsPath?: string;
  home?: string;
  scope?: HookScope;
}): string {
  if (opts.settingsPath) return path.resolve(opts.settingsPath);
  const home = opts.home ?? os.homedir();
  if (opts.scope === "global") {
    return path.join(home, ".claude", "settings.json");
  }
  const repo = opts.repoPath ? path.resolve(opts.repoPath) : process.cwd();
  const repoClaude = path.join(repo, ".claude", "settings.local.json");
  const repoClaudeAlt = path.join(repo, ".claude", "settings.json");
  if (fs.existsSync(repoClaude)) return repoClaude;
  if (fs.existsSync(repoClaudeAlt)) return repoClaudeAlt;
  if (fs.existsSync(path.join(repo, ".git")) || fs.existsSync(path.join(repo, ".claude"))) {
    return repoClaude;
  }
  const userClaude = path.join(home, ".claude", "settings.json");
  if (fs.existsSync(userClaude)) return userClaude;
  return repoClaude;
}

function upsertHookInDoc(
  doc: Record<string, unknown>,
  eventName: "SessionStart" | "Stop",
  commandStr: string,
): { changed: boolean; newDoc: Record<string, unknown> } {
  const newDoc = JSON.parse(JSON.stringify(doc)) as Record<string, unknown>;
  const hooksObj: Record<string, unknown> =
    newDoc.hooks && typeof newDoc.hooks === "object" && !Array.isArray(newDoc.hooks)
      ? { ...(newDoc.hooks as Record<string, unknown>) }
      : {};

  const existing = hooksObj[eventName];
  const list: any[] = Array.isArray(existing) ? [...existing] : [];

  let found = false;
  let changed = !Array.isArray(existing);

  for (let i = 0; i < list.length; i++) {
    const item = list[i];
    if (!item || typeof item !== "object") continue;

    if (Array.isArray(item.hooks)) {
      for (let j = 0; j < item.hooks.length; j++) {
        const h = item.hooks[j];
        if (h && typeof h === "object" && typeof h.command === "string" && h.command.includes(commandStr)) {
          found = true;
          if (h.command !== commandStr || h.type !== "command") {
            item.hooks[j] = { ...h, type: "command", command: commandStr };
            changed = true;
          }
        }
      }
    } else if (typeof item.command === "string" && item.command.includes(commandStr)) {
      found = true;
      list[i] = { matcher: "", hooks: [{ type: "command", command: commandStr }] };
      changed = true;
    }
  }

  if (!found) {
    list.push({
      matcher: "",
      hooks: [{ type: "command", command: commandStr }],
    });
    changed = true;
  }

  hooksObj[eventName] = list;
  newDoc.hooks = hooksObj;
  return { changed, newDoc };
}

function removeHookFromDoc(
  doc: Record<string, unknown>,
  eventName: "SessionStart" | "Stop",
  commandStr: string,
): { changed: boolean; newDoc: Record<string, unknown> } {
  const newDoc = JSON.parse(JSON.stringify(doc)) as Record<string, unknown>;
  const hooksObj: Record<string, unknown> =
    newDoc.hooks && typeof newDoc.hooks === "object" && !Array.isArray(newDoc.hooks)
      ? { ...(newDoc.hooks as Record<string, unknown>) }
      : {};

  const changed = removeClaudeHookEvent(hooksObj, eventName, commandStr);
  if (Object.keys(hooksObj).length > 0) {
    newDoc.hooks = hooksObj;
  } else {
    delete newDoc.hooks;
  }
  return { changed, newDoc };
}

export function runSetupChecklist(opts: SetupOptions = {}): SetupChecklistReport {
  const mode: SetupMode = opts.undo
    ? "undo"
    : opts.yes || opts.mode === "apply"
      ? "apply"
      : opts.mode ?? "dry-run";

  const step: SetupStep | "all" = opts.step ?? "all";
  const env = opts.env ?? (process.env as Record<string, string | undefined>);
  const home = opts.home ?? env.HOME ?? os.homedir();
  const naradaHomeDir = opts.naradaHome ?? env.NARADA_HOME ?? path.join(home, ".narada");
  const transport: ConnectTransport = opts.transport ?? "stdio";
  const port = opts.port ?? resolvePort(env, home);
  const now = opts.now ?? Date.now;
  const ts = now();

  const runMcp = step === "all" || step === "mcp";
  const runHooks = step === "all" || step === "hooks";
  const runDaemon = step === "all" || step === "daemon";

  const items: SetupChecklistItem[] = [];
  if (mode === "apply" && (opts.naradaHome || env.NARADA_HOME)) {
    try {
      openStore().registerProject("Narada", path.join(import.meta.dir, ".."));
    } catch {
      // A missing store is reported by doctor, not by setup.
    }
  }

  // ==========================================
  // 1. MCP registration per agent
  // ==========================================
  if (runMcp) {
    const agentResults: McpAgentSetupResult[] = [];
    const shouldApplyMcp = mode === "apply";
    const isUndoMcp = mode === "undo";

    for (const agent of AGENTS) {
      const configPath = configPathForAgent(agent, home);
      try {
        if (isUndoMcp) {
          const res = restoreLatestBackup(configPath);
          agentResults.push({
            agent,
            installed: false,
            binaryPath: null,
            status: res.restored ? `restored from ${res.backupPath}` : "already clean (no backup)",
            registrationState: "none",
            action: "noop",
            configPath,
            backupPath: res.backupPath,
            diff: "",
            applied: res.restored,
          });
          continue;
        }

        // Dry-run or Apply: call connectAgents safely for this single agent if possible,
        // or evaluate agent state with failure isolation.
        let singlePlan: AgentPlan | undefined;
        try {
          const connectRes = connectAgents({
            yes: shouldApplyMcp,
            transport,
            port,
            home,
            naradaHome: naradaHomeDir,
            env,
            which: opts.which,
            spawn: opts.spawn,
            now,
          });
          singlePlan = connectRes.plans.find((p) => p.agent === agent);
        } catch (innerErr: any) {
          // If connectAgents throws for some global reason, isolate it to this agent
          agentResults.push({
            agent,
            installed: false,
            binaryPath: null,
            status: `failed: ${innerErr?.message || String(innerErr)}`,
            registrationState: "none",
            action: "noop",
            configPath,
            backupPath: null,
            diff: "",
            applied: false,
            error: innerErr?.message || String(innerErr),
          });
          continue;
        }

        if (!singlePlan) {
          agentResults.push({
            agent,
            installed: false,
            binaryPath: null,
            status: "not installed",
            registrationState: "none",
            action: "skip",
            configPath,
            backupPath: null,
            diff: "",
            applied: false,
          });
          continue;
        }

        let statusText = "already registered (no change)";
        if (!singlePlan.installed && !singlePlan.configExists && singlePlan.action === "skip") {
          statusText = "not installed";
        } else if (shouldApplyMcp) {
          if (singlePlan.applied) {
            statusText = "registered now";
          } else if (singlePlan.action === "noop") {
            statusText = "already registered (no change)";
          } else {
            statusText = `failed: registration not applied`;
          }
        } else {
          // dry-run
          if (singlePlan.action === "noop") {
            statusText = "already registered (no change)";
          } else {
            statusText = "pending registration";
          }
        }

        agentResults.push({
          agent,
          installed: singlePlan.installed,
          binaryPath: singlePlan.binaryPath,
          status: statusText,
          registrationState: singlePlan.registrationState,
          action: singlePlan.action,
          configPath: singlePlan.configPath,
          backupPath: singlePlan.backupPath,
          diff: singlePlan.diff,
          applied: singlePlan.applied,
        });
      } catch (err: any) {
        // Absolute failure isolation: failure of one agent NEVER blocks others!
        agentResults.push({
          agent,
          installed: false,
          binaryPath: null,
          status: `failed: ${err?.message || String(err)}`,
          registrationState: "none",
          action: "noop",
          configPath,
          backupPath: null,
          diff: "",
          applied: false,
          error: err?.message || String(err),
        });
      }
    }

    const hasFailedAgent = agentResults.some((a) => a.status.startsWith("failed:"));
    const relevantAgents = agentResults.filter((a) => a.installed || a.action !== "skip");
    const allRegistered =
      relevantAgents.length > 0 &&
      relevantAgents.every((a) => a.status === "already registered (no change)" || a.status === "registered now");

    items.push({
      id: "mcp",
      step: "mcp",
      title: "MCP registration",
      description: "Registers Narada MCP server in installed coding agent configs",
      state: hasFailedAgent ? "repair" : allRegistered ? "all_set" : "needs_setup",
      status: hasFailedAgent
        ? "Some agents failed MCP registration"
        : allRegistered
          ? "All installed agents registered"
          : "Agents pending registration",
      agents: agentResults,
      actionsAvailable: ["apply", "undo", "dry-run"],
    });
  }

  // ==========================================
  // 2 & 3. Session-start and Session-end hooks
  // ==========================================
  if (runHooks) {
    const settingsPath = resolveHookSettingsPath({
      repoPath: opts.repoPath,
      settingsPath: opts.settingsPath,
      home,
      scope: opts.scope,
    });

    const fileExists = fs.existsSync(settingsPath);
    let rawText = "";
    let currentDoc: Record<string, unknown> = {};
    if (fileExists) {
      try {
        rawText = fs.readFileSync(settingsPath, "utf-8");
        if (rawText.trim()) {
          const parsed = JSON.parse(rawText);
          if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
            currentDoc = parsed;
          }
        }
      } catch {
        currentDoc = {};
      }
    }

    const hookStatus = inspectClaudeHookSettings(settingsPath);
    let commonBackupPath: string | null = null;
    let hooksFileRestoredInUndo = false;

    // --- Session-Start Hook ---
    const startCmd = "narada hook session-start";
    if (mode === "undo") {
      let restored = false;
      let bakPath: string | null = null;
      try {
        const res = restoreLatestBackup(settingsPath);
        restored = res.restored;
        bakPath = res.backupPath;
        if (restored) hooksFileRestoredInUndo = true;
      } catch {}

      if (!restored && hookStatus.sessionStartEnabled) {
        const { changed, newDoc } = removeHookFromDoc(currentDoc, "SessionStart", startCmd);
        if (changed) {
          writeAtomic0600(settingsPath, `${JSON.stringify(newDoc, null, 2)}\n`);
        }
      }

      items.push({
        id: "session-start",
        step: "hooks",
        title: "Session-start context hook",
        description: "Injects Narada project context at agent session start",
        state: "disabled",
        status: restored ? `restored from ${bakPath}` : "disabled",
        file: settingsPath,
        backupPath: bakPath,
        actionsAvailable: ["apply", "undo", "dry-run"],
      });
    } else {
      const alreadyStart = hookStatus.sessionStartEnabled;
      const { newDoc } = upsertHookInDoc(currentDoc, "SessionStart", startCmd);
      const newContent = `${JSON.stringify(newDoc, null, 2)}\n`;
      const diff = alreadyStart ? "" : createUnifiedDiff(settingsPath, fileExists ? rawText : null, newContent);
      const projectedBackup = fileExists && !alreadyStart ? createBackupPath(settingsPath, ts) : null;

      let statusText = "already registered (no change)";
      let appliedBackupPath: string | null = null;

      if (mode === "apply") {
        if (alreadyStart) {
          statusText = "already registered (no change)";
        } else {
          try {
            if (!commonBackupPath) {
              commonBackupPath = backupFileIfExists(settingsPath, ts);
            }
            appliedBackupPath = commonBackupPath;
            writeAtomic0600(settingsPath, newContent);
            statusText = "registered now";
            // Update in-memory state for subsequent session-end hook
            currentDoc = newDoc;
            rawText = newContent;
          } catch (err: any) {
            statusText = `failed: ${err?.message || String(err)}`;
          }
        }
      } else {
        statusText = alreadyStart ? "already registered (no change)" : "pending registration";
      }

      items.push({
        id: "session-start",
        step: "hooks",
        title: "Session-start context hook",
        description: "Injects Narada project context at agent session start",
        state: alreadyStart || statusText === "registered now" ? "enabled" : "disabled",
        status: statusText,
        file: settingsPath,
        diff,
        backupPath: mode === "apply" ? appliedBackupPath : projectedBackup,
        actionsAvailable: ["apply", "undo", "dry-run"],
      });
    }

    // --- Session-End Hook ---
    const endCmd = "narada hook session-end";
    if (mode === "undo") {
      let restored = hooksFileRestoredInUndo;
      let bakPath: string | null = findLatestBackup(settingsPath);
      if (!restored) {
        try {
          const res = restoreLatestBackup(settingsPath);
          restored = res.restored;
          bakPath = res.backupPath;
        } catch {}
      }

      if (!restored && hookStatus.sessionEndEnabled) {
        const { changed, newDoc } = removeHookFromDoc(currentDoc, "Stop", endCmd);
        if (changed) {
          writeAtomic0600(settingsPath, `${JSON.stringify(newDoc, null, 2)}\n`);
        }
      }

      items.push({
        id: "session-end",
        step: "hooks",
        title: "Session-end handoff hook",
        description: "Drafts handoff packet at agent session end",
        state: "disabled",
        status: restored ? `restored from ${bakPath}` : "disabled",
        file: settingsPath,
        backupPath: bakPath,
        actionsAvailable: ["apply", "undo", "dry-run"],
      });
    } else {
      const updatedHookStatus = inspectClaudeHookSettings(settingsPath);
      const alreadyEnd = updatedHookStatus.sessionEndEnabled;
      const { newDoc } = upsertHookInDoc(currentDoc, "Stop", endCmd);
      const newContent = `${JSON.stringify(newDoc, null, 2)}\n`;
      const diff = alreadyEnd ? "" : createUnifiedDiff(settingsPath, fileExists ? rawText : null, newContent);
      const projectedBackup = fileExists && !alreadyEnd ? createBackupPath(settingsPath, ts) : null;

      let statusText = "already registered (no change)";
      let appliedBackupPath: string | null = null;

      if (mode === "apply") {
        if (alreadyEnd) {
          statusText = "already registered (no change)";
        } else {
          try {
            if (!commonBackupPath) {
              commonBackupPath = backupFileIfExists(settingsPath, ts);
            }
            appliedBackupPath = commonBackupPath;
            writeAtomic0600(settingsPath, newContent);
            statusText = "registered now";
          } catch (err: any) {
            statusText = `failed: ${err?.message || String(err)}`;
          }
        }
      } else {
        statusText = alreadyEnd ? "already registered (no change)" : "pending registration";
      }

      items.push({
        id: "session-end",
        step: "hooks",
        title: "Session-end handoff hook",
        description: "Drafts handoff packet at agent session end",
        state: alreadyEnd || statusText === "registered now" ? "enabled" : "disabled",
        status: statusText,
        file: settingsPath,
        diff,
        backupPath: mode === "apply" ? appliedBackupPath : projectedBackup,
        actionsAvailable: ["apply", "undo", "dry-run"],
      });
    }
  }

  // ==========================================
  // 4. Background daemon
  // ==========================================
  if (runDaemon) {
    const daemonPaths = resolveDaemonPaths({ env, home, naradaHome: naradaHomeDir });
    const unitExists = fs.existsSync(daemonPaths.unitPath);

    if (mode === "undo") {
      let uninstalled = false;
      let restoredBak: string | null = null;
      try {
        const res = uninstallDaemon({ env, restoreBackup: true });
        uninstalled = res.uninstalled;
        restoredBak = res.restoredBackupPath ?? null;
      } catch {}

      items.push({
        id: "daemon",
        step: "daemon",
        title: "Background daemon",
        description: "Runs background bridge and scheduler",
        state: "not_installed",
        status: uninstalled ? (restoredBak ? `uninstalled and restored backup (${restoredBak})` : "uninstalled") : "failed: uninstall failed",
        file: daemonPaths.unitPath,
        backupPath: restoredBak,
        actionsAvailable: ["apply", "undo", "dry-run"],
      });
    } else {
      let diff = "";
      let backupPath: string | null = null;
      let statusText = unitExists ? "already registered (no change)" : "pending registration";

      if (mode === "apply") {
        try {
          const res = installDaemon({
            dryRun: false,
            port,
            intervalMs: DEFAULT_DAEMON_INTERVAL_MS,
            env,
          });
          backupPath = res.backupPath ?? null;
          diff = res.diff ?? "";
          statusText = unitExists && !res.backupPath ? "already registered (no change)" : "registered now";
        } catch (err: any) {
          statusText = `failed: ${err?.message || String(err)}`;
        }
      } else {
        // dry-run
        try {
          const res = installDaemon({
            dryRun: true,
            port,
            intervalMs: DEFAULT_DAEMON_INTERVAL_MS,
            env,
          });
          diff = res.diff ?? "";
          backupPath = res.backupPath ?? null;
          statusText = unitExists && !diff ? "already registered (no change)" : "pending registration";
        } catch (err: any) {
          statusText = `failed: ${err?.message || String(err)}`;
        }
      }

      items.push({
        id: "daemon",
        step: "daemon",
        title: "Background daemon",
        description: "Runs background bridge and scheduler",
        state: (unitExists && !diff) || statusText === "registered now" ? "installed" : "not_installed",
        status: statusText,
        file: daemonPaths.unitPath,
        diff,
        backupPath,
        actionsAvailable: ["apply", "undo", "dry-run"],
      });
    }
  }

  // Calculate overallState and buttonLabel
  const hasFailures = items.some(
    (item) =>
      item.state === "repair" ||
      item.status.startsWith("failed:") ||
      (item.agents && item.agents.some((a) => a.status.startsWith("failed:"))),
  );

  const isAllSet = items.every((item) => {
    if (item.status === "pending registration" || item.status.startsWith("failed:")) return false;
    if (item.id === "mcp") return item.state === "all_set";
    if (item.id === "session-start" || item.id === "session-end") return item.state === "enabled";
    if (item.id === "daemon") return item.state === "installed";
    return true;
  });

  const isNeedsSetup = items.every((item) => {
    if (item.id === "mcp") return item.state === "needs_setup";
    if (item.id === "session-start" || item.id === "session-end") return item.state === "disabled";
    if (item.id === "daemon") return item.state === "not_installed";
    return true;
  });

  let overallState: "all_set" | "needs_setup" | "repair";
  let buttonLabel: "All set" | "Repair" | "Set up";

  if (hasFailures) {
    overallState = "repair";
    buttonLabel = "Repair";
  } else if (isAllSet) {
    overallState = "all_set";
    buttonLabel = "All set";
  } else if (isNeedsSetup) {
    overallState = "needs_setup";
    buttonLabel = "Set up";
  } else {
    overallState = "repair";
    buttonLabel = "Repair";
  }

  return {
    dryRun: mode === "dry-run",
    mode,
    step,
    overallState,
    buttonLabel,
    items,
    timestamp: new Date(ts).toISOString(),
  };
}

export function formatChecklistReport(report: SetupChecklistReport): string {
  const lines: string[] = [];
  lines.push(`Narada Setup Checklist (Mode: ${report.mode})`);
  lines.push("─".repeat(50));

  for (const item of report.items) {
    const isDone =
      item.state === "all_set" ||
      item.state === "enabled" ||
      item.state === "installed" ||
      item.status === "already registered (no change)" ||
      item.status === "registered now";

    const icon = item.status.startsWith("failed:") ? "[!]" : isDone ? "[✓]" : "[ ]";
    lines.push(`${icon} ${item.title}:`);

    if (item.agents && item.agents.length > 0) {
      for (const a of item.agents) {
        lines.push(`    • ${a.agent.padEnd(7)}: ${a.status} (config: ${a.configPath})`);
        if (a.backupPath) {
          lines.push(`      Backup: ${a.backupPath}`);
        }
        if (a.diff && report.dryRun) {
          lines.push(`      Diff:\n${a.diff.split("\n").map((l) => `        ${l}`).join("\n")}`);
        }
      }
    } else {
      lines.push(`    Status: ${item.status}`);
      if (item.file) {
        lines.push(`    File:   ${item.file}`);
      }
      if (item.backupPath) {
        lines.push(`    Backup: ${item.backupPath}`);
      }
      if (item.diff && report.dryRun && item.diff.trim()) {
        lines.push(`    Diff:\n${item.diff.split("\n").map((l) => `      ${l}`).join("\n")}`);
      }
    }
    lines.push("");
  }

  lines.push("─".repeat(50));
  lines.push(`Overall: ${report.buttonLabel} (${report.overallState})`);

  if (report.dryRun) {
    lines.push("\nDry run complete. No files were modified.");
    lines.push("To apply MCP:      narada connect --yes");
    lines.push("To enable hooks:   narada connect --step hooks --yes");
    lines.push("To install daemon: narada connect --step daemon --yes");
    lines.push("To undo:           narada connect --undo");
  }

  return lines.join("\n");
}
