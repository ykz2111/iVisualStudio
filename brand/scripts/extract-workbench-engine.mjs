import { readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
export function extractEngine(html) {
  const start = html.indexOf('      const clamp =');
  const state = html.indexOf('      /* ── state');
  const model = html.indexOf('      function defaultsFor(a)');
  const end = html.indexOf('      /* ── history');
  if ([start, state, model, end].some((n) => n < 0) || !(start < state && state < model && model < end)) throw new Error('v5 engine extraction markers changed.');
  return '/* Generated from playground-v5.html by extract-workbench-engine.mjs. Do not edit. */\n"use strict";\nconst AssetWorkbenchEngine = (() => {\n' + html.slice(start, state) + html.slice(model, end) + '\nreturn { ASSETS, defaultsFor, norm, sanitise, buildSVG, GLYPHS, GLYPH_NAMES, PATTERNS, FONTS, RANGES, COLOUR_KEYS, STYLE_KEYS, ENUMS, LOOKS, PALETTE, GROUP_LABELS };\n})();\n';
}
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const source = await readFile(path.join(root, 'brand/studio/playground-v5.html'), 'utf8');
  const target = process.argv[2] ? path.resolve(process.argv[2]) : path.join(root, 'brand/studio/asset-workbench-engine.js');
  await writeFile(target, extractEngine(source));
  console.log('Generated Workbench engine.');
}
