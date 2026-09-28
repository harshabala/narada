import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

// Tests must never touch the real ~/.narada or the real Obsidian vault, whatever the caller's environment.
process.env.NARADA_HOME ??= fs.mkdtempSync(path.join(os.tmpdir(), "narada-test-home-"));
process.env.OBSIDIAN_VAULT_PATH ??= fs.mkdtempSync(path.join(os.tmpdir(), "narada-test-vault-"));
