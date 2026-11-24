import { expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { getCapacity } from "./capacity.ts";
import { readPlans, refreshEstimates } from "./plans.ts";
import { Store } from "./store.ts";

test("a plans file parses and a missing allowance stays unknown", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-plans-"));
  const file = path.join(dir, "plans.toml");
  fs.writeFileSync(file, `
[grok]
plan = "basic"
windowHours = 24
allowanceTokens = 1000000
capability = "standard"
strengths = ["implementation"]
`);
  expect(readPlans(file).grok?.allowanceTokens).toBe(1_000_000);
  expect(readPlans(path.join(dir, "missing.toml"))).toEqual({});
  fs.writeFileSync(path.join(dir, "bad.toml"), "this is not toml [");
  expect(readPlans(path.join(dir, "bad.toml"))).toEqual({});
});

test("usage inside the window becomes an estimate and no allowance stays unknown", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-est-"));
  const db = new Store(path.join(dir, "n.db"));
  const now = Date.parse("2026-11-24T12:00:00Z");
  refreshEstimates(db, {
    grok: { plan: "basic", windowHours: 24, allowanceTokens: 1_000_000, capability: "standard", strengths: [] },
    antigravity: { plan: "free", windowHours: 24, capability: "standard", strengths: [] },
  }, [{ agent: "grok", startedAt: new Date(now - 60_000).toISOString(), usage: { total: 250_000 } }], now);
  const rows = getCapacity(db, now);
  const grok = rows.find((row) => row.agent === "grok");
  expect(grok?.source).toBe("estimated");
  expect(grok?.usedPct).toBe(25);
  expect(rows.find((row) => row.agent === "antigravity")?.note).toBe("Add your plan to ~/.narada/plans.toml");
  db.close();
});
