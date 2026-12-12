const assert = require('node:assert/strict');
const test = require('node:test');
const { readFile, mkdir } = require('node:fs/promises');
const { createServer } = require('node:http');
const { once } = require('node:events');
const path = require('node:path');
const playwright = require('playwright');
const root = path.resolve(__dirname, '../..', process.env.STUDIO_ROOT || 'dist');
let server, browser, base;
const pages = ['brand/studio/surface-kit.html', 'brand/studio/svg-bones.html', 'brand/studio/forge2.html', 'brand/studio/asset-forge.html', 'brand/studio/playground-v5.html', 'brand/studio/playground-v4.html', 'brand/studio/playground-v2.html', 'brand/studio/playground.html', 'brand/buttons/playground.html', 'brand/buttons/playground-claude.html', 'groove-labs-brand-studio.html', 'ide-mobile-studio.html', 'brand/design-system-samples.html'];
test.before(async () => {
  server = createServer(async (req, res) => {
    const pathname = new URL(req.url, 'http://localhost').pathname;
    const file = path.resolve(root, '.' + decodeURIComponent(pathname === '/' ? '/index.html' : pathname));
    if (!file.startsWith(root + path.sep)) { res.writeHead(403).end(); return; }
    const mime = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png', '.ico': 'image/x-icon', '.json': 'application/json' }[path.extname(file)] || 'application/octet-stream';
    let body;
    try { body = await readFile(file); }
    catch (_) { res.writeHead(404).end(); return; }
    res.writeHead(200, { 'Content-Type': mime }).end(body);
  });
  server.listen(0, '127.0.0.1'); await once(server, 'listening'); base = 'http://127.0.0.1:' + server.address().port;
  browser = await playwright[process.env.PW_BROWSER || 'chromium'].launch();
});
test.after(async () => { await browser?.close(); if (server?.listening) await new Promise((resolve) => server.close(resolve)); });
async function open(t, route, width = 390) {
  const page = await browser.newPage({ viewport: { width, height: 844 }, acceptDownloads: true });
  t.after(() => page.close());
  page.setDefaultTimeout(10000);
  await page.goto(base + '/' + route);
  return page;
}
for (const width of [320, 390, 768, 1280]) {
  test('Every suite page starts at ' + width + 'px', async (t) => {
    const page = await browser.newPage({ viewport: { width, height: 844 } }); t.after(() => page.close());
    for (const route of pages) {
      const failures = [];
      const error = (e) => failures.push(e.message);
      const response = (r) => { if (!r.ok()) failures.push(r.status() + ' ' + r.url()); };
      page.on('pageerror', error); page.on('response', response);
      try {
        await page.goto(base + '/' + route);
        assert.equal(await page.locator('.suite-nav').count(), 1, route + ' has suite navigation');
        assert.equal(await page.locator('.suite-nav nav a').count(), pages.length);
        assert.deepEqual(failures, [], route + ' loads without errors');
      } catch (failure) {
        await mkdir(path.resolve(__dirname, '../../test-results'), { recursive: true });
        await page.screenshot({ path: path.resolve(__dirname, '../../test-results/' + path.basename(route) + '-' + width + '-' + (process.env.PW_BROWSER || 'chromium') + '.png') });
        throw failure;
      } finally { page.off('pageerror', error); page.off('response', response); }
    }
  });
}
test('Surface Kit exports valid SVG for every surface and keeps draft edits during kit export', async (t) => {
  const page = await open(t, 'brand/studio/surface-kit.html');
  const ids = await page.locator('#family button').evaluateAll((buttons) => buttons.map((b) => b.dataset.id));
  assert.ok(ids.length >= 27);
  const checks = await page.evaluate(() => SURFACES.map((s) => {
    const source = currentSVG(s); const doc = new DOMParser().parseFromString(source, 'image/svg+xml');
    return { id: s.id, valid: !doc.querySelector('parsererror'), width: Number(doc.documentElement.getAttribute('width')), expected: s.w };
  }));
  for (const item of checks) { assert.ok(item.valid, item.id); assert.equal(item.width, item.expected); }
  await page.locator('#brand').fill('Snapshot Brand');
  const completed = page.waitForEvent('download');
  await page.locator('#download-kit').click();
  await page.locator('#brand').fill('New Draft');
  const download = await completed;
  const bytes = await readFile(await download.path());
  assert.equal(bytes.readUInt32LE(0), 0x04034b50);
  assert.match(bytes.toString(), /Snapshot Brand/);
  assert.equal(await page.locator('#brand').inputValue(), 'New Draft');
  assert.match(bytes.toString(), /web\/og\.png/);
});
test('Unsafe SVG is rejected, valid custom dimensions are exported', async (t) => {
  const page = await open(t, 'ide-mobile-studio.html', 1280);
  const rejected = await page.evaluate(() => ['<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20"><script>alert(1)</script></svg>', '<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20"><image href="https://example.com/image.png"/></svg>', '<svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)" width="20" height="20"/>'].map((source) => { try { PlaygroundSuite.svgInfo(source, true); return false; } catch (_) { return true; } }));
  assert.deepEqual(rejected, [true, true, true]);
  await page.locator('#awOpenBtn').click();
  await page.locator('.aw-tabs [data-tab="edit"]').click();
  await page.locator('#edSvg').fill('<svg xmlns="http://www.w3.org/2000/svg" width="200" height="100"><rect width="200" height="100" fill="#38BDF8"/></svg>');
  await page.locator('#edApply').click();
  const [download] = await Promise.all([page.waitForEvent('download'), page.locator('#edDownloadPng').click()]);
  const png = await readFile(await download.path()); assert.equal(png.readUInt32BE(16), 400); assert.equal(png.readUInt32BE(20), 200);
});
test('SVG Bones ignores directives in quoted titles and restores a saved project', async (t) => {
  const page = await open(t, 'brand/studio/svg-bones.html');
  await page.locator('#prompt').fill('Banner "Story in violet" sky 1200x630');
  await page.locator('#form button').click();
  const spec = await page.evaluate(() => ({ kind: state.spec.kind, accent: state.spec.accent, width: state.spec.w }));
  assert.deepEqual(spec, { kind: 'banner', accent: '#38BDF8', width: 1200 });
  const [download] = await Promise.all([page.waitForEvent('download'), page.getByRole('button', { name: 'Save project', exact: true }).click()]);
  const bytes = await readFile(await download.path());
  await page.locator('#prompt').fill('icon');
  await page.locator('.suite-project input[type=file]').setInputFiles({ name: 'bones.json', mimeType: 'application/json', buffer: bytes });
  await page.waitForFunction(() => document.querySelector('#prompt').value.includes('Story in violet'));
  await page.locator('.suite-project input[type=file]').setInputFiles({ name: 'bad.json', mimeType: 'application/json', buffer: Buffer.from('{"app":"wrong"}') });
  await page.waitForFunction(() => document.querySelector('.suite-project [role=status]').textContent.includes('kept'));
  assert.match(await page.locator('#prompt').inputValue(), /Story in violet/);
});
test('Local-only policy, guarded raster sizes and landing redirect', async (t) => {
  const page = await open(t, 'index.html');
  await page.waitForURL(/surface-kit\.html$/);
  assert.match(await page.locator('meta[http-equiv="Content-Security-Policy"]').getAttribute('content'), /connect-src blob: data:/);
  const result = await page.evaluate(() => {
    try { PlaygroundSuite.checkSize(9000, 100); return false; } catch (_) { return true; }
  });
  assert.equal(result, true);
  await page.setViewportSize({ width: 844, height: 390 });
  await page.emulateMedia({ reducedMotion: 'reduce' });
  assert.equal(await page.locator('#download-kit').isVisible(), true);
});
