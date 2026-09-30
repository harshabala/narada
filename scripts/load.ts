#!/usr/bin/env bun
/**
 * Load test against an isolated bridge (own NARADA_HOME, own vault, own port; never ~/.narada or :4040).
 *   bun scripts/load.ts [--seconds 10] [--rate 100] [--procs 5] [--claimers 5] [--port 4631] [--p99 250]
 * rate = total events/second across all procs. Exit code 1 if any assertion fails; the last stdout line is a JSON report.
 */
import { Database } from "bun:sqlite";
import { spawn } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

const ROOT = path.resolve(import.meta.dir, "..");
const args = process.argv.slice(2);
const opt = (name: string, def: number): number => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? Number(args[i + 1]) : def;
};
const PROJECT = "load-test";

function percentile(sorted: number[], p: number): number {
  if (!sorted.length) return 0;
  return sorted[Math.min(sorted.length - 1, Math.ceil((p / 100) * sorted.length) - 1)]!;
}

async function rpc(base: string, token: string, name: string, toolArgs: Record<string, unknown>, id: number) {
  const t0 = performance.now();
  const res = await fetch(`${base}/mcp`, {
    method: "POST",
    headers: { "Content-Type": "application/json", Accept: "application/json, text/event-stream", Authorization: `Bearer ${token}` },
    body: JSON.stringify({ jsonrpc: "2.0", id, method: "tools/call", params: { name, arguments: toolArgs } }),
  });
  const body: any = await res.json().catch(() => null);
  return { status: res.status, ms: performance.now() - t0, result: body?.result as { isError?: boolean; structuredContent?: any } | undefined };
}

// ---------------------------------------------------------------- worker
async function worker() {
  const [i, perProc, seconds, port, token] = [opt("worker", 0), opt("per-proc", 20), opt("seconds", 10), opt("port", 4631), process.env.LOAD_TOKEN!];
  const base = `http://127.0.0.1:${port}`;
  const total = perProc * seconds;
  const gap = 1000 / perProc;
  const start = performance.now();
  const jobs: Promise<void>[] = [];
  const out = { sent: 0, ok: 0, errors: 0, fivexx: 0, latencies: [] as number[], ids: [] as number[] };
  for (let n = 0; n < total; n++) {
    const wait = start + n * gap - performance.now();
    if (wait > 1) await Bun.sleep(wait);
    out.sent++;
    jobs.push(
      rpc(base, token, "narada_post_event", { project: PROJECT, agent: `Load-${i}`, type: "progress", summary: `load ${i}-${n}`, client_event_id: `w${i}-${n}` }, n + 1)
        .then((r) => {
          out.latencies.push(r.ms);
          if (r.status >= 500) out.fivexx++;
          if (r.status === 200 && r.result && !r.result.isError) {
            out.ok++;
            out.ids.push(r.result.structuredContent.event_id);
          } else out.errors++;
        })
        .catch(() => void out.errors++),
    );
  }
  await Promise.all(jobs);
  console.log(JSON.stringify(out));
}

// ---------------------------------------------------------------- main
async function main() {
  const seconds = opt("seconds", 10);
  const rate = opt("rate", 100);
  const procs = opt("procs", 5);
  const claimers = opt("claimers", 5);
  const port = opt("port", 4631);
  const p99Bar = opt("p99", 250);
  const perProc = Math.round(rate / procs);

  const home = process.env.NARADA_HOME || fs.mkdtempSync(path.join(os.tmpdir(), "narada-load-home-"));
  if (path.resolve(home) === path.join(os.homedir(), ".narada") || port === 4040) throw new Error("refusing to run against the real ~/.narada or port 4040");
  const vault = process.env.NARADA_EXPORT_DIR || process.env.OBSIDIAN_VAULT_PATH || fs.mkdtempSync(path.join(os.tmpdir(), "narada-load-vault-"));
  const env = { ...process.env, NARADA_HOME: home, NARADA_EXPORT_DIR: vault, NARADA_SKIP_VAULT_GIT: "1", PORT: String(port), NARADA_RATE_READ: "1000000", NARADA_RATE_WRITE: "1000000" } as Record<string, string>;
  delete env.NARADA_DB_PATH;

  const bridge = spawn("bun", ["run", "http-server.ts"], { cwd: ROOT, env, stdio: "ignore" });
  const base = `http://127.0.0.1:${port}`;
  const failures: string[] = [];
  const stop = async () => {
    if (bridge.exitCode !== null) return;
    const done = new Promise<void>((r) => bridge.once("exit", () => r()));
    bridge.kill();
    await done;
  };
  try {
    for (let k = 0; ; k++) {
      try {
        if ((await fetch(`${base}/health`)).ok) break;
      } catch {}
      if (k > 200) throw new Error("bridge did not start");
      await Bun.sleep(50);
    }
    const token = fs.readFileSync(path.join(home, "token"), "utf-8").trim();
    const auth = { Authorization: `Bearer ${token}` };

    // SSE listener
    const sseIds = new Set<number>();
    const sseAbort = new AbortController();
    const sseRes = await fetch(`${base}/api/events`, { headers: auth, signal: sseAbort.signal });
    void (async () => {
      const reader = sseRes.body!.getReader();
      const dec = new TextDecoder();
      let buf = "";
      try {
        for (;;) {
          const { value, done } = await reader.read();
          if (done) return;
          buf += dec.decode(value, { stream: true });
          let idx: number;
          while ((idx = buf.indexOf("\n\n")) >= 0) {
            const block = buf.slice(0, idx);
            buf = buf.slice(idx + 2);
            if (!block.startsWith("event: store_event")) continue;
            const data = /data: (.*)/.exec(block)?.[1];
            if (data) sseIds.add(JSON.parse(data).id);
          }
        }
      } catch {}
    })();

    // task pool for the claimers
    const POOL = 10;
    const tasks: string[] = [];
    for (let t = 0; t < POOL; t++) {
      const r = await rpc(base, token, "narada_create_task", { project: PROJECT, agent: "Load-setup", title: `pool ${t}` }, t + 1);
      tasks.push(r.result!.structuredContent.task_id);
    }
    const setupEvents = 0;
    void setupEvents;

    // event workers (separate processes)
    const started = performance.now();
    const workerRuns = Array.from({ length: procs }, (_, i) => {
      const p = spawn("bun", [import.meta.path, "--worker", String(i), "--per-proc", String(perProc), "--seconds", String(seconds), "--port", String(port)], {
        cwd: ROOT,
        env: { ...env, LOAD_TOKEN: token },
        stdio: ["ignore", "pipe", "inherit"],
      });
      let out = "";
      p.stdout!.on("data", (d) => (out += d));
      return new Promise<any>((resolve, reject) => {
        p.once("exit", (code) => (code === 0 ? resolve(JSON.parse(out.trim().split("\n").pop()!)) : reject(new Error(`worker ${i} exited ${code}`))));
      });
    });

    // claimers: every second all claimers contend for the same rotating task; exactly one may win, then it releases
    const claimLat: number[] = [];
    let claim5xx = 0;
    let claimOk = 0;
    let claimConflicts = 0;
    let doubleClaims = 0;
    let claimOther = 0;
    for (let tick = 0; tick < seconds; tick++) {
      const tickStart = performance.now();
      const taskId = tasks[tick % POOL]!;
      const rs = await Promise.all(
        Array.from({ length: claimers }, (_, k) => rpc(base, token, "narada_claim", { project: PROJECT, agent: `Claimer-${k}`, task_id: taskId, ttl_seconds: 60 }, tick * 100 + k)),
      );
      const winners: { k: number; claimId: string }[] = [];
      rs.forEach((r, k) => {
        claimLat.push(r.ms);
        if (r.status >= 500) claim5xx++;
        if (r.status === 200 && r.result && !r.result.isError) winners.push({ k, claimId: r.result.structuredContent.claim_id });
        else if (r.status === 200 && r.result?.isError) claimConflicts++;
        else claimOther++;
      });
      claimOk += winners.length;
      if (winners.length > 1) doubleClaims += winners.length - 1;
      if (winners.length === 0) failures.push(`tick ${tick}: nobody won a free task`);
      for (const w of winners) {
        const r = await rpc(base, token, "narada_unclaim", { project: PROJECT, agent: `Claimer-${w.k}`, claim_id: w.claimId }, tick * 100 + 50 + w.k);
        claimLat.push(r.ms);
        if (r.status >= 500) claim5xx++;
      }
      const rest = 1000 - (performance.now() - tickStart);
      if (rest > 0) await Bun.sleep(rest);
    }

    const reports = await Promise.all(workerRuns);
    const elapsed = (performance.now() - started) / 1000;
    await Bun.sleep(1200); // SSE poll interval is 250 ms
    sseAbort.abort();

    // ---- verify against the store itself
    const db = new Database(path.join(home, "narada.db"), { readonly: true });
    const rows = db.query("SELECT id, client_event_id, type FROM events WHERE project = ? ORDER BY id").all(PROJECT) as { id: number; client_event_id: string | null; type: string }[];
    const allRows = db.query("SELECT id, type, summary FROM events WHERE project = ? ORDER BY id").all(PROJECT) as { id: number; type: string; summary: string }[];
    db.close();

    const expected = new Set<string>();
    for (let i = 0; i < procs; i++) for (let n = 0; n < perProc * seconds; n++) expected.add(`w${i}-${n}`);
    const seen = new Map<string, number>();
    for (const r of rows) if (r.client_event_id) seen.set(r.client_event_id, (seen.get(r.client_event_id) ?? 0) + 1);
    const lost = [...expected].filter((c) => !seen.has(c)).length;
    const dupes = [...seen.values()].filter((v) => v > 1).length;
    const idsContiguous = rows.length > 0 && rows[rows.length - 1]!.id - rows[0]!.id + 1 === rows.length;
    const ackedIds = new Set(reports.flatMap((r) => r.ids as number[]));
    const ackedMissing = [...ackedIds].filter((id) => !rows.some((r) => r.id === id)).length;

    // server-side double-claim check: per task, claimed and unclaimed must strictly alternate
    let alternationBreaks = 0;
    const holder = new Map<string, boolean>();
    const claimEvents = (() => {
      const d = new Database(path.join(home, "narada.db"), { readonly: true });
      const r = d.query("SELECT type, payload FROM events WHERE project = ? AND type IN ('claimed','unclaimed') ORDER BY id").all(PROJECT) as { type: string; payload: string }[];
      d.close();
      return r;
    })();
    for (const e of claimEvents) {
      const tid = JSON.parse(e.payload).task_id as string | undefined;
      if (!tid) continue;
      const held = holder.get(tid) ?? false;
      if (e.type === "claimed") {
        if (held) alternationBreaks++;
        holder.set(tid, true);
      } else {
        if (!held) alternationBreaks++;
        holder.set(tid, false);
      }
    }
    void allRows;

    const lat = [...reports.flatMap((r) => r.latencies as number[]), ...claimLat].sort((a, b) => a - b);
    const evLat = reports.flatMap((r) => r.latencies as number[]).sort((a, b) => a - b);
    const fivexx = reports.reduce((n, r) => n + r.fivexx, 0) + claim5xx;
    const sent = reports.reduce((n, r) => n + r.sent, 0);
    const workerErrors = reports.reduce((n, r) => n + r.errors, 0);
    const sseMissing = rows.concat(allRows as any).length && [...new Set(allRows.map((r) => r.id))].filter((id) => !sseIds.has(id)).length;

    const report = {
      seconds,
      target_events_per_sec: perProc * procs,
      procs,
      claimers_per_sec: claimers,
      elapsed_s: Number(elapsed.toFixed(2)),
      events_sent: sent,
      events_expected: expected.size,
      events_stored: seen.size,
      events_lost: lost,
      duplicate_client_event_ids: dupes,
      ids_contiguous: idsContiguous,
      acked_ids_missing_from_store: ackedMissing,
      worker_errors: workerErrors,
      http_5xx: fivexx,
      claims_won: claimOk,
      claim_conflicts: claimConflicts,
      claim_other_errors: claimOther,
      double_claims_client: doubleClaims,
      claim_alternation_breaks_server: alternationBreaks,
      sse_store_events_received: sseIds.size,
      sse_events_missed: sseMissing,
      latency_ms: { p50: +percentile(lat, 50).toFixed(1), p95: +percentile(lat, 95).toFixed(1), p99: +percentile(lat, 99).toFixed(1), max: +(lat[lat.length - 1] ?? 0).toFixed(1), n: lat.length },
      event_post_latency_ms: { p50: +percentile(evLat, 50).toFixed(1), p99: +percentile(evLat, 99).toFixed(1) },
      p99_bar_ms: p99Bar,
      failures,
    };
    if (lost) failures.push(`${lost} events lost`);
    if (dupes) failures.push(`${dupes} duplicated client_event_ids`);
    if (!idsContiguous) failures.push("event ids are not contiguous");
    if (ackedMissing) failures.push(`${ackedMissing} acknowledged event ids missing from the store`);
    if (workerErrors) failures.push(`${workerErrors} failed event posts`);
    if (fivexx) failures.push(`${fivexx} 5xx responses`);
    if (doubleClaims || alternationBreaks) failures.push(`double-claim detected (client ${doubleClaims}, server ${alternationBreaks})`);
    if (claimOther) failures.push(`${claimOther} claim requests failed at the transport level`);
    if (sseMissing) failures.push(`SSE missed ${sseMissing} events`);
    if (sseIds.size === 0) failures.push("SSE client received no events");
    if (report.latency_ms.p99 > p99Bar) failures.push(`p99 latency ${report.latency_ms.p99} ms exceeds ${p99Bar} ms`);
    console.log(JSON.stringify(report));
    process.exitCode = failures.length ? 1 : 0;
  } finally {
    await stop();
  }
}

if (args.includes("--worker")) await worker();
else await main();
