import { readFileSync } from "node:fs";
import { buildTree } from "./tree.mjs";

try {
  if (process.argv.length !== 3) throw new Error("Usage: node tools/generate-tree.mjs <allowlist.json>");
  const input = JSON.parse(readFileSync(process.argv[2], "utf8"));
  console.log(JSON.stringify(buildTree(input), null, 2));
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
