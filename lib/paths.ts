import * as os from "node:os";
import * as path from "node:path";
import { DEFAULT_PORT, loadConfig, migrateLegacyVaultIfNeeded, resolveBunBin, resolveNaradaBin } from "./config.ts";

export { resolveBunBin, resolveNaradaBin };

export type VaultSource = "env" | "config" | "icloud" | "export-dir" | "default";

export function resolveVault(
  env: NodeJS.ProcessEnv = process.env,
  home: string = os.homedir(),
): { path: string; source: VaultSource } {
  if (env.NARADA_EXPORT_DIR) return { path: env.NARADA_EXPORT_DIR, source: "export-dir" };
  if (env.OBSIDIAN_VAULT_PATH) return { path: env.OBSIDIAN_VAULT_PATH, source: "env" };
  const cfg = loadConfig(env, home);
  if (cfg.export_dir) return { path: cfg.export_dir, source: "config" };
  // Existing Obsidian users keep their vault: pin it in config.toml the first time we would otherwise fall back to the empty default.
  const migrated = migrateLegacyVaultIfNeeded(env, home);
  if (migrated.migrated && migrated.path) return { path: migrated.path, source: "config" };
  return { path: path.join(home, ".narada", "export"), source: "default" };
}

export function resolveVaultPath(
  env: NodeJS.ProcessEnv = process.env,
  home: string = os.homedir(),
): string {
  return resolveVault(env, home).path;
}

export function resolveObsidianVault(
  env: NodeJS.ProcessEnv = process.env,
  home: string = os.homedir(),
): string | null {
  if (env.OBSIDIAN_VAULT_PATH) return env.OBSIDIAN_VAULT_PATH;
  const cfg = loadConfig(env, home);
  return cfg.obsidian_vault ?? null;
}

export function resolvePort(
  env: NodeJS.ProcessEnv = process.env,
  home: string = os.homedir(),
): number {
  const envPort = Number(env.PORT);
  if (Number.isInteger(envPort) && envPort >= 1 && envPort <= 65535) {
    return envPort;
  }
  const cfg = loadConfig(env, home);
  return cfg.port || DEFAULT_PORT;
}
