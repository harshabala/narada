import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import { spawn } from "node:child_process";
import * as fs from "node:fs";
import * as path from "node:path";
import { ROOT, makeSandbox, mcpCall, readToken, startBridge } from "./harden-testutil.ts";
import { rotateToken } from "./rotate.ts";
import { TokenVerifier, getBridgeToken, prevTokenPath, tokenPath } from "./security.ts";

let saved: string | undefined;
let home = "";
beforeEach(() => {
  saved = process.env.NARADA_HOME;
  home = fs.mkdtempSync(path.join(require("node:os").tmpdir(), "narada-rot-"));
  process.env.NARADA_HOME = home;
});
afterEach(() => {
  if (saved === undefined) delete process.env.NARADA_HOME;
  else process.env.NARADA_HOME = saved;
});

const mode = (f: string) => fs.statSync(f).mode & 0o777;

describe("rotation", () => {
  test("writes a 64-hex token with 0600 and records the previous one with an expiry", () => {
    const first = getBridgeToken();
    const r = rotateToken();
    expect(r.token).toMatch(/^[0-9a-f]{64}$/);
    expect(r.token).not.toBe(first);
    expect(fs.readFileSync(tokenPath(), "utf-8").trim()).toBe(r.token);
    expect(mode(tokenPath())).toBe(0o600);
    expect(mode(prevTokenPath())).toBe(0o600);
    const prev = JSON.parse(fs.readFileSync(prevTokenPath(), "utf-8"));
    expect(prev.token).toBe(first);
    expect(prev.expires_at).toBeGreaterThan(Date.now() + 100_000);
  });

  test("old token works during grace and fails after; new works immediately", () => {
    let now = 1_000_000;
    const clock = () => now;
    const old = getBridgeToken();
    const v = new TokenVerifier(undefined, clock);
    expect(v.verify(old)).toBe(true);
    const r = rotateToken({ now: clock });
    // same instant as construction: must not depend on the once-per-second throttle
    expect(v.verify(r.token)).toBe(true);
    expect(v.verify(old)).toBe(true);
    now += 119_000;
    expect(v.verify(old)).toBe(true);
    now += 2_000;
    expect(v.verify(old)).toBe(false);
    expect(v.verify(r.token)).toBe(true);
    expect(v.verify("x".repeat(64))).toBe(false);
  });

  test("a rotation with --grace 0 invalidates the old token at once", () => {
    const old = getBridgeToken();
    const v = new TokenVerifier();
    const r = rotateToken({ graceMs: 0 });
    expect(fs.existsSync(prevTokenPath())).toBe(false);
    expect(v.verify(r.token)).toBe(true);
    expect(v.verify(old)).toBe(false);
  });

  test("a hostile or short token file is rejected, never adopted, and never silently replaced", () => {
    fs.mkdirSync(home, { recursive: true });
    fs.writeFileSync(tokenPath(), "short\n", { mode: 0o600 });
    expect(() => getBridgeToken()).toThrow(/invalid/);
    expect(fs.readFileSync(tokenPath(), "utf-8")).toBe("short\n");
    fs.writeFileSync(tokenPath(), `${"a".repeat(40)}\nextra line with spaces\n`);
    expect(() => getBridgeToken()).toThrow(/invalid/);

    // a running verifier keeps its last good token when the file turns hostile
    fs.rmSync(tokenPath());
    const good = getBridgeToken();
    const v = new TokenVerifier();
    fs.writeFileSync(tokenPath(), "weak");
    expect(v.verify("weak")).toBe(false);
    expect(v.verify(good)).toBe(true);

    // an unusable token.prev is ignored
    fs.writeFileSync(prevTokenPath(), JSON.stringify({ token: "weak", expires_at: Date.now() + 1e6 }));
    const v2 = new TokenVerifier(good);
    expect(v2.verify("weak")).toBe(false);

    // explicit rotation is the recovery path and leaves no grace token for a weak file
    rotateToken();
    expect(getBridgeToken()).toMatch(/^[0-9a-f]{64}$/);
  });

  test("the file is created only when absent", () => {
    expect(fs.existsSync(tokenPath())).toBe(false);
    const t = getBridgeToken();
    expect(t).toMatch(/^[0-9a-f]{64}$/);
    expect(getBridgeToken()).toBe(t);
    expect(mode(tokenPath())).toBe(0o600);
  });

  test("concurrent rotations from separate processes leave a valid, private token and grace file", async () => {
    const sb = makeSandbox();
    process.env.NARADA_HOME = sb.home;
    getBridgeToken();
    const runs = Array.from({ length: 8 }, () => {
      const p = spawn("bun", ["cli.ts", "token", "rotate"], { cwd: ROOT, env: sb.env, stdio: ["ignore", "pipe", "pipe"] });
      let out = "";
      p.stdout!.on("data", (d) => (out += d));
      p.stderr!.on("data", (d) => (out += d));
      return new Promise<{ code: number | null; out: string }>((r) => p.once("exit", (code) => r({ code, out })));
    });
    const results = await Promise.all(runs);
    for (const r of results) expect(r.code, r.out).toBe(0);
    const tok = fs.readFileSync(tokenPath(), "utf-8").trim();
    expect(tok).toMatch(/^[0-9a-f]{64}$/);
    const prev = JSON.parse(fs.readFileSync(prevTokenPath(), "utf-8"));
    expect(prev.token).toMatch(/^[0-9a-f]{64}$/);
    expect(prev.token).not.toBe(tok);
    expect(mode(tokenPath())).toBe(0o600);
    expect(mode(prevTokenPath())).toBe(0o600);
    expect(fs.readdirSync(sb.home).filter((f) => f.endsWith(".tmp") || f.endsWith(".lock"))).toEqual([]);
    for (const r of results) expect(r.out).not.toContain(tok);
  });
});

describe("token CLI", () => {
  test("show prints the path only; --reveal prints the token", () => {
    const sb = makeSandbox();
    process.env.NARADA_HOME = sb.home;
    const tok = getBridgeToken();
    const run = (...a: string[]) => Bun.spawnSync(["bun", "cli.ts", "token", ...a], { cwd: ROOT, env: sb.env });
    const plain = run("show").stdout.toString();
    expect(plain).toContain(path.join(sb.home, "token"));
    expect(plain).not.toContain(tok);
    expect(run("show", "--reveal").stdout.toString()).toContain(tok);
    const rot = run("rotate");
    expect(rot.exitCode).toBe(0);
    expect(rot.stdout.toString()).not.toMatch(/[0-9a-f]{64}/);
  });
});

describe("running bridge picks up rotation without restart", () => {
  test("old token valid in grace then rejected; new token valid at once", async () => {
    const sb = makeSandbox();
    process.env.NARADA_HOME = sb.home;
    getBridgeToken();
    const bridge = await startBridge(sb, 4632);
    try {
      const old = readToken(sb);
      const get = (t: string) => fetch(`${bridge.base}/api/attention`, { headers: { Authorization: `Bearer ${t}` } });
      expect((await get(old)).status).toBe(200);
      const rot = Bun.spawnSync(["bun", "cli.ts", "token", "rotate", "--grace", "2"], { cwd: ROOT, env: sb.env });
      expect(rot.exitCode).toBe(0);
      const fresh = readToken(sb);
      expect(fresh).not.toBe(old);
      expect((await get(fresh)).status).toBe(200);
      expect((await get(old)).status).toBe(200);
      expect((await mcpCall(bridge.base, old, "narada_status", { project: "x", agent: "PM" })).status).toBe(200);
      await Bun.sleep(2300);
      const res = await get(old);
      expect(res.status).toBe(401);
      expect((await get(fresh)).status).toBe(200);
    } finally {
      await bridge.stop();
    }
  });
});
