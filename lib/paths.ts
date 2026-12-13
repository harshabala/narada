import * as os from "node:os";
import * as path from "node:path";
import { DEFAULT_PORT, loadConfig, migrateLegacyVaultIfNeeded, resolveBunBin, resolveNaradaBin } from "./config.ts";

export { resolveBunBin, resolveNaradaBin };

export type VaultSource = "env" | "config" | "icloud" | "export-dir" | "default";

export function resolveVault(
  env: NodeJS.ProcessEnv = process.env,
  home: string = os.homedir(),
): { path: string; source: VaultSource } {
  // Primary export directory environment variable is NARADA_EXPORT_DIR.
  if (env.NARADA_EXPORT_DIR) return { path: env.NARADA_EXPORT_DIR, source: "export-dir" };
  // OBSIDIAN_VAULT_PATH is preserved as a deprecated backward-compatible alias.
  if (env.OBSIDIAN_VAULT_PATH) return { path: env.OBSIDIAN_VAULT_PATH, source: "env" };
  const cfg = loadConfig(env, home);
  if (cfg.export_dir) return { path: cfg.export_dir, source: "config" };
  // Existing legacy export directory users keep their folder: pin it in config.toml the first time we would otherwise fall back to the empty default.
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

export const DEFAULT_BRIDGE_PROBE_MS = 800;

export interface ProbeBridgeOpts {
  timeoutMs?: number;
  env?: NodeJS.ProcessEnv;
  home?: string;
  /** Injected for tests; only the call signature is used (not Bun's `fetch.preconnect`). */
  fetch?: (input: string | URL | Request, init?: RequestInit) => Promise<Response>;
}

export interface BridgeProbe {
  ok: boolean;
  foreign: boolean;
  port: number;
  name: string | null;
  status: string | null;
  pid: number | null;
  exportAccess: string | null;
}

function emptyProbe(port: number, foreign = false): BridgeProbe {
  return { ok: false, foreign, port, name: null, status: null, pid: null, exportAccess: null };
}

/** GET /health on 127.0.0.1. `ok` only when JSON `name` is `narada-bridge`. */
export async function probeBridge(port?: number, opts: ProbeBridgeOpts = {}): Promise<BridgeProbe> {
  const env = opts.env ?? process.env;
  const home = opts.home ?? os.homedir();
  const resolved = port ?? resolvePort(env, home);
  const timeoutMs = opts.timeoutMs ?? DEFAULT_BRIDGE_PROBE_MS;
  const fetcher = opts.fetch ?? fetch;
  try {
    const res = await fetcher(`http://127.0.0.1:${resolved}/health`, {
      signal: AbortSignal.timeout(timeoutMs),
    });
    let body: any = null;
    try {
      body = await res.json();
    } catch {
      return emptyProbe(resolved, res.ok);
    }
    const name = typeof body?.name === "string" ? body.name : null;
    const status = typeof body?.status === "string" ? body.status : null;
    const pid = typeof body?.pid === "number" ? body.pid : null;
    const exportAccess = typeof body?.exportAccess === "string" ? body.exportAccess : null;
    const isNarada = name === "narada-bridge";
    return {
      ok: res.ok && isNarada,
      foreign: res.ok && !isNarada,
      port: resolved,
      name,
      status,
      pid,
      exportAccess,
    };
  } catch {
    return emptyProbe(resolved);
  }
}
