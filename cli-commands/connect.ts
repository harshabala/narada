import {
  type ConnectTransport,
  connectAgents,
  formatConnectReport,
  formatStatusTable,
  getConnectStatus,
} from "../lib/connect.ts";
import {
  type HookScope,
  type SetupStep,
  formatChecklistReport,
  runSetupChecklist,
} from "../lib/setup.ts";

function parseConnectArgs(args: string[]): {
  yes: boolean;
  undo: boolean;
  dryRunExplicit: boolean;
  status: boolean;
  json: boolean;
  step?: SetupStep;
  scope: HookScope;
  transport: ConnectTransport;
  port?: number;
} {
  let yes = false;
  let undo = false;
  let dryRunExplicit = false;
  let status = false;
  let json = false;
  let step: SetupStep | undefined;
  let scope: HookScope = "repo";
  let transport: ConnectTransport = "stdio";
  let port: number | undefined;

  for (let i = 0; i < args.length; i++) {
    const a = args[i]!;
    if (a === "--yes" || a === "-y") {
      yes = true;
    } else if (a === "--dry-run") {
      dryRunExplicit = true;
    } else if (a === "--undo") {
      undo = true;
    } else if (a === "--status") {
      status = true;
    } else if (a === "--json") {
      json = true;
    } else if (a === "--step") {
      const next = args[++i];
      if (next !== "mcp" && next !== "hooks" && next !== "daemon") {
        throw new Error(`Invalid --step value "${next ?? ""}". Expected "mcp", "hooks", or "daemon".`);
      }
      step = next;
    } else if (a.startsWith("--step=")) {
      const val = a.slice("--step=".length);
      if (val !== "mcp" && val !== "hooks" && val !== "daemon") {
        throw new Error(`Invalid --step value "${val}". Expected "mcp", "hooks", or "daemon".`);
      }
      step = val as SetupStep;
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
    } else if (a === "--scope") {
      const next = args[++i];
      if (next !== "repo" && next !== "global") {
        throw new Error(`Invalid --scope value "${next ?? ""}". Expected "repo" or "global".`);
      }
      scope = next;
    } else if (a.startsWith("--scope=")) {
      const val = a.slice("--scope=".length);
      if (val !== "repo" && val !== "global") {
        throw new Error(`Invalid --scope value "${val}". Expected "repo" or "global".`);
      }
      scope = val as HookScope;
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
        `Unknown argument "${a}". Usage: narada connect [--yes] [--undo] [--step mcp|hooks|daemon] [--scope repo|global] [--dry-run] [--transport stdio|http] | narada connect --status [--json]`,
      );
    }
  }

  return { yes, undo, dryRunExplicit, status, json, step, scope, transport, port };
}

export const command = {
  name: "connect",
  help: "narada connect [--yes] [--undo] [--step mcp|hooks|daemon] [--dry-run] [--transport stdio|http] | --status [--json]   Manage Narada setup checklist, agent MCP connections, hooks, and background daemon",
  run(args: string[]): void {
    const parsed = parseConnectArgs(args);

    // 1. Status mode
    if (parsed.status) {
      const statusResult = getConnectStatus({
        transport: parsed.transport,
        port: parsed.port,
      });
      const checklistReport = runSetupChecklist({
        mode: "status",
        step: parsed.step ?? "all",
        scope: parsed.scope,
        transport: parsed.transport,
        port: parsed.port,
      });

      if (parsed.json) {
        console.log(
          JSON.stringify(
            {
              ...statusResult,
              checklist: checklistReport,
            },
            null,
            2,
          ),
        );
      } else {
        console.log(formatStatusTable(statusResult));
        console.log("\nSetup checklist status:");
        for (const item of checklistReport.items) {
          const isDone =
            (item.state === "all_set" ||
              item.state === "enabled" ||
              item.state === "installed" ||
              item.status === "already registered (no change)" ||
              item.status === "registered now") &&
            item.status !== "pending registration";
          const icon = item.status.startsWith("failed:") ? "[!]" : isDone ? "[✓]" : "[ ]";
          console.log(`  ${icon} ${item.title.padEnd(28)}: ${item.status}`);
        }
        console.log(`Overall setup: ${checklistReport.buttonLabel} (${checklistReport.overallState})`);
      }
      return;
    }

    // 2. Specific step requested via --step
    if (parsed.step) {
      if (parsed.step === "mcp" && parsed.yes) {
        // Apply MCP registration via standard connectAgents
        const res = connectAgents({
          yes: true,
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
        return;
      }

      const mode = parsed.undo ? "undo" : parsed.yes ? "apply" : "dry-run";
      const report = runSetupChecklist({
        mode,
        step: parsed.step,
        scope: parsed.scope,
        transport: parsed.transport,
        port: parsed.port,
      });

      if (parsed.json) {
        console.log(JSON.stringify(report, null, 2));
      } else {
        console.log(formatChecklistReport(report));
      }
      return;
    }

    // 3. Undo all steps
    if (parsed.undo) {
      const report = runSetupChecklist({
        mode: "undo",
        step: "all",
        transport: parsed.transport,
        port: parsed.port,
      });

      if (parsed.json) {
        console.log(JSON.stringify(report, null, 2));
      } else {
        console.log(formatChecklistReport(report));
      }
      return;
    }

    // 4. `narada connect --yes` (applies MCP, backwards compatible with ProjectStore.connectAgents())
    if (parsed.yes) {
      const res = connectAgents({
        yes: true,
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
      return;
    }

    // 5. Default: dry-run checklist preview
    const report = runSetupChecklist({
      mode: "dry-run",
      step: "all",
      scope: parsed.scope,
      transport: parsed.transport,
      port: parsed.port,
    });

    if (parsed.json) {
      console.log(JSON.stringify(report, null, 2));
    } else {
      console.log(formatChecklistReport(report));
    }
  },
};
