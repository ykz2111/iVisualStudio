const assert = require("node:assert/strict");
const { once } = require("node:events");
const { readFile } = require("node:fs/promises");
const { createServer } = require("node:http");
const path = require("node:path");
const test = require("node:test");
const { chromium } = require("playwright");

const root = path.resolve(__dirname, "../..");
const contentTypes = new Map([
  ["/ide-mobile-studio.html", "text/html; charset=utf-8"],
  ["/brand/buttons/playground.html", "text/html; charset=utf-8"],
  ["/brand/tokens.css", "text/css; charset=utf-8"],
  ["/brand/ide-icon-16.png", "image/png"],
  ["/brand/ide-icon-32.png", "image/png"],
  ...["codespaces", "gitlab-ide", "openvscode-server", "ssh-devcontainers", "visual-studio"]
    .map((name) => ["/brand/buttons/" + name + ".svg", "image/svg+xml"]),
]);

let server;
let browser;
let studioURL;

test.before(async () => {
  server = createServer(async (request, response) => {
    const contentType = contentTypes.get(request.url);
    if (!contentType) {
      response.writeHead(404).end();
      return;
    }
    try {
      const body = await readFile(path.join(root, request.url));
      response.writeHead(200, { "Content-Type": contentType }).end(body);
    } catch (error) {
      response.writeHead(500).end(error.message);
    }
  });
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  studioURL = "http://127.0.0.1:" + server.address().port + "/ide-mobile-studio.html";
  browser = await chromium.launch({ executablePath: process.env.STUDIO_CHROMIUM_PATH });
});

test.after(async () => {
  try {
    await browser?.close();
  } finally {
    if (server?.listening) await new Promise((resolve) => server.close(resolve));
  }
});

for (const width of [320, 390, 1280]) {
  test("Studio renders and runs the simulator at " + width + "px", async (t) => {
    const page = await browser.newPage({ viewport: { width, height: 844 } });
    t.after(() => page.close());
    page.setDefaultTimeout(5000);
    const failures = [];
    page.on("pageerror", (error) => failures.push(error.message));
    page.on("requestfailed", (request) => failures.push(request.url()));
    page.on("response", (response) => {
      if (!response.ok()) failures.push(response.status() + " " + response.url());
    });

    await page.goto(studioURL);
    assert.equal(await page.locator("#variantsGrid [data-variant]").count(), 8);
    const layout = await page.evaluate(() => {
      const keys = Array.from(document.querySelectorAll(".thumb-key"), (key) => key.getBoundingClientRect());
      return {
        documentWidth: document.documentElement.scrollWidth,
        viewportWidth: document.documentElement.clientWidth,
        phoneWidth: document.querySelector(".iphone-chassis").getBoundingClientRect().width,
        keyHeight: Math.min(...keys.map((key) => key.height)),
        keyGap: keys[1].left - keys[0].right,
        runWidth: keys.at(-1).width,
      };
    });
    assert.equal(layout.documentWidth, layout.viewportWidth, "the page stays within the viewport");
    assert.equal(layout.phoneWidth, 424, "the simulator keeps its calibrated width");
    assert.ok(layout.keyHeight >= 48, "coding keys remain at least 48px tall");
    assert.ok(layout.keyGap >= 8, "coding keys keep at least 8px between them");
    assert.equal(layout.runWidth, 72, "RUN keeps its 72px slot");

    const island = page.locator("#islandText");
    const previousHost = await island.textContent();
    await page.locator("#islandBtn").click();
    assert.notEqual(await island.textContent(), previousHost);

    const terminal = page.locator("#ideTerminalSheet");
    const terminalHandle = page.locator("#sheetHandle");
    const run = page.locator("[data-key-action=run]");
    await run.click();
    assert.equal(await terminal.getAttribute("data-expanded"), "true");
    assert.equal(await terminalHandle.getAttribute("aria-expanded"), "true");
    assert.match(await page.locator("#terminalLog").textContent(), /Simulated build succeeded/);
    await terminalHandle.click();
    assert.equal(await terminal.getAttribute("data-expanded"), "false");
    await run.click();
    await run.click();
    assert.equal(await terminal.getAttribute("data-expanded"), "true");
    assert.deepEqual(failures, []);
  });
}

test("Studio sheets, brand persistence, and asset downloads", async (t) => {
  const page = await browser.newPage({ acceptDownloads: true });
  t.after(() => page.close());
  page.setDefaultTimeout(5000);
  await page.goto(studioURL);

  const heatmap = page.locator("#toggleHeatmapBtn");
  await heatmap.click();
  assert.equal(await heatmap.getAttribute("aria-pressed"), "true");
  for (const [trigger, sheet] of [
    ["#toggleCmdPaletteBtn", "#cmdPaletteSheet"],
    ["#planBtn", "#planSheet"],
    ["#researchBtn", "#researchSheet"],
    ["#chatSummaryBtn", "#chatSummarySheet"],
  ]) {
    const dialog = page.locator(sheet);
    await page.locator(trigger).click();
    assert.equal(await dialog.isVisible(), true);
    await page.keyboard.press("Escape");
    assert.equal(await dialog.isVisible(), false);
  }

  const name = "iVisual QA";
  await page.locator("#nameInput").fill(name);
  await page.waitForFunction((brandName) => document.querySelector("#liveNameBadge").textContent === brandName, name);
  await page.reload();
  assert.equal(await page.locator("#nameInput").inputValue(), name);

  for (const [button, extension] of [
    ["#expCssBtn", ".css"],
    ["#expJsonBtn", ".json"],
    ["#downloadSvgBtn", ".svg"],
    ["#exp1024Btn", ".png"],
  ]) {
    const [download] = await Promise.all([
      page.waitForEvent("download"),
      page.locator(button).click(),
    ]);
    assert.equal(path.extname(download.suggestedFilename()), extension);
    const data = await readFile(await download.path());
    switch (extension) {
      case ".css":
        assert.match(data.toString(), /--ide-hit-recommended/);
        break;
      case ".json":
        assert.ok(JSON.parse(data).$schema);
        break;
      case ".svg":
        assert.match(data.toString(), /<svg/);
        break;
      case ".png":
        assert.equal(data.subarray(1, 4).toString(), "PNG");
        assert.equal(data.readUInt32BE(16), 1024);
        assert.equal(data.readUInt32BE(20), 1024);
        break;
    }
  }
});

for (const width of [320, 390, 1280]) {
  test("Button playground previews and exports at " + width + "px", async (t) => {
    const page = await browser.newPage({ viewport: { width, height: 844 }, acceptDownloads: true });
    t.after(() => page.close());
    page.setDefaultTimeout(5000);
    const failures = [];
    page.on("pageerror", (error) => failures.push(error.message));
    page.on("response", (response) => {
      if (!response.ok()) failures.push(response.status() + " " + response.url());
    });
    await page.goto(studioURL.replace("ide-mobile-studio.html", "brand/buttons/playground.html"));
    assert.equal(await page.locator("#catalog button").count(), 5);
    assert.equal(await page.locator("#catalog button[data-id=jetbrains-gateway]").count(), 0);
    await page.keyboard.press("Tab");
    await page.keyboard.press("Enter");
    assert.equal(await page.evaluate(() => document.activeElement.id), "editor");
    await page.locator("#catalog button[data-id=visual-studio]").click();
    assert.equal(await page.locator("#catalog [aria-pressed=true]").count(), 1);
    assert.equal(await page.locator("#catalog [aria-pressed=true] .selected-mark").isVisible(), true);
    await page.locator("#label").fill("iDE <test>");
    await page.locator("#glyph").selectOption("container");
    await page.locator("#accent").selectOption("#38BDF8");
    await page.locator("#background").selectOption("#111926");
    await page.locator("#width").fill("192");
    await page.waitForFunction(() => document.querySelector("#preview").naturalWidth > 0);
    const source = await page.locator("#svg-source").inputValue();
    assert.match(source, /iDE &lt;test&gt;/);
    assert.match(source, /width="384" height="64"/);
    assert.match(source, /fill="#111926" stroke="#38BDF8"/);
    assert.match(source, /M8 1 14.5 4.5/);
    assert.equal(await page.evaluate(async () => {
      const preview = document.querySelector("#preview");
      return await (await fetch(preview.src)).text();
    }), source);
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), true);

    const [svgDownload] = await Promise.all([
      page.waitForEvent("download"), page.locator("#download-svg").click(),
    ]);
    assert.equal((await readFile(await svgDownload.path())).toString(), source);
    for (const scale of [2, 4, 8]) {
      await page.locator("#scale").selectOption(String(scale));
      assert.equal(await page.locator("#png-dimensions").textContent(), `${192 * scale} × ${32 * scale} px PNG`);
      const [pngDownload] = await Promise.all([
        page.waitForEvent("download"), page.locator("#download-png").click(),
      ]);
      const png = await readFile(await pngDownload.path());
      assert.equal(png.subarray(1, 4).toString(), "PNG");
      assert.equal(png.readUInt32BE(16), 192 * scale);
      assert.equal(png.readUInt32BE(20), 32 * scale);
    }
    assert.deepEqual(failures, []);
  });
}
