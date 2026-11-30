import { expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { gitHookStatus } from "./doctor-hooks.ts";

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
