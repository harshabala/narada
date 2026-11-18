import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import {
  connectAgents,
  defaultWhich,
  formatConnectReport,
  formatStatusTable,
  getConnectStatus,
  inspectAgentRegistration,
  parseClaudeMcpList,
  resolveNaradaBin,
} from "./connect.ts";

const REPO_ROOT = path.resolve(import.meta.dir, "..");

let tmpRoot = "";
let tmpHome = "";
let tmpNaradaHome = "";
let tmpBinDir = "";

function createFakeVendorBin(name: string, logFile: string): string {
  const binPath = path.join(tmpBinDir, name);
  // Claude fake: outputs {"loggedIn":true} when called as "claude auth status"
  // so that the new checkAuth() real-CLI auth detection works in tests.
  const claudeScript = `#!/bin/sh
echo "${name} $*" >> "${logFile}"
if [ "$1 $2" = "auth status" ]; then
  echo '{"loggedIn":true,"authMethod":"oauth"}'
fi
exit 0
`;
  const genericScript = `#!/bin/sh
echo "${name} $*" >> "${logFile}"
exit 0
`;
  const script = name === "claude" ? claudeScript : genericScript;
  fs.writeFileSync(binPath, script, { mode: 0o755 });
  fs.chmodSync(binPath, 0o755);
  return binPath;
}

function listAllFiles(dir: string): string[] {
  if (!fs.existsSync(dir)) return [];
  const out: string[] = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...listAllFiles(full));
    } else {
      out.push(full);
    }
  }
  return out.sort();
}

beforeEach(() => {
  tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), "narada-connect-test-"));
  tmpHome = path.join(tmpRoot, "home");
  tmpNaradaHome = path.join(tmpRoot, "narada-home");
  tmpBinDir = path.join(tmpRoot, "bin");
  fs.mkdirSync(tmpHome, { recursive: true, mode: 0o700 });
  fs.mkdirSync(tmpNaradaHome, { recursive: true, mode: 0o700 });
  fs.mkdirSync(tmpBinDir, { recursive: true, mode: 0o700 });
});

afterEach(() => {
  if (tmpRoot && fs.existsSync(tmpRoot)) {
    fs.rmSync(tmpRoot, { recursive: true, force: true });
  }
});

describe("narada connect", () => {
  test("dry-run detects installed CLIs, prints planned changes, and writes zero files", () => {
    const logFile = path.join(tmpRoot, "invocations.log");
    createFakeVendorBin("claude", logFile);
    createFakeVendorBin("codex", logFile);
    createFakeVendorBin("grok", logFile);
    createFakeVendorBin("agy", logFile);
    const fakeNarada = createFakeVendorBin("narada", logFile);

    const env = {
      HOME: tmpHome,
      NARADA_HOME: tmpNaradaHome,
      PATH: tmpBinDir,
    };

    const res = connectAgents({ home: tmpHome, naradaHome: tmpNaradaHome, env });
    expect(res.dryRun).toBe(true);
    expect(res.naradaBin).toBe(fakeNarada);
    expect(res.plans.map((p) => [p.agent, p.installed, p.action, p.applied])).toEqual([
      ["claude", true, "register", false],
      ["codex", true, "register", false],
      ["grok", true, "register", false],
      ["agy", true, "register", false],
    ]);

    const report = formatConnectReport(res);
    expect(report).toContain("dry-run");
    expect(report).toContain(`claude mcp add --scope user narada -- ${fakeNarada} mcp`);
    expect(report).toContain(`codex mcp add narada -- ${fakeNarada} mcp`);
    expect(report).toContain(`grok mcp add narada -- ${fakeNarada} mcp`);
    expect(report).toContain(`agy mcp add narada ${fakeNarada} mcp`);

    // Verify zero files written in tmpHome, tmpNaradaHome, and no vendor binaries executed
    expect(listAllFiles(tmpHome)).toEqual([]);
    expect(listAllFiles(tmpNaradaHome)).toEqual([]);
    expect(fs.existsSync(logFile)).toBe(false);
  });

  test("--yes applies registrations with fake vendor binaries in temp PATH and temp HOME", () => {
    const logFile = path.join(tmpRoot, "invocations.log");
    createFakeVendorBin("claude", logFile);
    createFakeVendorBin("codex", logFile);
    createFakeVendorBin("grok", logFile);
    createFakeVendorBin("agy", logFile);
    const fakeNarada = createFakeVendorBin("narada", logFile);

    const env = {
      HOME: tmpHome,
      NARADA_HOME: tmpNaradaHome,
      PATH: tmpBinDir,
    };

    const res = connectAgents({ yes: true, home: tmpHome, naradaHome: tmpNaradaHome, env, now: () => 1700000000000 });
    expect(res.dryRun).toBe(false);
    expect(res.plans.every((p) => p.applied)).toBe(true);

    // Check fake binary invocations
    const invocations = fs.readFileSync(logFile, "utf-8").trim().split("\n");
    expect(invocations).toEqual([
      `claude mcp add --scope user narada -- ${fakeNarada} mcp`,
      `codex mcp add narada -- ${fakeNarada} mcp`,
      `grok mcp add narada -- ${fakeNarada} mcp`,
      `agy mcp add narada ${fakeNarada} mcp`,
    ]);

    // Check config files written in temp HOME
    const claudeCfg = JSON.parse(fs.readFileSync(path.join(tmpHome, ".claude.json"), "utf-8"));
    expect(claudeCfg.mcpServers.narada).toEqual({
      type: "stdio",
      command: fakeNarada,
      args: ["mcp"],
    });

    const codexToml = Bun.TOML.parse(fs.readFileSync(path.join(tmpHome, ".codex", "config.toml"), "utf-8")) as any;
    expect(codexToml.mcp_servers.narada).toEqual({
      command: fakeNarada,
      args: ["mcp"],
    });

    const grokToml = Bun.TOML.parse(fs.readFileSync(path.join(tmpHome, ".grok", "config.toml"), "utf-8")) as any;
    expect(grokToml.mcp_servers.narada).toEqual({
      command: fakeNarada,
      args: ["mcp"],
      enabled: true,
    });

    const agyCfg = JSON.parse(fs.readFileSync(path.join(tmpHome, ".gemini", "config", "mcp_config.json"), "utf-8"));
    expect(agyCfg.mcpServers.narada).toEqual({
      command: fakeNarada,
      args: ["mcp"],
      disabled: false,
    });

    // Re-running is a no-op
    const second = connectAgents({ yes: true, home: tmpHome, naradaHome: tmpNaradaHome, env });
    expect(second.plans.map((p) => p.action)).toEqual(["noop", "noop", "noop", "noop"]);
  });

  test("migrates legacy run.sh to narada mcp and backs up existing config files (.narada.bak.<ts>)", () => {
    const logFile = path.join(tmpRoot, "invocations.log");
    createFakeVendorBin("claude", logFile);
    createFakeVendorBin("grok", logFile);
    const fakeNarada = path.join(tmpHome, ".local", "bin", "narada");

    // Seed legacy Claude config pointing to run.sh
    const claudePath = path.join(tmpHome, ".claude.json");
    const legacyClaudeContent = JSON.stringify(
      {
        userID: "user-123",
        mcpServers: {
          other: { type: "stdio", command: "npx", args: ["other-mcp"] },
          narada: { type: "stdio", command: "/Users/dev/.config/narada/run.sh", args: [] },
        },
      },
      null,
      2,
    );
    fs.writeFileSync(claudePath, legacyClaudeContent, { mode: 0o600 });

    // Seed legacy Grok config pointing to run.sh
    const grokPath = path.join(tmpHome, ".grok", "config.toml");
    fs.mkdirSync(path.dirname(grokPath), { recursive: true, mode: 0o700 });
    const legacyGrokContent = `[ui]\nscreen_mode = "minimal"\n\n[mcp_servers.narada]\ncommand = "/Users/dev/.config/narada/run.sh"\nargs = []\nenabled = true\n`;
    fs.writeFileSync(grokPath, legacyGrokContent, { mode: 0o600 });

    const env = {
      HOME: tmpHome,
      NARADA_HOME: tmpNaradaHome,
      PATH: tmpBinDir,
    };

    expect(inspectAgentRegistration("claude", tmpHome, fakeNarada).state).toBe("legacy");
    expect(inspectAgentRegistration("grok", tmpHome, fakeNarada).state).toBe("legacy");
    expect(parseClaudeMcpList("narada: /Users/dev/.config/narada/run.sh - ✓ Connected", fakeNarada).state).toBe("legacy");
    expect(parseClaudeMcpList(`narada: ${fakeNarada} mcp - ✓ Connected`, fakeNarada)).toEqual({
      state: "registered",
      matchesTarget: true,
    });

    // Dry run first: detects migrate action and planned backup paths without writing backups
    const dry = connectAgents({ yes: false, home: tmpHome, naradaHome: tmpNaradaHome, env, now: () => 1700000001234 });
    const claudeDry = dry.plans.find((p) => p.agent === "claude")!;
    const grokDry = dry.plans.find((p) => p.agent === "grok")!;
    expect(claudeDry.action).toBe("migrate");
    expect(grokDry.action).toBe("migrate");
    expect(fs.existsSync(`${claudePath}.narada.bak.1700000001234`)).toBe(false);

    // Apply with --yes
    const applied = connectAgents({ yes: true, home: tmpHome, naradaHome: tmpNaradaHome, env, now: () => 1700000005678 });
    const claudePlan = applied.plans.find((p) => p.agent === "claude")!;
    const grokPlan = applied.plans.find((p) => p.agent === "grok")!;

    expect(claudePlan.action).toBe("migrate");
    expect(claudePlan.backupPath).toBe(`${claudePath}.narada.bak.1700000005678`);
    expect(fs.existsSync(claudePlan.backupPath!)).toBe(true);
    expect(fs.readFileSync(claudePlan.backupPath!, "utf-8")).toBe(legacyClaudeContent);

    expect(grokPlan.action).toBe("migrate");
    expect(grokPlan.backupPath).toBe(`${grokPath}.narada.bak.1700000005678`);
    expect(fs.existsSync(grokPlan.backupPath!)).toBe(true);
    expect(fs.readFileSync(grokPlan.backupPath!, "utf-8")).toBe(legacyGrokContent);

    // Verify Claude ran remove then add
    const invocations = fs.readFileSync(logFile, "utf-8").trim().split("\n");
    expect(invocations).toContain("claude mcp remove -s user narada");
    expect(invocations).toContain(`claude mcp add --scope user narada -- ${fakeNarada} mcp`);

    // Verify migrated configs preserve unrelated entries and update narada to <naradaBin> mcp
    const updatedClaude = JSON.parse(fs.readFileSync(claudePath, "utf-8"));
    expect(updatedClaude.userID).toBe("user-123");
    expect(updatedClaude.mcpServers.other).toEqual({ type: "stdio", command: "npx", args: ["other-mcp"] });
    expect(updatedClaude.mcpServers.narada).toEqual({
      type: "stdio",
      command: fakeNarada,
      args: ["mcp"],
    });

    const updatedGrok = Bun.TOML.parse(fs.readFileSync(grokPath, "utf-8")) as any;
    expect(updatedGrok.ui.screen_mode).toBe("minimal");
    expect(updatedGrok.mcp_servers.narada).toEqual({
      command: fakeNarada,
      args: ["mcp"],
      enabled: true,
    });
  });

  test("supports --transport http and redacts bearer token in display output", () => {
    const logFile = path.join(tmpRoot, "invocations.log");
    createFakeVendorBin("claude", logFile);
    createFakeVendorBin("codex", logFile);
    const secretToken = "a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2";
    fs.writeFileSync(path.join(tmpNaradaHome, "token"), `${secretToken}\n`, { mode: 0o600 });

    const env = {
      HOME: tmpHome,
      NARADA_HOME: tmpNaradaHome,
      PATH: tmpBinDir,
    };

    const res = connectAgents({
      yes: true,
      transport: "http",
      port: 4545,
      home: tmpHome,
      naradaHome: tmpNaradaHome,
      env,
    });

    const report = formatConnectReport(res);
    expect(report).not.toContain(secretToken);
    expect(report).toContain("<redacted>");
    expect(report).toContain("http://127.0.0.1:4545/mcp");

    const claudeCfg = JSON.parse(fs.readFileSync(path.join(tmpHome, ".claude.json"), "utf-8"));
    expect(claudeCfg.mcpServers.narada).toEqual({
      type: "http",
      url: "http://127.0.0.1:4545/mcp",
      headers: {
        Authorization: `Bearer ${secretToken}`,
      },
    });
  });

  test("--status and --status --json report installed, authenticated, registered, and last_mcp_call from seeded audit.jsonl", () => {
    const logFile = path.join(tmpRoot, "invocations.log");
    createFakeVendorBin("claude", logFile);
    createFakeVendorBin("grok", logFile);
    const fakeNarada = resolveNaradaBin({ home: tmpHome, env: { HOME: tmpHome, PATH: tmpBinDir } });

    // Seed Claude auth & registration
    fs.mkdirSync(path.join(tmpHome, ".claude"), { recursive: true, mode: 0o700 });
    fs.writeFileSync(path.join(tmpHome, ".claude", ".credentials.json"), "{}", { mode: 0o600 });
    fs.writeFileSync(
      path.join(tmpHome, ".claude.json"),
      JSON.stringify({ mcpServers: { narada: { type: "stdio", command: fakeNarada, args: ["mcp"] } } }),
      { mode: 0o600 },
    );

    // Seed Grok legacy registration
    fs.mkdirSync(path.join(tmpHome, ".grok"), { recursive: true, mode: 0o700 });
    fs.writeFileSync(
      path.join(tmpHome, ".grok", "config.toml"),
      `[mcp_servers.narada]\ncommand = "/old/narada/run.sh"\nargs = []\nenabled = true\n`,
      { mode: 0o600 },
    );

    // Seed audit.jsonl with MCP tool calls
    const auditEntries = [
      { ts: "2026-09-30T07:10:00.000Z", transport: "stdio", tool: "narada_status", actor: "Claude Code", ok: true },
      { ts: "2026-09-30T07:25:00.000Z", transport: "stdio", tool: "narada_claim", actor: "claude", ok: true },
      { ts: "2026-09-30T07:15:00.000Z", transport: "http", tool: "narada_list_tasks", actor: "Grok", ok: true },
      { ts: "2026-09-30T08:00:00.000Z", transport: "rest", tool: "POST /api/init", actor: "PM", ok: true },
    ];
    fs.writeFileSync(
      path.join(tmpNaradaHome, "audit.jsonl"),
      `${auditEntries.map((e) => JSON.stringify(e)).join("\n")}\n`,
      { mode: 0o600 },
    );

    const env = {
      HOME: tmpHome,
      NARADA_HOME: tmpNaradaHome,
      PATH: tmpBinDir,
    };

    const status = getConnectStatus({ home: tmpHome, naradaHome: tmpNaradaHome, env });
    expect(status.last_mcp_call).toBe("2026-09-30T07:25:00.000Z");

    const byAgent = Object.fromEntries(status.agents.map((a) => [a.agent, a]));
    expect(byAgent.claude).toMatchObject({
      agent: "claude",
      installed: true,
      authenticated: true,
      registered: true,
      registrationState: "registered",
      last_mcp_call: "2026-09-30T07:25:00.000Z",
    });
    expect(byAgent.codex).toMatchObject({
      agent: "codex",
      installed: false,
      authenticated: false,
      registered: false,
      registrationState: "none",
      last_mcp_call: null,
    });
    expect(byAgent.grok).toMatchObject({
      agent: "grok",
      installed: true,
      authenticated: false,
      registered: false,
      registrationState: "legacy",
      last_mcp_call: "2026-09-30T07:15:00.000Z",
    });
    expect(byAgent.agy).toMatchObject({
      agent: "agy",
      installed: false,
      authenticated: false,
      registered: false,
      registrationState: "none",
      last_mcp_call: null,
    });

    const table = formatStatusTable(status);
    expect(table).toContain("agent  | installed | authenticated | registered      | last_mcp_call");
    expect(table).toContain("claude | yes       | yes           | yes             | 2026-09-30T07:25:00.000Z");
    expect(table).toContain("grok   | yes       | unknown       | legacy (run.sh) | 2026-09-30T07:15:00.000Z");


    // Also test CLI invocation `narada connect --status --json`
    const cliRun = Bun.spawnSync(["bun", "cli.ts", "connect", "--status", "--json"], {
      cwd: REPO_ROOT,
      env: {
        ...process.env,
        HOME: tmpHome,
        NARADA_HOME: tmpNaradaHome,
        PATH: `${tmpBinDir}${path.delimiter}${path.dirname(process.execPath)}`,
      },
    });
    expect(cliRun.exitCode).toBe(0);
    const parsedJson = JSON.parse(cliRun.stdout.toString("utf-8"));
    expect(parsedJson.last_mcp_call).toBe("2026-09-30T07:25:00.000Z");
    expect(parsedJson.agents.find((a: any) => a.agent === "claude").last_mcp_call).toBe("2026-09-30T07:25:00.000Z");
  });
});

// Regression: the menubar app runs the CLI with launchd's bare PATH
// (/usr/bin:/bin:/usr/sbin:/sbin), so `connect --status` reported every agent
// as not installed. Lookup must also search the standard per-user bin dirs.
describe("defaultWhich fallback dirs", () => {
  test("finds an agent in ~/.local/bin when PATH is launchd's bare PATH", () => {
    const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-which-"));
    const bin = path.join(home, ".local", "bin");
    fs.mkdirSync(bin, { recursive: true });
    const claude = path.join(bin, "claude");
    fs.writeFileSync(claude, "#!/bin/sh\n");
    fs.chmodSync(claude, 0o755);
    try {
      const which = defaultWhich({ HOME: home, PATH: "/usr/bin:/bin:/usr/sbin:/sbin" });
      expect(which("claude")).toBe(claude);
      expect(which("definitely-not-an-agent-xyz")).toBeNull();
    } finally {
      fs.rmSync(home, { recursive: true, force: true });
    }
  });
});
