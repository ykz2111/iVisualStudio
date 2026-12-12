#!/usr/bin/env node
/* Generate catalog snapshots from the same pure engine the Workbench uses. */
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';
import { extractEngine } from './extract-workbench-engine.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const html = await readFile(path.join(root, 'brand/studio/playground-v5.html'), 'utf8');
const context = vm.createContext({ document: { createElement: () => ({ getContext: () => ({ font: '16px system-ui', measureText(text) {
  const px = Number(/([\d.]+)px/.exec(this.font)?.[1] || 16);
  return { width: String(text).length * px * 0.56 };
} }) }) } });
vm.runInContext(extractEngine(html) + '\nglobalThis.engine = AssetWorkbenchEngine;', context);
const { ASSETS, defaultsFor, buildSVG } = context.engine;
const output = path.join(root, 'brand/generated');
await mkdir(output, { recursive: true });
const assets = [];
for (const asset of ASSETS) {
  const svg = buildSVG(asset, defaultsFor(asset));
  if (!svg.startsWith('<svg ') || !svg.endsWith('</svg>')) throw new Error('Invalid SVG for ' + asset.id);
  const file = asset.id + '.svg';
  await writeFile(path.join(output, file), svg + '\n');
  assets.push({ id: asset.id, name: asset.name, group: asset.group, kind: asset.kind, width: asset.width, height: asset.height, file });
}
await writeFile(path.join(output, 'manifest.json'), JSON.stringify({ generatedBy: 'brand/scripts/generate-assets.mjs', count: assets.length, assets }, null, 2) + '\n');
console.log('Generated ' + assets.length + ' SVG snapshots. Text fitting uses deterministic approximate metrics; browsers use their installed fonts.');
