#!/usr/bin/env bun
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as path from "node:path";
import * as os from "node:os";

const DEFAULT_VAULT_PATH =
  process.env.OBSIDIAN_VAULT_PATH ||
  path.join(os.homedir(), "Library/Mobile Documents/iCloud~md~obsidian/Documents");
const PROJECTS_DIR = path.join(DEFAULT_VAULT_PATH, "My Projects");

const CLI_PATH = path.join(__dirname, "cli.ts");
const BRIDGE_URL = "http://127.0.0.1:4040";

const TEST_PROJ_CLI = "test-e2e-cli-temp";
const TEST_PROJ_HTTP = "test-e2e-http-temp";

let passed = 0;
let failed = 0;

function assert(condition: boolean, testName: string, errorDetail?: any) {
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
    env: { ...process.env, OBSIDIAN_VAULT_PATH: DEFAULT_VAULT_PATH },
  });
}

function cleanupProject(projectName: string) {
  const p = path.join(PROJECTS_DIR, projectName);
  if (fs.existsSync(p)) {
    fs.rmSync(p, { recursive: true, force: true });
  }
}

async function runAllTests() {
  console.log("\n=======================================================");
  console.log("  🧪 Obsidian PM End-to-End Test Suite");
  console.log("=======================================================\n");

  cleanupProject(TEST_PROJ_CLI);
  cleanupProject(TEST_PROJ_HTTP);

  // ----------------------------------------------------
  // Suite 1: CLI Operations & Security
  // ----------------------------------------------------
  console.log("▶ 1. Testing CLI Commands & Path Security");

  // 1.1 --help
  const helpRes = runCLI(["--help"]);
  assert(helpRes.status === 0 && helpRes.stdout.includes("Obsidian PM CLI"), "CLI: --help runs cleanly");

  // 1.2 list
  const listRes = runCLI(["list"]);
  assert(listRes.status === 0 && listRes.stdout.includes("Projects in Obsidian"), "CLI: list command executes");

  // 1.3 init
  const initRes = runCLI(["init", TEST_PROJ_CLI, "E2E Test Goal Statement"]);
  assert(initRes.status === 0 && fs.existsSync(path.join(PROJECTS_DIR, TEST_PROJ_CLI, "00-PRD.md")), "CLI: init creates project directory & PRD");
  assert(fs.existsSync(path.join(PROJECTS_DIR, TEST_PROJ_CLI, "01-Dashboard.md")), "CLI: init creates 01-Dashboard.md");
  assert(fs.existsSync(path.join(PROJECTS_DIR, TEST_PROJ_CLI, "02-Handoff.md")), "CLI: init creates 02-Handoff.md");

  // 1.4 context
  const contextRes = runCLI(["context", TEST_PROJ_CLI]);
  assert(contextRes.status === 0 && contextRes.stdout.includes("E2E Test Goal Statement"), "CLI: context outputs PRD contents");

  // 1.5 progress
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
  assert(dashContent.includes("E2E-Agent") && dashContent.includes("Refining automated checks"), "CLI: Dashboard reflects agent, status, and active focus");

  // 1.6 handoff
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
  assert(handoffContent.includes("Auditor-Agent") && handoffContent.includes("Ready for code review"), "CLI: Handoff note written with intended target agent");

  // 1.7 latest-handoff
  const latestHandoffRes = runCLI(["latest-handoff", TEST_PROJ_CLI]);
  assert(latestHandoffRes.status === 0 && latestHandoffRes.stdout.includes("Auditor-Agent"), "CLI: latest-handoff extracts active handoff");

  // 1.8 Path traversal defense
  const traversalRes = runCLI(["progress", "../../etc", "--status", "blocked"]);
  assert(traversalRes.status !== 0, "CLI Security: Directory traversal (../../etc) is rejected");

  console.log("\n▶ 2. Testing HTTP Bridge REST API (:4040)");

  // 2.1 /health
  try {
    const healthRes = await fetch(`${BRIDGE_URL}/health`);
    const healthData = await healthRes.json();
    assert(healthRes.status === 200 && healthData.status === "active", "HTTP: GET /health returns 200 active");
  } catch (e) {
    assert(false, "HTTP: GET /health is accessible", e);
  }

  // 2.2 /api/init (POST)
  try {
    const initHttpRes = await fetch(`${BRIDGE_URL}/api/init`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ projectName: TEST_PROJ_HTTP, goal: "HTTP API Initialized Goal" }),
    });
    const initHttpData = await initHttpRes.json();
    assert(initHttpRes.status === 200 && initHttpData.success === true, "HTTP: POST /api/init creates project");
  } catch (e) {
    assert(false, "HTTP: POST /api/init", e);
  }

  // 2.3 /api/projects
  try {
    const projRes = await fetch(`${BRIDGE_URL}/api/projects`);
    const projData = await projRes.json();
    const found = projData.projects?.some((p: any) => p.name === TEST_PROJ_HTTP);
    assert(projRes.status === 200 && found, "HTTP: GET /api/projects lists newly created project");
  } catch (e) {
    assert(false, "HTTP: GET /api/projects", e);
  }

  // 2.4 /api/context
  try {
    const ctxRes = await fetch(`${BRIDGE_URL}/api/context?project=${TEST_PROJ_HTTP}`);
    const ctxData = await ctxRes.json();
    assert(ctxRes.status === 200 && ctxData.prd.includes("HTTP API Initialized Goal"), "HTTP: GET /api/context returns valid PRD");
  } catch (e) {
    assert(false, "HTTP: GET /api/context", e);
  }

  // 2.5 /api/progress (POST)
  try {
    const progHttpRes = await fetch(`${BRIDGE_URL}/api/progress`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        projectName: TEST_PROJ_HTTP,
        agentName: "HTTP-Agent",
        status: "in_progress",
        milestoneOrTask: "HTTP Endpoint Verified",
        pmSummary: "Automated progress via fetch",
      }),
    });
    const progHttpData = await progHttpRes.json();
    assert(progHttpRes.status === 200 && progHttpData.success === true, "HTTP: POST /api/progress updates dashboard");
  } catch (e) {
    assert(false, "HTTP: POST /api/progress", e);
  }

  // 2.6 /api/handoff (POST)
  try {
    const handoffHttpRes = await fetch(`${BRIDGE_URL}/api/handoff`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        projectName: TEST_PROJ_HTTP,
        toAgent: "Cursor-Reviewer",
        fromAgent: "HTTP-Agent",
        summary: "Handoff triggered via REST API",
        nextSteps: "Run regression tests",
      }),
    });
    const handoffHttpData = await handoffHttpRes.json();
    assert(handoffHttpRes.status === 200 && handoffHttpData.success === true, "HTTP: POST /api/handoff updates handoff note");
  } catch (e) {
    assert(false, "HTTP: POST /api/handoff", e);
  }

  // 2.7 HTTP Security Traversal Check
  try {
    const badReq = await fetch(`${BRIDGE_URL}/api/context?project=..`);
    assert(badReq.status === 400 || badReq.status === 404, "HTTP Security: Path traversal (?project=..) rejected with 400/404");
  } catch (e) {
    assert(false, "HTTP Security: Path traversal", e);
  }

  console.log("\n▶ 3. Testing Real-time SSE Stream & File Watcher");

  // 3.1 SSE Connection
  try {
    const sseResponse = await fetch(`${BRIDGE_URL}/api/events`);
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

  console.log("\n▶ 4. Testing Menubar App Binary & Runtime Health");

  // 4.1 Check app bundle on disk
  const appPath = path.join(os.homedir(), "Applications/ObsidianPM.app");
  assert(fs.existsSync(appPath), `AppKit: ~/Applications/ObsidianPM.app bundle exists`);

  // 4.2 Check running process
  const pgrepRes = spawnSync("pgrep", ["-fl", "ObsidianPM"], { encoding: "utf-8" });
  assert(pgrepRes.status === 0 && pgrepRes.stdout.includes("ObsidianPM"), "AppKit: ObsidianPM process is actively running in menubar");

  // ----------------------------------------------------
  // Teardown
  // ----------------------------------------------------
  console.log("\n▶ 5. Teardown & Vault Sanitization");
  cleanupProject(TEST_PROJ_CLI);
  cleanupProject(TEST_PROJ_HTTP);
  assert(!fs.existsSync(path.join(PROJECTS_DIR, TEST_PROJ_CLI)) && !fs.existsSync(path.join(PROJECTS_DIR, TEST_PROJ_HTTP)), "Teardown: All test projects cleanly scrubbed from vault");

  console.log("\n=======================================================");
  console.log(`  Summary: \x1b[32m${passed} passed\x1b[0m, \x1b[${failed > 0 ? "31" : "32"}m${failed} failed\x1b[0m (${passed + failed} total)`);
  console.log("=======================================================\n");

  if (failed > 0) {
    process.exit(1);
  }
}

runAllTests().catch((err) => {
  console.error("Fatal Test Suite Failure:", err);
  process.exit(1);
});
