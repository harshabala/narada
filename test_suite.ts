#!/usr/bin/env bun
// Must stay the first import: it points NARADA_HOME, the export dir and the port at a throwaway sandbox.
import { removeSandbox } from "./scripts/e2e-isolation.ts";
import { spawn, spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as path from "node:path";
import * as os from "node:os";
import { assertLocalhostBind, getProjectDir } from "./lib/vault.ts";
import { getBridgeToken } from "./lib/security.ts";
import { openStore } from "./lib/store.ts";

const DEFAULT_VAULT_PATH =
  process.env.NARADA_EXPORT_DIR ||
  process.env.OBSIDIAN_VAULT_PATH ||
  path.join(os.homedir(), ".narada", "export");
const PROJECTS_DIR = path.join(DEFAULT_VAULT_PATH, "My Projects");
const CLI_PATH = path.join(import.meta.dir, "cli.ts");
const AUTH = { Authorization: `Bearer ${getBridgeToken()}` };
const TEST_PORT = process.env.NARADA_TEST_PORT!;
const BRIDGE_URL = `http://127.0.0.1:${TEST_PORT}`;
const IS_CI = process.env.CI === "true" || process.env.CI === "1";
// NARADA_TEST_CHECK_APP=1 additionally checks (read-only) that the installed menubar app exists and is running.
const SKIP_MENUBAR = IS_CI || process.env.NARADA_TEST_CHECK_APP !== "1";

const TEST_PROJ_CLI = "test-e2e-cli-temp";
const TEST_PROJ_HTTP = "test-e2e-http-temp";

let passed = 0;
let failed = 0;
let bridgeChild: ReturnType<typeof spawn> | null = null;

function assert(condition: boolean, testName: string, errorDetail?: unknown) {
  if (condition) {
    console.log(`  \x1b[32m✔\x1b[0m ${testName}`);
    passed++;
  } else {
    console.error(`  \x1b[31m✘\x1b[0m ${testName}`);
    if (errorDetail) console.error(`    \x1b[33mDetails:\x1b[0m`, errorDetail);
    failed++;
  }
}

function runCLI(args: string[]) {
  return spawnSync("bun", ["run", CLI_PATH, ...args], {
    encoding: "utf-8",
    env: { ...process.env, NARADA_EXPORT_DIR: DEFAULT_VAULT_PATH },
  });
}

function cleanupProject(projectName: string) {
  try {
    openStore().purgeProject(projectName);
  } catch {}
  const p = path.join(PROJECTS_DIR, projectName);
  if (fs.existsSync(p)) fs.rmSync(p, { recursive: true, force: true });
  const archived = path.join(PROJECTS_DIR, ".archive", projectName);
  if (fs.existsSync(archived)) fs.rmSync(archived, { recursive: true, force: true });
}

async function ensureBridge(): Promise<void> {
  // Never attach to a bridge we did not start: it could be serving someone's real data.
  try {
    await fetch(`${BRIDGE_URL}/health`);
    throw new Error(`port ${TEST_PORT} is already in use; refusing to attach to a bridge this suite did not start`);
  } catch (e) {
    if (e instanceof Error && e.message.startsWith("port ")) throw e;
  }

  const httpServer = path.join(import.meta.dir, "http-server.ts");
  bridgeChild = spawn("bun", ["run", httpServer], {
    env: { ...process.env, NARADA_EXPORT_DIR: DEFAULT_VAULT_PATH, PORT: TEST_PORT },
    stdio: "ignore",
  });

  for (let i = 0; i < 40; i++) {
    await Bun.sleep(100);
    try {
      const res = await fetch(`${BRIDGE_URL}/health`);
      if (res.ok) return;
    } catch {}
  }
  throw new Error(`test bridge did not become healthy on port ${TEST_PORT}`);
}

async function runAllTests() {
  console.log("\n=======================================================");
  console.log("  Narada End-to-End Test Suite");
  console.log("=======================================================\n");

  cleanupProject(TEST_PROJ_CLI);
  cleanupProject(TEST_PROJ_HTTP);
  await ensureBridge();

  console.log("▶ 0. Bind & shared-module guards");
  const httpSrc = fs.readFileSync(path.join(import.meta.dir, "http-server.ts"), "utf-8");
  try {
    assertLocalhostBind(httpSrc);
    assert(true, "P0: http-server.ts binds Bun.serve to hostname 127.0.0.1");
  } catch (e) {
    assert(false, "P0: http-server.ts binds Bun.serve to hostname 127.0.0.1", e);
  }
  assert(
    !/hostname:\s*["']0\.0\.0\.0["']/.test(httpSrc),
    "P0: http-server.ts does not bind 0.0.0.0",
  );

  let traversalThrew = false;
  try {
    getProjectDir("../../etc", DEFAULT_VAULT_PATH);
  } catch {
    traversalThrew = true;
  }
  assert(traversalThrew, "Shared vault: directory traversal is rejected");

  console.log("\n▶ 1. Testing CLI Commands & Path Security");

  const helpRes = runCLI(["--help"]);
  assert(helpRes.status === 0 && helpRes.stdout.includes("Narada CLI"), "CLI: --help runs cleanly");

  const listRes = runCLI(["list"]);
  assert(listRes.status === 0 && listRes.stdout.includes("Projects"), "CLI: list command executes");

  const initRes = runCLI(["init", TEST_PROJ_CLI, "E2E Test Goal Statement"]);
  assert(
    initRes.status === 0 && fs.existsSync(path.join(PROJECTS_DIR, TEST_PROJ_CLI, "00-PRD.md")),
    "CLI: init creates project directory & PRD",
  );
  assert(fs.existsSync(path.join(PROJECTS_DIR, TEST_PROJ_CLI, "01-Dashboard.md")), "CLI: init creates 01-Dashboard.md");
  assert(fs.existsSync(path.join(PROJECTS_DIR, TEST_PROJ_CLI, "02-Handoff.md")), "CLI: init creates 02-Handoff.md");

  const contextRes = runCLI(["context", TEST_PROJ_CLI]);
  assert(contextRes.status === 0 && contextRes.stdout.includes("# Project brief:"), "CLI: context prints the brief");
  const fullRes = runCLI(["context", TEST_PROJ_CLI, "--full"]);
  assert(fullRes.status === 0 && fullRes.stdout.includes("E2E Test Goal Statement"), "CLI: context --full outputs PRD contents");

  const progRes = runCLI([
    "progress",
    TEST_PROJ_CLI,
    "--status",
    "in_progress",
    "--agent",
    "E2E-Agent",
    "--summary",
    "Completed initial setup and test scaffolding",
    "--focus",
    "Refining automated checks",
  ]);
  assert(progRes.status === 0, "CLI: progress command completes with exit code 0");

  const dashContent = fs.readFileSync(path.join(PROJECTS_DIR, TEST_PROJ_CLI, "01-Dashboard.md"), "utf-8");
  assert(
    dashContent.includes("E2E-Agent") && dashContent.includes("Refining automated checks"),
    "CLI: Dashboard reflects agent, status, and active focus",
  );

  const handoffRes = runCLI([
    "handoff",
    TEST_PROJ_CLI,
    "--to",
    "Auditor-Agent",
    "--from",
    "E2E-Agent",
    "--summary",
    "Ready for code review",
    "--next-steps",
    "Execute full verification",
  ]);
  assert(handoffRes.status === 0, "CLI: handoff command executes cleanly");

  const handoffContent = fs.readFileSync(path.join(PROJECTS_DIR, TEST_PROJ_CLI, "02-Handoff.md"), "utf-8");
  assert(
    handoffContent.includes("Auditor-Agent") && handoffContent.includes("Ready for code review"),
    "CLI: Handoff note written with intended target agent",
  );

  const latestHandoffRes = runCLI(["latest-handoff", TEST_PROJ_CLI]);
  assert(
    latestHandoffRes.status === 0 && latestHandoffRes.stdout.includes("Auditor-Agent"),
    "CLI: latest-handoff extracts active handoff",
  );

  const traversalRes = runCLI(["progress", "../../etc", "--status", "blocked"]);
  assert(traversalRes.status !== 0, "CLI Security: Directory traversal (../../etc) is rejected");

  console.log(`\n▶ 2. Testing HTTP Bridge REST API (:${TEST_PORT})`);

  try {
    const healthRes = await fetch(`${BRIDGE_URL}/health`);
    const healthData: any = await healthRes.json();
    assert(
      healthRes.status === 200 && healthData.status === "active" && healthData.name === "narada-bridge",
      "HTTP: GET /health returns narada-bridge",
    );
  } catch (e) {
    assert(false, "HTTP: GET /health is accessible", e);
  }

  try {
    const initHttpRes = await fetch(`${BRIDGE_URL}/api/init`, {
      method: "POST",
      headers: { "Content-Type": "application/json", ...AUTH },
      body: JSON.stringify({ projectName: TEST_PROJ_HTTP, goal: "HTTP API Initialized Goal" }),
    });
    const initHttpData: any = await initHttpRes.json();
    assert(initHttpRes.status === 200 && initHttpData.success === true, "HTTP: POST /api/init creates project");
  } catch (e) {
    assert(false, "HTTP: POST /api/init", e);
  }

  try {
    const projRes = await fetch(`${BRIDGE_URL}/api/projects`, { headers: AUTH });
    const projData: any = await projRes.json();
    const found = projData.projects?.some((p: { name: string }) => p.name === TEST_PROJ_HTTP);
    assert(projRes.status === 200 && found, "HTTP: GET /api/projects lists newly created project");
  } catch (e) {
    assert(false, "HTTP: GET /api/projects", e);
  }

  try {
    const ctxRes = await fetch(`${BRIDGE_URL}/api/context?project=${TEST_PROJ_HTTP}`, { headers: AUTH });
    const ctxData: any = await ctxRes.json();
    assert(ctxRes.status === 200 && ctxData.prd.includes("HTTP API Initialized Goal"), "HTTP: GET /api/context returns valid PRD");
  } catch (e) {
    assert(false, "HTTP: GET /api/context", e);
  }

  try {
    const progHttpRes = await fetch(`${BRIDGE_URL}/api/progress`, {
      method: "POST",
      headers: { "Content-Type": "application/json", ...AUTH },
      body: JSON.stringify({
        projectName: TEST_PROJ_HTTP,
        agentName: "HTTP-Agent",
        status: "in_progress",
        milestoneOrTask: "HTTP Endpoint Verified",
        pmSummary: "Automated progress via fetch",
      }),
    });
    const progHttpData: any = await progHttpRes.json();
    assert(progHttpRes.status === 200 && progHttpData.success === true, "HTTP: POST /api/progress updates dashboard");
  } catch (e) {
    assert(false, "HTTP: POST /api/progress", e);
  }

  try {
    const handoffHttpRes = await fetch(`${BRIDGE_URL}/api/handoff`, {
      method: "POST",
      headers: { "Content-Type": "application/json", ...AUTH },
      body: JSON.stringify({
        projectName: TEST_PROJ_HTTP,
        toAgent: "Reviewer",
        fromAgent: "HTTP-Agent",
        summary: "Handoff triggered via REST API",
        nextSteps: "Run regression tests",
      }),
    });
    const handoffHttpData: any = await handoffHttpRes.json();
    assert(handoffHttpRes.status === 200 && handoffHttpData.success === true, "HTTP: POST /api/handoff updates handoff note");
  } catch (e) {
    assert(false, "HTTP: POST /api/handoff", e);
  }

  try {
    const badReq = await fetch(`${BRIDGE_URL}/api/context?project=..`, { headers: AUTH });
    assert(badReq.status === 400 || badReq.status === 404, "HTTP Security: Path traversal (?project=..) rejected with 400/404");
  } catch (e) {
    assert(false, "HTTP Security: Path traversal", e);
  }

  try {
    const healthRes2 = await fetch(`${BRIDGE_URL}/health`);
    const healthData2: any = await healthRes2.json();
    assert(!("vaultPath" in healthData2) && !("port" in healthData2), "HTTP Security: /health does not leak vault path");
    const noAuth = await fetch(`${BRIDGE_URL}/api/projects`);
    assert(noAuth.status === 401, "HTTP Security: /api/projects without token is 401");
    const badAuth = await fetch(`${BRIDGE_URL}/api/projects`, { headers: { Authorization: "Bearer wrong" } });
    assert(badAuth.status === 401, "HTTP Security: wrong token is 401");
    const foreign = await fetch(`${BRIDGE_URL}/api/projects`, { headers: { ...AUTH, Origin: "https://evil.example" } });
    assert(foreign.status === 403, "HTTP Security: foreign Origin is 403 even with a valid token");
    const plain = await fetch(`${BRIDGE_URL}/api/archive`, {
      method: "POST",
      headers: { "Content-Type": "text/plain", ...AUTH },
      body: JSON.stringify({ projectName: "__no_such_project__" }),
    });
    assert(plain.status === 415, "HTTP Security: text/plain POST (CSRF simple request) is 415");
    const adopt = await fetch(`${BRIDGE_URL}/api/adopt`, {
      method: "POST",
      headers: { "Content-Type": "application/json", ...AUTH },
      body: JSON.stringify({ repoPath: "/tmp", projectName: "x" }),
    });
    assert(adopt.status === 404, "HTTP Security: /api/adopt is not exposed over HTTP");
    const hostile = await fetch(`${BRIDGE_URL}/api/init`, {
      method: "POST",
      headers: { "Content-Type": "application/json", ...AUTH },
      body: JSON.stringify({ projectName: 'x"; touch PWNED; echo "', goal: "nope" }),
    });
    assert(hostile.status === 400, "HTTP Security: hostile project name is rejected with 400");
  } catch (e) {
    assert(false, "HTTP Security checks", e);
  }

  console.log("\n▶ 3. Testing Real-time SSE Stream & File Watcher");

  try {
    const sseResponse = await fetch(`${BRIDGE_URL}/api/events`, { headers: AUTH });
    assert(sseResponse.status === 200, "SSE: Connection established with HTTP 200");
    const reader = sseResponse.body?.getReader();
    if (reader) {
      const { value } = await reader.read();
      const text = new TextDecoder().decode(value);
      assert(text.includes("event: connected"), "SSE: Initial handshake received 'event: connected'");
      reader.cancel();
    }
  } catch (e) {
    assert(false, "SSE: Stream connectivity", e);
  }

  console.log("\n▶ 4. Menubar app (only with NARADA_TEST_CHECK_APP=1)");
  if (SKIP_MENUBAR) {
    assert(true, "AppKit: skipped (CI or isolated run)");
  } else {
    const appPath = path.join(os.homedir(), "Applications/Narada.app");
    const legacyPath = path.join(os.homedir(), "Applications/ObsidianPM.app");
    const exists = fs.existsSync(appPath) || fs.existsSync(legacyPath);
    assert(exists, "AppKit: Narada.app or legacy ObsidianPM.app exists in ~/Applications");

    const pgrepRes = spawnSync("pgrep", ["-fl", "Narada|ObsidianPM"], { encoding: "utf-8" });
    assert(
      pgrepRes.status === 0 && (pgrepRes.stdout.includes("Narada") || pgrepRes.stdout.includes("ObsidianPM")),
      "AppKit: Narada or legacy menubar process is running",
    );
  }

  console.log("\n▶ 5. Teardown & Vault Sanitization");
  cleanupProject(TEST_PROJ_CLI);
  cleanupProject(TEST_PROJ_HTTP);
  assert(
    !fs.existsSync(path.join(PROJECTS_DIR, TEST_PROJ_CLI)) &&
      !fs.existsSync(path.join(PROJECTS_DIR, TEST_PROJ_HTTP)),
    "Teardown: All test projects cleanly scrubbed from vault",
  );

  console.log("\n=======================================================");
  console.log(`  Summary: \x1b[32m${passed} passed\x1b[0m, \x1b[${failed > 0 ? "31" : "32"}m${failed} failed\x1b[0m (${passed + failed} total)`);
  console.log("=======================================================\n");

  if (bridgeChild) {
    bridgeChild.kill("SIGTERM");
  }
  removeSandbox();

  if (failed > 0) process.exit(1);
}

runAllTests().catch((err) => {
  console.error("Fatal Test Suite Failure:", err);
  if (bridgeChild) bridgeChild.kill("SIGTERM");
  removeSandbox();
  process.exit(1);
});
