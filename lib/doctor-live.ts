export function liveVersionCheck(liveDir: string): { ok: boolean; detail: string } {
  const head = git(liveDir, ["rev-parse", "HEAD"]);
  if (!head.ok) return { ok: true, detail: "not a git checkout" };
  const origin = git(liveDir, ["rev-parse", "origin/main"]);
  if (!origin.ok) return { ok: true, detail: "origin/main is not known" };
  const behind = git(liveDir, ["rev-list", "--count", `${head.out}..${origin.out}`]);
  const count = Number(behind.out);
  if (!behind.ok || !Number.isFinite(count) || count === 0) {
    return { ok: true, detail: "level with origin/main" };
  }
  return { ok: false, detail: `${count} commits behind main` };
}

function git(cwd: string, args: string[]): { ok: boolean; out: string } {
  const result = Bun.spawnSync(["git", ...args], { cwd, stdout: "pipe", stderr: "pipe" });
  return {
    ok: result.exitCode === 0,
    out: new TextDecoder().decode(result.stdout).trim(),
  };
}
