import { baseline, formatBaseline, loadAliases, scanSessions } from "../lib/tokens.ts";

export const command = {
  name: "tokens",
  help: "narada tokens [--agent a] [--project p] [--json]       Baseline: tokens before first edit, per agent per project (reads agent transcripts, read-only)",
  run(args: string[]): void {
    const flag = (n: string) => {
      const i = args.indexOf(`--${n}`);
      return i >= 0 ? args[i + 1] : undefined;
    };
    const agent = flag("agent");
    const project = flag("project")?.toLowerCase();
    const rows = baseline(scanSessions(undefined, loadAliases())).filter((r) => (!agent || r.agent === agent) && (!project || r.project === project));
    if (args.includes("--json")) console.log(JSON.stringify({ rows }, null, 2));
    else console.log(rows.length ? formatBaseline(rows) : "No agent sessions found.");
  },
};
