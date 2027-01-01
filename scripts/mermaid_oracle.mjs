#!/usr/bin/env node
// Deterministic Mermaid 13 oracle CLI used by the Ruby oracle scripts.
// Accepts the subset of mmdc's command line those scripts use:
//   --version, -i <input>, -o <output> (plus ignored --configFile/--cssFile).
// Renders through Mermaid 13's DOM-free Node API (no Chromium/Puppeteer).
import { mkdirSync, readFileSync, writeFileSync, existsSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const VERSION = "13.0.0";

function parseArgs(argv) {
  const args = { input: null, output: null, config: null };
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === "--version") args.version = true;
    else if (a === "-i" || a === "--input") args.input = argv[++i];
    else if (a === "-o" || a === "--output") args.output = argv[++i];
    else if (a === "--configFile" || a === "--cssFile" ||
             a === "--puppeteerConfigFile") {
      const v = argv[++i];
      if (a === "--configFile") args.config = v;
    } else if (a.startsWith("--")) {
      if (i + 1 < argv.length && !argv[i + 1].startsWith("-")) i += 1;
    }
  }
  return args;
}

function xmlEscape(s) {
  return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;")
    .replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function writeErrorSvg(output, message) {
  const svg = `<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" id="mermaid" width="100" height="40" viewBox="0 0 100 40" role="img" aria-roledescription="error"><style xmlns="http://www.w3.org/1999/xhtml">text { font-family: sans-serif; }</style><text x="5" y="20">${xmlEscape(message.split("\n")[0])}</text></svg>
`;
  mkdirSync(dirname(resolve(output)), { recursive: true });
  writeFileSync(output, svg);
}

const args = parseArgs(process.argv.slice(2));
if (args.version) {
  process.stdout.write(`${VERSION}\n`);
  process.exit(0);
}
if (!args.input || !args.output) {
  process.stderr.write("usage: mermaid_oracle.mjs -i INPUT -o OUTPUT\n");
  process.exit(2);
}

let config = {
  fontFamily: "Noto Sans",
  themeVariables: { fontFamily: "Noto Sans" },
};
if (args.config && existsSync(args.config)) {
  try {
    const parsed = JSON.parse(readFileSync(args.config, "utf8"));
    config = { ...config, ...parsed };
  } catch {
    // fall back to defaults
  }
}

const sourcePath = resolve(args.input);
const outputPath = resolve(args.output);
if (!existsSync(sourcePath)) {
  writeErrorSvg(outputPath, `input not found: ${args.input}`);
  process.stderr.write(`Error: input not found: ${args.input}\n    at /mermaid.js:1:1\n`);
  process.exit(1);
}
const source = readFileSync(sourcePath, "utf8");

try {
  const { default: mermaid } = await import("mermaid");
  const result = await mermaid.render("mermaid", source, {
    config: { ...config, deterministic: true },
    now: 0,
  });
  mkdirSync(dirname(outputPath), { recursive: true });
  writeFileSync(outputPath, result.svg);
  process.exit(0);
} catch (e) {
  const message = e && e.message ? e.message : String(e);
  writeErrorSvg(outputPath, message);
  process.stderr.write(`Error: ${message.split("\n")[0]}\n    at /mermaid.js:1:1\n`);
  process.exit(1);
}
