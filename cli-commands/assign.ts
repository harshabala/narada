import { ASSIGNMENT_STATES, TIERS, cancelAssignment, listAssignments, listRoster, postAssignment, updateRoster, type AssignmentState, type Tier } from "../lib/assignments.ts";
import { openStore } from "../lib/store.ts";

function parse(args: string[]): { pos: string[]; flags: Record<string, string> } {
  const pos: string[] = [];
  const flags: Record<string, string> = {};
  for (let i = 0; i < args.length; i++) {
    const a = args[i]!;
    if (a.startsWith("--")) {
      const eq = a.indexOf("=");
      if (eq > 0) flags[a.slice(2, eq)] = a.slice(eq + 1);
      else if (args[i + 1] !== undefined && !args[i + 1]!.startsWith("--")) flags[a.slice(2)] = args[++i]!;
      else flags[a.slice(2)] = "true";
    } else pos.push(a);
  }
  return { pos, flags };
}
const split = (v: string | undefined): string[] => (v ? v.split("|").map((s) => s.trim()).filter(Boolean) : []);

export const commands = [
  {
    name: "assign",
    help: 'narada assign <project> --to <agent> --goal "..." [--scope ..] [--steps "a|b"] [--done-when ..] [--constraints "a|b"] [--report-back ..] [--from <name>] [--supersedes <id>]   Leave instructions for another agent',
    run(args: string[]): void {
      const { pos, flags } = parse(args);
      const project = pos[0];
      if (!project || !flags.to || !flags.goal) throw new Error('usage: narada assign <project> --to <agent> --goal "..."');
      const a = postAssignment(openStore(), {
        project,
        from: flags.from ?? "PM",
        to: flags.to,
        supersedes: flags.supersedes,
        spec: { goal: flags.goal, scope: flags.scope, steps: split(flags.steps), done_when: flags["done-when"], constraints: split(flags.constraints), report_back: flags["report-back"] },
      });
      console.log(`${a.id} for ${a.to} (pending). ${a.to} sees it first when it calls narada_get_context with its name.`);
    },
  },
  {
    name: "assignments",
    help: "narada assignments <project> [--to <agent>] [--state pending|picked_up|done|declined|superseded] [--cancel <id>]   List or withdraw instructions left for agents",
    run(args: string[]): void {
      const { pos, flags } = parse(args);
      const project = pos[0];
      if (!project) throw new Error("usage: narada assignments <project> [--to <agent>] [--state s] [--cancel <id>]");
      const store = openStore();
      if (flags.cancel) {
        const a = cancelAssignment(store, { project, id: flags.cancel, by: flags.from ?? "PM" });
        console.log(`${a.id} withdrawn.`);
        return;
      }
      if (flags.state && !ASSIGNMENT_STATES.includes(flags.state as AssignmentState)) throw new Error(`--state must be one of ${ASSIGNMENT_STATES.join(", ")}`);
      const rows = listAssignments(store, { project, to: flags.to, state: flags.state as AssignmentState | undefined });
      if (!rows.length) return void console.log("No assignments.");
      for (const a of rows) console.log(`${a.id}\t${a.state}\t${a.from} -> ${a.to}\t${a.spec.goal}${a.result ? `\t=> ${a.result}` : ""}`);
    },
  },
  {
    name: "roster",
    help: 'narada roster [--set <agent> [--tier expensive|standard|cheap] [--suited-to "..."] [--launch cmd]]   Agents available on this machine and their cost tier',
    run(args: string[]): void {
      const { flags } = parse(args);
      const store = openStore();
      if (flags.set) {
        if (flags.tier && !TIERS.includes(flags.tier as Tier)) throw new Error(`--tier must be one of ${TIERS.join(", ")}`);
        updateRoster(store, { name: flags.set, tier: flags.tier as Tier | undefined, suitedTo: flags["suited-to"], launch: flags.launch });
      }
      for (const r of listRoster(store)) console.log(`${r.name}\t${r.tier}\t${r.launch}\t${r.suitedTo || "(suited-to not set)"}`);
    },
  },
];
