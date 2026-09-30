import {
  type ConnectTransport,
  connectAgents,
  formatConnectReport,
  formatStatusTable,
  getConnectStatus,
} from "../lib/connect.ts";

function parseConnectArgs(args: string[]): {
  yes: boolean;
  status: boolean;
  json: boolean;
  transport: ConnectTransport;
  port?: number;
} {
  let yes = false;
  let status = false;
  let json = false;
  let transport: ConnectTransport = "stdio";
  let port: number | undefined;

  for (let i = 0; i < args.length; i++) {
    const a = args[i]!;
    if (a === "--yes" || a === "-y") {
      yes = true;
    } else if (a === "--dry-run") {
      yes = false;
    } else if (a === "--status") {
      status = true;
    } else if (a === "--json") {
      json = true;
    } else if (a === "--transport" || a === "-t") {
      const next = args[++i];
      if (next !== "stdio" && next !== "http") {
        throw new Error(`Invalid --transport value "${next ?? ""}". Expected "stdio" or "http".`);
      }
      transport = next;
    } else if (a.startsWith("--transport=")) {
      const val = a.slice("--transport=".length);
      if (val !== "stdio" && val !== "http") {
        throw new Error(`Invalid --transport value "${val}". Expected "stdio" or "http".`);
      }
      transport = val;
    } else if (a === "--port") {
      const next = Number(args[++i]);
      if (!Number.isInteger(next) || next < 1 || next > 65535) {
        throw new Error("Invalid --port value. Expected an integer between 1 and 65535.");
      }
      port = next;
    } else if (a.startsWith("--port=")) {
      const next = Number(a.slice("--port=".length));
      if (!Number.isInteger(next) || next < 1 || next > 65535) {
        throw new Error("Invalid --port value. Expected an integer between 1 and 65535.");
      }
      port = next;
    } else {
      throw new Error(
        `Unknown argument "${a}". Usage: narada connect [--yes] [--transport stdio|http] | narada connect --status [--json]`,
      );
    }
  }

  return { yes, status, json, transport, port };
}

export const command = {
  name: "connect",
  help: "narada connect [--yes] [--transport stdio|http] | --status [--json]   Register Narada MCP across installed coding agents",
  run(args: string[]): void {
    const parsed = parseConnectArgs(args);
    if (parsed.status) {
      const statusResult = getConnectStatus({
        transport: parsed.transport,
        port: parsed.port,
      });
      if (parsed.json) {
        console.log(JSON.stringify(statusResult, null, 2));
      } else {
        console.log(formatStatusTable(statusResult));
      }
      return;
    }

    const res = connectAgents({
      yes: parsed.yes,
      transport: parsed.transport,
      port: parsed.port,
    });
    if (parsed.json) {
      const safePlans = res.plans.map((p) => ({
        ...p,
        commands: p.displayCommands,
      }));
      console.log(JSON.stringify({ ...res, plans: safePlans }, null, 2));
      return;
    }
    console.log(formatConnectReport(res));
  },
};
