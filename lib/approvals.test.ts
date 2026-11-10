import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import { spawn } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { approveCommand, approvalsCommand } from "../cli-commands/approve.ts";
import {
  getApproval,
  listApprovals,
  requestApproval,
  resolveApproval,
  waitForApproval,
} from "./approvals.ts";
import type { ExecutorRunInput } from "./executor.ts";
import { AcpClient, setDefaultAcpApprovalOptions } from "./executors/acp.ts";
import { ClaudeExecutor } from "./executors/claude.ts";
import { GrokAcpExecutor } from "./executors/grok-acp.ts";
import { Group } from "./executors/stream.ts";
import { rotateHumanToken } from "./rotate.ts";
import {
  HumanTokenVerifier,
  getBridgeToken,
  guardHumanRequest,
  humanTokenPath,
  loadOrCreateHumanToken,
  loadOrCreateToken,
} from "./security.ts";
import { SCHEMA_VERSION, Store, closeStore, openStore, type EventType } from "./store.ts";
import { callTool, listTools } from "./tools.ts";

const ROOT = path.resolve(import.meta.dir, "..");
const FAKE_AGENT = path.join(import.meta.dir, "executors", "fixtures", "fake-agent.ts");

let tmpHome: string;
let tmpVault: string;
let savedEnv: Record<string, string | undefined>;
const ENV_KEYS = [
  "NARADA_HOME",
  "NARADA_DB_PATH",
  "OBSIDIAN_VAULT_PATH",
  "NARADA_SKIP_VAULT_GIT",
  "NARADA_EXECUTOR_PERMISSIONS",
  "NARADA_FAKE_PROTO",
  "NARADA_FAKE_MODE",
  "NARADA_FAKE_OUT",
  "NARADA_FAKE_KIND",
];

beforeEach(() => {
  savedEnv = Object.fromEntries(ENV_KEYS.map((k) => [k, process.env[k]]));
  tmpHome = fs.mkdtempSync(path.join(os.tmpdir(), "narada-approvals-home-"));
  tmpVault = fs.mkdtempSync(path.join(os.tmpdir(), "narada-approvals-vault-"));
  process.env.NARADA_HOME = tmpHome;
  process.env.NARADA_DB_PATH = path.join(tmpHome, "narada.db");
  process.env.OBSIDIAN_VAULT_PATH = tmpVault;
  process.env.NARADA_SKIP_VAULT_GIT = "1";
  closeStore();
  setDefaultAcpApprovalOptions(null);
});

afterEach(() => {
  setDefaultAcpApprovalOptions(null);
  closeStore();
  for (const k of ENV_KEYS) {
    if (savedEnv[k] === undefined) delete process.env[k];
    else process.env[k] = savedEnv[k];
  }
  fs.rmSync(tmpHome, { recursive: true, force: true });
  fs.rmSync(tmpVault, { recursive: true, force: true });
});

describe("approvals: schema v3 and full lifecycle", () => {
  test("store starts at schema_version 3 and creates approvals table + index", () => {
    const store = openStore();
    expect(SCHEMA_VERSION).toBe(3);
    expect(store.getMeta("schema_version")).toBe("3");
    const idx = store.db
      .query("SELECT name FROM sqlite_master WHERE type = 'index' AND name = 'idx_approvals_project_status'")
      .get() as { name: string } | null;
    expect(idx?.name).toBe("idx_approvals_project_status");
  });

  test("request -> list pending -> resolve approve/deny -> events and metadata-only audit", () => {
    const store = openStore();
    const a1 = requestApproval(store, {
      project: "Alpha",
      agent: "Grok",
      actionSummary: "Write config.json",
      metadata: { kind: "edit", file: "config.json" },
      ttlSeconds: 300,
    });
    expect(a1.status).toBe("pending");
    expect(a1.scope).toBe("once");
    expect(a1.project).toBe("Alpha");
    expect(a1.metadata).toEqual({ kind: "edit", file: "config.json" });

    const a2 = requestApproval(store, {
      project: "Alpha",
      agent: "Claude Code",
      actionSummary: "Run rm -rf dist",
      metadata: { kind: "execute" },
    });

    const pending = listApprovals(store, { project: "Alpha", status: "pending" });
    expect(pending.map((p) => p.approvalId)).toEqual([a2.approvalId, a1.approvalId]);

    const approved = resolveApproval(store, {
      approvalId: a1.approvalId,
      decision: "approved",
      resolvedBy: "harsha",
      reason: "safe config update",
    });
    expect(approved.status).toBe("approved");
    expect(approved.scope).toBe("once");
    expect(approved.resolvedBy).toBe("harsha");
    expect(approved.decisionReason).toBe("safe config update");
    expect(approved.resolvedAt).toBeString();

    const denied = resolveApproval(store, {
      approvalId: a2.approvalId,
      decision: "denied",
      resolvedBy: "harsha",
      reason: "too destructive",
    });
    expect(denied.status).toBe("denied");
    expect(denied.scope).toBe("once");

    expect(listApprovals(store, { project: "Alpha", status: "pending" })).toHaveLength(0);
    expect(listApprovals(store, { project: "Alpha", status: "approved" })).toHaveLength(1);
    expect(listApprovals(store, { project: "Alpha", status: "denied" })).toHaveLength(1);

    const events = store.listEvents({ project: "Alpha" });
    expect(events.map((e) => e.type)).toEqual([
      "approval.requested",
      "approval.requested",
      "approval.resolved",
      "approval.resolved",
    ]);

    const audits = store.listAudit();
    expect(audits.filter((a) => a.tool === "approval.resolve")).toHaveLength(2);
    expect(JSON.stringify(audits)).not.toContain("safe config update");
    expect(JSON.stringify(audits)).not.toContain("too destructive");

    // Cannot resolve an already-resolved approval
    expect(() =>
      resolveApproval(store, {
        approvalId: a1.approvalId,
        decision: "denied",
        resolvedBy: "harsha",
      }),
    ).toThrow(/already approved/);
  });

  test("expiry: pending rows auto-expire when expires_at <= now, and waitForApproval resolves on approval or timeout", async () => {
    const store = openStore();
    let now = Date.parse("2026-09-30T10:00:00.000Z");
    store.clock = () => now;

    const exp = requestApproval(store, {
      project: "Alpha",
      agent: "Grok",
      actionSummary: "Deploy to prod",
      ttlSeconds: 60,
    });
    expect(getApproval(store, exp.approvalId)?.status).toBe("pending");

    now += 61_000;
    const afterExpiry = getApproval(store, exp.approvalId);
    expect(afterExpiry?.status).toBe("expired");
    expect(listApprovals(store, { project: "Alpha", status: "pending" })).toHaveLength(0);
    expect(listApprovals(store, { project: "Alpha", status: "expired" })).toHaveLength(1);
    expect(() =>
      resolveApproval(store, {
        approvalId: exp.approvalId,
        decision: "approved",
        resolvedBy: "human",
      }),
    ).toThrow(/expired/);

    // waitForApproval resolves when approved asynchronously
    store.clock = () => Date.now();
    const live = requestApproval(store, {
      project: "Alpha",
      agent: "Grok",
      actionSummary: "Run migration",
      ttlSeconds: 60,
    });
    setTimeout(() => {
      resolveApproval(store, {
        approvalId: live.approvalId,
        decision: "approved",
        resolvedBy: "human",
      });
    }, 60);
    const waited = await waitForApproval(store, live.approvalId, { pollMs: 15, timeoutMs: 2000 });
    expect(waited.status).toBe("approved");

    // waitForApproval expires when timeoutMs elapses
    const slow = requestApproval(store, {
      project: "Alpha",
      agent: "Grok",
      actionSummary: "Unanswered action",
      ttlSeconds: 600,
    });
    const timedOut = await waitForApproval(store, slow.approvalId, { pollMs: 15, timeoutMs: 80 });
    expect(timedOut.status).toBe("expired");
  });

  test("allowForProject persists blanket project approval for matching project + action kind only", () => {
    const store = openStore();
    const first = requestApproval(store, {
      project: "Alpha",
      agent: "Grok",
      actionSummary: "Edit src/index.ts",
      metadata: { kind: "edit" },
    });
    expect(first.status).toBe("pending");

    const resolved = resolveApproval(store, {
      approvalId: first.approvalId,
      decision: "approved",
      resolvedBy: "human",
      allowForProject: true,
    });
    expect(resolved.status).toBe("approved");
    expect(resolved.scope).toBe("project");

    // Subsequent edit on same project auto-approves immediately
    const second = requestApproval(store, {
      project: "Alpha",
      agent: "Claude Code",
      actionSummary: "Edit src/utils.ts",
      metadata: { kind: "edit" },
    });
    expect(second.status).toBe("approved");
    expect(second.scope).toBe("project");

    // Different action kind on same project still requires approval
    const execReq = requestApproval(store, {
      project: "Alpha",
      agent: "Claude Code",
      actionSummary: "Execute rm -rf /tmp/x",
      metadata: { kind: "execute" },
    });
    expect(execReq.status).toBe("pending");

    // Same action kind on a DIFFERENT project still requires approval
    const otherProj = requestApproval(store, {
      project: "Beta",
      agent: "Grok",
      actionSummary: "Edit src/index.ts",
      metadata: { kind: "edit" },
    });
    expect(otherProj.status).toBe("pending");
  });
});

describe("approvals: security invariant (human-only capability)", () => {
  test("human.token is 0600, distinct from agent token, and guardHumanRequest gives 403 to agent token", async () => {
    const agentToken = loadOrCreateToken();
    const humanToken = loadOrCreateHumanToken();
    expect(agentToken).toMatch(/^[0-9a-f]{64}$/);
    expect(humanToken).toMatch(/^[0-9a-f]{64}$/);
    expect(humanToken).not.toBe(agentToken);
    expect(fs.statSync(humanTokenPath()).mode & 0o777).toBe(0o600);

    const url = "http://127.0.0.1:4040/api/approvals/resolve";
    // No token -> 401
    const noAuth = guardHumanRequest(new Request(url, { method: "POST" }));
    expect(noAuth?.status).toBe(401);

    // Agent token -> 403 Forbidden
    const withAgent = guardHumanRequest(
      new Request(url, {
        method: "POST",
        headers: { Authorization: `Bearer ${agentToken}`, "Content-Type": "application/json" },
      }),
    );
    expect(withAgent?.status).toBe(403);
    expect(((await withAgent!.json()) as any).error).toContain("Forbidden");

    // Human token in Authorization: Bearer -> allowed (null)
    const withHumanBearer = guardHumanRequest(
      new Request(url, {
        method: "POST",
        headers: { Authorization: `Bearer ${humanToken}`, "Content-Type": "application/json" },
      }),
    );
    expect(withHumanBearer).toBeNull();

    // Human token in X-Narada-Human-Token header -> allowed (null)
    const withHumanHeader = guardHumanRequest(
      new Request(url, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${agentToken}`,
          "X-Narada-Human-Token": humanToken,
          "Content-Type": "application/json",
        },
      }),
    );
    expect(withHumanHeader).toBeNull();

    // Rotate human token preserves grace window
    const verifier = new HumanTokenVerifier();
    const rotated = rotateHumanToken({ graceMs: 60_000 });
    expect(rotated.token).not.toBe(humanToken);
    expect(verifier.verify(rotated.token)).toBe(true);
    expect(verifier.verify(humanToken)).toBe(true);
  });

  test("MCP narada_resolve_approval rejects missing or agent token and accepts human_token", () => {
    const store = openStore();
    const agentToken = getBridgeToken();
    const humanToken = loadOrCreateHumanToken();

    expect(listTools("stdio").map((t) => t.name)).toContain("narada_request_approval");
    expect(listTools("stdio").map((t) => t.name)).toContain("narada_list_approvals");
    expect(listTools("stdio").map((t) => t.name)).toContain("narada_resolve_approval");

    const reqRes = callTool(
      "narada_request_approval",
      { project: "Alpha", agent: "Grok", action_summary: "Run deploy script" },
      { store, transport: "stdio" },
    );
    expect(reqRes.isError).toBeFalsy();
    const approvalId = (reqRes.structuredContent as any).approval_id;

    // Without human_token -> rejected with 403
    const missingTok = callTool(
      "narada_resolve_approval",
      { approval_id: approvalId, decision: "approved" },
      { store, transport: "stdio" },
    );
    expect(missingTok.isError).toBe(true);
    expect(missingTok.content[0]!.text).toContain("403 Forbidden: human token required");

    // With agent token -> rejected with 403
    const wrongTok = callTool(
      "narada_resolve_approval",
      { approval_id: approvalId, decision: "approved", human_token: agentToken },
      { store, transport: "stdio" },
    );
    expect(wrongTok.isError).toBe(true);
    expect(wrongTok.content[0]!.text).toContain("403 Forbidden: human token required");

    // Still pending after failed resolve attempts
    const listRes = callTool("narada_list_approvals", { project: "Alpha", status: "pending" }, { store, transport: "stdio" });
    expect((listRes.structuredContent as any).approvals).toHaveLength(1);

    // With valid human_token -> succeeds
    const okRes = callTool(
      "narada_resolve_approval",
      { approval_id: approvalId, decision: "approved", human_token: humanToken, reason: "approved by human" },
      { store, transport: "stdio" },
    );
    expect(okRes.isError).toBeFalsy();
    expect((okRes.structuredContent as any).status).toBe("approved");
  });

  test("HTTP POST /api/approvals/resolve returns 403 for agent bearer token and 200 for human bearer token", async () => {
    const port = 4689;
    const base = `http://127.0.0.1:${port}`;
    const agentToken = getBridgeToken();
    const humanToken = loadOrCreateHumanToken();

    const env = {
      ...process.env,
      NARADA_HOME: tmpHome,
      NARADA_DB_PATH: path.join(tmpHome, "narada.db"),
      OBSIDIAN_VAULT_PATH: tmpVault,
      NARADA_SKIP_VAULT_GIT: "1",
      PORT: String(port),
    } as Record<string, string>;

    const bridge = spawn("bun", ["run", "http-server.ts"], { cwd: ROOT, env, stdio: "ignore" });
    try {
      for (let i = 0; i < 100; i++) {
        try {
          if ((await fetch(`${base}/health`)).ok) break;
        } catch {}
        await Bun.sleep(40);
      }

      // Agent can request an approval
      const createRes = await fetch(`${base}/api/approvals/request`, {
        method: "POST",
        headers: { Authorization: `Bearer ${agentToken}`, "Content-Type": "application/json" },
        body: JSON.stringify({ project: "Alpha", agent: "Grok", actionSummary: "Modify schema" }),
      });
      expect(createRes.status).toBe(200);
      const created = (await createRes.json()) as any;
      expect(created.approval.status).toBe("pending");
      const approvalId = created.approval_id;

      // Agent can list approvals
      const listRes = await fetch(`${base}/api/approvals?project=Alpha&status=pending`, {
        headers: { Authorization: `Bearer ${agentToken}` },
      });
      expect(listRes.status).toBe(200);
      expect(((await listRes.json()) as any).approvals).toHaveLength(1);

      // GET /api/human-token is never exposed
      const leakRes = await fetch(`${base}/api/human-token`, {
        headers: { Authorization: `Bearer ${agentToken}` },
      });
      expect(leakRes.status).toBe(404);

      // Agent token calling POST /api/approvals/resolve gets 403!
      const agentResolveRes = await fetch(`${base}/api/approvals/resolve`, {
        method: "POST",
        headers: { Authorization: `Bearer ${agentToken}`, "Content-Type": "application/json" },
        body: JSON.stringify({ approvalId, decision: "approved" }),
      });
      expect(agentResolveRes.status).toBe(403);
      expect(((await agentResolveRes.json()) as any).error).toContain("Forbidden");

      // Human token calling POST /api/approvals/resolve gets 200!
      const humanResolveRes = await fetch(`${base}/api/approvals/resolve`, {
        method: "POST",
        headers: { Authorization: `Bearer ${humanToken}`, "Content-Type": "application/json" },
        body: JSON.stringify({ approvalId, decision: "approved", reason: "verified" }),
      });
      expect(humanResolveRes.status).toBe(200);
      const resolvedBody = (await humanResolveRes.json()) as any;
      expect(resolvedBody.approval.status).toBe("approved");
    } finally {
      bridge.kill();
    }
  });
});

describe("approvals: CLI commands", () => {
  test("narada approvals and narada approve resolve pending request with local human.token", async () => {
    const store = openStore();
    const a = requestApproval(store, {
      project: "Alpha",
      agent: "Grok",
      actionSummary: "Publish package",
    });

    const logs: string[] = [];
    const origLog = console.log;
    console.log = (...args: unknown[]) => logs.push(args.join(" "));
    try {
      approvalsCommand.run(["--project", "Alpha", "--status", "pending"]);
      expect(logs.join("\n")).toContain(a.approvalId);

      logs.length = 0;
      await approveCommand.run([a.approvalId, "--allow-project", "--reason", "ship it"]);
      expect(logs.join("\n")).toContain(`Approved [${a.approvalId}]`);
      expect(logs.join("\n")).toContain("[scope=project]");
    } finally {
      console.log = origLog;
    }

    const updated = getApproval(store, a.approvalId);
    expect(updated?.status).toBe("approved");
    expect(updated?.scope).toBe("project");
    expect(updated?.decisionReason).toBe("ship it");
  });
});

describe("approvals: executor in-flow waiting", () => {
  test("ACP session/request_permission pauses for approval and continues once approved", async () => {
    const store = openStore();
    const outFile = path.join(tmpHome, "acp-out.jsonl");
    process.env.NARADA_FAKE_PROTO = "acp";
    process.env.NARADA_FAKE_MODE = "permission";
    process.env.NARADA_FAKE_OUT = outFile;
    process.env.NARADA_FAKE_KIND = "execute";

    const seenApprovals: string[] = [];
    setDefaultAcpApprovalOptions({
      store,
      project: "Alpha",
      agent: "Grok",
      policy: "ask",
      approvalPollMs: 15,
      approvalTimeoutMs: 5000,
      onApprovalRequested: (a) => {
        seenApprovals.push(a.approvalId);
        setTimeout(() => {
          resolveApproval(store, {
            approvalId: a.approvalId,
            decision: "approved",
            resolvedBy: "human",
          });
        }, 50);
      },
    });

    const events: { type: EventType; summary: string }[] = [];
    const input: ExecutorRunInput = {
      project: "Alpha",
      taskId: "t_1",
      taskTitle: "run command",
      claimId: "claim-1",
      packet: "PACKET",
      cwd: tmpHome,
      env: { NARADA_PROJECT: "Alpha", NARADA_TASK_ID: "t_1", NARADA_CLAIM_ID: "claim-1" },
      signal: new AbortController().signal,
    };

    const exec = new GrokAcpExecutor({
      cmd: [process.execPath, FAKE_AGENT],
      policy: "deny",
      timeoutMs: 10_000,
      killGraceMs: 200,
    });
    const res = await exec.run(input, (type, summary) => events.push({ type, summary }));
    expect(res).toEqual({ ok: true, summary: "edited" });
    expect(seenApprovals).toHaveLength(1);
    expect(getApproval(store, seenApprovals[0]!)?.status).toBe("approved");
  });

  test("AcpClient directly with store/ask pauses on session/request_permission and cancels when denied", async () => {
    const store = openStore();
    const outFile = path.join(tmpHome, "acp-direct.jsonl");
    const proc = new Group([process.execPath, FAKE_AGENT], {
      cwd: tmpHome,
      env: {
        ...process.env,
        NARADA_FAKE_PROTO: "acp",
        NARADA_FAKE_MODE: "permission",
        NARADA_FAKE_OUT: outFile,
        NARADA_FAKE_KIND: "execute",
      } as Record<string, string>,
    });

    const acp = new AcpClient(proc, {
      store,
      project: "Alpha",
      agent: "Grok",
      policy: "ask",
      approvalPollMs: 15,
      approvalTimeoutMs: 5000,
      onApprovalRequested: (a) => {
        setTimeout(() => {
          resolveApproval(store, {
            approvalId: a.approvalId,
            decision: "denied",
            resolvedBy: "human",
          });
        }, 40);
      },
    });

    try {
      await acp.request("initialize", { protocolVersion: 1, clientCapabilities: {}, clientInfo: { name: "narada", version: "0" } });
      const s = await acp.request("session/new", { cwd: tmpHome, mcpServers: [] });
      const res = await acp.request("session/prompt", { sessionId: s.sessionId, prompt: [{ type: "text", text: "go" }] });
      expect(res.stopReason).toBe("cancelled");
      const all = listApprovals(store, { project: "Alpha", status: "denied" });
      expect(all).toHaveLength(1);
    } finally {
      await acp.close();
    }
  });

  test("ClaudeExecutor with store/ask waits for approval on permission_denials and succeeds when approved", async () => {
    const store = openStore();
    const outFile = path.join(tmpHome, "claude-out.jsonl");
    process.env.NARADA_FAKE_PROTO = "claude";
    process.env.NARADA_FAKE_MODE = "permission";
    process.env.NARADA_FAKE_OUT = outFile;

    const input: ExecutorRunInput = {
      project: "Alpha",
      taskId: "t_1",
      taskTitle: "write file",
      claimId: "claim-1",
      packet: "PACKET",
      cwd: tmpHome,
      env: { NARADA_PROJECT: "Alpha", NARADA_TASK_ID: "t_1", NARADA_CLAIM_ID: "claim-1" },
      signal: new AbortController().signal,
    };

    const exec = new ClaudeExecutor({
      cmd: [process.execPath, FAKE_AGENT],
      policy: "ask",
      store,
      approvalPollMs: 15,
      approvalTimeoutMs: 5000,
      onApprovalRequested: (a) => {
        setTimeout(() => {
          resolveApproval(store, {
            approvalId: a.approvalId,
            decision: "approved",
            resolvedBy: "human",
          });
        }, 40);
      },
    });
    const res = await exec.run(input, () => {});
    expect(res.ok).toBe(true);
    expect(listApprovals(store, { project: "Alpha", status: "approved" })).toHaveLength(1);
  });
});
