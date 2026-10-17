import { createBackup, restoreBackup, type BackupManifest } from "../lib/backup.ts";

function describeCounts(c: Partial<BackupManifest["counts"]>): string {
  const parts = [`${c.events ?? 0} events`, `${c.tasks ?? 0} tasks`, `${c.issues ?? 0} issues`, `${c.approvals ?? 0} approvals`];
  if (c.export_files !== undefined) parts.push(`${c.export_files} export files`);
  return parts.join(", ");
}

export const commands = [
  {
    name: "backup",
    help: "narada backup [--out <file.tar.gz>]                  Write a portable backup: store snapshot, config, audit log, export files (never tokens)",
    run(args: string[]): void {
      const i = args.indexOf("--out");
      const { file, manifest } = createBackup({ out: i >= 0 ? args[i + 1] : undefined });
      console.log(`Backup written: ${file} (mode 600)`);
      console.log(`  ${describeCounts(manifest.counts)}, schema ${manifest.schema_version}`);
      console.log("  Copy it off this disk to protect against losing the machine. Restore with `narada restore <file>`.");
    },
  },
  {
    name: "restore",
    help: "narada restore <file.tar.gz> [--yes]                 Preview (default) or apply a backup; current files are moved to ~/.narada/pre-restore-<time>",
    async run(args: string[]): Promise<void> {
      const file = args.find((a) => !a.startsWith("--"));
      if (!file) throw new Error("Usage: narada restore <file.tar.gz> [--yes]");
      const yes = args.includes("--yes");
      const r = await restoreBackup({ file, yes });
      console.log(`Backup from ${r.manifest.created}: ${describeCounts(r.manifest.counts)}`);
      console.log(`Current store:      ${r.current ? describeCounts(r.current) : "none"}`);
      if (!r.applied) {
        console.log("\nDry run: nothing changed. Re-run with --yes to replace the current store (it is moved aside, not deleted).");
        return;
      }
      console.log(`\nRestored. Previous files: ${r.preRestoreDir}`);
      console.log(`Export files: ${r.exportCopied} copied, ${r.exportSkipped} already present (left untouched)`);
      if (r.configKept) console.log("Kept this machine's config.toml; the backup's copy is config.toml.from-backup.");
      console.log(`Regenerated markdown for ${r.rebuilt} project(s). Start the daemon again with \`narada daemon install\`.`);
    },
  },
];
