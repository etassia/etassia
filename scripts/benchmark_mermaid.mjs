#!/usr/bin/env node
// In-process Mermaid 13 benchmark worker for `rake benchmark`.
//
//   node scripts/benchmark_mermaid.mjs warm request.json
//   node scripts/benchmark_mermaid.mjs batch request.json
//   node scripts/benchmark_mermaid.mjs cold source.mmd
//
// The request/response is JSON so the Ruby harness measures in-process warm
// render time (no CLI or file I/O per render), one timed batch pass, and a
// cold single render respectively. `mermaid` is resolved from the pinned
// package-lock dependency; the deterministic config matches
// scripts/mermaid_oracle.mjs (no browser or Chromium involved).
import { readFileSync } from "node:fs";
import { performance } from "node:perf_hooks";

const [mode, arg] = process.argv.slice(2);
if (!mode || !arg) {
  process.stderr.write("usage: benchmark_mermaid.mjs warm|batch|cold <file>\n");
  process.exit(2);
}

const config = {
  fontFamily: "Noto Sans",
  themeVariables: { fontFamily: "Noto Sans" },
  deterministic: true,
};
const { default: mermaid } = await import("mermaid");
const render = async (source) => {
  const result = await mermaid.render("mermaid", source, { config, now: 0 });
  if (typeof result.svg !== "string" || !result.svg.startsWith("<svg")) {
    throw new Error("mermaid render did not return SVG");
  }
  return result.svg;
};

if (mode === "cold") {
  await render(readFileSync(arg, "utf8"));
} else {
  const request = JSON.parse(readFileSync(arg, "utf8"));
  if (mode === "warm") {
    const types = Object.keys(request.sources);
    for (let r = 0; r < (request.warmup ?? 2); r += 1) {
      for (const type of types) await render(request.sources[type]);
    }
    const samples = Object.fromEntries(types.map((type) => [type, []]));
    for (let i = 0; i < request.iterations; i += 1) {
      for (const type of types) {
        const started = performance.now();
        await render(request.sources[type]);
        samples[type].push(performance.now() - started);
      }
    }
    process.stdout.write(JSON.stringify({ samples }));
  } else if (mode === "batch") {
    const warmup = request.warmup ?? 1;
    for (let r = 0; r < warmup; r += 1) {
      for (const source of request.sources) await render(source);
    }
    const started = performance.now();
    for (const source of request.sources) await render(source);
    const totalMs = performance.now() - started;
    process.stdout.write(JSON.stringify({ total_ms: totalMs, diagrams: request.sources.length }));
  } else {
    process.stderr.write(`unknown mode: ${mode}\n`);
    process.exit(2);
  }
}
