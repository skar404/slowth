// Builds a browser port of the Slowth extension from the shared WebExt sources.
//   node BrowserExtensions/build.mjs <target> [--webext <path>] [--out <dir>] [--no-zip]
// <target> is a folder here with a target.json (e.g. Chrome). Xcode never reads
// this folder: nothing in it can reach the Safari/iOS/macOS app bundles.
import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const option = name => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : undefined; };
const targetArg = args.find((a, i) => !a.startsWith("--") && !["--webext", "--out"].includes(args[i - 1]));

function fail(message) {
  console.error("build: " + message);
  process.exit(1);
}

const targets = fs.readdirSync(here).filter(d => fs.existsSync(path.join(here, d, "target.json")));
const targetDir = targets.find(d => d.toLowerCase() === String(targetArg).toLowerCase());
if (!targetDir) fail(`usage: build.mjs <${targets.join("|")}> [--webext <path>] [--out <dir>] [--no-zip]`);

const target = JSON.parse(fs.readFileSync(path.join(here, targetDir, "target.json"), "utf8"));
const webext = path.resolve(option("--webext") || path.join(here, "..", "WebExt"));
const dist = path.resolve(option("--out") || path.join(here, "dist", target.name));
if (!fs.existsSync(path.join(webext, "manifest.json"))) fail("WebExt not found at " + webext);
// Each port is released on its own (tag <name>-<version>, e.g. chrome-2026.12.1), independent of the
// app release that versions WebExt/manifest.json.
if (!/^[1-9]\d{3}\.[1-9]\d?\.[1-9]\d*$/.test(String(target.version))) {
  fail(`${targetDir}/target.json needs a version such as 2026.12.1 (year.month.index, no leading zeros)`);
}

const SKIP = new Set(["tests", ".DS_Store", "manifest.json", "_locales"]);
const noDsStore = p => path.basename(p) !== ".DS_Store";

fs.rmSync(dist, { recursive: true, force: true });
fs.mkdirSync(dist, { recursive: true });

// 1. Shared sources.
for (const entry of fs.readdirSync(webext)) {
  if (!SKIP.has(entry)) fs.cpSync(path.join(webext, entry), path.join(dist, entry), { recursive: true, filter: noDsStore });
}

// 2. Locales the browser accepts; others are dropped (English fallback).
//    Optional per-target edits: `replace` rewrites words in a message (and fails
//    if the word survives, e.g. "Safari" in the store description); `messages`
//    names a folder of <locale>/messages.json merged in, with en as fallback.
const supported = target.locales?.supported ? new Set(target.locales.supported) : null;
const aliases = target.locales?.aliases || {};
const replace = target.locales?.replace || [];
const readJSON = file => JSON.parse(fs.readFileSync(file, "utf8"));
const extraDir = target.locales?.messages && path.join(here, targetDir, target.locales.messages);
const extra = locale => {
  const file = extraDir && path.join(extraDir, locale, "messages.json");
  return file && fs.existsSync(file) ? readJSON(file) : {};
};
const kept = [], dropped = [];
for (const locale of fs.readdirSync(path.join(webext, "_locales"))) {
  if (locale.startsWith(".")) continue;
  const name = !supported || supported.has(locale) ? locale : aliases[locale];
  if (!name || (name !== locale && fs.existsSync(path.join(webext, "_locales", name)))) { dropped.push(locale); continue; }
  const messages = { ...readJSON(path.join(webext, "_locales", locale, "messages.json")), ...extra("en"), ...extra(locale) };
  for (const { key, from, to } of replace) {
    if (!messages[key]) fail(`${locale}: message ${key} missing`);
    messages[key] = { ...messages[key], message: messages[key].message.split(from).join(to) };
    if (messages[key].message.includes(from)) fail(`${locale}: ${key} still mentions ${from}`);
  }
  fs.mkdirSync(path.join(dist, "_locales", name), { recursive: true });
  fs.writeFileSync(path.join(dist, "_locales", name, "messages.json"), JSON.stringify(messages, null, 2) + "\n");
  kept.push(name);
}

// 3. Target files (dist path → source path relative to BrowserExtensions/).
for (const [to, from] of Object.entries(target.files || {})) {
  fs.cpSync(path.join(here, from), path.join(dist, to), { recursive: true, filter: noDsStore });
}

// 4. Manifest derived from WebExt's, so sites, content scripts and version stay in sync.
const manifest = JSON.parse(fs.readFileSync(path.join(webext, "manifest.json"), "utf8"));
let scripts = [...(manifest.background?.scripts || [])];
// `inject` puts files right after a shared script (the local backend must load
// after config.js and before rules-loader.js); `append` adds target scripts last.
for (const { file, after } of target.background?.inject || []) {
  const at = scripts.indexOf(after);
  if (at < 0) fail(`background script ${after} not found in WebExt manifest`);
  scripts.splice(at + 1, 0, file);
}
scripts.push(...(target.background?.append || []));
if (target.background?.type === "service_worker") {
  fs.writeFileSync(path.join(dist, "service-worker.js"),
    "// Generated by BrowserExtensions/build.mjs from WebExt/manifest.json background.scripts.\n" +
    `importScripts(\n${scripts.map(s => `  ${JSON.stringify(s)}`).join(",\n")}\n);\n`);
  manifest.background = { service_worker: "service-worker.js" };
} else if (target.background?.type === "scripts") {
  manifest.background = { scripts };
}
const webextVersion = manifest.version;
manifest.version = target.version;
if (target.description) manifest.description = target.description;
manifest.permissions = (manifest.permissions || []).filter(p => !(target.removePermissions || []).includes(p));
Object.assign(manifest, target.manifest || {});
fs.writeFileSync(path.join(dist, "manifest.json"), JSON.stringify(manifest, null, 2) + "\n");

// The popup footer shows the release version; WebExt carries the app's.
const popup = path.join(dist, manifest.action?.default_popup || "app.html");
const label = `Slowth v${webextVersion}<`;
const html = fs.readFileSync(popup, "utf8");
if (html.split(label).length !== 2) fail(`expected one "${label}" version label in the popup`);
fs.writeFileSync(popup, html.replace(label, `Slowth v${target.version}<`));

// 5. Every file the manifest names must exist.
const referenced = [
  manifest.background?.service_worker, ...(manifest.background?.scripts || []), ...scripts,
  manifest.action?.default_popup,
  ...Object.values(manifest.icons || {}), ...Object.values(manifest.action?.default_icon || {}),
  ...(manifest.content_scripts || []).flatMap(cs => [...(cs.js || []), ...(cs.css || [])]),
  ...(manifest.web_accessible_resources || []).flatMap(r => r.resources)
].filter(Boolean);
for (const file of new Set(referenced)) {
  if (!fs.existsSync(path.join(dist, file))) fail("missing " + file);
}
if (!fs.existsSync(path.join(dist, "_locales", manifest.default_locale || "en", "messages.json"))) fail("default locale missing");

console.log(`Built Slowth ${manifest.version} for ${targetDir} → ${path.relative(process.cwd(), dist)}`);
console.log(`Locales: ${kept.length} kept${dropped.length ? `, dropped: ${dropped.join(", ")}` : ""}`);

// 6. Store package.
if (!args.includes("--no-zip")) {
  const zip = path.join(path.dirname(dist), `slowth-${target.name}-${manifest.version}.zip`);
  fs.rmSync(zip, { force: true });
  execFileSync("zip", ["-qr", "-X", zip, "."], { cwd: dist, stdio: "inherit" });
  console.log("Package: " + path.relative(process.cwd(), zip));
}
