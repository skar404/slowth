// Validates a browser release tag and prints GitHub Actions outputs.
//   node BrowserExtensions/release.mjs chrome-v2026.12.1
// Tags are <target>-v<version>; the version must equal <Target>/target.json's.
// App releases use plain v<version> tags and never match this pattern.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const tag = process.argv[2] || "";

export function parseTag(value) {
  const match = /^([a-z]+)-v([1-9]\d{3}\.[1-9]\d?\.[1-9]\d*)$/.exec(value);
  if (!match) return null;
  const dir = fs.readdirSync(here).find(d => d.toLowerCase() === match[1] &&
    fs.existsSync(path.join(here, d, "target.json")));
  return dir ? { dir, name: match[1], version: match[2] } : null;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const parsed = parseTag(tag);
  if (!parsed) {
    console.error(`release: expected a tag such as chrome-v2026.12.1 or firefox-v2026.12.1, got "${tag}"`);
    process.exit(1);
  }
  const target = JSON.parse(fs.readFileSync(path.join(here, parsed.dir, "target.json"), "utf8"));
  if (target.name !== parsed.name || target.version !== parsed.version) {
    console.error(`release: ${tag} does not match ${parsed.dir}/target.json (${target.name} ${target.version}); bump the version there first`);
    process.exit(1);
  }
  console.log(`target=${parsed.name}`);
  console.log(`dir=${parsed.dir}`);
  console.log(`version=${parsed.version}`);
  console.log(`zip=BrowserExtensions/dist/slowth-${parsed.name}-${parsed.version}.zip`);
}
