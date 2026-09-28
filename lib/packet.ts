import type { EventRow, IssueRow, TaskRow } from "./store.ts";

export const PACKET_MAX_LINES = 80;
const MAX_FIELD = 160;

export interface PacketInput {
  project: string;
  goal: { description: string; check?: string };
  events: EventRow[];
  tasks: TaskRow[];
  issues: IssueRow[];
}

const oneLine = (s: string, max = MAX_FIELD): string => {
  const t = s.replace(/\s+/g, " ").trim();
  return t.length > max ? `${t.slice(0, max - 1)}…` : t;
};

export function buildPacket(input: PacketInput): string {
  const { project, goal, events, tasks, issues } = input;
  const task = tasks.find((t) => t.status !== "done");
  const lastPass = [...events].reverse().find((e) => e.type === "goal_check" && (e.payload as any)?.passed === true);

  const goalLines = (goal.description || "(no description in .narada/project.toml)").split("\n").slice(0, 8).map((l) => oneLine(l));
  const openIssues = issues.filter((i) => i.status === "open").slice(-5);

  const head: string[] = [
    `# Handoff packet: ${oneLine(project, 64)}`,
    "",
    "## Goal",
    ...goalLines,
    goal.check ? `Check: \`${oneLine(goal.check)}\`` : "Check: none (the supervisor will not auto-complete this project)",
    "",
    "## Core",
    "- Work only inside the project repo; do not delegate to other agents.",
    "- Do not edit .narada/project.toml or run the goal check as a substitute for doing the work.",
    "- Report through Narada events; blocked or needs human input means emit `blocked`.",
    "",
    "## Verified",
    lastPass
      ? `- Last passing goal check at ${lastPass.ts}: ${oneLine(String((lastPass.payload as any)?.tail ?? "") || lastPass.summary)}`
      : "- Nothing verified yet: no passing goal check on record.",
    "",
  ];
  const tail: string[] = [
    "",
    "## Open",
    task ? `- ${task.id}: ${oneLine(task.title, 300)}` : "- No open task.",
    ...openIssues.map((i) => `- issue (${i.severity}): ${oneLine(i.title)}`),
    "",
    "## Next",
    task
      ? `- Finish "${oneLine(task.title, 120)}" this cycle${goal.check ? " so the goal check exits 0" : ""}.`
      : "- Nothing to do this cycle.",
    "- Stop when done; do not start other work.",
    "",
    "## Evidence",
    "- Emit one progress event stating what changed.",
    "- Report every file you created or changed as an artifact.",
    "- Return a short summary; on failure say exactly what failed.",
  ];

  const recent = [...events].reverse().map((e) => `- #${e.id} ${e.type} by ${oneLine(e.actor, 40)}: ${oneLine(e.summary, 100)}`);
  const fixed = head.length + tail.length + 1;
  const room = Math.max(0, PACKET_MAX_LINES - fixed);
  let shown = recent;
  let note: string[] = [];
  if (recent.length > room) {
    const listed = Math.max(0, room - 1);
    shown = recent.slice(0, listed);
    note = [`(${recent.length - listed} older events omitted; they remain in the event log)`];
  }
  const eventBlock = shown.length || note.length ? ["Recent events (newest first):", ...shown] : ["No events yet."];
  const lines = [...head, ...eventBlock, ...tail, ...note];
  if (lines.length > PACKET_MAX_LINES) {
    const omitted = recent.length;
    return [...lines.slice(0, PACKET_MAX_LINES - 1), `(${omitted} events omitted; see event log)`].join("\n");
  }
  return lines.join("\n");
}
