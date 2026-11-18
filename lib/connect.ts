import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { resolvePort } from "./paths.ts";
import { getBridgeToken, readTokenFile } from "./security.ts";
import { openStore } from "./store.ts";

export type AgentId = "claude" | "codex" | "grok" | "agy";
export type ConnectTransport = "stdio" | "http";
export type RegistrationState = "none" | "legacy" | "registered";
export type ConnectAction = "noop" | "register" | "migrate" | "update" | "skip";

export const AGENTS: readonly AgentId[] = ["claude", "codex", "grok", "agy"] as const;

export interface SpawnResult {
  exitCode: number;
  stdout: string;
  stderr: string;
}

export type SpawnFn = (
  cmd: string[],
  opts: { env: Record<string, string | undefined>; home: string },
) => SpawnResult;

export interface ConnectOptions {
  yes?: boolean;
  transport?: ConnectTransport;
  port?: number;
  home?: string;
  naradaHome?: string;
  env?: Record<string, string | undefined>;
  which?: (name: string) => string | null;
  spawn?: SpawnFn;
  now?: () => number;
}

export interface AgentPlan {
  agent: AgentId;
  installed: boolean;
  binaryPath: string | null;
  registrationState: RegistrationState;
  action: ConnectAction;
  configPath: string;
  configExists: boolean;
  backupPath: string | null;
  commands: string[][];
  displayCommands: string[];
  diff: string;
  applied: boolean;
}

export interface ConnectResult {
  dryRun: boolean;
  transport: ConnectTransport;
  naradaBin: string;
  plans: AgentPlan[];
}

export type AuthStatus = "yes" | "no" | "unknown";

export interface AgentStatus {
  agent: AgentId;
  installed: boolean;
  binaryPath: string | null;
  auth: AuthStatus;
  authStatus?: AuthStatus;
  authenticated: boolean;
  fixCommand: string | null;
  registered: boolean;
  registrationState: RegistrationState;
  configPath: string;
  last_mcp_call: string | null;
  lastMcpCall: string | null;
}

export interface ConnectStatusResult {
  agents: AgentStatus[];
  last_mcp_call: string | null;
  lastMcpCall: string | null;
}

const AGENT_ACTOR_ALIASES: Record<AgentId, readonly string[]> = {
  claude: ["claude", "claude code", "claude-code", "claudecode", "anthropic"],
  codex: ["codex", "codex-cli", "openai"],
  grok: ["grok", "grok-code", "grok code", "grok-acp", "xai"],
  agy: ["agy", "antigravity", "gemini", "antigravity / gemini", "antigravity/gemini"],
};

/**
 * Per-user bin dirs searched after PATH. The menubar app runs this CLI with
 * launchd's bare PATH, which contains none of them; executors already search
 * the same dirs (lib/executors/*.ts), so status must too or it reports
 * installed agents as missing.
 */
const AGENT_FALLBACK_DIRS = ["~/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "~/.bun/bin"];

export function defaultWhich(env: Record<string, string | undefined>): (name: string) => string | null {
  const home = env.HOME ?? os.homedir();
  const fallback = AGENT_FALLBACK_DIRS.map((d) => d.replace(/^~/, home));
  const searchPath = [...(env.PATH ?? process.env.PATH ?? "").split(path.delimiter), ...fallback]
    .filter(Boolean)
    .join(path.delimiter);
  return (name: string) => Bun.which(name, { PATH: searchPath });
}

function defaultSpawn(cmd: string[], opts: { env: Record<string, string | undefined>; home: string }): SpawnResult {
  const childEnv: Record<string, string> = {};
  for (const [k, v] of Object.entries(opts.env)) {
    if (v !== undefined) childEnv[k] = v;
  }
  childEnv.HOME = opts.home;
  try {
    const res = Bun.spawnSync(cmd, {
      cwd: opts.home,
      env: childEnv,
      stdin: "ignore",
      stdout: "pipe",
      stderr: "pipe",
    });
    return {
      exitCode: res.exitCode ?? 1,
      stdout: res.stdout ? Buffer.from(res.stdout).toString("utf-8") : "",
      stderr: res.stderr ? Buffer.from(res.stderr).toString("utf-8") : "",
    };
  } catch (err: any) {
    return {
      exitCode: 1,
      stdout: "",
      stderr: err?.message || String(err),
    };
  }
}

export function resolveNaradaBin(opts: {
  env?: Record<string, string | undefined>;
  home?: string;
  which?: (name: string) => string | null;
} = {}): string {
  const env = opts.env ?? process.env;
  const home = opts.home ?? env.HOME ?? os.homedir();
  const which = opts.which ?? defaultWhich(env);
  if (env.NARADA_BIN && env.NARADA_BIN.trim()) return env.NARADA_BIN.trim();
  const found = which("narada");
  if (found) return found;
  return path.join(home, ".local", "bin", "narada");
}

function resolveHome(opts: ConnectOptions): string {
  const env = opts.env ?? process.env;
  return opts.home ?? env.HOME ?? os.homedir();
}

function resolveNaradaHome(opts: ConnectOptions, home: string): string {
  const env = opts.env ?? process.env;
  return opts.naradaHome ?? env.NARADA_HOME ?? path.join(home, ".narada");
}

function connectPort(opts: ConnectOptions): number {
  if (typeof opts.port === "number" && Number.isInteger(opts.port) && opts.port >= 1 && opts.port <= 65535) {
    return opts.port;
  }
  return resolvePort(opts.env ?? process.env, resolveHome(opts));
}

function isLegacyCommand(cmd: unknown, args: unknown): boolean {
  if (typeof cmd === "string" && (cmd.endsWith("/run.sh") || cmd === "run.sh" || cmd.includes("narada/run.sh"))) {
    return true;
  }
  if (Array.isArray(args) && args.some((a) => typeof a === "string" && (a.endsWith("/run.sh") || a === "run.sh" || a.includes("narada/run.sh")))) {
    return true;
  }
  return false;
}

function readTextSafe(file: string): string | null {
  try {
    return fs.readFileSync(file, "utf-8");
  } catch {
    return null;
  }
}

function parseJsonSafe(raw: string | null): Record<string, any> | null {
  if (!raw) return null;
  try {
    const v = JSON.parse(raw);
    return v && typeof v === "object" && !Array.isArray(v) ? v : null;
  } catch {
    return null;
  }
}

function parseTomlSafe(raw: string | null): Record<string, any> | null {
  if (!raw) return null;
  try {
    const v = Bun.TOML.parse(raw);
    return v && typeof v === "object" ? (v as Record<string, any>) : null;
  } catch {
    return null;
  }
}

export function configPathForAgent(agent: AgentId, home: string): string {
  switch (agent) {
    case "claude":
      return path.join(home, ".claude.json");
    case "codex":
      return path.join(home, ".codex", "config.toml");
    case "grok":
      return path.join(home, ".grok", "config.toml");
    case "agy": {
      const alt = path.join(home, ".gemini", "antigravity", "mcp_config.json");
      const primary = path.join(home, ".gemini", "config", "mcp_config.json");
      if (fs.existsSync(alt) && !fs.existsSync(primary)) return alt;
      return primary;
    }
  }
}

export function parseClaudeMcpList(
  output: string,
  naradaBin?: string,
): { state: RegistrationState; matchesTarget: boolean } {
  for (const rawLine of output.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line.startsWith("narada:") && !line.startsWith("narada ")) continue;
    if (/run\.sh/.test(line)) {
      return { state: "legacy", matchesTarget: false };
    }
    const matchesBin = naradaBin ? line.includes(`${naradaBin} mcp`) : /\bnarada\s+mcp\b/.test(line);
    const matchesHttp = /\/mcp\b/.test(line);
    return { state: "registered", matchesTarget: matchesBin || matchesHttp };
  }
  return { state: "none", matchesTarget: false };
}

function inspectClaudeRegistration(
  home: string,
  naradaBin: string,
  transport: ConnectTransport,
  port: number,
): { state: RegistrationState; matchesTarget: boolean } {
  const files = [path.join(home, ".claude.json"), path.join(home, ".claude", "settings.json")];
  for (const file of files) {
    const parsed = parseJsonSafe(readTextSafe(file));
    const entry = parsed?.mcpServers?.narada;
    if (!entry || typeof entry !== "object") continue;
    if (isLegacyCommand(entry.command, entry.args)) {
      return { state: "legacy", matchesTarget: false };
    }
    if (transport === "http") {
      const expectedUrl = `http://127.0.0.1:${port}/mcp`;
      const ok = entry.type === "http" && entry.url === expectedUrl;
      return { state: "registered", matchesTarget: ok };
    }
    const argsOk = Array.isArray(entry.args) && entry.args.length === 1 && entry.args[0] === "mcp";
    const cmdOk = entry.command === naradaBin;
    return { state: "registered", matchesTarget: cmdOk && argsOk };
  }
  return { state: "none", matchesTarget: false };
}

function inspectTomlMcpRegistration(
  file: string,
  naradaBin: string,
  transport: ConnectTransport,
  port: number,
  requireEnabled: boolean,
): { state: RegistrationState; matchesTarget: boolean } {
  const raw = readTextSafe(file);
  if (!raw) return { state: "none", matchesTarget: false };
  const parsed = parseTomlSafe(raw);
  const entry = parsed?.mcp_servers?.narada;
  if (entry && typeof entry === "object") {
    if (isLegacyCommand(entry.command, entry.args)) {
      return { state: "legacy", matchesTarget: false };
    }
    const enabledOk = !requireEnabled || entry.enabled !== false;
    if (transport === "http") {
      const expectedUrl = `http://127.0.0.1:${port}/mcp`;
      return { state: "registered", matchesTarget: entry.url === expectedUrl && enabledOk };
    }
    const argsOk = Array.isArray(entry.args) && entry.args.length === 1 && entry.args[0] === "mcp";
    const cmdOk = entry.command === naradaBin;
    return { state: "registered", matchesTarget: cmdOk && argsOk && enabledOk };
  }
  // Fallback regex check if TOML had syntax quirk elsewhere
  if (/\[mcp_servers\.narada\]/.test(raw)) {
    if (/run\.sh/.test(raw)) return { state: "legacy", matchesTarget: false };
    return { state: "registered", matchesTarget: false };
  }
  return { state: "none", matchesTarget: false };
}

function inspectAgyRegistration(
  home: string,
  naradaBin: string,
  transport: ConnectTransport,
  port: number,
): { state: RegistrationState; matchesTarget: boolean } {
  const files = [
    path.join(home, ".gemini", "config", "mcp_config.json"),
    path.join(home, ".gemini", "antigravity", "mcp_config.json"),
  ];
  for (const file of files) {
    const parsed = parseJsonSafe(readTextSafe(file));
    const entry = parsed?.mcpServers?.narada;
    if (!entry || typeof entry !== "object") continue;
    if (isLegacyCommand(entry.command, entry.args)) {
      return { state: "legacy", matchesTarget: false };
    }
    if (transport === "http") {
      const expectedUrl = `http://127.0.0.1:${port}/mcp`;
      const ok = (entry.serverUrl === expectedUrl || entry.url === expectedUrl) && entry.disabled !== true;
      return { state: "registered", matchesTarget: ok };
    }
    const argsOk = Array.isArray(entry.args) && entry.args.length === 1 && entry.args[0] === "mcp";
    const cmdOk = entry.command === naradaBin && entry.disabled !== true;
    return { state: "registered", matchesTarget: cmdOk && argsOk };
  }
  return { state: "none", matchesTarget: false };
}

export function inspectAgentRegistration(
  agent: AgentId,
  home: string,
  naradaBin: string,
  transport: ConnectTransport = "stdio",
  port = 4040,
): { state: RegistrationState; matchesTarget: boolean } {
  switch (agent) {
    case "claude":
      return inspectClaudeRegistration(home, naradaBin, transport, port);
    case "codex":
      return inspectTomlMcpRegistration(path.join(home, ".codex", "config.toml"), naradaBin, transport, port, false);
    case "grok":
      return inspectTomlMcpRegistration(path.join(home, ".grok", "config.toml"), naradaBin, transport, port, true);
    case "agy":
      return inspectAgyRegistration(home, naradaBin, transport, port);
  }
}

function redactCommandArgs(cmd: string[]): string {
  return cmd
    .map((part) => {
      if (/^Authorization:\s*Bearer\s+/i.test(part)) {
        return '"Authorization: Bearer <redacted>"';
      }
      if (/\s/.test(part)) return JSON.stringify(part);
      return part;
    })
    .join(" ");
}

function readOrCreateBridgeToken(naradaHomeDir: string, createIfMissing: boolean): string {
  const tokFile = path.join(naradaHomeDir, "token");
  const existing = readTokenFile(tokFile);
  if (existing) return existing;
  if (!createIfMissing) return "<bridge-token>";
  const prev = process.env.NARADA_HOME;
  process.env.NARADA_HOME = naradaHomeDir;
  try {
    return getBridgeToken();
  } finally {
    if (prev === undefined) delete process.env.NARADA_HOME;
    else process.env.NARADA_HOME = prev;
  }
}

function buildCommandsForAgent(
  agent: AgentId,
  state: RegistrationState,
  naradaBin: string,
  transport: ConnectTransport,
  port: number,
  token: string,
): string[][] {
  const url = `http://127.0.0.1:${port}/mcp`;
  switch (agent) {
    case "claude": {
      const cmds: string[][] = [];
      if (state === "legacy" || state === "registered") {
        cmds.push(["claude", "mcp", "remove", "-s", "user", "narada"]);
      }
      if (transport === "http") {
        cmds.push(["claude", "mcp", "add", "--scope", "user", "--transport", "http", "narada", url, "--header", `Authorization: Bearer ${token}`]);
      } else {
        cmds.push(["claude", "mcp", "add", "--scope", "user", "narada", "--", naradaBin, "mcp"]);
      }
      return cmds;
    }
    case "codex": {
      const cmds: string[][] = [];
      if (state === "legacy" || state === "registered") {
        cmds.push(["codex", "mcp", "remove", "narada"]);
      }
      if (transport === "http") {
        cmds.push(["codex", "mcp", "add", "narada", "--url", url, "--bearer-token-env-var", "NARADA_TOKEN"]);
      } else {
        cmds.push(["codex", "mcp", "add", "narada", "--", naradaBin, "mcp"]);
      }
      return cmds;
    }
    case "grok": {
      if (transport === "http") {
        return [["grok", "mcp", "add", "--transport", "http", "narada", url, "--header", `Authorization: Bearer ${token}`]];
      }
      return [["grok", "mcp", "add", "narada", "--", naradaBin, "mcp"]];
    }
    case "agy": {
      const cmds: string[][] = [];
      if (state === "legacy") {
        cmds.push(["agy", "mcp", "remove", "narada"]);
      }
      if (transport === "http") {
        cmds.push(["agy", "mcp", "add", "--header", `Authorization: Bearer ${token}`, "narada", url]);
      } else {
        cmds.push(["agy", "mcp", "add", "narada", naradaBin, "mcp"]);
      }
      return cmds;
    }
  }
}

function buildDiffForAgent(
  agent: AgentId,
  configPath: string,
  naradaBin: string,
  transport: ConnectTransport,
  port: number,
): string {
  const url = `http://127.0.0.1:${port}/mcp`;
  switch (agent) {
    case "claude": {
      const snippet =
        transport === "http"
          ? { type: "http", url, headers: { Authorization: "Bearer <redacted>" } }
          : { type: "stdio", command: naradaBin, args: ["mcp"] };
      return `${configPath}: mcpServers.narada = ${JSON.stringify(snippet)}`;
    }
    case "codex": {
      const body =
        transport === "http"
          ? `[mcp_servers.narada]\nurl = ${JSON.stringify(url)}\nbearer_token_env_var = "NARADA_TOKEN"`
          : `[mcp_servers.narada]\ncommand = ${JSON.stringify(naradaBin)}\nargs = ["mcp"]`;
      return `${configPath}:\n${body}`;
    }
    case "grok": {
      const body =
        transport === "http"
          ? `[mcp_servers.narada]\nurl = ${JSON.stringify(url)}\nenabled = true`
          : `[mcp_servers.narada]\ncommand = ${JSON.stringify(naradaBin)}\nargs = ["mcp"]\nenabled = true`;
      return `${configPath}:\n${body}`;
    }
    case "agy": {
      const snippet =
        transport === "http"
          ? { serverUrl: url, headers: { Authorization: "Bearer <redacted>" }, disabled: false }
          : { command: naradaBin, args: ["mcp"], disabled: false };
      return `${configPath}: mcpServers.narada = ${JSON.stringify(snippet)}`;
    }
  }
}

function backupFileIfExists(filePath: string, ts: number): string | null {
  if (!fs.existsSync(filePath)) return null;
  const bak = `${filePath}.narada.bak.${ts}`;
  fs.copyFileSync(filePath, bak);
  try {
    fs.chmodSync(bak, 0o600);
  } catch {}
  return bak;
}

function writeFile0600(filePath: string, content: string): void {
  fs.mkdirSync(path.dirname(filePath), { recursive: true, mode: 0o700 });
  fs.writeFileSync(filePath, content, { mode: 0o600 });
  try {
    fs.chmodSync(filePath, 0o600);
  } catch {}
}

function upsertTomlMcpSection(existingContent: string | null, sectionBody: string): string {
  const header = "[mcp_servers.narada]";
  const block = `${header}\n${sectionBody.trim()}\n`;
  if (!existingContent || !existingContent.trim()) {
    return block;
  }
  const lines = existingContent.split(/\r?\n/);
  const out: string[] = [];
  let inTarget = false;
  let replaced = false;

  for (const line of lines) {
    const trimmed = line.trim();
    if (trimmed.startsWith("[") && trimmed.endsWith("]")) {
      if (trimmed === header) {
        inTarget = true;
        if (!replaced) {
          if (out.length > 0 && out[out.length - 1]!.trim() !== "") out.push("");
          out.push(header, ...sectionBody.trim().split("\n"));
          replaced = true;
        }
        continue;
      }
      if (inTarget) {
        inTarget = false;
        if (out.length > 0 && out[out.length - 1]!.trim() !== "") out.push("");
      }
    }
    if (!inTarget) {
      out.push(line);
    }
  }

  if (!replaced) {
    while (out.length > 0 && out[out.length - 1]!.trim() === "") out.pop();
    if (out.length > 0) out.push("");
    out.push(header, ...sectionBody.trim().split("\n"));
  }

  return `${out.join("\n").replace(/\n+$/, "")}\n`;
}

function ensureConfigUpdated(
  agent: AgentId,
  configPath: string,
  naradaBin: string,
  transport: ConnectTransport,
  port: number,
  token: string,
): void {
  const url = `http://127.0.0.1:${port}/mcp`;
  switch (agent) {
    case "claude": {
      const existing = parseJsonSafe(readTextSafe(configPath)) ?? {};
      const mcpServers =
        existing.mcpServers && typeof existing.mcpServers === "object" && !Array.isArray(existing.mcpServers)
          ? { ...existing.mcpServers }
          : {};
      mcpServers.narada =
        transport === "http"
          ? { type: "http", url, headers: { Authorization: `Bearer ${token}` } }
          : { type: "stdio", command: naradaBin, args: ["mcp"] };
      const updated = { ...existing, mcpServers };
      writeFile0600(configPath, `${JSON.stringify(updated, null, 2)}\n`);
      break;
    }
    case "codex": {
      const existing = readTextSafe(configPath);
      const section =
        transport === "http"
          ? `url = ${JSON.stringify(url)}\nbearer_token_env_var = "NARADA_TOKEN"`
          : `command = ${JSON.stringify(naradaBin)}\nargs = ["mcp"]`;
      writeFile0600(configPath, upsertTomlMcpSection(existing, section));
      break;
    }
    case "grok": {
      const existing = readTextSafe(configPath);
      const section =
        transport === "http"
          ? `url = ${JSON.stringify(url)}\nenabled = true`
          : `command = ${JSON.stringify(naradaBin)}\nargs = ["mcp"]\nenabled = true`;
      writeFile0600(configPath, upsertTomlMcpSection(existing, section));
      break;
    }
    case "agy": {
      const existing = parseJsonSafe(readTextSafe(configPath)) ?? {};
      const mcpServers =
        existing.mcpServers && typeof existing.mcpServers === "object" && !Array.isArray(existing.mcpServers)
          ? { ...existing.mcpServers }
          : {};
      mcpServers.narada =
        transport === "http"
          ? { disabled: false, headers: { Authorization: `Bearer ${token}` }, serverUrl: url }
          : { args: ["mcp"], command: naradaBin, disabled: false };
      const updated = { ...existing, mcpServers };
      writeFile0600(configPath, `${JSON.stringify(updated, null, 2)}\n`);
      break;
    }
  }
}

export function connectAgents(opts: ConnectOptions = {}): ConnectResult {
  const env = opts.env ?? process.env;
  const home = resolveHome(opts);
  const naradaHomeDir = resolveNaradaHome(opts, home);
  const which = opts.which ?? defaultWhich(env);
  const spawn = opts.spawn ?? defaultSpawn;
  const now = opts.now ?? Date.now;
  const yes = opts.yes === true;
  const transport: ConnectTransport = opts.transport ?? "stdio";
  if (transport !== "stdio" && transport !== "http") {
    throw new Error(`Invalid transport "${transport}". Expected "stdio" or "http".`);
  }
  const port = connectPort(opts);
  const naradaBin = resolveNaradaBin({ env, home, which });
  const token = transport === "http" ? readOrCreateBridgeToken(naradaHomeDir, yes) : "<unused>";

  const plans: AgentPlan[] = [];
  const ts = now();

  for (const agent of AGENTS) {
    const binaryPath = which(agent);
    const installed = binaryPath !== null;
    const configPath = configPathForAgent(agent, home);
    const configExists = fs.existsSync(configPath);
    const reg = inspectAgentRegistration(agent, home, naradaBin, transport, port);

    let action: ConnectAction;
    if (!installed && reg.state === "none") {
      action = "skip";
    } else if (reg.state === "legacy") {
      action = "migrate";
    } else if (reg.state === "none") {
      action = "register";
    } else if (!reg.matchesTarget) {
      action = "update";
    } else {
      action = "noop";
    }

    const commands =
      action === "skip" || action === "noop"
        ? []
        : buildCommandsForAgent(agent, reg.state, naradaBin, transport, port, token);
    const displayCommands = commands.map(redactCommandArgs);
    const diff =
      action === "skip" || action === "noop"
        ? ""
        : buildDiffForAgent(agent, configPath, naradaBin, transport, port);

    let backupPath: string | null = null;
    let applied = false;

    if (yes && (action === "register" || action === "migrate" || action === "update")) {
      backupPath = backupFileIfExists(configPath, ts);
      if (installed && binaryPath) {
        for (const cmd of commands) {
          const actualCmd = [binaryPath, ...cmd.slice(1)];
          spawn(actualCmd, { env, home });
        }
      }
      // Ensure config file on disk reflects the target configuration
      const checkAfter = inspectAgentRegistration(agent, home, naradaBin, transport, port);
      if (!checkAfter.matchesTarget) {
        ensureConfigUpdated(agent, configPath, naradaBin, transport, port, token);
      }
      applied = true;
    } else if (!yes && configExists && (action === "register" || action === "migrate" || action === "update")) {
      backupPath = `${configPath}.narada.bak.${ts}`;
    }

    plans.push({
      agent,
      installed,
      binaryPath,
      registrationState: reg.state,
      action,
      configPath,
      configExists,
      backupPath,
      commands,
      displayCommands,
      diff,
      applied,
    });
  }

  return {
    dryRun: !yes,
    transport,
    naradaBin,
    plans,
  };
}

export function matchAgentFromActor(actor: unknown): AgentId | null {
  if (typeof actor !== "string" || !actor.trim()) return null;
  const norm = actor.trim().toLowerCase().replace(/[_]+/g, " ").replace(/\s+/g, " ");
  for (const agent of AGENTS) {
    if (AGENT_ACTOR_ALIASES[agent].includes(norm)) return agent;
    if (norm.startsWith(`${agent} `) || norm.startsWith(`${agent}/`) || norm.startsWith(`${agent}-`)) return agent;
  }
  if (norm.includes("claude")) return "claude";
  if (norm.includes("codex")) return "codex";
  if (norm.includes("grok")) return "grok";
  if (norm.includes("antigravity") || norm.includes("gemini") || norm === "agy") return "agy";
  return null;
}

function isMcpAuditRow(row: Record<string, any>): boolean {
  const transport = row.transport;
  const tool = typeof row.tool === "string" ? row.tool : "";
  if (transport === "rest") return false;
  if (tool === "auth" || tool.startsWith("GET ") || tool.startsWith("POST ")) return false;
  if (transport === "stdio" || transport === "http" || transport === "mcp") return true;
  if (tool.startsWith("narada_")) return true;
  return Boolean(row.actor || row.agent || row.client);
}

function maxIso(a: string | null, b: string | null): string | null {
  if (!a) return b;
  if (!b) return a;
  return b > a ? b : a;
}

export function readLastMcpCalls(naradaHomeDir: string): {
  perAgent: Record<AgentId, string | null>;
  overall: string | null;
} {
  const perAgent: Record<AgentId, string | null> = {
    claude: null,
    codex: null,
    grok: null,
    agy: null,
  };
  let overall: string | null = null;

  const ingestRow = (row: Record<string, any> | null) => {
    if (!row || typeof row !== "object") return;
    if (!isMcpAuditRow(row)) return;
    const ts =
      typeof row.ts === "string"
        ? row.ts
        : typeof row.timestamp === "string"
          ? row.timestamp
          : typeof row.time === "string"
            ? row.time
            : null;
    if (!ts) return;
    overall = maxIso(overall, ts);
    const agent = matchAgentFromActor(row.actor ?? row.agent ?? row.client);
    if (agent) {
      perAgent[agent] = maxIso(perAgent[agent], ts);
    }
  };

  // 1. Read JSONL audit files if present (audit.jsonl, audit.log, audit.log.1, audit.log.2)
  for (const name of ["audit.jsonl", "audit.log", "audit.log.1", "audit.log.2"]) {
    const file = path.join(naradaHomeDir, name);
    const raw = readTextSafe(file);
    if (!raw) continue;
    for (const line of raw.split(/\r?\n/)) {
      const trimmed = line.trim();
      if (!trimmed) continue;
      try {
        ingestRow(JSON.parse(trimmed));
      } catch {}
    }
  }

  // 2. Read SQLite audit table only if narada.db already exists (never create narada.db on status check)
  const dbPath = process.env.NARADA_DB_PATH || path.join(naradaHomeDir, "narada.db");
  if (fs.existsSync(dbPath)) {
    try {
      const rows = openStore(dbPath).listAudit({ limit: 1000 });
      for (const r of rows) {
        ingestRow(r);
      }
    } catch {}
  }

  return { perAgent, overall };
}

function dirHasEntriesBesides(dir: string, ignoreNames: Set<string>): boolean {
  try {
    const entries = fs.readdirSync(dir);
    return entries.some((e) => !ignoreNames.has(e) && !e.includes(".narada.bak."));
  } catch {
    return false;
  }
}

export function extractJsonFromOutput(text: string): Record<string, any> | null {
  try {
    return JSON.parse(text);
  } catch {}
  const start = text.indexOf("{");
  const end = text.lastIndexOf("}");
  if (start !== -1 && end > start) {
    try {
      return JSON.parse(text.slice(start, end + 1));
    } catch {}
  }
  return null;
}

export function checkAuth(
  agent: AgentId,
  opts: {
    home?: string;
    env?: Record<string, string | undefined>;
    which?: (name: string) => string | null;
    spawn?: SpawnFn;
  } = {},
): { status: AuthStatus; authenticated: boolean; fixCommand: string | null } {
  const env = opts.env ?? process.env;
  const home = opts.home ?? env.HOME ?? os.homedir();
  const which = opts.which ?? defaultWhich(env);
  const spawn = opts.spawn ?? defaultSpawn;
  const bin = which(agent);

  if (!bin) {
    const fix = agent === "claude" ? "claude /login" : agent === "codex" ? "codex login" : agent === "grok" ? "grok login" : "export GEMINI_API_KEY=...";
    return { status: "no", authenticated: false, fixCommand: fix };
  }

  switch (agent) {
    case "claude": {
      try {
        const res = spawn([bin, "auth", "status"], { env, home });
        const text = (res.stdout + "\n" + res.stderr).trim();
        const json = extractJsonFromOutput(text);
        if (json && json.loggedIn === true) {
          return { status: "yes", authenticated: true, fixCommand: null };
        }
      } catch {}
      return { status: "no", authenticated: false, fixCommand: "claude /login" };
    }
    case "codex": {
      try {
        const res = spawn([bin, "login", "status"], { env, home });
        const text = (res.stdout + "\n" + res.stderr).trim();
        if (res.exitCode === 0 && text.includes("Logged in")) {
          return { status: "yes", authenticated: true, fixCommand: null };
        }
      } catch {}
      return { status: "no", authenticated: false, fixCommand: "codex login" };
    }
    case "grok": {
      // Grok vendor CLI has no non-interactive auth check subcommand; state is unknown, never ready.
      return { status: "unknown", authenticated: false, fixCommand: "grok login" };
    }
    case "agy": {
      // agy vendor CLI has no non-interactive auth check subcommand; state is unknown, never ready.
      return { status: "unknown", authenticated: false, fixCommand: "export GEMINI_API_KEY=..." };
    }
  }
}

export function isAgentAuthenticated(
  agent: AgentId,
  home: string,
  env: Record<string, string | undefined> = process.env,
  which?: (name: string) => string | null,
  spawn?: SpawnFn,
): boolean {
  return checkAuth(agent, { home, env, which, spawn }).authenticated;
}

export function getConnectStatus(opts: ConnectOptions = {}): ConnectStatusResult {
  const env = opts.env ?? process.env;
  const home = resolveHome(opts);
  const naradaHomeDir = resolveNaradaHome(opts, home);
  const which = opts.which ?? defaultWhich(env);
  const spawn = opts.spawn ?? defaultSpawn;
  const transport: ConnectTransport = opts.transport ?? "stdio";
  const port = connectPort(opts);
  const naradaBin = resolveNaradaBin({ env, home, which });
  const audit = readLastMcpCalls(naradaHomeDir);

  const agents: AgentStatus[] = AGENTS.map((agent) => {
    const binaryPath = which(agent);
    const installed = binaryPath !== null;
    const authResult = checkAuth(agent, { home, env, which, spawn });
    const configPath = configPathForAgent(agent, home);
    const reg = inspectAgentRegistration(agent, home, naradaBin, transport, port);
    const registered = reg.state === "registered";
    const lastCall = audit.perAgent[agent];
    return {
      agent,
      installed,
      binaryPath,
      auth: authResult.status,
      authStatus: authResult.status,
      authenticated: authResult.authenticated,
      fixCommand: authResult.fixCommand,
      registered,
      registrationState: reg.state,
      configPath,
      last_mcp_call: lastCall,
      lastMcpCall: lastCall,
    };
  });

  return {
    agents,
    last_mcp_call: audit.overall,
    lastMcpCall: audit.overall,
  };
}

export function formatStatusTable(status: ConnectStatusResult): string {
  const headers = ["agent", "installed", "authenticated", "registered", "last_mcp_call"];
  const rows = status.agents.map((a) => [
    a.agent,
    a.installed ? "yes" : "no",
    a.auth ?? (a.authenticated ? "yes" : "no"),
    a.registrationState === "legacy" ? "legacy (run.sh)" : a.registered ? "yes" : "no",
    a.last_mcp_call ?? "never",
  ]);
  const widths = headers.map((h, idx) => Math.max(h.length, ...rows.map((r) => r[idx]!.length)));
  const fmtRow = (cols: string[]) => cols.map((c, idx) => c.padEnd(widths[idx]!)).join(" | ");
  const sep = widths.map((w) => "-".repeat(w)).join("-+-");
  const lines = [fmtRow(headers), sep, ...rows.map(fmtRow)];

  const neededFixes = status.agents.filter((a) => a.installed && a.auth !== "yes" && a.fixCommand);
  if (neededFixes.length > 0) {
    lines.push("");
    lines.push("Fix guidance (copy & run):");
    for (const f of neededFixes) {
      lines.push(`  ${f.agent}: ${f.fixCommand}`);
    }
  }
  return lines.join("\n");
}

export function formatConnectReport(res: ConnectResult): string {
  const lines: string[] = [];
  lines.push(
    res.dryRun
      ? `Narada connect (dry-run — no files modified; pass --yes to apply)`
      : `Narada connect (applied — transport: ${res.transport})`,
  );
  lines.push(`Narada binary: ${res.naradaBin}\n`);

  for (const p of res.plans) {
    if (p.action === "skip") {
      lines.push(`- ${p.agent}: not installed (skipped)`);
      continue;
    }
    if (p.action === "noop") {
      lines.push(`- ${p.agent}: already registered (${p.configPath})`);
      continue;
    }
    const verb =
      p.action === "migrate"
        ? res.dryRun
          ? "will migrate legacy run.sh -> narada mcp"
          : "migrated legacy run.sh -> narada mcp"
        : p.action === "update"
          ? res.dryRun
            ? "will update registration"
            : "updated registration"
          : res.dryRun
            ? "will register"
            : "registered";
    lines.push(`- ${p.agent}: ${verb}`);
    if (p.backupPath) {
      lines.push(`  backup: ${p.backupPath}`);
    }
    for (const cmd of p.displayCommands) {
      lines.push(`  command: ${cmd}`);
    }
    if (p.diff) {
      for (const dLine of p.diff.split("\n")) {
        lines.push(`  config: ${dLine}`);
      }
    }
  }
  return lines.join("\n");
}
