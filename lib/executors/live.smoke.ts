#!/usr/bin/env bun
// Live smoke test against the REAL vendor CLIs. Uses real vendor quota / auth — never run
// by `bun test` or CI. Gated behind NARADA_LIVE_EXECUTORS=1 so it can't fire by accident.
//
//   NARADA_LIVE_EXECUTORS=1 NARADA_HOME=$(mktemp -d) OBSIDIAN_VAULT_PATH=$(mktemp -d) \
//     NARADA_SKIP_VAULT_GIT=1 bun lib/executors/live.smoke.ts [grok|claude|agy|codex ...]
//
// Runs each requested adapter with a trivial, tool-free prompt in a throwaway git repo,
// and prints pass/fail/needs-auth/timeout plus elapsed seconds. Never fabricates a result.
import { execSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import type { Executor, ExecutorRunInput } from "../executor.ts";
import { AgyExecutor } from "./agy.ts";
import { ClaudeExecutor } from "./claude.ts";
import { CodexExecutor } from "./codex.ts";
import { GrokAcpExecutor } from "./grok-acp.ts";

if (process.env.NARADA_LIVE_EXECUTORS !== "1") {
  console.error("Refusing to run: set NARADA_LIVE_EXECUTORS=1 to use real vendor quota.");
  process.exit(1);
}

const PROMPT = "Reply with the single word ok. Do not use tools.";
const requested = process.argv.slice(2);
const all: [string, () => Executor][] = [
  ["grok", () => new GrokAcpExecutor({ timeoutMs: 120_000 })],
  ["claude", () => new ClaudeExecutor({ timeoutMs: 120_000 })],
  ["agy", () => new AgyExecutor({ timeoutMs: 120_000 })],
  ["codex", () => new CodexExecutor({ timeoutMs: 120_000 })],
];
const targets = all.filter(([name]) => requested.length === 0 || requested.includes(name));

async function smoke(name: string, mk: () => Executor): Promise<void> {
  const cwd = fs.mkdtempSync(path.join(os.tmpdir(), `narada-live-${name}-`));
  execSync("git init -q", { cwd });
  execSync('git -c user.email=a@b.c -c user.name=narada commit -q --allow-empty -m init', { cwd });
  const ctrl = new AbortController();
  const input: ExecutorRunInput = {
    project: "live-smoke",
    taskId: "t_live",
    taskTitle: "live smoke",
    claimId: "live-smoke-claim",
    packet: PROMPT,
    cwd,
    env: { NARADA_PROJECT: "live-smoke", NARADA_TASK_ID: "t_live", NARADA_CLAIM_ID: "live-smoke-claim" },
    signal: ctrl.signal,
  };
  const events: string[] = [];
  const t0 = Date.now();
  try {
    const result = await mk().run(input, (type, summary) => events.push(`${type}: ${summary}`));
    const secs = ((Date.now() - t0) / 1000).toFixed(1);
    console.log(`[${name}] ${result.ok ? "PASS" : "FAIL"} in ${secs}s — ${result.summary}`);
    if (events.length) console.log(`[${name}] events: ${events.join(" | ")}`);
  } catch (err: any) {
    const secs = ((Date.now() - t0) / 1000).toFixed(1);
    console.log(`[${name}] ERROR in ${secs}s — ${err?.message || err}`);
  } finally {
    fs.rmSync(cwd, { recursive: true, force: true });
  }
}

for (const [name, mk] of targets) {
  await smoke(name, mk);
}
