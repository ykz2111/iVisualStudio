/* One static artifact for FreeMilk, GitHub Pages and GitLab Pages. */
import { cp, mkdir, readFile, readdir, rm, stat, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';
import sharp from 'sharp';
import { extractEngine } from '../brand/scripts/extract-workbench-engine.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const OUT = path.join(ROOT, 'dist');
const origin = process.env.SITE_URL || process.env.CI_PAGES_URL || '';
if (origin && !/^https?:\/\//.test(origin)) throw new Error('SITE_URL must be an absolute HTTP(S) URL.');
const pages = [
  'brand/studio/surface-kit.html', 'brand/studio/svg-bones.html', 'brand/studio/forge2.html',
  'brand/studio/asset-forge.html', 'brand/studio/playground-v5.html', 'brand/studio/playground-v4.html',
  'brand/studio/playground-v2.html', 'brand/studio/playground.html', 'brand/buttons/playground.html',
  'brand/buttons/playground-claude.html', 'groove-labs-brand-studio.html', 'ide-mobile-studio.html',
  'brand/design-system-samples.html'
];
await rm(OUT, { recursive: true, force: true });
await mkdir(OUT, { recursive: true });
await cp(path.join(ROOT, 'site'), OUT, { recursive: true });
await cp(path.join(ROOT, 'brand'), path.join(OUT, 'brand'), {
  recursive: true,
  filter: (source) => !/(?:^|\/)(?:node_modules|scripts|\.git)(?:\/|$)/.test(source) && !/package(?:-lock)?\.json$/.test(source)
});
for (const name of ['ide-mobile-studio.html', 'groove-labs-brand-studio.html', 'index.html']) await cp(path.join(ROOT, name), path.join(OUT, name));
await mkdir(path.join(OUT, 'docs'), { recursive: true });
for (const name of ['IOS-PORT-PLAN.md', 'CONVERSATION-EXPORT.md', 'PROJECT-CHAT-SUMMARY.md']) await cp(path.join(ROOT, 'docs', name), path.join(OUT, 'docs', name));
let home = await readFile(path.join(ROOT, 'site/index.html'), 'utf8');
home = home.replaceAll('@@SITE_URL@@', origin.replace(/\/$/, '') || '.');
await writeFile(path.join(OUT, 'home.html'), home);
await writeFile(path.join(OUT, 'forge.html'), '<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta http-equiv="refresh" content="0;url=./brand/studio/forge2.html"><title>Asset Forge 2</title><a href="./brand/studio/forge2.html">Open Asset Forge 2</a></html>');

const engine = extractEngine(await readFile(path.join(ROOT, 'brand/studio/playground-v5.html'), 'utf8'));
new vm.Script(engine, { filename: 'asset-workbench-engine.js' });
await writeFile(path.join(OUT, 'brand/studio/asset-workbench-engine.js'), engine);

// Read the selected geometry from its generator; do not hand-edit generated assets.
const generator = await readFile(path.join(ROOT, 'brand/scripts/build-ide-brandkit.mjs'), 'utf8');
const microFunction = generator.slice(generator.indexOf('function buildIdeMicroSvg()'), generator.indexOf('function buildIdeMonoSvg()'));
const micro = vm.runInNewContext(microFunction + '\nbuildIdeMicroSvg();');
if (!micro.startsWith('<svg')) throw new Error('BASE-2 generator did not return SVG.');
await writeFile(path.join(OUT, 'brand/ide-icon-micro.svg'), micro);
// Suite identity only. Native assets and other historical artwork stay untouched.
for (const size of [16, 32, 64, 128, 256, 512, 1024]) {
  await sharp(Buffer.from(micro)).resize(size, size).png().toFile(path.join(OUT, 'brand/ide-icon-' + size + '.png'));
}
await sharp(Buffer.from(micro)).resize(180, 180).flatten({ background: '#0A0F18' }).png().toFile(path.join(OUT, 'brand/apple-touch-icon.png'));

// Preserve the existing slot resolution contract of build-pages.py.
const slots = JSON.parse(await readFile(path.join(ROOT, 'site/assets/slots.json'), 'utf8'));
await mkdir(path.join(OUT, 'assets/visible'), { recursive: true });
for (const [slot, info] of Object.entries(slots.visible || {})) {
  const candidates = [info.decided && path.join(ROOT, 'site/assets/decided', info.decided), info.asset && path.join(ROOT, 'site/assets/decided', info.asset + '.svg'), info.asset && path.join(ROOT, 'site/assets/placeholders', info.asset + '.svg'), path.join(ROOT, 'site/assets/placeholders', slot + '.svg')].filter(Boolean);
  for (const candidate of candidates) {
    if (!candidate.startsWith(path.join(ROOT, 'site/assets') + path.sep)) throw new Error('Invalid slot asset path.');
    try { await stat(candidate); await cp(candidate, path.join(OUT, 'assets/visible', slot + '.svg')); break; } catch (error) { if (error.code !== 'ENOENT') throw error; }
  }
}

const scripts = [];
const policy = "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self' data:; connect-src blob: data:; object-src 'none'; base-uri 'none'; form-action 'none'; frame-src 'none'";
for (const name of pages) {
  const target = path.join(OUT, name), dir = path.dirname(target);
  let html = await readFile(target, 'utf8');
  html = html.replaceAll('ide-mobile-studio-regenerated.html', 'ide-mobile-studio.html');
  html = html.replace(/name="viewport" content="([^"]*)"/i, (_, value) => 'name="viewport" content="' + value.replace(/,?\s*viewport-fit=cover/, '') + ', viewport-fit=cover"');
  const relative = (file) => './' + path.relative(dir, path.join(OUT, file)).split(path.sep).join('/');
  const shared = 'brand/studio/shared/';
  let head = '';
  if (!html.includes('shared/runtime.js')) head += '<script src="' + relative(shared + 'runtime.js') + '"></script>\n';
  if (!html.includes('shared/navigation.js')) head += '<script src="' + relative(shared + 'navigation.js') + '"></script>\n';
  html = html.replace(/<head>/i, '<head>\n<meta http-equiv="Content-Security-Policy" content="' + policy + '">\n' + head);
  html = html.replace(/<\/head>/i, (name === 'ide-mobile-studio.html' ? '<link rel="stylesheet" href="./studio.css">\n' : '') + '<link rel="stylesheet" href="' + relative(shared + 'suite.css') + '">\n</head>');
  let number = 0;
  html = html.replace(/<script\b([^>]*)>([\s\S]*?)<\/script>/gi, (whole, attrs, code) => {
    if (/\bsrc\s*=|type\s*=\s*["']application\/json/i.test(attrs)) return whole;
    if (!code.trim()) return whole;
    const script = path.basename(name, '.html') + '.runtime-' + (++number) + '.js';
    new vm.Script(code, { filename: name + ':' + number });
    scripts.push([path.join(dir, script), code]);
    return '<script src="./' + script + '"></script>';
  });
  if (/\son[a-z]+\s*=/i.test(html)) throw new Error('Inline event handler in ' + name);
  await writeFile(target, html);
}
for (const [file, content] of scripts) await writeFile(file, content);

// Syntax and actual HTML resource references are build gates, including legacy pages.
async function walk(dir) {
  const out = [];
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    const file = path.join(dir, entry.name);
    if (entry.isDirectory()) out.push(...await walk(file)); else out.push(file);
  }
  return out;
}
for (const file of await walk(OUT)) {
  if (file.endsWith('.js')) new vm.Script(await readFile(file, 'utf8'), { filename: path.relative(OUT, file) });
  if (!file.endsWith('.html')) continue;
  const html = await readFile(file, 'utf8');
  for (const match of html.matchAll(/\b(?:src|href)=["']([^"']+)["']/g)) {
    const link = match[1];
    if (/^(?:[a-z][a-z0-9+.-]*:|\/\/|#)/i.test(link)) continue;
    const pathname = decodeURIComponent(link.split(/[?#]/)[0]);
    if (!pathname) continue;
    const resolved = path.resolve(path.dirname(file), pathname);
    if (!(resolved === OUT || resolved.startsWith(OUT + path.sep))) throw new Error('Link escapes output: ' + link);
    try { await stat(resolved); } catch { throw new Error(path.relative(OUT, file) + ': missing ' + link); }
  }
}
await mkdir(path.join(OUT, '.openai'), { recursive: true });
await writeFile(path.join(OUT, '.openai/hosting.json'), '{"static":{"directory":"dist"},"d1":null,"r2":null}\n');
await writeFile(path.join(OUT, 'release.json'), JSON.stringify({ suite: 'iVisualStudio', base: 'BASE-2', localOnly: true, pages }, null, 2));
console.log('Built ' + pages.length + ' playgrounds. JavaScript syntax and internal resources verified.');
