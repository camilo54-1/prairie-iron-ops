// @vitest-environment node
//
// Guards the rule "the secret key may only be used in server-side code".
// These tests read the source files as text; they never load the secret.

import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

const ROOT = join(__dirname, "..", "..");
const SOURCE_DIRS = ["app", "lib", "components"];
const ROOT_FILES = ["proxy.ts"];

function sourceFiles(): string[] {
  const files: string[] = [];
  const walk = (dir: string) => {
    for (const name of readdirSync(dir)) {
      const path = join(dir, name);
      if (statSync(path).isDirectory()) walk(path);
      else if (/\.(ts|tsx|js|jsx|mjs)$/.test(name) && !/\.test\.(ts|tsx)$/.test(name)) {
        files.push(path);
      }
    }
  };
  for (const dir of SOURCE_DIRS) {
    if (existsSync(join(ROOT, dir))) walk(join(ROOT, dir));
  }
  for (const file of ROOT_FILES) {
    if (existsSync(join(ROOT, file))) files.push(join(ROOT, file));
  }
  return files.map((file) => relative(ROOT, file));
}

const read = (file: string) => readFileSync(join(ROOT, file), "utf8");
const isServerOnly = (code: string) => /^import ["']server-only["'];/.test(code.trimStart());

describe("secret key boundary", () => {
  it("only lib/supabase/admin.ts mentions SUPABASE_SECRET_KEY", () => {
    const offenders = sourceFiles().filter(
      (file) => file !== join("lib", "supabase", "admin.ts") && read(file).includes("SUPABASE_SECRET_KEY"),
    );
    expect(offenders).toEqual([]);
  });

  it("lib/supabase/admin.ts starts with import 'server-only'", () => {
    expect(isServerOnly(read(join("lib", "supabase", "admin.ts")))).toBe(true);
  });

  it("lib/supabase/server.ts starts with import 'server-only'", () => {
    expect(isServerOnly(read(join("lib", "supabase", "server.ts")))).toBe(true);
  });

  it("files that are not server-only read only NEXT_PUBLIC_ environment variables", () => {
    const offenders: string[] = [];
    for (const file of sourceFiles()) {
      const code = read(file);
      if (isServerOnly(code)) continue;
      for (const match of code.matchAll(/process\.env\.([A-Z0-9_]+)/g)) {
        if (!match[1].startsWith("NEXT_PUBLIC_") && match[1] !== "NODE_ENV") {
          offenders.push(`${file}: ${match[1]}`);
        }
      }
    }
    expect(offenders).toEqual([]);
  });

  it("no client component imports the admin or server Supabase clients", () => {
    const offenders = sourceFiles().filter((file) => {
      const code = read(file);
      return (
        /^["']use client["']/.test(code.trimStart()) &&
        /from ["']@\/lib\/supabase\/(admin|server)["']/.test(code)
      );
    });
    expect(offenders).toEqual([]);
  });
});
