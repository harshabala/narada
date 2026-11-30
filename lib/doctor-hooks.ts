import * as fs from "node:fs";
import * as path from "node:path";

const HOOK_FILES = ["prepare-commit-msg", "commit-msg"] as const;

export function gitHookStatus(repoRoot: string): "installed" | "missing" | "conflict" {
  const hooksDir = resolveHooksDir(repoRoot);
  const texts = HOOK_FILES.map((name) => readHook(path.join(hooksDir, name)));
  const present = texts.filter((text): text is string => text != null);
  if (present.length === 0) return "missing";
  if (present.some((text) => !text.includes("agentsview git-hook"))) return "conflict";
  return "installed";
}

export const AGENTS_VIEW_HOOK_INSTALL = "agentsview git-hook install";

function resolveHooksDir(repoRoot: string): string {
  try {
    const result = Bun.spawnSync({
      cmd: ["git", "-C", repoRoot, "rev-parse", "--git-path", "hooks"],
      stdout: "pipe",
    });
    const value = result.exitCode === 0 ? result.stdout.toString().trim() : "";
    if (value) return path.isAbsolute(value) ? value : path.join(repoRoot, value);
  } catch {
    // A fixture that is not a real git repo falls through to .git/config.
  }
  const config = readHook(path.join(repoRoot, ".git", "config")) ?? "";
  const match = config.match(/hooksPath\s*=\s*(\S+)/);
  if (!match) return path.join(repoRoot, ".git", "hooks");
  const value = match[1].replace(/^"|"$/g, "");
  return path.isAbsolute(value) ? value : path.join(repoRoot, value);
}

function readHook(file: string): string | null {
  try {
    return fs.readFileSync(file, "utf8");
  } catch {
    return null;
  }
}
