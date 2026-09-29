import { auditLogPath } from "../lib/audit.ts";
import { openStore } from "../lib/store.ts";

export const command = {
  name: "audit",
  help: "narada audit [--since <id>] [--limit <n>] [--json]   Print the metadata-only audit log (tool calls, REST writes, auth failures)",
  run(args: string[]): void {
    const val = (name: string): string | undefined => {
      const i = args.findIndex((a) => a === `--${name}` || a.startsWith(`--${name}=`));
      if (i < 0) return undefined;
      const a = args[i]!;
      return a.includes("=") ? a.slice(a.indexOf("=") + 1) : args[i + 1];
    };
    const since = val("since");
    const limit = val("limit");
    const sinceId = since === undefined ? undefined : Number(since);
    const lim = limit === undefined ? 50 : Number(limit);
    if ((sinceId !== undefined && (!Number.isInteger(sinceId) || sinceId < 0)) || !Number.isInteger(lim) || lim < 1) {
      throw new Error("Usage: narada audit [--since <id>] [--limit <n>] [--json]");
    }
    const rows = openStore().listAudit({ sinceId, limit: lim });
    if (args.includes("--json")) {
      for (const r of rows) console.log(JSON.stringify(r));
      return;
    }
    if (!rows.length) console.log(`No audit rows yet (mirror: ${auditLogPath()}).`);
    for (const r of rows) {
      console.log(
        `${String(r.id).padStart(6)}  ${r.ts}  ${r.transport.padEnd(5)}  ${r.ok ? "ok  " : "FAIL"}  ${r.tool}` +
          `${r.project ? `  project=${r.project}` : ""}${r.actor ? `  actor=${r.actor}` : ""}${r.errorCode ? `  code=${r.errorCode}` : ""}` +
          `  ${r.durationMs}ms  in=${r.bytesIn}B out=${r.bytesOut}B`,
      );
    }
  },
};
