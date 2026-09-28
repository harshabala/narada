import { knownProjects, projectProject } from "../lib/projection.ts";
import { resolveVaultPath } from "../lib/paths.ts";

export const command = {
  name: "rebuild",
  help: "narada rebuild [<project>|--all]                      Regenerate dashboard, handoff and issues markdown from the store",
  run(args: string[]): void {
    const all = args.includes("--all");
    const name = args.find((a) => !a.startsWith("--"));
    if (!all && !name) throw new Error("Usage: narada rebuild <project> | narada rebuild --all");
    const vault = resolveVaultPath();
    const targets = all ? knownProjects() : [name!];
    if (!targets.length) {
      console.log("Nothing to rebuild: the store has no projects. Run `narada import` to load them from existing markdown.");
      return;
    }
    for (const project of targets) {
      const { written } = projectProject(project, vault);
      console.log(`${project}: ${written.length ? `regenerated ${written.join(", ")}` : "already up to date"}`);
    }
  },
};
