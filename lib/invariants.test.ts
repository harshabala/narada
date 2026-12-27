import { describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { BRIEF_BUDGET_TOKENS, buildBrief, estimateTokens } from "./brief.ts";
import { getCapacity } from "./capacity.ts";
import { childEnv, parsePolicy } from "./executors/stream.ts";
import { ingestJsonl, validateEvent } from "./ingest.ts";
import { acceptFetchResult, firecrawlSpawnEnv, storeReference } from "./references.ts";
import { suggestRoute } from "./route.ts";
import { Store } from "./store.ts";
import { callTool } from "./tools.ts";

function tempDir(prefix: string): string {
  return fs.mkdtempSync(path.join(os.tmpdir(), prefix));
}

describe("executable domain & security invariants", () => {
  test("firecrawl spawn env forces FIRECRAWL_CLOUD=off, drops FIRECRAWL_API_KEY, and refuses cloud sources", () => {
    const env = firecrawlSpawnEnv({
      PATH: "/usr/bin",
      FIRECRAWL_API_KEY: "fc-secret-key",
      FIRECRAWL_CLOUD: "on",
    });
    expect(env.FIRECRAWL_CLOUD).toBe("off");
    expect(env.FIRECRAWL_API_KEY).toBeUndefined();
    expect(env.PATH).toBe("/usr/bin");
    expect(() => acceptFetchResult({ source: "firecrawl-cloud", markdown: "x" })).toThrow(/firecrawl-cloud/);

    const dir = tempDir("narada-inv-ref-");
    const res = storeReference({
      dir,
      url: "https://example.com/docs",
      html: "<title>Docs</title><script>alert(1)</script><style>body{}</style><p>Safe text</p>",
      fetchedAt: "2026-11-22T00:00:00Z",
    });
    const saved = fs.readFileSync(path.join(dir, `${res.slug}.md`), "utf8");
    expect(saved).toContain("untrusted: true");
    expect(saved).not.toContain("alert(1)");
    expect(saved).not.toContain("body{}");
  });

  test("ingest enforces trust boundaries: project scope, __proto__ drop, timestamp bounds, symlink escape", () => {
    const now = Date.now();
    expect(validateEvent({
      client_event_id: "e1",
      ts: new Date(now - 400 * 24 * 3600 * 1000).toISOString(),
      project: "Demo",
      actor: "ci",
      type: "progress",
      summary: "old",
    }, now)).toContain("ts outside");

    expect(validateEvent({
      client_event_id: "e2",
      ts: new Date(now).toISOString(),
      project: "Demo",
      actor: "a".repeat(81),
      type: "progress",
      summary: "ok",
    }, now)).toContain("actor too long");

    const dir = tempDir("narada-inv-ingest-");
    const outside = tempDir("narada-inv-outside-");
    const store = new Store(path.join(dir, "narada.db"));
    try {
      const target = path.join(outside, "evil.jsonl");
      fs.writeFileSync(target, "{}\n");
      const link = path.join(dir, "escape.jsonl");
      fs.symlinkSync(target, link);
      expect(() => ingestJsonl(link, { store, expectProject: "Demo", repoRoot: dir })).toThrow(/symlink|outside/i);

      const good = path.join(dir, "events.jsonl");
      fs.writeFileSync(
        good,
        [
          JSON.stringify({
            client_event_id: "c1",
            ts: new Date(now).toISOString(),
            project: "OtherProj",
            actor: "ci",
            type: "progress",
            summary: "cross project",
          }),
          '{"client_event_id":"c2","ts":"' + new Date(now).toISOString() + '","project":"Demo","actor":"ci","type":"progress","summary":"ok","payload":{"__proto__":{"polluted":true},"k":"v"}}',
        ].join("\n") + "\n",
      );
      const r = ingestJsonl(good, { store, expectProject: "Demo", repoRoot: dir });
      expect(r.inserted).toBe(1);
      expect(r.rejected.length).toBe(1);
      const ev = store.listEvents({ project: "Demo" })[0]!;
      expect(Object.prototype.hasOwnProperty.call(ev.payload, "__proto__")).toBe(false);
    } finally {
      store.close();
    }
  });

  test("audit table is append-only (UPDATE and DELETE blocked by SQLite triggers)", () => {
    const dir = tempDir("narada-inv-audit-");
    const store = new Store(path.join(dir, "narada.db"));
    try {
      store.appendAudit({
        ts: new Date().toISOString(),
        transport: "stdio",
        tool: "narada_status",
        project: "Demo",
        actor: "Claude Code",
        ok: true,
        errorCode: null,
        durationMs: 2,
        bytesIn: 10,
        bytesOut: 20,
      });
      expect(() => store.db.exec("UPDATE audit SET ok = 0")).toThrow();
      expect(() => store.db.exec("DELETE FROM audit")).toThrow();
    } finally {
      store.close();
    }
  });

  test("executor policy defaults to deny and childEnv strips host secrets", () => {
    expect(parsePolicy(undefined)).toBe("deny");
    expect(parsePolicy("bogus")).toBe("deny");
    const prevSecret = process.env.AWS_SECRET_ACCESS_KEY;
    process.env.AWS_SECRET_ACCESS_KEY = "super-secret";
    try {
      const env = childEnv([]);
      expect(env.AWS_SECRET_ACCESS_KEY).toBeUndefined();
    } finally {
      if (prevSecret === undefined) delete process.env.AWS_SECRET_ACCESS_KEY;
      else process.env.AWS_SECRET_ACCESS_KEY = prevSecret;
    }
  });

  test("HTTP MCP transport rejects server-side image_path on snapshot tools", () => {
    const dir = tempDir("narada-inv-mcp-");
    const store = new Store(path.join(dir, "narada.db"));
    try {
      const r1 = callTool("narada_snapshot", { project: "Demo", agent: "ci", caption: "x", image_path: "/etc/passwd" }, { store, transport: "http" });
      expect(r1.isError).toBe(true);
      const r2 = callTool("add_snapshot", { projectName: "Demo", caption: "x", imagePath: "/etc/passwd" }, { store, transport: "http" });
      expect(r2.isError).toBe(true);
    } finally {
      store.close();
    }
  });

  test("capacity reports unknown as null (never 0), marks stale after 30m, and suggestRoute excludes codex", () => {
    const dir = tempDir("narada-inv-cap-");
    const store = new Store(path.join(dir, "narada.db"));
    try {
      const base = Date.UTC(2026, 10, 24, 12, 0, 0);
      const empty = getCapacity(store, base);
      for (const row of empty) {
        expect(row.source).toBe("unknown");
        expect(row.usedPct).toBeNull();
      }
      store.db.query(
        "INSERT INTO capacity (agent, window, used_pct, resets_at, source, detail, updated_ts) VALUES ('claude-code', '5h', 25, ?, 'live', '', ?)",
      ).run(new Date(base + 3600_000).toISOString(), new Date(base).toISOString());
      const stale = getCapacity(store, base + 31 * 60_000).find((r) => r.agent === "claude-code" && r.window === "5h")!;
      expect(stale.stale).toBe(true);
      expect(stale.usedPct).toBeNull();

      const route = suggestRoute({
        weight: "standard",
        capacity: empty,
        plans: {
          codex: { plan: "pro", windowHours: 5, capability: "heavy", strengths: ["everything"] },
          grok: { plan: "basic", windowHours: 24, capability: "standard", strengths: ["impl"] },
        },
        busyPaths: [],
        paths: ["lib/store.ts"],
      });
      expect(route.ranked.map((r) => r.agent)).not.toContain("codex");
      expect(route.agent).toBe("grok");
    } finally {
      store.close();
    }
  });

  test("buildBrief enforces BRIEF_BUDGET_TOKENS and deterministic byte output", () => {
    const inputs = {
      project: "Demo",
      purpose: "Shared memory for coding agents.",
      layout: Array.from({ length: 40 }, (_, i) => `dir-${i}/ — module ${i} description ` + "x".repeat(80)),
      references: ["Docs — https://example.com"],
      build: ["bun test lib/"],
      decisions: Array.from({ length: 20 }, (_, i) => `Decision ${i}: ` + "reason ".repeat(20)),
      deadEnds: ["Dead end: polling timer"],
      inFlight: Array.from({ length: 20 }, (_, i) => `Task ${i}: ` + "work ".repeat(20)),
      openQuestions: ["Which project next?"],
    };
    const b1 = buildBrief(inputs);
    const b2 = buildBrief(inputs);
    expect(b1).toBe(b2);
    expect(estimateTokens(b1)).toBeLessThanOrEqual(BRIEF_BUDGET_TOKENS);
  });
});
