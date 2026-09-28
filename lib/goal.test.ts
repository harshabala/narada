import { afterEach, beforeEach, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { readGoal, runGoalCheck } from "./goal.ts";

let dir: string;
beforeEach(() => {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-goal-"));
});
afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

const alive = (pid: number) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
};

test("readGoal: defaults when the file is absent, and no check", () => {
  const g = readGoal(dir);
  expect(g.check).toBeUndefined();
  expect([g.maxCycles, g.maxMinutes, g.claimTtlS, g.goalCheckIntervalS]).toEqual([20, 240, 900, 60]);
});

test("readGoal: parses, clamps, and ignores wrongly typed fields", () => {
  fs.mkdirSync(path.join(dir, ".narada"));
  fs.writeFileSync(
    path.join(dir, ".narada", "project.toml"),
    `id = "p"\nname = "P"\n[goal]\ndescription = "ship"\ncheck = "true"\n[supervisor]\nmax_cycles = 5000\nmax_minutes = "x"\nclaim_ttl_s = 30\n`,
  );
  const g = readGoal(dir);
  expect(g).toMatchObject({ id: "p", description: "ship", check: "true", maxCycles: 1000, maxMinutes: 240, claimTtlS: 30 });
});

test("readGoal: unparseable toml falls back to defaults with a warning", () => {
  fs.mkdirSync(path.join(dir, ".narada"));
  fs.writeFileSync(path.join(dir, ".narada", "project.toml"), "a = = 1\n");
  const g = readGoal(dir);
  expect(g.check).toBeUndefined();
  expect(g.warning).toMatch(/unparseable/);
});

test("runGoalCheck: pass, fail, and output tail cap", async () => {
  expect((await runGoalCheck("echo hi", dir)).passed).toBe(true);
  const fail = await runGoalCheck("echo nope; exit 3", dir);
  expect(fail).toMatchObject({ passed: false, exitCode: 3 });
  const big = await runGoalCheck("yes x | head -c 100000; echo END", dir, { maxOutputBytes: 100 });
  expect(big.tail.length).toBeLessThanOrEqual(100);
  expect(big.tail).toContain("END");
});

test("runGoalCheck: timeout kills the whole process group", async () => {
  const pidFile = path.join(dir, "pid");
  const res = await runGoalCheck(`sleep 60 & echo $! > "${pidFile}"; wait`, dir, { timeoutMs: 300 });
  expect(res).toMatchObject({ passed: false, timedOut: true });
  const pid = Number(fs.readFileSync(pidFile, "utf-8").trim());
  await Bun.sleep(50);
  expect(alive(pid)).toBe(false);
});
