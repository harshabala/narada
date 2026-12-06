import * as fs from "node:fs";
import * as path from "node:path";

const HOOK_FILES = ["prepare-commit-msg", "commit-msg"] as const;

export function gitHookStatus(repoRoot: string): "installed" | "missing" | "conflict" {
  const hooksDir = resolveHooksDir(repoRoot);
  const texts = HOOK_FILES.map((name) => readHook(path.join(hooksDir, name)));
  if (texts.every((text) => text == null)) return "missing";
  if (texts.some((text) => text?.includes("agentsview git-hook"))) return "installed";
  return "conflict";
}

export const AGENTS_VIEW_HOOK_INSTALL = "agentsview git-hook install";

function resolveHooksDir(repoRoot: string): string {
  const config = readHook(path.join(repoRoot, ".git", "config")) ?? "";
  const match = config.match(/hooksPath\s*=\s*(\S+)/);
  if (!match?.[1]) return path.join(repoRoot, ".git", "hooks");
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
