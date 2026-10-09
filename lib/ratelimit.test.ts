import { afterAll, describe, expect, test } from "bun:test";
import { RateLimiter, rateLimitConfig, tokenFingerprint } from "./security.ts";
import { makeSandbox, mcpCall, readToken, startBridge } from "./harden-testutil.ts";
import { rotateToken } from "./rotate.ts";

describe("RateLimiter", () => {
  test("allows up to the limit inside the window, then reports Retry-After", () => {
    let t = 0;
    const rl = new RateLimiter(60_000, () => t);
    for (let i = 0; i < 5; i++) expect(rl.check("k", 5)).toBe(0);
    expect(rl.check("k", 5)).toBe(60);
    t = 30_000;
    expect(rl.check("k", 5)).toBe(30);
    t = 60_001;
    expect(rl.check("k", 5)).toBe(0); // first hit slid out
    expect(rl.check("k", 5)).toBe(0);
  });

  test("keys are independent and rejected calls are not counted", () => {
    let t = 0;
    const rl = new RateLimiter(1000, () => t);
    expect(rl.check("a", 1)).toBe(0);
    expect(rl.check("a", 1)).toBeGreaterThan(0);
    expect(rl.check("a", 1)).toBeGreaterThan(0);
    expect(rl.check("b", 1)).toBe(0);
    t = 1001;
    expect(rl.check("a", 1)).toBe(0);
  });

  test("fingerprint is a short sha256 prefix, not the token", () => {
    const t = "ab".repeat(32);
    const fp = tokenFingerprint(t);
    expect(fp).toMatch(/^[0-9a-f]{12}$/);
    expect(t).not.toContain(fp);
  });

  test("config defaults to 600/120 per minute and flags invalid env values", () => {
    expect(rateLimitConfig({})).toEqual({ read: 600, write: 120, windowMs: 60_000, problems: [] });
    const c = rateLimitConfig({ NARADA_RATE_READ: "50", NARADA_RATE_WRITE: "abc", NARADA_RATE_WINDOW_MS: "-1" });
    expect(c.read).toBe(50);
    expect(c.write).toBe(120);
    expect(c.windowMs).toBe(60_000);
    expect(c.problems.length).toBe(2);
  });
});

const savedHome = process.env.NARADA_HOME;
afterAll(() => {
  if (savedHome === undefined) delete process.env.NARADA_HOME;
  else process.env.NARADA_HOME = savedHome;
});

describe("bridge rate limiting", () => {
  test("429 with Retry-After per token; reads and writes have separate budgets; anonymous floods are capped", async () => {
    const sb = makeSandbox();
    require("node:fs").mkdirSync(sb.home, { recursive: true });
    process.env.NARADA_HOME = sb.home;
    const bridge = await startBridge(sb, 4634, { NARADA_RATE_READ: "6", NARADA_RATE_WRITE: "3", NARADA_RATE_WINDOW_MS: "4000" });
    try {
      const tok = readToken(sb);
      const get = (t: string) => fetch(`${bridge.base}/api/attention`, { headers: { Authorization: `Bearer ${t}` } });
      const write = (t: string, i: number) => mcpCall(bridge.base, t, "narada_create_task", { project: "rl", agent: "PM", title: `t${i}` }, i);

      const w = [];
      for (let i = 0; i < 5; i++) w.push((await write(tok, i)).status);
      expect(w).toEqual([200, 200, 200, 429, 429]);
      const limited = await write(tok, 9);
      expect(limited.headers.get("retry-after")).toMatch(/^[1-4]$/);
      expect(((await limited.json()) as any).error).toBe("rate_limited");

      // reads have their own budget and are unaffected by the exhausted write budget
      const r = [];
      for (let i = 0; i < 8; i++) r.push((await get(tok)).status);
      expect(r).toEqual([200, 200, 200, 200, 200, 200, 429, 429]);

      // a different token (rotation) has its own budget
      const fresh = rotateToken().token;
      expect((await get(fresh)).status).toBe(200);
      expect((await write(fresh, 20)).status).toBe(200);

      // health probes are never limited
      for (let i = 0; i < 10; i++) expect((await fetch(`${bridge.base}/health`)).status).toBe(200);

      // failed auth is capped too, so it cannot be used to flood the audit log
      const codes = new Set<number>();
      for (let i = 0; i < 12; i++) codes.add((await fetch(`${bridge.base}/api/attention`)).status);
      expect(codes.has(401)).toBe(true);
      expect(codes.has(429)).toBe(true);

      await Bun.sleep(4200);
      expect((await get(tok)).status).toBe(200);
    } finally {
      await bridge.stop();
    }
  }, { timeout: 20_000 });
});
