import { spawn } from "node:child_process";
import * as fs from "node:fs";
import * as path from "node:path";

export interface GoalConfig {
  id?: string;
  name?: string;
  description: string;
  check?: string;
  maxCycles: number;
  maxMinutes: number;
  claimTtlS: number;
  goalCheckIntervalS: number;
  warning?: string;
}

export interface GoalCheckResult {
  passed: boolean;
  exitCode: number | null;
  tail: string;
  timedOut?: boolean;
}

const str = (v: unknown, max: number): string | undefined =>
  typeof v === "string" && v.trim() ? v.trim().slice(0, max) : undefined;

const int = (v: unknown, def: number, min: number, max: number): number =>
  typeof v === "number" && Number.isFinite(v) ? Math.min(Math.max(Math.floor(v), min), max) : def;

export function readGoal(root: string): GoalConfig {
  const defaults: GoalConfig = { description: "", maxCycles: 20, maxMinutes: 240, claimTtlS: 900, goalCheckIntervalS: 60 };
  const file = path.join(root, ".narada", "project.toml");
  let raw: string;
  try {
    raw = fs.readFileSync(file, "utf-8");
  } catch {
    return defaults;
  }
  let doc: any;
  try {
    doc = Bun.TOML.parse(raw);
  } catch (err: any) {
    return { ...defaults, warning: `ignored unparseable ${file}: ${err?.message || err}` };
  }
  const obj = (v: unknown): Record<string, unknown> => (v && typeof v === "object" && !Array.isArray(v) ? (v as Record<string, unknown>) : {});
  const goal = obj(doc?.goal);
  const sup = obj(doc?.supervisor);
  return {
    id: str(doc?.id, 64),
    name: str(doc?.name, 200),
    description: str(goal.description, 2000) ?? "",
    check: str(goal.check, 2000),
    maxCycles: int(sup.max_cycles, defaults.maxCycles, 1, 1000),
    maxMinutes: int(sup.max_minutes, defaults.maxMinutes, 1, 7 * 24 * 60),
    claimTtlS: int(sup.claim_ttl_s, defaults.claimTtlS, 1, 24 * 3600),
    goalCheckIntervalS: int(sup.goal_check_interval_s, defaults.goalCheckIntervalS, 0, 24 * 3600),
  };
}

export function runGoalCheck(
  cmd: string,
  cwd: string,
  opts: { timeoutMs?: number; maxOutputBytes?: number } = {},
): Promise<GoalCheckResult> {
  const timeoutMs = opts.timeoutMs ?? 300_000;
  const maxBytes = opts.maxOutputBytes ?? 4096;
  return new Promise((resolve) => {
    const child = spawn("sh", ["-c", cmd], { cwd, detached: true, stdio: ["ignore", "pipe", "pipe"] });
    let buf = Buffer.alloc(0);
    let timedOut = false;
    let settled = false;
    const keep = (chunk: Buffer) => {
      buf = Buffer.concat([buf, chunk]);
      if (buf.length > maxBytes) buf = buf.subarray(buf.length - maxBytes);
    };
    child.stdout!.on("data", keep);
    child.stderr!.on("data", keep);
    const killGroup = () => {
      try {
        if (child.pid) process.kill(-child.pid, "SIGKILL");
      } catch {}
    };
    const timer = setTimeout(() => {
      timedOut = true;
      killGroup();
    }, timeoutMs);
    const finish = (exitCode: number | null) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      killGroup();
      resolve({ passed: !timedOut && exitCode === 0, exitCode, tail: buf.toString("utf-8"), timedOut: timedOut || undefined });
    };
    child.on("error", (err) => {
      keep(Buffer.from(String(err.message)));
      finish(null);
    });
    child.on("close", (code) => finish(code));
  });
}
