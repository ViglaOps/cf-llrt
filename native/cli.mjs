import yargs from "yargs/browser";
import { version } from "../package.json";
import { GLOBAL_OPTIONS } from "../src/lib/global-options.ts";
import { entries, excluded } from "./commands.mjs";

// Upstream helpers expect Node's argv layout, including a script at index 1.
if (process.versions.llrt) process.argv.splice(1, 0, "cf");
const args = process.argv.slice(2);

function commandTree() {
  const root = { children: new Map() };
  for (const [path, command] of entries) {
    let node = root;
    for (const word of path) {
      if (!node.children.has(word)) node.children.set(word, { children: new Map() });
      node = node.children.get(word);
    }
    node.command = command;
  }
  return root;
}

function register(parser, node) {
  for (const [name, child] of node.children) {
    if (child.command) parser.command(child.command);
    else parser.command(name, name, (group) => register(group, child));
  }
  return parser.demandCommand(1);
}

if (args.length === 1 && args[0] === "--list-excluded") {
  for (const [command, reason] of excluded) console.log(command + "\t" + reason);
} else {
  const parser = yargs(args)
    .scriptName("cf")
    .strict()
    .exitProcess(false)
    .option("quiet", GLOBAL_OPTIONS.quiet)
    .option("zone", GLOBAL_OPTIONS.zone)
    .version(version).alias("version", "v")
    .help().alias("help", "h")
    .epilog("Run cf --list-excluded for commands omitted from this binary.")
    .fail((message, error) => { throw error ?? new Error(message); });
  try {
    await register(parser, commandTree()).parseAsync();
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    process.exit(1);
  }
}
