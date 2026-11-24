import { afterEach, expect, test } from "bun:test";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { liveVersionCheck } from "./doctor-live.ts";

const roots: string[] = [];

afterEach(() => {
  for (const root of roots.splice(0)) rmSync(root, { recursive: true, force: true });
});

function git(cwd: string, args: string[]) {
  const result = Bun.spawnSync(["git", ...args], { cwd, stdout: "pipe", stderr: "pipe" });
  if (result.exitCode !== 0) throw new Error(new TextDecoder().decode(result.stderr));
}

function repo(): string {
  const root = mkdtempSync(path.join(tmpdir(), "narada-live-"));
  roots.push(root);
  git(root, ["init", "-b", "main"]);
  git(root, ["config", "user.email", "test@example.com"]);
  git(root, ["config", "user.name", "Test"]);
  for (const message of ["a", "b", "c", "d"]) {
    git(root, ["commit", "--allow-empty", "-m", message]);
  }
  git(root, ["update-ref", "refs/remotes/origin/main", "HEAD"]);
  git(root, ["reset", "--hard", "HEAD~3"]);
  return root;
}

test("a checkout three commits behind origin/main is not ok", () => {
  const behind = liveVersionCheck(repo());
  expect(behind.ok).toBe(false);
  expect(behind.detail).toContain("3 commits behind main");
});

test("a checkout level with origin/main is ok", () => {
  const root = repo();
  git(root, ["reset", "--hard", "origin/main"]);
  expect(liveVersionCheck(root).ok).toBe(true);
});

test("a directory that is not a git checkout is ok", () => {
  const root = mkdtempSync(path.join(tmpdir(), "narada-not-git-"));
  roots.push(root);
  const result = liveVersionCheck(root);
  expect(result.ok).toBe(true);
  expect(result.detail).toBe("not a git checkout");
});
