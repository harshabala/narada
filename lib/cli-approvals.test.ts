import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { spawn } from "node:child_process";
import { approveCommand, denyCommand, approvalCommand, resolveApprovalViaHttpOrLocal } from "../cli-commands/approve.ts";
import { statusCommand, watchCommand, fetchStatusData, renderDashboard } from "../cli-commands/status.ts";
import { closeStore, openStore } from "./store.ts";
import { requestApproval, getApproval } from "./approvals.ts";
import { getBridgeToken, loadOrCreateHumanToken } from "./security.ts";

const ROOT = path.resolve(import.meta.dir, "..");

const ENV_KEYS = [
  "NARADA_HOME",
  "NARADA_DB_PATH",
  "NARADA_SKIP_VAULT_GIT",
  "NARADA_LOCAL_ONLY",
  "PORT",
];

let savedEnv: Record<string, string | undefined> = {};
let tmpHome: string;
let tmpExport: string;

beforeEach(() => {
  savedEnv = Object.fromEntries(ENV_KEYS.map((k) => [k, process.env[k]]));
  tmpHome = fs.mkdtempSync(path.join(os.tmpdir(), "narada-cli-appr-home-"));
  tmpExport = fs.mkdtempSync(path.join(os.tmpdir(), "narada-cli-appr-export-"));
  process.env.NARADA_HOME = tmpHome;
  process.env.NARADA_DB_PATH = path.join(tmpHome, "narada.db");
  process.env.NARADA_SKIP_VAULT_GIT = "1";
  closeStore();
});

afterEach(() => {
  closeStore();
  for (const k of ENV_KEYS) {
    if (savedEnv[k] === undefined) delete process.env[k];
    else process.env[k] = savedEnv[k];
  }
  fs.rmSync(tmpHome, { recursive: true, force: true });
  fs.rmSync(tmpExport, { recursive: true, force: true });
});

describe("terminal-first CLI approvals", () => {
  test("narada approve without arguments lists pending approvals in table with hints", async () => {
    const store = openStore();
    const logs: string[] = [];
    const origLog = console.log;
    console.log = (...args: unknown[]) => logs.push(args.join(" "));

    try {
      // 1. When empty
      await approveCommand.run([]);
      expect(logs.join("\n")).toContain("No pending approvals.");

      // 2. When pending approval exists
      logs.length = 0;
      const app = requestApproval(store, {
        project: "my-service",
        agent: "codex",
        actionSummary: "write to src/auth.ts",
      });

      await approveCommand.run([]);
      const out = logs.join("\n");
      expect(out).toContain(app.approvalId);
      expect(out).toContain("my-service");
      expect(out).toContain("codex");
      expect(out).toContain("write to src/auth.ts");
      expect(out).toContain("To approve: narada approve <id>");
      expect(out).toContain("To deny:    narada deny <id>");
    } finally {
      console.log = origLog;
    }
  });

  test("narada approval without arguments lists pending approvals in table with hints", async () => {
    const store = openStore();
    const app = requestApproval(store, {
      project: "web-app",
      agent: "claude",
      actionSummary: "run db migration",
    });

    const logs: string[] = [];
    const origLog = console.log;
    console.log = (...args: unknown[]) => logs.push(args.join(" "));

    try {
      await approvalCommand.run([]);
      const out = logs.join("\n");
      expect(out).toContain(app.approvalId);
      expect(out).toContain("web-app");
      expect(out).toContain("claude");
      expect(out).toContain("run db migration");
      expect(out).toContain("To approve: narada approve <id>");
      expect(out).toContain("To deny:    narada deny <id>");
    } finally {
      console.log = origLog;
    }
  });

  test("narada approve <id> resolves pending approval and prints confirmation", async () => {
    const store = openStore();
    const app = requestApproval(store, {
      project: "backend",
      agent: "codex",
      actionSummary: "write to src/auth.ts",
    });

    const logs: string[] = [];
    const origLog = console.log;
    console.log = (...args: unknown[]) => logs.push(args.join(" "));

    try {
      await approveCommand.run([app.approvalId]);
      const out = logs.join("\n");
      expect(out).toBe(`✓ Approved [${app.approvalId}] for agent codex: "write to src/auth.ts"`);
    } finally {
      console.log = origLog;
    }

    const updated = getApproval(store, app.approvalId);
    expect(updated?.status).toBe("approved");
    expect(updated?.resolvedBy).toBe("human");
  });

  test("narada deny <id> resolves pending approval as denied and prints confirmation", async () => {
    const store = openStore();
    const app = requestApproval(store, {
      project: "backend",
      agent: "codex",
      actionSummary: "delete prod database",
    });

    const logs: string[] = [];
    const origLog = console.log;
    console.log = (...args: unknown[]) => logs.push(args.join(" "));

    try {
      await denyCommand.run([app.approvalId, "--reason", "too dangerous"]);
      const out = logs.join("\n");
      expect(out).toBe(`✓ Denied [${app.approvalId}] for agent codex: "delete prod database"`);
    } finally {
      console.log = origLog;
    }

    const updated = getApproval(store, app.approvalId);
    expect(updated?.status).toBe("denied");
    expect(updated?.decisionReason).toBe("too dangerous");
  });

  test("narada approval subcommands route to approve and deny", async () => {
    const store = openStore();
    const app1 = requestApproval(store, {
      project: "api",
      agent: "agy",
      actionSummary: "install package express",
    });
    const app2 = requestApproval(store, {
      project: "api",
      agent: "agy",
      actionSummary: "reboot host",
    });

    const logs: string[] = [];
    const origLog = console.log;
    console.log = (...args: unknown[]) => logs.push(args.join(" "));

    try {
      await approvalCommand.run(["approve", app1.approvalId]);
      expect(logs.join("\n")).toContain(`✓ Approved [${app1.approvalId}]`);

      logs.length = 0;
      await approvalCommand.run(["deny", app2.approvalId]);
      expect(logs.join("\n")).toContain(`✓ Denied [${app2.approvalId}]`);
    } finally {
      console.log = origLog;
    }

    expect(getApproval(store, app1.approvalId)?.status).toBe("approved");
    expect(getApproval(store, app2.approvalId)?.status).toBe("denied");
  });

  test("resolve approval via loopback HTTP POST /api/approvals/:id/resolve", async () => {
    const store = openStore();
    const port = 4889;
    const base = `http://127.0.0.1:${port}`;
    loadOrCreateHumanToken();

    const env = {
      ...process.env,
      NARADA_HOME: tmpHome,
      NARADA_DB_PATH: path.join(tmpHome, "narada.db"),
      PORT: String(port),
    } as Record<string, string>;

    const bridge = spawn("bun", ["run", "http-server.ts"], { cwd: ROOT, env, stdio: "ignore" });
    try {
      let healthy = false;
      for (let i = 0; i < 100; i++) {
        try {
          const hRes = await fetch(`${base}/health`);
          if (hRes.ok) {
            healthy = true;
            break;
          }
        } catch {}
        await Bun.sleep(40);
      }
      expect(healthy).toBe(true);

      const app = requestApproval(store, {
        project: "payment-svc",
        agent: "codex",
        actionSummary: "write to src/stripe.ts",
      });

      // Execute approval resolution targeting loopback HTTP bridge
      process.env.PORT = String(port);
      const res = await resolveApprovalViaHttpOrLocal({
        approvalId: app.approvalId,
        decision: "approved",
        port,
      });

      expect(res.approvalId).toBe(app.approvalId);
      expect(res.status).toBe("approved");

      // Verify in store and verify HTTP transport was executed
      const updated = getApproval(store, app.approvalId);
      expect(updated?.status).toBe("approved");

      const auditEntries = store.listAudit({ project: "payment-svc" });
      expect(auditEntries.some((a) => a.transport === "rest" && a.ok)).toBe(true);
    } finally {
      bridge.kill("SIGTERM");
    }
  });
});

describe("narada status & watch mode", () => {
  test("fetchStatusData gathers bridge, claims, approvals, and events", async () => {
    const store = openStore();
    const taskId = store.createTask("proj-a", "task-1");
    store.claimTask({ project: "proj-a", taskId, agent: "codex", ttlSeconds: 300 });

    requestApproval(store, {
      project: "proj-a",
      agent: "codex",
      actionSummary: "edit settings",
    });

    store.appendEvent({
      project: "proj-a",
      actor: "codex",
      type: "progress",
      summary: "making progress",
    });

    const data = await fetchStatusData(store, 4040);
    expect(data.activeClaims).toHaveLength(1);
    expect(data.activeClaims[0]!.taskId).toBe(taskId);
    expect(data.pendingApprovals).toHaveLength(1);
    expect(data.recentEvents.length).toBeGreaterThanOrEqual(1);
  });

  test("renderDashboard renders ANSI sections accurately", async () => {
    const store = openStore();
    const taskId = store.createTask("proj-x", "build-frontend");
    store.claimTask({ project: "proj-x", taskId, agent: "claude", ttlSeconds: 120 });

    requestApproval(store, {
      project: "proj-x",
      agent: "claude",
      actionSummary: "run npm build",
    });

    store.appendEvent({
      project: "proj-x",
      actor: "claude",
      type: "progress",
      summary: "bundled assets",
    });

    const data = await fetchStatusData(store, 4040);
    const output = renderDashboard(data, false);

    expect(output).toContain("Narada Live Status");
    expect(output).toContain("ACTIVE CLAIMS");
    expect(output).toContain(taskId);
    expect(output).toContain("PENDING APPROVALS");
    expect(output).toContain("run npm build");
    expect(output).toContain("RECENT EVENTS (PULSE)");
    expect(output).toContain("bundled assets");
  });

  test("narada status --json prints JSON dashboard output", async () => {
    const store = openStore();
    requestApproval(store, {
      project: "proj-z",
      agent: "agy",
      actionSummary: "read token",
    });

    const logs: string[] = [];
    const origLog = console.log;
    console.log = (...args: unknown[]) => logs.push(args.join(" "));

    try {
      await statusCommand.run(["--json"]);
      const parsed = JSON.parse(logs.join("\n"));
      expect(parsed).toHaveProperty("bridge");
      expect(parsed).toHaveProperty("attention");
      expect(parsed).toHaveProperty("activeClaims");
      expect(parsed).toHaveProperty("pendingApprovals");
      expect(parsed).toHaveProperty("recentEvents");
      expect(parsed.pendingApprovals.length).toBeGreaterThanOrEqual(1);
    } finally {
      console.log = origLog;
    }
  });

  test("narada watch runs non-interactively without error and accepts interval-ms", async () => {
    const logs: string[] = [];
    const origLog = console.log;
    console.log = (...args: unknown[]) => logs.push(args.join(" "));

    try {
      await watchCommand.run(["--once", "--interval-ms", "2000"]);
      expect(logs.join("\n")).toContain("Narada Live Status");
    } finally {
      console.log = origLog;
    }
  });
});
