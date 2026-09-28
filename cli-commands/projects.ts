import { resolveVaultPath } from "../lib/paths.ts";
import { openStore } from "../lib/store.ts";
import { listProjects } from "../lib/vault.ts";

export const command = {
  name: "projects",
  help: "narada projects                                        Show the project registry with root paths and status",
  run(): void {
    const vault = resolveVaultPath();
    const status = new Map(listProjects(vault).map((p) => [p.name, p]));
    const rows = openStore().listProjects();
    const registered = new Set(rows.map((r) => r.name));
    if (!rows.length && !status.size) {
      console.log("No projects yet.");
      console.log("Fix: run `narada init <dir>` inside a repo, or `narada discover --add` to register repos under your home folder.");
      return;
    }
    for (const r of rows) {
      const p = status.get(r.name);
      console.log(`${r.name}\t${p?.status ?? "no-vault-files"}\t${r.rootPath ?? "-"}`);
    }
    for (const p of status.values()) {
      if (!registered.has(p.name)) console.log(`${p.name}\t${p.status}\t- (not registered)`);
    }
  },
};
