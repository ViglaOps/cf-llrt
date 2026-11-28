// Run inside the extracted packages/cli directory so its import map resolves.
import { readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { build } from "esbuild";

const generated = "src/commands/_generated";
function catalog(name) {
  const json = readFileSync(`${generated}/_meta/${name}.json`, "utf8");
  return JSON.parse(json).commands;
}

const commands = catalog("commands");
const manual = new Set(catalog("hand-written-commands").map(({ command }) => command));
const deny = (process.env.CF_NATIVE_DENY ?? "").split(/\s+/).filter(Boolean);

function matches(path, prefix) {
  return path === prefix || path.startsWith(prefix + "/");
}

for (const prefix of deny) {
  if (!commands.some(({ fullPath }) => matches(fullPath.join("/"), prefix))) {
    throw new Error("Unknown command or group in CF_NATIVE_DENY: " + prefix);
  }
}

function exclusionReason(command, path) {
  if (deny.some((prefix) => matches(path, prefix))) return "excluded by build option";
  if (manual.has(command)) return "hand-written workflow";
  const handler = readFileSync(`${generated}/${path}.ts`, "utf8");
  if (handler.includes('from "#lib/raw-fetch.js"')) return "raw response";
  if (/import\s*\{[^}]*\brequestApi\b[^}]*\}\s*from\s*"#lib\/auth\.js"/.test(handler)) {
    return "passthrough request";
  }
  if (/\bnew FormData\s*\(/.test(handler)) return "multipart upload";
}

const imports = [];
const entries = [];
const excluded = [];
for (const { command, fullPath } of commands) {
  const path = fullPath.join("/");
  const reason = exclusionReason(command, path);
  if (reason) {
    excluded.push([command, reason]);
    continue;
  }
  const name = "leaf" + entries.length;
  imports.push(`import ${name} from ${JSON.stringify(`../${generated}/${path}.ts`)};`);
  entries.push(`[${JSON.stringify(fullPath)}, ${name}]`);
}
writeFileSync("native/commands.mjs", [
  ...imports,
  `export const entries = [${entries.join(",\n")}];`,
  `export const excluded = ${JSON.stringify(excluded)};`,
].join("\n"));
console.log(`${entries.length} included, ${excluded.length} excluded`);

const runtime = resolve("native/runtime.mjs");
const browserImports = {
  "https://unpkg.com/cliui@8.0.1/index.mjs": "cliui/index.mjs",
  "https://unpkg.com/yargs-parser@21.1.1/browser.js": "yargs-parser/browser.js",
};

await build({
  entryPoints: ["native/cli.mjs"],
  outfile: "native.mjs",
  bundle: true,
  platform: "node",
  format: "esm",
  target: "es2022",
  minify: true,
  alias: {
    "#lib/auth.js": runtime,
    "#lib/local.js": runtime,
    "#lib/progress.js": runtime,
    "#lib/prompt.js": runtime,
    "#lib/telemetry/index.js": runtime,
    "#lib/ui/theme.js": runtime,
  },
  plugins: [{
    // The browser build of yargs imports two ESM files by URL.
    name: "bundle-yargs-browser-dependencies",
    setup(builder) {
      builder.onResolve({ filter: /^https?:\/\// }, ({ path }) => {
        if (!browserImports[path]) throw new Error("Unexpected remote import: " + path);
        return { path: resolve("../../node_modules", browserImports[path]) };
      });
    },
  }],
});
