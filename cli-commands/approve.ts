import { recordAudit } from "../lib/audit.ts";
import { resolvePort } from "../lib/paths.ts";
import { HumanTokenVerifier, loadOrCreateHumanToken } from "../lib/security.ts";
import { openStore, type ApprovalRow, type ApprovalStatus } from "../lib/store.ts";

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

export function formatCountdown(ms: number): string {
  if (ms <= 0) return "expired";
  const totalSeconds = Math.floor(ms / 1000);
  const hours = Math.floor(totalSeconds / 3600);
  const minutes = Math.floor((totalSeconds % 3600) / 60);
  const seconds = totalSeconds % 60;
  if (hours > 0) {
    return `${hours}h ${minutes}m`;
  }
  if (minutes > 0) {
    return `${minutes}m ${seconds}s`;
  }
  return `${seconds}s`;
}

export function formatApprovalTable(rows: ApprovalRow[]): string {
  const headers = ["ID", "PROJECT", "AGENT", "SUMMARY", "EXPIRES"];
  const colWidths = [headers[0]!.length, headers[1]!.length, headers[2]!.length, headers[3]!.length, headers[4]!.length];
  const formattedRows = rows.map((r) => {
    const diffMs = new Date(r.expiresAt).getTime() - Date.now();
    const expires = formatCountdown(diffMs);
    const cols = [r.approvalId, r.project, r.agent, r.actionSummary, expires];
    cols.forEach((c, i) => {
      colWidths[i] = Math.max(colWidths[i]!, c.length);
    });
    return cols;
  });

  const lines: string[] = [];
  lines.push(headers.map((h, i) => h.padEnd(colWidths[i]!)).join("  "));
  for (const cols of formattedRows) {
    lines.push(cols.map((c, i) => c.padEnd(colWidths[i]!)).join("  "));
  }
  lines.push("");
  lines.push("To approve: narada approve <id>");
  lines.push("To deny:    narada deny <id>");
  return lines.join("\n");
}

export async function resolveApprovalViaHttpOrLocal(opts: {
  approvalId: string;
  decision: "approved" | "denied";
  allowForProject?: boolean;
  reason?: string;
  resolvedBy?: string;
  port?: number;
}): Promise<ApprovalRow> {
  const approvalId = opts.approvalId.trim();
  const decision = opts.decision;
  const allowForProject = opts.allowForProject ?? false;
  const reason = opts.reason;
  const resolvedBy = opts.resolvedBy || "human";
  const port = opts.port ?? resolvePort();
  const humanToken = loadOrCreateHumanToken();

  // 1. Try loopback HTTP POST /api/approvals/:id/resolve
  if (process.env.NARADA_LOCAL_ONLY !== "1") {
    try {
      const url = `http://127.0.0.1:${port}/api/approvals/${encodeURIComponent(approvalId)}/resolve`;
      const res = await fetch(url, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${humanToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          decision,
          allowForProject,
          reason,
          resolvedBy,
        }),
        signal: AbortSignal.timeout(1500),
      });

      if (res.ok) {
        const data = (await res.json()) as any;
        if (data?.approval) {
          return data.approval as ApprovalRow;
        }
      } else if (res.status !== 401) {
        // If it's a 400 error, only throw if the local store doesn't have it either
        let errMsg = `HTTP ${res.status}`;
        try {
          const errJson = (await res.json()) as any;
          if (errJson?.error) errMsg = errJson.error;
        } catch {}
        const local = openStore().getApproval(approvalId);
        if (!local) {
          throw new Error(errMsg);
        }
      }
    } catch (err: any) {
      const msg = String(err?.message || "");
      if (
        msg &&
        !msg.includes("fetch failed") &&
        !msg.includes("ECONNREFUSED") &&
        !msg.includes("TimeoutError") &&
        !err.name?.includes("TimeoutError") &&
        !msg.includes("aborted")
      ) {
        throw err;
      }
    }
  }

  // 2. Direct internal approvals engine
  if (!new HumanTokenVerifier().verify(humanToken)) {
    throw new Error("403 Forbidden: valid human approval token required");
  }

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
  return row;
}

export function listPendingApprovals(args: string[]): void {
  const project = flagValue(args, "project");
  const store = openStore();
  const rows = store.listApprovals({
    project,
    status: "pending",
  });

  if (hasFlag(args, "json")) {
    console.log(JSON.stringify({ approvals: rows }));
    return;
  }

  if (!rows.length) {
    console.log("No pending approvals.");
    return;
  }

  console.log(formatApprovalTable(rows));
}

export const approveCommand = {
  name: "approve",
  help: "narada approve [approval-id] [--deny] [--allow-project] [--reason <text>]   Approve a pending approval request (or list pending when run without ID)",
  async run(args: string[]): Promise<void> {
    const approvalId = firstPositional(args, new Set(["reason", "by", "project"]));
    if (!approvalId) {
      listPendingApprovals(args);
      return;
    }

    const decision = hasFlag(args, "deny") ? ("denied" as const) : ("approved" as const);
    const allowForProject = hasFlag(args, "allow-project") || hasFlag(args, "allow-for-project");
    const reason = flagValue(args, "reason");
    const resolvedBy = flagValue(args, "by") || "human";

    const row = await resolveApprovalViaHttpOrLocal({
      approvalId,
      decision,
      allowForProject,
      reason,
      resolvedBy,
    });

    if (hasFlag(args, "json")) {
      console.log(JSON.stringify(row));
      return;
    }

    const action = row.actionSummary || (row as any).action_summary || "";
    const verb = decision === "approved" ? "Approved" : "Denied";
    const scopeNote = row.scope === "project" ? " [scope=project]" : "";
    console.log(`✓ ${verb} [${row.approvalId}] for agent ${row.agent}: "${action}"${scopeNote}`);
  },
};

export const denyCommand = {
  name: "deny",
  help: "narada deny [approval-id] [--reason <text>]   Deny a pending approval request (or list pending when run without ID)",
  async run(args: string[]): Promise<void> {
    const approvalId = firstPositional(args, new Set(["reason", "by", "project"]));
    if (!approvalId) {
      listPendingApprovals(args);
      return;
    }

    const reason = flagValue(args, "reason");
    const resolvedBy = flagValue(args, "by") || "human";

    const row = await resolveApprovalViaHttpOrLocal({
      approvalId,
      decision: "denied",
      reason,
      resolvedBy,
    });

    if (hasFlag(args, "json")) {
      console.log(JSON.stringify(row));
      return;
    }

    const action = row.actionSummary || (row as any).action_summary || "";
    console.log(`✓ Denied [${row.approvalId}] for agent ${row.agent}: "${action}"`);
  },
};

export const approvalCommand = {
  name: "approval",
  help: "narada approval [approve|deny <id>] [--project <p>]   Alias and subcommand route for pending approvals",
  async run(args: string[]): Promise<void> {
    const sub = args[0];
    if (sub === "approve") {
      await approveCommand.run(args.slice(1));
      return;
    }
    if (sub === "deny") {
      await denyCommand.run(args.slice(1));
      return;
    }
    if (sub === "list") {
      listPendingApprovals(args.slice(1));
      return;
    }
    const potentialId = firstPositional(args, new Set(["reason", "by", "project"]));
    if (potentialId) {
      await approveCommand.run(args);
      return;
    }
    listPendingApprovals(args);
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
export const commands = [approveCommand, denyCommand, approvalCommand, approvalsCommand];
