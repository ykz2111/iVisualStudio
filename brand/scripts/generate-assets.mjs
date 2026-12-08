#!/usr/bin/env node
/**
 * Generates every SVG asset defined in brand/studio/playground-v5.html
 * into brand/generated/ along with brand/generated/manifest.json.
 *
 * Runs the playground's own SVG engine in a minimal DOM/Canvas stub so
 * generated files stay 100% in sync with playground-v5.html.
 */
import { mkdir, readFile, writeFile } from "node:fs/promises";
import path from "node:path";
import vm from "node:vm";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(__dirname, "../..");
const htmlPath = path.join(root, "brand/studio/playground-v5.html");
const outDir = path.join(root, "brand/generated");

const html = await readFile(htmlPath, "utf8");
const scriptMatch = html.match(/<script>([\s\S]*?)<\/script>\s*<\/body>/);
if (!scriptMatch) {
  throw new Error("Could not locate <script> block in playground-v5.html");
}

function makeEl(tag = "div") {
  const attrs = new Map();
  const children = [];
  const el = {
    tagName: tag.toUpperCase(),
    dataset: {},
    style: { setProperty() {} },
    className: "",
    children,
    value: "",
    textContent: "",
    innerHTML: "",
    title: "",
    disabled: false,
    hidden: false,
    checked: false,
    options: [{ text: "Obsidian" }],
    selectedIndex: 0,
    setAttribute(k, v) { attrs.set(k, String(v)); },
    getAttribute(k) { return attrs.get(k) ?? null; },
    append(...nodes) { children.push(...nodes); },
    replaceChildren(...nodes) { children.length = 0; children.push(...nodes); },
    addEventListener() {},
    querySelector() { return makeEl(); },
    querySelectorAll() { return []; },
    closest() { return null; },
    focus() {},
    click() {},
    remove() {},
    getContext() {
      return {
        font: '600 16px system-ui',
        measureText(text) {
          const m = /(\d+(?:\.\d+)?)px/.exec(this.font);
          const px = m ? Number(m[1]) : 16;
          return { width: String(text).length * px * 0.56 };
        },
        drawImage() {}
      };
    }
  };
  return el;
}

const bySelector = new Map();
const getEl = (sel) => {
  if (!bySelector.has(sel)) bySelector.set(sel, makeEl());
  return bySelector.get(sel);
};

// Expose allAssets, valuesFor, norm, buildSVG on globalThis before the IIFE closes
const instrumented = scriptMatch[1].replace(
  /buildGlyphGrid\(\);/,
  "globalThis.__bench = { allAssets, valuesFor, norm, buildSVG }; buildGlyphGrid();"
);

const context = vm.createContext({
  console,
  Math,
  Number,
  String,
  Boolean,
  Array,
  Object,
  JSON,
  Map,
  Set,
  Date,
  RegExp,
  Error,
  TextEncoder,
  Uint8Array,
  DataView,
  Blob: class Blob { constructor(parts, opts) { this.parts = parts; this.type = opts?.type; } },
  URL: { createObjectURL: () => "blob:mock", revokeObjectURL() {} },
  localStorage: { getItem: () => null, setItem() {} },
  navigator: {},
  setTimeout: () => 0,
  clearTimeout() {},
  requestAnimationFrame: () => 0,
  Option: class Option { constructor(text, value) { this.text = text; this.value = value; } },
  Image: class Image {},
  window: { addEventListener() {} },
  document: {
    activeElement: null,
    createElement: (tag) => makeEl(tag),
    querySelector: (sel) => getEl(sel),
    querySelectorAll: () => [],
    addEventListener() {},
    body: makeEl("body")
  }
});

vm.runInContext(instrumented, context, { filename: "playground-v5.html" });

const { allAssets, valuesFor, norm, buildSVG } = context.__bench;
const assets = allAssets();

await mkdir(outDir, { recursive: true });
const manifest = [];

for (const asset of assets) {
  const values = norm(valuesFor(asset.id));
  const svg = buildSVG(asset, values);
  if (!svg.startsWith("<svg ") || !svg.endsWith("</svg>")) {
    throw new Error(`Invalid SVG generated for ${asset.id}`);
  }
  const file = `${asset.id}.svg`;
  await writeFile(path.join(outDir, file), svg + "\n", "utf8");
  manifest.push({
    id: asset.id,
    name: asset.name,
    group: asset.group,
    kind: asset.kind,
    width: values.width,
    height: values.height,
    file
  });
}

await writeFile(
  path.join(outDir, "manifest.json"),
  JSON.stringify({ generatedBy: "brand/scripts/generate-assets.mjs", count: manifest.length, assets: manifest }, null, 2) + "\n",
  "utf8"
);

console.log(`Generated ${manifest.length} SVG assets in brand/generated/`);
