import * as net from "node:net";
import { auditLogPath } from "../lib/audit.ts";
import { resolvePort } from "../lib/paths.ts";
import { getBridgeToken, tokenPath } from "../lib/security.ts";
import { storePath } from "../lib/store.ts";

function portFree(port: number): Promise<boolean> {
  return new Promise((resolve) => {
    const srv = net.createServer();
    srv.once("error", () => resolve(false));
    srv.listen(port, "127.0.0.1", () => srv.close(() => resolve(true)));
  });
}

async function describeOwner(port: number): Promise<string> {
  try {
    const res = await fetch(`http://127.0.0.1:${port}/health`, { signal: AbortSignal.timeout(1000) });
    const body = (await res.json()) as { name?: string };
    if (body?.name === "narada-bridge") return "another Narada bridge is already running there";
  } catch {}
  return "another process is listening there";
}

export const command = {
  name: "serve",
  help: "narada serve [--port <n>]                              Run the HTTP bridge in the foreground (default port 4040; 127.0.0.1 only)",
  async run(args: string[]): Promise<void> {
    const i = args.findIndex((a) => a === "--port" || a.startsWith("--port="));
    let port = resolvePort();
    if (i >= 0) {
      const a = args[i]!;
      port = Number(a.includes("=") ? a.slice(a.indexOf("=") + 1) : args[i + 1]);
    }
    if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error("--port must be an integer between 1 and 65535");
    if (!(await portFree(port))) {
      throw new Error(`cannot start: 127.0.0.1:${port} is already in use (${await describeOwner(port)}). Stop it or pass --port <n>.`);
    }
    process.env.PORT = String(port);
    getBridgeToken();
    console.log(`Narada bridge starting on http://127.0.0.1:${port} (loopback only)`);
    console.log(`  token: ${tokenPath()}  (never printed; \`narada token show --reveal\` to view)`);
    console.log(`  audit: ${auditLogPath()}  (+ audit table in ${storePath()})`);
    try {
      await import("../http-server.ts");
    } catch (err: any) {
      if (err?.code === "EADDRINUSE") throw new Error(`cannot start: 127.0.0.1:${port} is already in use. Stop the other process or pass --port <n>.`);
      throw err;
    }
  },
};
