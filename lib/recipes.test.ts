import { expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { readRecipes } from "./recipes.ts";

const seeds = [
  "security-pass.md",
  "ui-library-pass.md",
  "public-document-case.md",
  "review-and-merge.md",
  "owner-signoff-pack.md",
  "design-polish-pass.md",
];

test("the six seeds parse with steps, checks, and a done line", () => {
  const recipes = readRecipes(path.join(import.meta.dir, "..", "docs", "recipes"));
  expect(recipes.map((recipe) => recipe.file).sort()).toEqual([...seeds].sort());
  for (const recipe of recipes) {
    expect(recipe.steps.length).toBeGreaterThan(0);
    expect(recipe.checks.length).toBeGreaterThan(0);
    expect(recipe.doneWhen.length).toBeGreaterThan(0);
  }
});

test("a file without front matter is skipped and named", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-recipes-"));
  fs.writeFileSync(path.join(dir, "bare.md"), "No front matter.\n");
  const warnings: string[] = [];
  const recipes = readRecipes(dir, (message) => warnings.push(message));
  expect(recipes).toEqual([]);
  expect(warnings.join(" ")).toContain("bare.md");
});
