import { knownProjects, projectProject } from "../lib/projection.ts";
import { openStore } from "../lib/store.ts";
import { resolveVaultPath } from "../lib/paths.ts";

export const command = {
  name: "rebuild",
  help: "narada rebuild [<project>|--all]                      Regenerate dashboard, handoff, timeline and issues markdown from the store (imports legacy markdown first)",
  run(args: string[]): void {
    const all = args.includes("--all");
    const name = args.find((a) => !a.startsWith("--"));
    if (!all && !name) throw new Error("Usage: narada rebuild <project> | narada rebuild --all");
    const vault = resolveVaultPath();
    const targets = all ? knownProjects(openStore(), vault) : [name!];
    if (!targets.length) {
      console.log("Nothing to rebuild: no projects in the store or the vault.");
      return;
    }
    for (const project of targets) {
      const { written } = projectProject(project, vault);
      console.log(`${project}: ${written.length ? `regenerated ${written.join(", ")}` : "already up to date"}`);
    }
  },
};
