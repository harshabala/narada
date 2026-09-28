import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

export type VaultSource = "env" | "icloud" | "export-dir" | "default";

export function resolveVault(
  env: NodeJS.ProcessEnv = process.env,
  home: string = os.homedir(),
): { path: string; source: VaultSource } {
  if (env.OBSIDIAN_VAULT_PATH) return { path: env.OBSIDIAN_VAULT_PATH, source: "env" };
  const icloud = path.join(home, "Library/Mobile Documents/iCloud~md~obsidian/Documents");
  try {
    if (fs.statSync(icloud).isDirectory()) return { path: icloud, source: "icloud" };
  } catch {}
  if (env.NARADA_EXPORT_DIR) return { path: env.NARADA_EXPORT_DIR, source: "export-dir" };
  return { path: path.join(home, ".narada", "export"), source: "default" };
}

export function resolveVaultPath(): string {
  return resolveVault().path;
}
