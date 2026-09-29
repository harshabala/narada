import { spawn, type ChildProcess } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

export const ROOT = path.resolve(import.meta.dir, "..");

export interface Sandbox {
  home: string;
  vault: string;
  env: Record<string, string>;
}

export function makeSandbox(extra: Record<string, string> = {}): Sandbox {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-g-home-"));
  const vault = fs.mkdtempSync(path.join(os.tmpdir(), "narada-g-vault-"));
  const env = { ...process.env, NARADA_HOME: home, OBSIDIAN_VAULT_PATH: vault, NARADA_SKIP_VAULT_GIT: "1", ...extra } as Record<string, string>;
  delete env.NARADA_DB_PATH;
  return { home, vault, env };
}

export interface Bridge {
  proc: ChildProcess;
  base: string;
  stop(): Promise<void>;
}

export async function startBridge(sb: Sandbox, port: number, extraEnv: Record<string, string> = {}): Promise<Bridge> {
  const proc = spawn("bun", ["run", "http-server.ts"], { cwd: ROOT, env: { ...sb.env, ...extraEnv, PORT: String(port) }, stdio: "ignore" });
  const base = `http://127.0.0.1:${port}`;
  for (let i = 0; i < 200; i++) {
    try {
      if ((await fetch(`${base}/health`)).ok) break;
    } catch {}
    await Bun.sleep(50);
    if (i === 199) throw new Error("bridge did not start");
  }
  return {
    proc,
    base,
    async stop() {
      if (proc.exitCode !== null) return;
      const done = new Promise<void>((r) => proc.once("exit", () => r()));
      proc.kill();
      await done;
    },
  };
}

export function readToken(sb: Sandbox): string {
  return fs.readFileSync(path.join(sb.home, "token"), "utf-8").trim();
}

export function mcpCall(base: string, token: string, name: string, args: Record<string, unknown>, id = 1): Promise<Response> {
  return fetch(`${base}/mcp`, {
    method: "POST",
    headers: { "Content-Type": "application/json", Accept: "application/json, text/event-stream", Authorization: `Bearer ${token}` },
    body: JSON.stringify({ jsonrpc: "2.0", id, method: "tools/call", params: { name, arguments: args } }),
  });
}
