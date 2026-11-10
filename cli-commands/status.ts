import { openStore, type Store, type ActiveClaimRow, type EventRow, type ApprovalRow } from "../lib/store.ts";
import { formatCountdown } from "./approve.ts";

export interface StatusData {
  bridge: {
    healthy: boolean;
    pid: number | null;
    port: number;
    status: string;
  };
  attention: Array<{ project: string; reasons: string[] }>;
  activeClaims: ActiveClaimRow[];
  pendingApprovals: ApprovalRow[];
  recentEvents: EventRow[];
}

export async function fetchStatusData(store: Store, port: number): Promise<StatusData> {
  let bridgeHealthy = false;
  let bridgePid: number | null = null;
  let bridgeStatus = "offline";

  try {
    const res = await fetch(`http://127.0.0.1:${port}/health`, {
      signal: AbortSignal.timeout(600),
    });
    if (res.ok) {
      const data = (await res.json()) as any;
      bridgeHealthy = true;
      bridgePid = data?.pid ?? null;
      bridgeStatus = data?.status || "active";
    }
  } catch {}

  const attention = store.attention();
  const activeClaims = store.listActiveClaims();
  const pendingApprovals = store.listApprovals({ status: "pending" });
  const recentEvents = store.recentEvents(5);

  return {
    bridge: {
      healthy: bridgeHealthy,
      pid: bridgePid,
      port,
      status: bridgeStatus,
    },
    attention,
    activeClaims,
    pendingApprovals,
    recentEvents,
  };
}

export function renderDashboard(data: StatusData, isWatch = false): string {
  const c = {
    reset: "\x1b[0m",
    bold: "\x1b[1m",
    dim: "\x1b[2m",
    green: "\x1b[32m",
    yellow: "\x1b[33m",
    red: "\x1b[31m",
    cyan: "\x1b[36m",
    magenta: "\x1b[35m",
    gray: "\x1b[90m",
  };

  const width = 72;
  const title = "── Narada Live Status ";
  const headerBar = `${c.cyan}${title}${"─".repeat(Math.max(0, width - title.length))}${c.reset}`;

  const bridgeStatusText = data.bridge.healthy
    ? `${c.green}● Active${c.reset} (PID ${data.bridge.pid ?? "?"}, Port ${data.bridge.port})`
    : `${c.red}○ Offline${c.reset} (Port ${data.bridge.port})`;

  const attCount = data.attention.length;
  const attentionText =
    attCount === 0
      ? `${c.green}0 items${c.reset}`
      : `${c.yellow}${attCount} item${attCount === 1 ? "" : "s"}${c.reset}`;

  const headerLine = `Bridge: ${bridgeStatusText}   Attention: ${attentionText}`;

  // 1. Active Claims
  const claimsTitle = `${c.bold}ACTIVE CLAIMS${c.reset}`;
  let claimsBlock = "";
  if (!data.activeClaims.length) {
    claimsBlock = `  ${c.dim}(no active claims)${c.reset}`;
  } else {
    const headers = ["PROJECT", "TASK", "AGENT", "LEASE"];
    const colWidths = [headers[0]!.length, headers[1]!.length, headers[2]!.length, headers[3]!.length];
    const rows = data.activeClaims.map((claim) => {
      const diffMs = new Date(claim.claimUntil).getTime() - Date.now();
      const lease = formatCountdown(diffMs);
      const cols = [claim.project, claim.taskId, claim.agent, lease];
      cols.forEach((col, idx) => {
        colWidths[idx] = Math.max(colWidths[idx]!, col.length);
      });
      return cols;
    });
    const lines: string[] = [];
    lines.push("  " + headers.map((h, i) => `${c.dim}${h.padEnd(colWidths[i]!)}${c.reset}`).join("  "));
    for (const cols of rows) {
      lines.push("  " + cols.map((col, i) => col.padEnd(colWidths[i]!)).join("  "));
    }
    claimsBlock = lines.join("\n");
  }

  // 2. Pending Approvals
  const approvalsTitle = `${c.bold}PENDING APPROVALS${c.reset}`;
  let approvalsBlock = "";
  if (!data.pendingApprovals.length) {
    approvalsBlock = `  ${c.dim}(no pending approvals)${c.reset}`;
  } else {
    const headers = ["ID", "PROJECT", "AGENT", "ACTION"];
    const colWidths = [headers[0]!.length, headers[1]!.length, headers[2]!.length, headers[3]!.length];
    const rows = data.pendingApprovals.map((app) => {
      const cols = [app.approvalId, app.project, app.agent, app.actionSummary];
      cols.forEach((col, idx) => {
        colWidths[idx] = Math.max(colWidths[idx]!, col.length);
      });
      return cols;
    });
    const lines: string[] = [];
    lines.push("  " + headers.map((h, i) => `${c.dim}${h.padEnd(colWidths[i]!)}${c.reset}`).join("  "));
    for (const cols of rows) {
      lines.push("  " + cols.map((col, i) => col.padEnd(colWidths[i]!)).join("  "));
    }
    lines.push(`  ${c.dim}To approve: narada approve <id>   To deny: narada deny <id>${c.reset}`);
    approvalsBlock = lines.join("\n");
  }

  // 3. Recent Events / Pulse
  const eventsTitle = `${c.bold}RECENT EVENTS (PULSE)${c.reset}`;
  let eventsBlock = "";
  if (!data.recentEvents.length) {
    eventsBlock = `  ${c.dim}(no recent events)${c.reset}`;
  } else {
    const lines = data.recentEvents.map((ev) => {
      const time = ev.ts ? ev.ts.slice(11, 19) : "--:--:--";
      const id = `#${ev.id}`.padEnd(6);
      return `  ${c.dim}${id}${c.reset} ${c.gray}${time}${c.reset}  ${c.cyan}${ev.project.padEnd(12)}${c.reset}  ${c.magenta}${ev.type.padEnd(14)}${c.reset}  ${c.yellow}${ev.actor.padEnd(10)}${c.reset}  ${ev.summary}`;
    });
    eventsBlock = lines.join("\n");
  }

  let footer = "";
  if (isWatch) {
    footer = `\n${c.gray}${"─".repeat(width)}${c.reset}\n${c.dim}Refresh: 1s · Press 'q' or Ctrl+C to exit${c.reset}`;
  }

  return [
    headerBar,
    headerLine,
    "",
    claimsTitle,
    claimsBlock,
    "",
    approvalsTitle,
    approvalsBlock,
    "",
    eventsTitle,
    eventsBlock,
    footer,
  ]
    .filter(Boolean)
    .join("\n");
}

function parseIntervalMs(args: string[]): number | undefined {
  const i = args.findIndex((a) => a === "--interval-ms" || a.startsWith("--interval-ms="));
  if (i < 0) return undefined;
  const a = args[i]!;
  const raw = a.includes("=") ? a.slice(a.indexOf("=") + 1) : args[i + 1];
  const num = raw ? Number(raw) : NaN;
  return Number.isFinite(num) && num > 0 ? num : undefined;
}

export async function runWatchLoop(
  store: Store,
  opts: { intervalMs?: number; once?: boolean; port?: number } = {},
): Promise<void> {
  const intervalMs = opts.intervalMs ?? 1000;
  const port = opts.port ?? (Number(process.env.PORT) || 4040);

  if (opts.once || !process.stdout.isTTY) {
    const data = await fetchStatusData(store, port);
    console.log(renderDashboard(data, true));
    return;
  }

  let stopped = false;
  let timer: any = null;

  const cleanup = () => {
    if (stopped) return;
    stopped = true;
    if (timer) clearInterval(timer);
    if (process.stdin.isTTY) {
      try {
        process.stdin.setRawMode(false);
        process.stdin.pause();
      } catch {}
    }
    process.stdout.write("\x1b[?25h\n");
  };

  process.on("exit", cleanup);
  process.on("uncaughtException", (err) => {
    cleanup();
    console.error(err);
    process.exit(1);
  });

  if (process.stdin.isTTY) {
    process.stdin.setRawMode(true);
    process.stdin.resume();
    process.stdin.setEncoding("utf8");
    process.stdin.on("data", (key: string) => {
      if (key === "q" || key === "Q" || key === "\u0003" || key === "\u001b") {
        cleanup();
        process.exit(0);
      }
    });
  }

  process.on("SIGINT", () => {
    cleanup();
    process.exit(0);
  });
  process.on("SIGTERM", () => {
    cleanup();
    process.exit(0);
  });

  const tick = async () => {
    if (stopped) return;
    try {
      const data = await fetchStatusData(store, port);
      process.stdout.write("\x1b[2J\x1b[H\x1b[?25l");
      process.stdout.write(renderDashboard(data, true) + "\n");
    } catch {}
  };

  await tick();
  timer = setInterval(tick, intervalMs);
}

export const statusCommand = {
  name: "status",
  help: "narada status [--watch|-w] [--interval-ms <n>] [--json]   Show live dashboard of bridge, claims, approvals, and events",
  async run(args: string[]): Promise<void> {
    const isWatch = args.includes("--watch") || args.includes("-w") || args.some((a) => a === "--watch=true");
    const isJson = args.includes("--json");
    const isOnce = args.includes("--once");
    const intervalMs = parseIntervalMs(args);
    const port = Number(process.env.PORT) || 4040;
    const store = openStore();

    if (isJson) {
      const data = await fetchStatusData(store, port);
      console.log(JSON.stringify(data, null, 2));
      return;
    }

    if (isWatch) {
      await runWatchLoop(store, { port, once: isOnce, intervalMs });
      return;
    }

    const data = await fetchStatusData(store, port);
    console.log(renderDashboard(data, false));
  },
};

export const watchCommand = {
  name: "watch",
  help: "narada watch [--interval-ms <n>]   Live watch mode alias for narada status --watch",
  async run(args: string[]): Promise<void> {
    const isOnce = args.includes("--once");
    const intervalMs = parseIntervalMs(args);
    const port = Number(process.env.PORT) || 4040;
    const store = openStore();
    await runWatchLoop(store, { port, once: isOnce, intervalMs });
  },
};

export const command = statusCommand;
export const commands = [statusCommand, watchCommand];
