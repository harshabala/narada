import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import type { ExecutorRunInput } from "../executor.ts";
import type { EventType } from "../store.ts";
import { AcpError, checkAcpAuthGuard } from "./acp.ts";
import { AgyExecutor } from "./agy.ts";
import { ClaudeExecutor } from "./claude.ts";
import { CodexExecutor, codexErrorMessage } from "./codex.ts";
import { GrokAcpExecutor } from "./grok-acp.ts";
import { BinaryNotFoundError, resolveBinary } from "./stream.ts";

const FAKE = path.join(import.meta.dir, "fixtures", "fake-agent.ts");
let tmp: string;
let outFile: string;
let saved: Record<string, string | undefined>;
const KEYS = ["NARADA_FAKE_EXIT", "NARADA_FAKE_REPLAY", "NARADA_FAKE_PROTO", "NARADA_FAKE_MODE", "NARADA_FAKE_OUT", "NARADA_FAKE_PIDFILE", "NARADA_FAKE_KIND", "SECRET_TOKEN", "AWS_SECRET_ACCESS_KEY", "OPENAI_API_KEY", "ANTHROPIC_API_KEY"];

beforeEach(() => {
  tmp = fs.mkdtempSync(path.join(os.tmpdir(), "narada-exec-"));
  outFile = path.join(tmp, "out.jsonl");
  saved = Object.fromEntries(KEYS.map((k) => [k, process.env[k]]));
});
afterEach(() => {
  for (const k of KEYS) (saved[k] === undefined ? delete process.env[k] : (process.env[k] = saved[k]));
  fs.rmSync(tmp, { recursive: true, force: true });
});

type Ev = { type: EventType; summary: string };
function harness(proto: string, mode: string, extra: Record<string, string> = {}) {
  process.env.NARADA_FAKE_PROTO = proto;
  process.env.NARADA_FAKE_MODE = mode;
  process.env.NARADA_FAKE_OUT = outFile;
  for (const [k, v] of Object.entries(extra)) process.env[k] = v;
  const events: Ev[] = [];
  const ctrl = new AbortController();
  const input: ExecutorRunInput = {
    project: "p",
    taskId: "t_1",
    taskTitle: "title",
    claimId: "claim-123",
    packet: "PACKET BODY",
    cwd: tmp,
    env: { NARADA_PROJECT: "p", NARADA_TASK_ID: "t_1", NARADA_CLAIM_ID: "claim-123" },
    signal: ctrl.signal,
  };
  return { events, ctrl, input, emit: (type: EventType, summary: string) => void events.push({ type, summary }), cmd: [process.execPath, FAKE] };
}
const records = (): any[] => (fs.existsSync(outFile) ? fs.readFileSync(outFile, "utf-8").trim().split("\n").filter(Boolean).map((l) => JSON.parse(l)) : []);
const rec = (kind: string) => records().find((r) => r.kind === kind);
const alive = (pid: number) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
};
async function expectGone(pidfile: string) {
  const [gc, leader] = fs.readFileSync(pidfile, "utf-8").trim().split("\n").map(Number) as [number, number];
  for (let i = 0; i < 30 && (alive(gc) || alive(leader)); i++) await Bun.sleep(50);
  expect(alive(gc)).toBe(false);
  expect(alive(leader)).toBe(false);
}

const opts = { timeoutMs: 20_000, killGraceMs: 200 };

describe("grok (ACP)", () => {
  const mk = (h: ReturnType<typeof harness>, o: object = {}) => new GrokAcpExecutor({ cmd: h.cmd, ...opts, ...o });

  test("happy path: session/new carries the narada MCP server and claim id", async () => {
    const h = harness("acp", "ok");
    const r = await mk(h).run(h.input, h.emit);
    expect(r).toEqual({ ok: true, summary: "all done" });
    const s = rec("session/new").params;
    expect(s.cwd).toBe(tmp);
    const srv = s.mcpServers[0];
    expect(srv.name).toBe("narada");
    expect(srv.args.at(-1)).toMatch(/server\.ts$/);
    expect(srv.env).toContainEqual({ name: "NARADA_CLAIM_ID", value: "claim-123" });
    const prompt = rec("prompt").params.prompt[0].text;
    expect(prompt).toContain("PACKET BODY");
    expect(prompt).toContain("claim-123");
  });

  test("permission request denied by default: needs_review and ok:false", async () => {
    const h = harness("acp", "permission");
    const r = await mk(h, { policy: "deny" }).run(h.input, h.emit);
    expect(r.ok).toBe(false);
    expect(r.summary).toMatch(/needs review/);
    expect(h.events.map((e) => e.type)).toContain("needs_review");
  });

  test("allow-edits lets an edit proceed but still denies execute", async () => {
    let h = harness("acp", "permission");
    let r = await mk(h, { policy: "allow-edits" }).run(h.input, h.emit);
    expect(r).toEqual({ ok: true, summary: "edited" });
    expect(h.events.some((e) => e.type === "needs_review")).toBe(false);
    h = harness("acp", "permission", { NARADA_FAKE_KIND: "execute" });
    r = await mk(h, { policy: "allow-edits" }).run(h.input, h.emit);
    expect(r.ok).toBe(false);
    expect(h.events.some((e) => e.type === "needs_review")).toBe(true);
  });

  test("abort mid-run sends session/cancel and the process group is gone", async () => {
    const pidfile = path.join(tmp, "pids");
    const h = harness("acp", "hang", { NARADA_FAKE_PIDFILE: pidfile });
    const p = mk(h).run(h.input, h.emit);
    await Bun.sleep(700);
    h.ctrl.abort();
    const r = await p;
    expect(r).toEqual({ ok: false, summary: "grok executor aborted" });
    expect(rec("cancel")).toBeTruthy();
    await expectGone(pidfile);
  });

  test("hung agent times out and is killed", async () => {
    const pidfile = path.join(tmp, "pids");
    const h = harness("acp", "hang", { NARADA_FAKE_PIDFILE: pidfile });
    const t0 = Date.now();
    const r = await mk(h, { timeoutMs: 600 }).run(h.input, h.emit);
    expect(r.summary).toBe("grok executor timed out");
    expect(Date.now() - t0).toBeLessThan(5000);
    await expectGone(pidfile);
  });

  test("crash: nonzero exit yields ok:false with capped stderr", async () => {
    const h = harness("acp", "crash");
    const r = await mk(h).run(h.input, h.emit);
    expect(r.ok).toBe(false);
    expect(r.summary).toMatch(/grok executor failed/);
    expect(r.summary.length).toBeLessThanOrEqual(300);
  });

  test("malformed and oversized lines are skipped, run still succeeds", async () => {
    const h = harness("acp", "malformed");
    const r = await mk(h).run(h.input, h.emit);
    expect(r.ok).toBe(true);
  });

  test("100 chunks yield at most a few progress events and never raw bodies", async () => {
    const h = harness("acp", "many");
    const r = await mk(h).run(h.input, h.emit);
    expect(r.ok).toBe(true);
    const progress = h.events.filter((e) => e.type === "progress");
    expect(progress.length).toBeLessThanOrEqual(2);
    for (const e of h.events) {
      expect(e.summary.length).toBeLessThanOrEqual(300);
      expect(e.summary).not.toContain("SECRET-BODY");
    }
  });

  test("child env holds only the allowlist", async () => {
    process.env.SECRET_TOKEN = "s3cret";
    process.env.AWS_SECRET_ACCESS_KEY = "aws";
    process.env.OPENAI_API_KEY = "oa";
    process.env.ANTHROPIC_API_KEY = "anth";
    const h = harness("acp", "ok");
    await mk(h).run(h.input, h.emit);
    const env = rec("env").env as Record<string, string>;
    expect(env.SECRET_TOKEN).toBeUndefined();
    expect(env.AWS_SECRET_ACCESS_KEY).toBeUndefined();
    expect(env.OPENAI_API_KEY).toBeUndefined();
    expect(env.ANTHROPIC_API_KEY).toBeUndefined();
    const allowed = new Set(["PATH", "HOME", "LANG", "TERM", "XAI_API_KEY", "GROK_API_KEY", "GROK_HOME", "XDG_CONFIG_HOME", "PWD", "SHLVL", "_", "OLDPWD"]);
    for (const k of Object.keys(env)) expect(allowed.has(k) || k.startsWith("NARADA_") || k.startsWith("__CF")).toBe(true);
  });

  test("auth failure in ACP results in ok:false and reason:needs_login", () => {
    const r = checkAcpAuthGuard("grok", "Not logged in · Please run /login");
    expect(r).not.toBeNull();
    expect(r!.ok).toBe(false);
    expect(r!.reason).toBe("needs_login");

    const err = new AcpError("Not logged in · Please run /login");
    expect(err.reason).toBe("needs_login");
  });
});

describe("claude (stream-json)", () => {
  const mk = (h: ReturnType<typeof harness>, o: object = {}) => new ClaudeExecutor({ cmd: h.cmd, ...opts, ...o });

  test("happy path; MCP config is 0600 during the run and removed afterwards; packet via stdin", async () => {
    const h = harness("claude", "ok");
    const r = await mk(h).run(h.input, h.emit);
    expect(r).toEqual({ ok: true, summary: "task complete: ok" });
    const m = rec("mcp");
    expect(m.mode).toBe(0o600);
    expect(JSON.parse(m.body).mcpServers.narada.args.at(-1)).toMatch(/server\.ts$/);
    expect(fs.existsSync(m.path)).toBe(false);
    expect(fs.existsSync(path.dirname(m.path))).toBe(false);
    const argv: string[] = rec("env").argv;
    for (const f of ["-p", "--output-format", "stream-json", "--verbose", "--strict-mcp-config"]) expect(argv).toContain(f);
    expect(argv).not.toContain("--permission-mode");
    expect(argv).not.toContain("PACKET BODY");
    expect(rec("stdin").lines.join("")).toContain("PACKET BODY");
  });

  test("policy maps to permission-mode", async () => {
    let h = harness("claude", "ok");
    await mk(h, { policy: "allow-edits" }).run(h.input, h.emit);
    let argv: string[] = rec("env").argv;
    expect(argv[argv.indexOf("--permission-mode") + 1]).toBe("acceptEdits");
    fs.rmSync(outFile);
    h = harness("claude", "ok");
    await mk(h, { policy: "allow-all" }).run(h.input, h.emit);
    argv = rec("env").argv;
    expect(argv[argv.indexOf("--permission-mode") + 1]).toBe("bypassPermissions");
  });

  test("permission denials become needs_review and ok:false", async () => {
    const h = harness("claude", "permission");
    const r = await mk(h).run(h.input, h.emit);
    expect(r.ok).toBe(false);
    expect(r.summary).toMatch(/needs review.*Write/);
    expect(h.events.some((e) => e.type === "needs_review")).toBe(true);
  });

  test("abort mid-run kills the group and removes the config", async () => {
    const pidfile = path.join(tmp, "pids");
    const h = harness("claude", "hang", { NARADA_FAKE_PIDFILE: pidfile });
    const p = mk(h).run(h.input, h.emit);
    await Bun.sleep(700);
    h.ctrl.abort();
    expect(await p).toEqual({ ok: false, summary: "claude executor aborted" });
    await expectGone(pidfile);
    expect(fs.existsSync(rec("mcp").path)).toBe(false);
  });

  test("hung agent times out", async () => {
    const pidfile = path.join(tmp, "pids");
    const h = harness("claude", "hang", { NARADA_FAKE_PIDFILE: pidfile });
    const r = await mk(h, { timeoutMs: 600 }).run(h.input, h.emit);
    expect(r.summary).toBe("claude executor timed out");
    await expectGone(pidfile);
  });

  test("crash, missing result, and error result all report ok:false", async () => {
    for (const mode of ["crash", "noresult", "error"]) {
      fs.rmSync(outFile, { force: true });
      const h = harness("claude", mode);
      const r = await mk(h).run(h.input, h.emit);
      expect(r.ok).toBe(false);
      expect(r.summary.length).toBeLessThanOrEqual(300);
    }
  });

  test("malformed and oversized lines are skipped", async () => {
    const h = harness("claude", "malformed");
    expect((await mk(h).run(h.input, h.emit)).ok).toBe(true);
  });

  test("100 assistant messages yield at most a few progress events", async () => {
    const h = harness("claude", "many");
    await mk(h).run(h.input, h.emit);
    expect(h.events.filter((e) => e.type === "progress").length).toBeLessThanOrEqual(2);
    for (const e of h.events) expect(e.summary).not.toContain("SECRET-BODY");
  });

  test("child env has no secrets beyond the allowlist", async () => {
    process.env.SECRET_TOKEN = "s3cret";
    process.env.OPENAI_API_KEY = "oa";
    process.env.ANTHROPIC_API_KEY = "anth";
    const h = harness("claude", "ok");
    await mk(h).run(h.input, h.emit);
    const env = rec("env").env as Record<string, string>;
    expect(env.SECRET_TOKEN).toBeUndefined();
    expect(env.OPENAI_API_KEY).toBeUndefined();
    expect(env.ANTHROPIC_API_KEY).toBe("anth");
  });

  test("claude returns ok:false with reason needs_login when output contains 'Not logged in'", async () => {
    const fakeScript = path.join(tmp, "fake-claude-login.sh");
    fs.writeFileSync(
      fakeScript,
      `#!/bin/sh\necho '{"type":"result","subtype":"success","is_error":false,"result":"Not logged in · Please run /login"}'\nexit 0\n`,
      { mode: 0o755 },
    );
    const h = harness("claude", "ok");
    const r = await new ClaudeExecutor({ cmd: [fakeScript] }).run(h.input, h.emit);
    expect(r.ok).toBe(false);
    expect(r.reason).toBe("needs_login");
    expect(r.summary).toContain("Not logged in");
  });
});

describe("agy (stream-json)", () => {
  const mk = (h: ReturnType<typeof harness>, o: object = {}) => new AgyExecutor({ cmd: h.cmd, ...opts, ...o });

  test("deny -> plan mode; allow-edits -> accept-edits; no MCP flags; -p= avoids the greedy-flag bug", async () => {
    let h = harness("agy", "ok");
    expect(await mk(h).run(h.input, h.emit)).toEqual({ ok: true, summary: "task complete: ok" });
    let argv: string[] = rec("env").argv;
    expect(argv).toContain("-p=");
    expect(argv).not.toContain("-p");
    expect(argv[argv.indexOf("--mode") + 1]).toBe("plan");
    expect(argv).toContain("--input-format");
    expect(argv.join(" ")).not.toMatch(/mcp/);
    expect(argv).not.toContain("--dangerously-skip-permissions");
    expect(JSON.parse(rec("stdin").lines[0]).event).toBe("user");
    fs.rmSync(outFile);
    h = harness("agy", "ok");
    await mk(h, { policy: "allow-edits" }).run(h.input, h.emit);
    argv = rec("env").argv;
    expect(argv[argv.indexOf("--mode") + 1]).toBe("accept-edits");
    expect(JSON.parse(rec("stdin").lines[0]).message.content[0].text).toBe("PACKET BODY");
    fs.rmSync(outFile);
    h = harness("agy", "ok");
    await mk(h, { policy: "allow-all" }).run(h.input, h.emit);
    argv = rec("env").argv;
    expect(argv).toContain("--dangerously-skip-permissions");
  });

  test("denied_actions become needs_review and ok:false", async () => {
    const h = harness("agy", "permission");
    const r = await mk(h).run(h.input, h.emit);
    expect(r.ok).toBe(false);
    expect(r.summary).toMatch(/needs review.*WriteToFile/);
    expect(h.events.some((e) => e.type === "needs_review")).toBe(true);
  });

  test("100 step_updates yield at most a few progress events and never raw bodies", async () => {
    const h = harness("agy", "many");
    const r = await mk(h).run(h.input, h.emit);
    expect(r.ok).toBe(true);
    expect(h.events.filter((e) => e.type === "progress").length).toBeLessThanOrEqual(2);
    for (const e of h.events) expect(e.summary).not.toContain("SECRET-BODY");
  });

  test("abort and crash", async () => {
    const pidfile = path.join(tmp, "pids");
    let h = harness("agy", "hang", { NARADA_FAKE_PIDFILE: pidfile });
    const p = mk(h).run(h.input, h.emit);
    await Bun.sleep(700);
    h.ctrl.abort();
    expect((await p).summary).toBe("agy executor aborted");
    await expectGone(pidfile);
    h = harness("agy", "crash");
    expect((await mk(h).run(h.input, h.emit)).ok).toBe(false);
  });

  test("agy returns ok:false with reason needs_login when output contains 'Not logged in'", async () => {
    const fakeScript = path.join(tmp, "fake-agy-login.sh");
    fs.writeFileSync(
      fakeScript,
      `#!/bin/sh\necho '{"event":"result","result":{"status":"SUCCESS","response":"Not logged in · Please run login"}}'\nexit 0\n`,
      { mode: 0o755 },
    );
    const h = harness("agy", "ok");
    const r = await new AgyExecutor({ cmd: [fakeScript] }).run(h.input, h.emit);
    expect(r.ok).toBe(false);
    expect(r.reason).toBe("needs_login");
    expect(r.summary).toContain("Not logged in");
  });
});

describe("codex (exec --json)", () => {
  const mk = (h: ReturnType<typeof harness>, o: object = {}) => new CodexExecutor({ cmd: h.cmd, ...opts, ...o });

  test("maps policy to sandbox, injects Narada MCP per run, prompt + claim on stdin", async () => {
    let h = harness("codex", "ok");
    expect(await mk(h, { policy: "deny" }).run(h.input, h.emit)).toEqual({ ok: true, summary: "task complete: ok" });
    const argv: string[] = rec("env").argv;
    expect(argv.slice(0, 3)).toEqual(["exec", "--json", "--ephemeral"]);
    expect(argv[argv.indexOf("--sandbox") + 1]).toBe("read-only");
    expect(argv.at(-1)).toBe("-");
    expect(argv.some((a) => a.startsWith("mcp_servers.narada.command="))).toBe(true);
    expect(argv.find((a) => a.startsWith("mcp_servers.narada.env="))).toContain("NARADA_CLAIM_ID");
    const stdin = rec("stdin").lines.join("\n");
    expect(stdin).toContain("PACKET BODY");
    expect(stdin).toContain("claim-123");
    expect(h.events.map((e) => e.summary)).toContain("edited 1 file");

    fs.rmSync(outFile, { force: true });
    h = harness("codex", "ok");
    await mk(h, { policy: "allow-edits" }).run(h.input, h.emit);
    const argv2: string[] = rec("env").argv;
    expect(argv2[argv2.indexOf("--sandbox") + 1]).toBe("workspace-write");
  });

  test("replays a real codex turn.failed stream as needs_upgrade", async () => {
    const h = harness("codex", "replay", { NARADA_FAKE_REPLAY: path.join(import.meta.dir, "fixtures", "codex-turn-failed-upgrade.jsonl") });
    const r = await mk(h).run(h.input, h.emit);
    expect(r.ok).toBe(false);
    expect(r.reason).toBe("needs_upgrade");
    expect(r.summary).toContain("requires a newer version of Codex");
  });

  test("replays a real successful codex run (B-08): the final message is the summary", async () => {
    const h = harness("codex", "replay", {
      NARADA_FAKE_REPLAY: path.join(import.meta.dir, "fixtures", "codex-live-turn-completed.jsonl"),
      NARADA_FAKE_EXIT: "0",
    });
    const r = await mk(h).run(h.input, h.emit);
    expect(r.ok).toBe(true);
    expect(r.summary).toContain("Added `farewell(name)`");
    expect(r.summary).not.toContain("I’ll update");
    // An instant replay collapses rate-limited progress into one event.
    expect(h.events).toHaveLength(1);
    expect(JSON.stringify(h.events)).not.toContain("redacted");
  });

  test("auth failure is needs_login; a stream with no turn.completed is a failure", async () => {
    let h = harness("codex", "login");
    let r = await mk(h).run(h.input, h.emit);
    expect(r.reason).toBe("needs_login");
    h = harness("codex", "noresult");
    r = await mk(h).run(h.input, h.emit);
    expect(r).toEqual({ ok: false, summary: "codex executor failed: no turn.completed event in stream" });
  });

  test("progress is rate-limited and never leaks message bodies", async () => {
    const h = harness("codex", "many");
    expect((await mk(h).run(h.input, h.emit)).ok).toBe(true);
    expect(h.events.length).toBeLessThan(10);
    expect(JSON.stringify(h.events)).not.toContain("SECRET-BODY");
  });

  test("abort kills the process", async () => {
    const h = harness("codex", "hang");
    const p = mk(h).run(h.input, h.emit);
    setTimeout(() => h.ctrl.abort(), 300);
    expect(await p).toEqual({ ok: false, summary: "codex executor aborted" });
  });

  test("unwraps nested JSON API errors", () => {
    expect(codexErrorMessage('{"type":"error","error":{"message":"inner"}}')).toBe("inner");
    expect(codexErrorMessage("plain")).toBe("plain");
  });
});

describe("binary resolution", () => {
  test("missing binary lists what was searched instead of crashing", async () => {
    expect(() => resolveBinary("definitely-not-a-real-cli-xyz")).toThrow(BinaryNotFoundError);
    const saved = process.env.PATH;
    const savedHome = process.env.HOME;
    process.env.PATH = tmp;
    process.env.HOME = tmp;
    try {
      const h = harness("acp", "ok");
      const r = await new GrokAcpExecutor().run(h.input, h.emit);
      expect(r.ok).toBe(false);
      expect(r.summary).toContain("Searched");
      expect(r.summary).toContain(tmp);
    } finally {
      process.env.PATH = saved;
      process.env.HOME = savedHome;
    }
  });
});
