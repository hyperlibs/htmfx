import { plugin } from "bun";
import { resolve } from "path";
import { gzipSync } from "zlib";
import { readFileSync } from "fs";

plugin({
  name: "fx-bundler",
  setup(build) {
    build.onLoad({ filter: /\.fx$/ }, async (args) => {
      const text = await Bun.file(args.path).text();
      return {
        contents: text,
        loader: "ts"
      };
    });
  }
});

const distDir = resolve(__dirname, "../dist");
const fullEntry = resolve(__dirname, "../src/index.fx");
const coreEntry = resolve(__dirname, "../src/core-entry.fx");

async function buildTarget(entrypoint: string, naming: string, format: "esm" | "iife") {
  const result = await Bun.build({
    entrypoints: [entrypoint],
    outdir: distDir,
    naming,
    target: "browser",
    format,
    minify: true,
    sourcemap: "external",
    loader: { ".fx": "ts" }
  });

  if (!result.success) {
    console.error(`[htmFX] Build failed (${naming}):`, result.logs);
    process.exit(1);
  }

  const outPath = resolve(distDir, naming);
  const bytes = readFileSync(outPath);
  const rawKb = (bytes.length / 1024).toFixed(2);
  const gzKb = (gzipSync(bytes).length / 1024).toFixed(2);
  console.log(`[htmFX] Built ${naming} (${format}): ${rawKb} KB raw / ${gzKb} KB gzipped`);
}

console.log("[htmFX] Building ESM, IIFE, and lightweight core bundles...");

await buildTarget(fullEntry, "htmfx.js", "esm");
await buildTarget(fullEntry, "htmfx.esm.js", "esm");
await buildTarget(fullEntry, "htmfx.iife.js", "iife");
await buildTarget(coreEntry, "htmfx-core.esm.js", "esm");

// Generate minimal WASM header binary placeholder for HMLR runtime compatibility
const wasmHeader = new Uint8Array([0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]);
await Bun.write(resolve(distDir, "htmfx.wasm"), wasmHeader);

console.log("[htmFX] All builds complete!");
