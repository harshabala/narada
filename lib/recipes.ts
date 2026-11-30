import * as fs from "node:fs";
import * as path from "node:path";

export interface Recipe {
  name: string;
  purpose: string;
  tier: "heavy" | "standard" | "light";
  scope: string;
  inputs: string[];
  steps: string[];
  skills: string[];
  checks: string[];
  doneWhen: string;
  file: string;
}

export function readRecipes(dir: string, warn: (message: string) => void = () => {}): Recipe[] {
  const recipes: Recipe[] = [];
  let names: string[] = [];
  try {
    names = fs.readdirSync(dir).filter((name) => name.endsWith(".md") && name !== "README.md");
  } catch {
    return recipes;
  }
  for (const name of names) {
    const text = fs.readFileSync(path.join(dir, name), "utf8");
    if (!text.startsWith("---")) {
      warn(`${name} has no front matter`);
      continue;
    }
    const parsed = parseRecipe(name, text);
    if (!parsed) {
      warn(`${name} is malformed`);
      continue;
    }
    recipes.push(parsed);
  }
  return recipes;
}

function parseRecipe(file: string, text: string): Recipe | null {
  const end = text.indexOf("\n---", 3);
  if (end < 0) return null;
  const front = text.slice(4, end);
  const body = text.slice(end + 4);
  const fields = parseFront(front);
  const tier = fields.tier;
  if (tier !== "heavy" && tier !== "standard" && tier !== "light") return null;
  return {
    name: fields.name ?? file.replace(/\.md$/, ""),
    purpose: fields.purpose ?? "",
    tier,
    scope: fields.scope ?? "",
    inputs: list(fields.inputs),
    steps: section(body, "Steps"),
    skills: list(fields.skills),
    checks: section(body, "Checks"),
    doneWhen: fields.doneWhen ?? "",
    file,
  };
}

function parseFront(text: string): Record<string, string> {
  const fields: Record<string, string> = {};
  for (const raw of text.split("\n")) {
    const match = raw.match(/^([A-Za-z]+):\s*(.*)$/);
    if (match) fields[match[1]] = match[2].trim();
  }
  return fields;
}

function list(value: string | undefined): string[] {
  if (!value) return [];
  return value.replace(/^\[|\]$/g, "").split(",").map((item) => item.trim()).filter(Boolean);
}

function section(body: string, title: string): string[] {
  const start = body.indexOf(`## ${title}`);
  if (start < 0) return [];
  const rest = body.slice(start);
  const next = rest.slice(1).search(/\n## /);
  const block = next < 0 ? rest : rest.slice(0, next + 1);
  return block.split("\n").filter((line) => line.startsWith("- ")).map((line) => line.slice(2).trim()).filter(Boolean);
}
