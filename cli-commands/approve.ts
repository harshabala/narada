import { recordAudit } from "../lib/audit.ts";
import { HumanTokenVerifier, loadOrCreateHumanToken } from "../lib/security.ts";
import { openStore, type ApprovalStatus } from "../lib/store.ts";

function flagValue(args: string[], name: string): string | undefined {
  const i = args.findIndex((a) => a === `--${name}` || a.startsWith(`--${name}=`));
  if (i < 0) return undefined;
  const a = args[i]!;
  if (a.includes("=")) return a.slice(a.indexOf("=") + 1);
  return args[i + 1] && !args[i + 1]!.startsWith("--") ? args[i + 1] : undefined;
}

function hasFlag(args: string[], name: string): boolean {
  return args.some((a) => a === `--${name}` || a === `--${name}=true` || a === `--${name}=1`);
}

function firstPositional(args: string[], valuedFlags: Set<string>): string | undefined {
  for (let i = 0; i < args.length; i++) {
    const a = args[i]!;
    if (a.startsWith("--")) {
      if (!a.includes("=")) {
        const key = a.slice(2);
        if (valuedFlags.has(key) && i + 1 < args.length && !args[i + 1]!.startsWith("--")) {
          i++;
        }
      }
      continue;
    }
    return a;
  }
  return undefined;
}

export const approveCommand = {
  name: "approve",
  help: "narada approve <approval-id> [--deny] [--allow-project] [--reason <text>]   Approve or deny a pending approval request",
  run(args: string[]): void {
    const approvalId = firstPositional(args, new Set(["reason", "by"]));
    if (!approvalId) {
      throw new Error("Usage: narada approve <approval-id> [--deny] [--allow-project] [--reason <text>]");
    }
    const humanToken = loadOrCreateHumanToken();
    if (!new HumanTokenVerifier().verify(humanToken)) {
      throw new Error("403 Forbidden: valid human approval token required");
    }
    const decision = hasFlag(args, "deny") ? ("denied" as const) : ("approved" as const);
    const allowForProject = hasFlag(args, "allow-project") || hasFlag(args, "allow-for-project");
    const reason = flagValue(args, "reason");
    const resolvedBy = flagValue(args, "by") || "human";

    const row = openStore().resolveApproval({
      approvalId,
      decision,
      resolvedBy,
      reason,
      allowForProject,
      transport: "cli",
    });
    recordAudit({
      transport: "stdio",
      tool: "cli.approve",
      project: row.project,
      actor: resolvedBy,
      ok: true,
    });

    if (hasFlag(args, "json")) {
      console.log(JSON.stringify(row));
      return;
    }
    const scopeNote = row.scope === "project" ? " [scope=project]" : "";
    console.log(`${decision === "approved" ? "Approved" : "Denied"} ${row.approvalId} (${row.project}: ${row.actionSummary})${scopeNote}`);
  },
};

export const approvalsCommand = {
  name: "approvals",
  help: "narada approvals [--project <p>] [--status pending|all]   List pending or all approval requests",
  run(args: string[]): void {
    const project = flagValue(args, "project");
    const statusRaw = flagValue(args, "status") ?? "pending";
    if (!["pending", "approved", "denied", "expired", "all"].includes(statusRaw)) {
      throw new Error("Usage: narada approvals [--project <p>] [--status pending|approved|denied|expired|all] [--json]");
    }
    const rows = openStore().listApprovals({
      project,
      status: statusRaw as ApprovalStatus | "all",
    });
    if (hasFlag(args, "json")) {
      console.log(JSON.stringify({ approvals: rows }));
      return;
    }
    if (!rows.length) {
      console.log("No approvals.");
      return;
    }
    for (const r of rows) {
      console.log(`${r.approvalId}\t${r.status}\t${r.scope}\t${r.project}\t${r.agent}\t${r.actionSummary}\texpires=${r.expiresAt}`);
    }
  },
};

export const command = approveCommand;
export const commands = [approveCommand, approvalsCommand];
