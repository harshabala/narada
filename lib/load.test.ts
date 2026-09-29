import { expect, test } from "bun:test";
import { ROOT, makeSandbox } from "./harden-testutil.ts";

// Reduced budget of scripts/load.ts (full run: 100 ev/s x 10 s x 5 procs + 5 claimers/s). Same assertions, same p99 bar.
test("load: no lost events, no 5xx, no double-claim, p99 < 250 ms, SSE delivers", () => {
  const sb = makeSandbox();
  const r = Bun.spawnSync(["bun", "scripts/load.ts", "--seconds", "3", "--rate", "45", "--procs", "3", "--claimers", "5", "--port", "4637"], {
    cwd: ROOT,
    env: sb.env,
    timeout: 60_000,
  });
  const out = r.stdout.toString().trim().split("\n").pop()!;
  const report = JSON.parse(out);
  expect(report.failures, out).toEqual([]);
  expect(r.exitCode).toBe(0);
  expect(report.events_lost).toBe(0);
  expect(report.events_stored).toBe(report.events_expected);
  expect(report.http_5xx).toBe(0);
  expect(report.double_claims_client + report.claim_alternation_breaks_server).toBe(0);
  expect(report.claims_won).toBe(3);
  expect(report.latency_ms.p99).toBeLessThan(250);
  expect(report.sse_store_events_received).toBeGreaterThanOrEqual(report.events_stored);
}, 90_000);
