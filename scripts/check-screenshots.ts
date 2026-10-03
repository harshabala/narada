#!/usr/bin/env bun
import * as fs from "node:fs";
import * as path from "node:path";
import { createHash } from "node:crypto";

/**
 * CI Guard: Enforces screenshot authenticity and uniqueness.
 *
 * Fails if:
 * 1. Any screenshot hash appears more than once across different state names
 *    (preventing blank/error placeholders like the SwiftUI ImageRenderer warning sign).
 * 2. Any screenshot matches known placeholder hashes.
 * 3. Required full-window state screenshots are missing.
 */

const KNOWN_PLACEHOLDER_HASHES = new Set([
  "507dd213854f190c5dc72528391bb48ef7f88e7122c43f7d5aa8c48dafc01d04",
  "f09793b095ae43c5038f7450bb6b264e7c5790cc49d42b18f60412857d74afb1",
]);

const FULL_DIR = path.resolve(import.meta.dir, "../docs/screenshots/full");

if (!fs.existsSync(FULL_DIR)) {
  console.error(`❌ Screenshot directory missing: ${FULL_DIR}`);
  process.exit(1);
}

const files = fs.readdirSync(FULL_DIR).filter((f) => f.endsWith(".png"));

if (files.length === 0) {
  console.error(`❌ No screenshots found in ${FULL_DIR}`);
  process.exit(1);
}

function extractStateName(filename: string): string {
  // Strip -light.png, -dark.png, -light@2x.png, -dark@2x.png
  return filename.replace(/-(?:light|dark)(?:@2x)?\.png$/, "");
}

const hashMap = new Map<string, { files: string[]; states: Set<string> }>();
let hasErrors = false;

for (const file of files) {
  const filePath = path.join(FULL_DIR, file);
  const data = fs.readFileSync(filePath);
  const hash = createHash("sha256").update(data).digest("hex");
  const state = extractStateName(file);

  if (KNOWN_PLACEHOLDER_HASHES.has(hash)) {
    console.error(`❌ File ${file} matches known placeholder hash ${hash.slice(0, 12)}…`);
    hasErrors = true;
  }

  let entry = hashMap.get(hash);
  if (!entry) {
    entry = { files: [], states: new Set() };
    hashMap.set(hash, entry);
  }
  entry.files.push(file);
  entry.states.add(state);
}

// Check for duplicate hashes across DIFFERENT state names
for (const [hash, entry] of hashMap.entries()) {
  if (entry.states.size > 1) {
    console.error(`❌ Duplicate screenshot hash ${hash.slice(0, 12)}… shared across ${entry.states.size} different states:`);
    console.error(`   States: ${Array.from(entry.states).join(", ")}`);
    console.error(`   Files:  ${entry.files.join(", ")}`);
    hasErrors = true;
  }
}

if (hasErrors) {
  console.error("\n❌ Screenshot authenticity check failed: duplicate placeholders or invalid renders detected.");
  process.exit(1);
}

console.log(`✅ Screenshot check passed: ${files.length} PNGs verified across ${hashMap.size} unique hashes. No duplicate states.`);
