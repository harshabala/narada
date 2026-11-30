import { expect, test } from "bun:test";
import { execFileSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { gitHookStatus } from "./doctor-hooks.ts";
import { Store } from "./store.ts";
import { runDoctor } from "./vault.ts";

function repo(): string {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-hooks-"));
  fs.mkdirSync(path.join(dir, ".git"), { recursive: true });
  return dir;
}

test("missing hooks, an AgentsView hook, a foreign hook, and hooksPath", () => {
  const bare = repo();
  expect(gitHookStatus(bare)).toBe("missing");

  const installed = repo();
  const hooks = path.join(installed, ".git", "hooks");
  fs.mkdirSync(hooks, { recursive: true });
  fs.writeFileSync(path.join(hooks, "prepare-commit-msg"), "#!/bin/sh\n# agentsview git-hook\n");
  expect(gitHookStatus(installed)).toBe("installed");

  const foreign = repo();
  const foreignHooks = path.join(foreign, ".git", "hooks");
  fs.mkdirSync(foreignHooks, { recursive: true });
  fs.writeFileSync(path.join(foreignHooks, "commit-msg"), "#!/bin/sh\necho keep-me\n");
  expect(gitHookStatus(foreign)).toBe("conflict");

  const custom = repo();
  const customHooks = path.join(custom, "custom-hooks");
  fs.mkdirSync(customHooks, { recursive: true });
  fs.writeFileSync(path.join(custom, ".git", "config"), "[core]\n\thooksPath = custom-hooks\n");
  fs.writeFileSync(path.join(customHooks, "prepare-commit-msg"), "#!/bin/sh\n# agentsview git-hook\n");
  expect(gitHookStatus(custom)).toBe("installed");

  const mixed = repo();
  const mixedHooks = path.join(mixed, ".git", "hooks");
  fs.mkdirSync(mixedHooks, { recursive: true });
  fs.writeFileSync(path.join(mixedHooks, "prepare-commit-msg"), "#!/bin/sh\n# agentsview git-hook\n");
  fs.writeFileSync(path.join(mixedHooks, "commit-msg"), "#!/bin/sh\necho keep-me\n");
  expect(gitHookStatus(mixed)).toBe("conflict");
});

test("a worktree git file and a global hooks path are not treated as missing", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "narada-worktree-"));
  const gitDir = path.join(root, "real-git");
  const hooks = path.join(root, "shared-hooks");
  fs.mkdirSync(gitDir, { recursive: true });
  fs.mkdirSync(hooks, { recursive: true });
  fs.writeFileSync(path.join(hooks, "prepare-commit-msg"), "#!/bin/sh\n# agentsview git-hook\n");
  execFileSync("git", ["init", "--bare", gitDir]);
  execFileSync("git", ["-C", gitDir, "config", "core.hooksPath", hooks]);
  fs.writeFileSync(path.join(root, ".git"), `gitdir: ${gitDir}\n`);
  expect(gitHookStatus(root)).toBe("installed");
});

test("doctor reports a missing hook for a registered project", async () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-home-"));
  const repo = fs.mkdtempSync(path.join(os.tmpdir(), "narada-repo-"));
  fs.mkdirSync(path.join(repo, ".git", "hooks"), { recursive: true });
  const store = new Store(path.join(home, "narada.db"));
  store.registerProject("fixture", repo);
  store.close();
  const previous = process.env.NARADA_HOME;
  const previousGlobal = process.env.GIT_CONFIG_GLOBAL;
  const previousNoSystem = process.env.GIT_CONFIG_NOSYSTEM;
  process.env.NARADA_HOME = home;
  process.env.GIT_CONFIG_GLOBAL = "/dev/null";
  process.env.GIT_CONFIG_NOSYSTEM = "1";
  try {
    const result = await runDoctor({ vaultPath: home, bunPath: process.execPath, httpServerSource: "/nope" });
    const check = result.checks.find((row) => row.name === "agentsview-git-hooks");
    expect(check?.ok).toBe(false);
    expect(check?.detail).toContain("agentsview git-hook install");
  } finally {
    if (previous === undefined) delete process.env.NARADA_HOME;
    else process.env.NARADA_HOME = previous;
    if (previousGlobal === undefined) delete process.env.GIT_CONFIG_GLOBAL;
    else process.env.GIT_CONFIG_GLOBAL = previousGlobal;
    if (previousNoSystem === undefined) delete process.env.GIT_CONFIG_NOSYSTEM;
    else process.env.GIT_CONFIG_NOSYSTEM = previousNoSystem;
  }
});
