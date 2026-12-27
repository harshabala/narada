import { expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { capacityRequest, claudeStatuslineDetail, getCapacity, recordClaudeStatus } from "./capacity.ts";
import { Store } from "./store.ts";

function store(): Store {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-cap-"));
  return new Store(path.join(dir, "n.db"));
}

test("a Claude reading is live until it is older than 30 minutes", () => {
  const db = store();
  const now = Date.parse("2026-11-24T12:00:00Z");
  recordClaudeStatus(db, {
    rate_limits: {
      five_hour: { used_percentage: 42, resets_at: now / 1000 + 3600 },
      seven_day: { used_percentage: 10, resets_at: now / 1000 + 86400 },
    },
  }, now);
  const fresh = getCapacity(db, now);
  const five = fresh.find((row) => row.agent === "claude-code" && row.window === "5h");
  expect(five?.source).toBe("live");
  expect(five?.usedPct).toBe(42);
  expect(five?.stale).toBe(false);

  const later = getCapacity(db, now + 31 * 60 * 1000);
  expect(later.find((row) => row.agent === "claude-code" && row.window === "5h")?.stale).toBe(true);
  expect(later.find((row) => row.agent === "claude-code" && row.window === "5h")?.usedPct).toBeNull();
  db.close();
});

test("missing readings stay unknown and are never zero", () => {
  const db = store();
  recordClaudeStatus(db, {}, Date.parse("2026-11-24T12:00:00Z"));
  const rows = getCapacity(db, Date.parse("2026-11-24T12:00:00Z"));
  expect([...new Set(rows.map((row) => row.agent))].sort()).toEqual(["antigravity", "claude-code", "grok"]);
  expect(rows.filter((row) => row.agent === "claude-code").map((row) => row.window).sort()).toEqual(["5h", "7d"]);
  expect(rows.every((row) => row.source === "unknown" && row.usedPct === null)).toBe(true);
  expect(rows.every((row) => row.note === "No reading yet")).toBe(true);
  db.close();
});

test("a capacity post records the reading and rejects an oversize body", () => {
  const db = store();
  const now = Date.parse("2026-11-24T12:00:00Z");
  const tooBig = capacityRequest(db, "x".repeat(64 * 1024 + 1), now);
  expect(tooBig.status).toBe(413);
  const ok = capacityRequest(db, JSON.stringify({
    rate_limits: { five_hour: { used_percentage: 42, resets_at: now / 1000 + 3600 } },
  }), now);
  expect(ok.status).toBe(200);
  expect(getCapacity(db, now).find((row) => row.window === "5h")?.usedPct).toBe(42);
  const missing = claudeStatuslineDetail(null, "/repo/scripts/narada-statusline.ts");
  expect(missing.ok).toBe(false);
  expect(missing.detail).toContain("statusLine");
  expect(missing.detail).toContain("narada-statusline.ts");
  const noClaude = claudeStatuslineDetail(null, "/repo/scripts/narada-statusline.ts", false);
  expect(noClaude.ok).toBe(true);
  expect(noClaude.detail).toContain("not set up");
  const emptySettings = claudeStatuslineDetail("{}", "/repo/scripts/narada-statusline.ts", false);
  expect(emptySettings.ok).toBe(false);
  db.close();
});
