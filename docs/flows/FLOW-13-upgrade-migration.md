# FLOW-13: Upgrade & Data Migration

## 1. Goal
Ensure existing users upgrading from legacy versions of Narada (or migrating from older Obsidian-coupled setups) retain 100% of their existing projects, event history, and vault locations without data loss, while ensuring that fresh installs start clean with neutral storage defaults.

## 2. Preconditions
- User has existing projects in an older database format or legacy iCloud vault directory.
- `~/.narada/config.toml` may or may not exist.

## 3. Numbered Steps
1. User upgrades Narada binary or opens new version.
2. **Database Migration Engine**:
   - Checks `schema_version` meta in `narada.db`.
   - Runs migrations sequentially inside an atomic transaction (v1 → v2 → v3).
   - In v3, creates the `approvals` table and indexes without altering existing events, tasks, or issues tables.
3. **Storage Path Migration**:
   - `migrateLegacyVaultIfNeeded()` runs on startup.
   - If an existing user was storing data in iCloud Obsidian documents (`~/Library/Mobile Documents/iCloud~md~obsidian/Documents/My Projects`), Narada pins `export_dir = "<path>"` into `~/.narada/config.toml`.
   - **Crucial Invariant:** It does **not** write `obsidian_vault` by default, ensuring Obsidian coupling remains an explicit user choice.
   - Zero files are deleted, renamed, or relocated.
4. **Clean Install Invariant**:
   - If running on a clean system where no legacy iCloud vault exists, `migrateLegacyVaultIfNeeded()` does nothing.
   - The export directory defaults cleanly to `~/.narada/export`.
5. User opens the Hub: all existing projects appear intact in the sidebar with complete event histories and status badges.

## 4. UI States
- **Seamless Upgrade:** App launches directly to Hub with existing projects preserved.
- **Diagnostics:** `narada doctor` confirms `schema_version = "3"` and reports active storage location.

## 5. Live Verification Status: ✅ Verified
- **Automated Tests:**
  - `lib/store-migration.test.ts`
    ```
    ✓ a v1 database migrates in place to v3 and keeps its data [18.65ms]
    ✓ a fresh database starts at v3 [9.00ms]
    ```
  - `lib/config.test.ts` & `lib/paths.test.ts`
    ```
    ✓ config.ts > migrateLegacyVaultIfNeeded skips clean home and migrates existing iCloud My Projects non-destructively [4.10ms]
    ✓ legacy Obsidian vault is kept, not silently abandoned > resolveVault pins existing iCloud vault in config.toml [2.06ms]
    ```
- **Screenshots:**
  - `docs/screenshots/flow-settings-storage-light@2x.png`
  - `docs/screenshots/03-all-clear-light@2x.png`

## 6. Fixing PRs
- PR #15 (`0c7d54b`): Schema version 3 migrations.
- PR #18 (`9f5a976`): Fixed legacy migration to write only `export_dir`, not `obsidian_vault`.
- PR #20 (`cf1c902`): CI synchronization and dead export validation.
