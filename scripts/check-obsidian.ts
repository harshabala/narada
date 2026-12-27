#!/usr/bin/env bun
import * as fs from "node:fs";
import * as path from "node:path";

/**
 * CI Guard: Enforces that Obsidian references are restricted to explicit
 * integration points, backward-compatibility aliases, and documentation.
 *
 * User-facing CLI copy, core protocol strings, and new features must use
 * neutral storage terminology (e.g. export directory, local store).
 */

const ALLOWLIST = new Set([
  // Optional export integration code & deprecated env alias support
  "cli-commands/export.ts",
  "lib/config.ts",
  "lib/paths.ts",
  "lib/vault.ts", // contains deprecated OBSIDIAN_VAULT_PATH doctor label

  // Tests verifying backward compatibility, deprecation, or negative assertions
  "lib/config.test.ts",
  "lib/paths.test.ts",
  "lib/cli-firstrun.test.ts",
  "lib/doctor-hardening.test.ts",
  "lib/zerotouch.e2e.test.ts",
  "lib/projection.hook.test.ts",
  "lib/projection.fidelity.test.ts",
  "lib/projection.ts",
  "lib/hub-endpoints.test.ts",
  "lib/mcp.integration.test.ts",
  "lib/swift-compat.test.ts",
  "lib/executors/live.smoke.ts",
  "lib/executors/stream.ts",
  "lib/supervisor.cli.test.ts",
  "lib/approvals.test.ts",
  "lib/assignments.test.ts",
  "lib/statusline-auth.test.ts",
  "lib/tokens-endpoint.test.ts",
  "lib/tools.test.ts",
  "lib/daemon.test.ts",
  "lib/harden-testutil.ts",
  "lib/backup.test.ts",
  "design/tokens.json",
  "menubar/Tests/NaradaTests/ExportDirResolutionTests.swift",
  "test-setup.ts",
  "test_suite.ts",

  // Documentation explaining the optional Obsidian integration or historical plans
  "README.md",
  "docs/archive/projection.md",
  "docs/archive/executors.md",
  "docs/archive/ui-ux/chatgpt-image-brief.md",
  "docs/ui-ux/README.md",
  "docs/archive/ui-ux/review-2026-09-23.md",
  "docs/archive/plans/2026-09-22-enforced-adoption-and-memory.md",
  "docs/archive/plans/2026-09-22-narada-rename-and-hardening.md",
  "docs/archive/plans/2026-09-22-path-to-10-for-grok.md",
  "docs/archive/plans/2026-09-28-narada-agent-bus-plan.md",
  "docs/archive/plans/2026-09-30-hub-fix-and-flows-package.md",
  "docs/archive/plans/2026-09-30-narada-10-of-10-package.md",
  "docs/archive/plans/2026-09-30-round3-corrections-package.md",
  "docs/archive/plans/2026-10-03-round4-corrections-package.md",
  "docs/archive/plans/2026-10-03-h1-h5-execution-plan.md",
  "docs/archive/plans/2026-10-03-round5-small-fixes.md",
  "docs/archive/flows/INDEX.md",
  "docs/archive/flows/FLOW-01-first-launch.md",
  "docs/archive/flows/FLOW-09-settings-storage.md",
  "docs/archive/flows/FLOW-13-upgrade-migration.md",
  "docs/archive/reviews/roast-rubric.md",
  "docs/archive/reviews/rams-principles.md",
  "docs/archive/reviews/nielsen-heuristics.md",

  // Scripts, CI workflow, package files
  "scripts/check-obsidian.ts",
  "scripts/dead-exports.ts",
  "scripts/e2e-isolation.ts",
  "scripts/install.sh",
  "scripts/load.ts",
  ".github/workflows/ci.yml",
  "scripts/ci-local.sh",
  "package.json",
  ".gitignore",
  "bun.lock",

  // Menubar app (Settings -> Integrations sheet and UI components)
  "docs/archive/menubar/DESIGN.md",
  "docs/archive/DESIGN.md",
  "docs/archive/PRODUCT.md",
  "docs/archive/brand.md",
  "menubar/DESIGN.md",
  "DESIGN.md",
  "PRODUCT.md",
  "brand.md",
  "design/tokens.json", // mirrors Theme.swift, incl. the NaradaTheme.obsidian integration colour alias
  "menubar/Sources/Narada/AppDelegate.swift",
  "menubar/Sources/Narada/Components.swift",
  "menubar/Sources/Narada/HubDetailView.swift",
  "menubar/Sources/Narada/HubSidebarView.swift",
  "menubar/Sources/Narada/HubView.swift",
  "menubar/Sources/Narada/Models.swift",
  "menubar/Sources/Narada/ProjectCard.swift",
  "menubar/Sources/Narada/ProjectStore.swift",
  "menubar/Sources/Narada/Sheets.swift",
  "menubar/Sources/Narada/SettingsWindow.swift",
  "menubar/Sources/Narada/HubWindow.swift",
  "menubar/Sources/Narada/Theme.swift",
  "menubar/Sources/Narada/CommandPalette.swift",
  "menubar/Sources/Narada/GlassSurface.swift",
  "menubar/Sources/Narada/SkillLibraryStore.swift",
  "menubar/Sources/Narada/Squircle.swift",
  "menubar/Sources/Narada/StateRenderer.swift",
  "docs/stitch/DESIGN_GAPS_AND_DECISIONS.md",
  "docs/stitch/INTERACTIONS_AND_RESPONSIVENESS.md",
  "docs/stitch/SURFACES_AND_SPECS.md",
  "scripts/check_design.py",
  "menubar/Tests/NaradaTests/NaradaLogicTests.swift",
]);

const IGNORED_DIRS = new Set([".git", ".impeccable", "node_modules", "dist", ".build"]);

function scanDir(dir: string, violations: Array<{ file: string; line: number; text: string }>) {
  const entries = fs.readdirSync(dir, { withFileTypes: true });
  for (const entry of entries) {
    if (IGNORED_DIRS.has(entry.name)) continue;
    const fullPath = path.join(dir, entry.name);
    const relPath = path.relative(".", fullPath);

    if (entry.isDirectory()) {
      scanDir(fullPath, violations);
    } else if (entry.isFile()) {
      if (ALLOWLIST.has(relPath)) continue;

      try {
        const content = fs.readFileSync(fullPath, "utf-8");
        const lines = content.split("\n");
        for (let i = 0; i < lines.length; i++) {
          const line = lines[i]!;
          if (/obsidian/i.test(line)) {
            violations.push({ file: relPath, line: i + 1, text: line.trim() });
          }
        }
      } catch {
        // Binary or unreadable file, skip
      }
    }
  }
}

const violations: Array<{ file: string; line: number; text: string }> = [];
scanDir(".", violations);

if (violations.length > 0) {
  console.error(`\x1b[31m[check-obsidian] Found ${violations.length} disallowed Obsidian reference(s):\x1b[0m\n`);
  for (const v of violations) {
    console.error(`  ${v.file}:${v.line} -> ${v.text}`);
  }
  console.error("\nOnly files in the explicit allowlist (optional integration code/docs) may mention Obsidian.");
  process.exit(1);
}

console.log("\x1b[32m✓ check-obsidian: All files comply with neutral storage terminology.\x1b[0m");
process.exit(0);
