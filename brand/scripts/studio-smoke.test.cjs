const assert = require("node:assert/strict");
const { once } = require("node:events");
const { readFile } = require("node:fs/promises");
const { createServer } = require("node:http");
const path = require("node:path");
const test = require("node:test");
const playwright = require("playwright");
const browserType = playwright[process.env.PW_BROWSER || 'chromium'];

const root = path.resolve(__dirname, "../..", process.env.STUDIO_ROOT || "");
const contentTypes = new Map([
  ["/ide-mobile-studio.html", "text/html; charset=utf-8"],
  ["/brand/studio/forge2.html", "text/html; charset=utf-8"],
  ["/groove-labs-brand-studio.html", "text/html; charset=utf-8"],
  ["/brand/buttons/playground.html", "text/html; charset=utf-8"],
  ["/brand/studio/playground-v5.html", "text/html; charset=utf-8"],
  ["/brand/studio/asset-workbench-engine.js", "text/javascript; charset=utf-8"],
  ["/brand/studio/asset-workbench.js", "text/javascript; charset=utf-8"],
  ["/brand/tokens.css", "text/css; charset=utf-8"],
  ["/brand/favicon.ico", "image/x-icon"],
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
    const pathname = new URL(request.url, 'http://localhost').pathname;
    const file = path.resolve(root, '.' + decodeURIComponent(pathname));
    const contentType = contentTypes.get(pathname) || ({ '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png', '.ico': 'image/x-icon', '.json': 'application/json' })[path.extname(file)];
    if (!contentType || !file.startsWith(root + path.sep)) { response.writeHead(404).end(); return; }
    try {
      const body = await readFile(file);
      response.writeHead(200, { "Content-Type": contentType }).end(body);
    } catch (error) {
      response.writeHead(500).end(error.message);
    }
  });
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  studioURL = "http://127.0.0.1:" + server.address().port + "/ide-mobile-studio.html";
  browser = await browserType.launch({ executablePath: process.env.PW_BROWSER && process.env.PW_BROWSER !== 'chromium' ? undefined : process.env.STUDIO_CHROMIUM_PATH });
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

test("Asset Workbench covers all five sections and applies changes", async (t) => {
  const page = await browser.newPage({ viewport: { width: 1280, height: 900 }, acceptDownloads: true });
  t.after(() => page.close());
  page.setDefaultTimeout(8000);
  const failures = [];
  page.on("pageerror", (error) => failures.push(error.message));
  page.on("requestfailed", (request) => failures.push(request.url()));
  page.on("response", (response) => {
    if (!response.ok()) failures.push(response.status() + " " + response.url());
  });

  await page.goto(studioURL);
  assert.equal(await page.locator("#awOpenBtn").count(), 1);
  await page.locator("#awOpenBtn").click();
  assert.equal(await page.locator(".aw-backdrop").count(), 1);
  assert.equal(await page.locator("#awLibList .aw-lib-item").count(), 47);
  assert.equal(await page.locator("#awCanvas img").count(), 1);
  const kit = await page.evaluate(() => ({
    count: AssetWorkbenchEngine.ASSETS.filter((asset) => asset.collection === "brand").length,
    look: AssetWorkbenchEngine.LOOKS.iVisualStudio,
    fonts: Object.keys(AssetWorkbenchEngine.FONTS),
  }));
  assert.equal(kit.count, 13, "the iVisualStudio collection is complete");
  assert.equal(kit.look.accent, "#38bdf8", "the default look stays on the canonical accent");
  assert.equal(kit.look.glow, false, "the default look has no glow");
  assert.ok(!kit.fonts.includes("serif"), "the product workbench does not offer serif");
  await page.locator('#awFilters [data-filter="brand"]').click();
  assert.equal(await page.locator("#awLibList .aw-lib-item").count(), 13);
  await page.locator('#awFilters [data-filter="all"]').click();

  for (const tab of ["imagine", "tweak", "customise", "edit", "prompt"]) {
    await page.locator(`.aw-tabs [role="tab"][data-tab="${tab}"]`).click();
    const panel = page.locator(`#awPanel${tab[0].toUpperCase() + tab.slice(1)}`);
    assert.equal(await panel.isVisible(), true, tab + " panel is visible");
  }

  await page.locator('.aw-tabs [role="tab"][data-tab="tweak"]').click();
  const before = await page.locator("#awCanvas img").getAttribute("src");
  await page.locator("#tw-radius").evaluate((el) => {
    el.value = "80";
    el.dispatchEvent(new Event("input", { bubbles: true }));
  });
  const after = await page.locator("#awCanvas img").getAttribute("src");
  assert.notEqual(before, after, "changing a tweak value re-renders the stage");

  await page.locator('.aw-tabs [role="tab"][data-tab="imagine"]').click();
  await page.locator("#imPrompt").fill("dark aurora, minimal, single accent, grid");
  await page.locator("#imGenerate").click();
  assert.equal(await page.locator("#imResults .aw-result").count(), 4, "four directions are generated");
  await page.locator('#imResults [data-apply-direction="0"]').click();
  await page.waitForFunction(() => document.querySelector(".aw-toast")?.textContent === "Direction applied.");

  await page.locator('.aw-tabs [role="tab"][data-tab="customise"]').click();
  await page.locator('[data-preset="Split tag"]').click();
  assert.equal(await page.locator("#awCanvas img").count(), 1);

  await page.locator('.aw-tabs [role="tab"][data-tab="edit"]').click();
  const customSvg = '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="200" viewBox="0 0 200 200"><rect width="200" height="200" rx="24" fill="#05080E"/><circle cx="100" cy="100" r="40" fill="#38BDF8"/></svg>';
  await page.locator("#edSvg").fill(customSvg);
  await page.locator("#edApply").click();
  await page.waitForFunction(() => document.querySelector("#awMarkupBadge")?.hidden === false);
  await page.locator("#edClear").click();
  await page.waitForFunction(() => document.querySelector("#awMarkupBadge")?.hidden === true);

  await page.locator('.aw-tabs [role="tab"][data-tab="prompt"]').click();
  await page.locator("#promptText").fill("amber, rounded, no glow, centered");
  await page.locator("#promptApply").click();
  await page.waitForFunction(() => document.querySelector(".aw-toast")?.textContent.startsWith("Applied cues"));

  await page.locator("#promptText").fill("saved distinctive prompt");
  await page.locator("#promptSave").click();
  await page.waitForFunction(() => document.querySelectorAll("#promptHistory .aw-history-item").length === 1);
  await page.locator("#promptText").fill("draft prompt that should not persist");
  await page.locator('[data-use-prompt="0"]').click();
  assert.equal(await page.locator("#promptText").inputValue(), "saved distinctive prompt", "saved prompt loads back into the editor");

  await page.locator("#awUndo").click();
  await page.locator("#awRedo").click();
  assert.deepEqual(failures, []);
});

test("Asset Workbench prompt history and PNG export", async (t) => {
  const page = await browser.newPage({ viewport: { width: 1280, height: 900 }, acceptDownloads: true });
  t.after(() => page.close());
  page.setDefaultTimeout(8000);
  const failures = [];
  page.on("pageerror", (error) => failures.push(error.message));
  page.on("response", (response) => { if (!response.ok()) failures.push(response.status() + " " + response.url()); });

  await page.goto(studioURL);
  await page.locator("#awOpenBtn").click();
  await page.locator('.aw-tabs [role="tab"][data-tab="prompt"]').click();
  await page.locator("#promptText").fill("saved distinctive prompt");
  await page.locator("#promptSave").click();
  await page.waitForFunction(() => document.querySelectorAll("#promptHistory .aw-history-item").length === 1);
  await page.locator("#promptText").fill("draft prompt that should not persist");
  await page.locator('[data-use-prompt="0"]').click();
  assert.equal(await page.locator("#promptText").inputValue(), "saved distinctive prompt", "saved prompt loads back into the editor");

  await page.locator('.aw-tabs [role="tab"][data-tab="customise"]').click();
  await page.locator("#exScale").selectOption("2");
  const [download] = await Promise.all([
    page.waitForEvent("download"),
    page.locator("#exPng").click(),
  ]);
  assert.match(download.suggestedFilename(), /@2x\.png$/);
  assert.deepEqual(failures, []);
});

test("Asset Workbench undo, redo, and SVG export", async (t) => {
  const page = await browser.newPage({ viewport: { width: 1280, height: 900 }, acceptDownloads: true });
  t.after(() => page.close());
  page.setDefaultTimeout(8000);
  const failures = [];
  page.on("pageerror", (error) => failures.push(error.message));
  page.on("response", (response) => { if (!response.ok()) failures.push(response.status() + " " + response.url()); });

  await page.goto(studioURL);
  await page.keyboard.press("w");
  assert.equal(await page.locator(".aw-backdrop").isVisible(), true, "W opens the workbench");
  await page.keyboard.press("w");
  assert.equal(await page.locator(".aw-backdrop").isHidden(), true, "W closes the workbench");
  await page.locator("#awOpenBtn").click();
  await page.locator('.aw-tabs [role="tab"][data-tab="tweak"]').click();
  const radiusBefore = await page.locator("#tw-radius").inputValue();
  await page.locator("#tw-radius").evaluate((el) => {
    el.value = "80";
    el.dispatchEvent(new Event("input", { bubbles: true }));
  });
  await page.waitForFunction(() => window.assetWorkbench.state.past.length === 1);
  assert.equal(await page.locator("#awUndo").isEnabled(), true);

  await page.locator("#awUndo").click();
  assert.equal(await page.locator("#tw-radius").inputValue(), radiusBefore, "undo restores the previous value");
  await page.locator("#awRedo").click();
  assert.equal(await page.locator("#tw-radius").inputValue(), "80", "redo restores the new value");

  const [download] = await Promise.all([
    page.waitForEvent("download"),
    page.locator("#awDownloadSvg").click(),
  ]);
  assert.match(download.suggestedFilename(), /\.svg$/);
  const stream = await download.createReadStream();
  let svg = "";
  for await (const chunk of stream) svg += chunk;
  assert.match(svg, /^<svg/);
  assert.deepEqual(failures, []);
});

test("Asset Workbench fits phone viewports", async (t) => {
  for (const width of [320, 390]) {
    const page = await browser.newPage({ viewport: { width, height: 844 } });
    t.after(() => page.close());
    page.setDefaultTimeout(8000);
    const failures = [];
    page.on("pageerror", (error) => failures.push(error.message));
    page.on("response", (response) => { if (!response.ok()) failures.push(response.status() + " " + response.url()); });
    await page.goto(studioURL);
    await page.locator("#awOpenBtn").click();
    const layout = await page.evaluate(() => ({
      documentWidth: document.documentElement.scrollWidth,
      viewportWidth: document.documentElement.clientWidth,
      shell: document.querySelector(".aw-shell").getBoundingClientRect().width,
      stage: document.querySelector(".aw-stage-col").getBoundingClientRect().height,
      workflow: document.querySelector(".aw-workflow").getBoundingClientRect().height,
      libraryVisible: getComputedStyle(document.querySelector(".aw-library")).visibility,
      compactActionHeight: Math.min(...Array.from(document.querySelectorAll(".aw-stage-actions .aw-btn"), (button) => button.getBoundingClientRect().height)),
    }));
    assert.equal(layout.documentWidth, layout.viewportWidth, "the workbench stays within a " + width + "px viewport");
    assert.ok(layout.shell <= layout.viewportWidth + 1, "the shell fits the viewport at " + width + "px");
    assert.ok(layout.stage > 200, "the stage keeps usable height at " + width + "px");
    assert.ok(layout.workflow > 360, "the workflow keeps a usable editing area at " + width + "px");
    assert.equal(layout.libraryVisible, "hidden", "the asset library starts as a drawer on phones");
    assert.ok(layout.compactActionHeight >= 44, "Workbench actions keep 44px touch targets");
    await page.locator("#awLibraryToggle").click();
    assert.equal(await page.locator(".aw-backdrop").getAttribute("class"), "aw-backdrop aw-library-open");
    assert.equal(await page.locator("#awLibraryBack").isVisible(), true);
    await page.locator("#awLibList .aw-lib-item").nth(1).click();
    assert.doesNotMatch(await page.locator(".aw-backdrop").getAttribute("class"), /aw-library-open/);
    assert.deepEqual(failures, []);
  }
});

test("Studio sheets, brand persistence, and asset downloads", async (t) => {
  const page = await browser.newPage({ acceptDownloads: true });
  t.after(() => page.close());
  page.setDefaultTimeout(5000);
  await page.goto(studioURL);

  const heatmap = page.locator("#toggleHeatmapBtn");
  await heatmap.click();
  assert.equal(await heatmap.getAttribute("aria-pressed"), "true");
  assert.equal(await page.locator("#planBtn, #researchBtn, #chatSummaryBtn, #planSheet, #researchSheet, #chatSummarySheet").count(), 0);
  for (const [trigger, sheet] of [
    ["#toggleCmdPaletteBtn", "#cmdPaletteSheet"],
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
  test("Asset Forge 2 renders and applies token Looks at " + width + "px", async (t) => {
    const page = await browser.newPage({ viewport: { width, height: 844 } });
    t.after(() => page.close());
    const failures = [];
    page.on("pageerror", (error) => failures.push(error.message));
    page.on("response", (response) => {
      if (!response.ok()) failures.push(response.status() + " " + response.url());
    });
    const forge2URL = studioURL.replace("ide-mobile-studio.html", "brand/studio/forge2.html");
    await page.goto(forge2URL);
    assert.equal(await page.title(), "Asset Forge 2 · iVisualStudio");
    assert.equal(await page.locator("#page-title").textContent(), "Asset Forge 2");
    const layout = await page.evaluate(() => ({
      documentWidth: document.documentElement.scrollWidth,
      viewportWidth: document.documentElement.clientWidth,
    }));
    assert.equal(layout.documentWidth, layout.viewportWidth, "Forge2 stays within the viewport");

    const looks = page.locator(".group").filter({ hasText: "Looks" });
    await looks.locator("summary").click();
    const select = page.locator("#look-select");
    assert.equal(await select.locator('option[value="builtin:Studio Signal"]').count(), 1);
    assert.equal(await select.locator('option[value="builtin:Paper Signal"]').count(), 1);
    await select.selectOption("builtin:Studio Signal");
    await page.locator("#apply-look").click();
    assert.match(await page.locator("#svg-source").inputValue(), /fill="#0a0f18" stroke="#38bdf8"/);
    await select.selectOption("builtin:Paper Signal");
    await page.locator("#apply-look").click();
    assert.match(await page.locator("#svg-source").inputValue(), /fill="#f4f9fd" stroke="#007acc"/);
    assert.deepEqual(failures, []);
  });
}

test("Forge2 and Studio links stay in the same tab", async (t) => {
  const page = await browser.newPage({ viewport: { width: 1280, height: 844 } });
  t.after(() => page.close());
  await page.goto(studioURL.replace("ide-mobile-studio.html", "brand/studio/forge2.html"));
  const studioLink = page.getByRole("link", { name: "Studio", exact: true });
  assert.equal(await studioLink.getAttribute("target"), null);
  await studioLink.click();
  await page.waitForURL(/\/ide-mobile-studio\.html$/);
  assert.equal(await page.locator("#planBtn, #researchBtn, #chatSummaryBtn, #planSheet, #researchSheet, #chatSummarySheet").count(), 0);
  const forge2Link = page.locator("#forge2Link");
  assert.equal(await forge2Link.getAttribute("target"), null);
  await forge2Link.click();
  await page.waitForURL(/\/brand\/studio\/forge2\.html$/);
  assert.equal(await page.locator("#page-title").textContent(), "Asset Forge 2");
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


async function selectGrooveFormat(page, id) {
  if (page.viewportSize().width > 1000) await page.locator(`[data-preset="${id}"]`).click();
  else await page.locator("#preset-select").selectOption(id);
  await page.locator("#preview").evaluate((image) => image.decode());
  await page.evaluate(() => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve))));
}

for (const width of [320, 390, 1280]) {
  test("Groove Labs renders all formats without overflow at " + width + "px", async (t) => {
    const page = await browser.newPage({ viewport: { width, height: 844 } });
    t.after(() => page.close());
    const failures = [];
    page.on("pageerror", (error) => failures.push(error.message));
    await page.goto(studioURL.replace("ide-mobile-studio.html", "groove-labs-brand-studio.html"));
    const formats = await page.locator("#preset-select option").evaluateAll((options) => options.map((option) => option.value));
    assert.equal(formats.length, 16);
    assert.equal(await page.locator("#company").inputValue(), "Groove Labs");
    assert.equal(await page.locator("#owner").inputValue(), "ykz21");
    for (const id of formats) {
      await selectGrooveFormat(page, id);
      const state = await page.evaluate(() => {
        const source = document.querySelector("#svg-source").value;
        const xml = new DOMParser().parseFromString(source, "image/svg+xml");
        return {
          malformed: !!xml.querySelector("parsererror"),
          width: Number(xml.documentElement.getAttribute("width")),
          height: Number(xml.documentElement.getAttribute("height")),
          expectedWidth: Number(document.querySelector("#width").value),
          expectedHeight: Number(document.querySelector("#height").value),
          overflow: document.documentElement.scrollWidth > window.innerWidth,
          previewWidth: document.querySelector("#preview").naturalWidth,
        };
      });
      assert.equal(state.malformed, false, id + " is valid SVG");
      assert.equal(state.width, state.expectedWidth, id + " width");
      assert.equal(state.height, state.expectedHeight, id + " height");
      assert.ok(state.previewWidth > 0, id + " loads its preview");
      assert.equal(state.overflow, false, id + " fits the viewport");
    }
    await selectGrooveFormat(page, "signature");
    assert.equal(await page.locator("#stage").evaluate((stage) => stage.classList.contains("light")), true);
    assert.deepEqual(failures, []);
  });
}

test("Groove Labs preserves per-format edits, escapes text, and restores projects", async (t) => {
  const page = await browser.newPage({ viewport: { width: 390, height: 844 }, acceptDownloads: true });
  t.after(() => page.close());
  await page.goto(studioURL.replace("ide-mobile-studio.html", "groove-labs-brand-studio.html"));
  const title = 'Groove <Labs> & "ykz21"';
  await page.locator("#title").fill(title);
  await page.locator("#caption").fill("");
  await page.locator("#width").fill("1440");
  const source = await page.locator("#svg-source").inputValue();
  assert.match(source, /Groove &lt;Labs&gt; &amp; &quot;ykz21&quot;/);
  await selectGrooveFormat(page, "signature");
  assert.equal(await page.locator("#title").inputValue(), "ykz21");
  await selectGrooveFormat(page, "logo");
  assert.equal(await page.locator("#title").inputValue(), title);
  assert.equal(await page.locator("#width").inputValue(), "1440");
  assert.equal(await page.locator("#caption").inputValue(), "");
  await page.reload();
  assert.equal(await page.locator("#svg-source").inputValue(), source);

  const [projectDownload] = await Promise.all([
    page.waitForEvent("download"), page.locator("#save-project").click(),
  ]);
  const saved = await readFile(await projectDownload.path());
  assert.equal(JSON.parse(saved).app, "groove-labs-brand-studio");
  page.once('dialog', (dialog) => dialog.accept());
  await page.locator("#reset-format").click();
  assert.equal(await page.locator("#width").inputValue(), "1200");
  await page.locator("#project-file").setInputFiles({ name: "brand.json", mimeType: "application/json", buffer: saved });
  await page.waitForFunction(() => document.querySelector("#width").value === "1440");
  assert.equal(await page.locator("#svg-source").inputValue(), source);
  await page.locator("#project-file").setInputFiles({ name: "bad.json", mimeType: "application/json", buffer: Buffer.from('{"version":1}') });
  await page.waitForFunction(() => document.querySelector("#status").dataset.error === "true");
  assert.equal(await page.locator("#svg-source").inputValue(), source, "invalid import leaves current artwork intact");
});

test("Groove Labs exports matching SVG, transparent PNG, and repeatable sigils", async (t) => {
  const page = await browser.newPage({ viewport: { width: 390, height: 844 }, acceptDownloads: true });
  t.after(() => page.close());
  await page.goto(studioURL.replace("ide-mobile-studio.html", "groove-labs-brand-studio.html"));
  await selectGrooveFormat(page, "avatar");
  await page.locator("#transparent").check();
  await page.locator("#png-scale").selectOption("2");
  const source = await page.locator("#svg-source").inputValue();
  const [svgDownload] = await Promise.all([
    page.waitForEvent("download"), page.locator("#download-svg").click(),
  ]);
  assert.equal((await readFile(await svgDownload.path())).toString(), source);
  assert.equal(svgDownload.suggestedFilename(), "ykz21-avatar-512x512.svg");
  const [pngDownload] = await Promise.all([
    page.waitForEvent("download"), page.locator("#download-png").click(),
  ]);
  const png = await readFile(await pngDownload.path());
  assert.equal(png.subarray(1, 4).toString(), "PNG");
  assert.equal(png.readUInt32BE(16), 1024);
  assert.equal(png.readUInt32BE(20), 1024);
  assert.equal(pngDownload.suggestedFilename(), "ykz21-avatar-1024x1024.png");
  const cornerAlpha = await page.evaluate(async (data) => {
    const image = new Image(); image.src = "data:image/png;base64," + data; await image.decode();
    const canvas = document.createElement("canvas"); canvas.width = image.width; canvas.height = image.height;
    const context = canvas.getContext("2d"); context.drawImage(image, 0, 0);
    return context.getImageData(0, 0, 1, 1).data[3];
  }, png.toString("base64"));
  assert.equal(cornerAlpha, 0);

  await selectGrooveFormat(page, "sigil");
  const original = await page.locator("#svg-source").inputValue();
  await page.locator("#new-variation").click();
  assert.notEqual(await page.locator("#svg-source").inputValue(), original);
  await page.locator("#seed").fill("21");
  assert.equal(await page.locator("#svg-source").inputValue(), original);
  await selectGrooveFormat(page, "desktop-wallpaper");
  await page.locator("#png-scale").selectOption("4");
  assert.equal(await page.locator("#download-png").isDisabled(), true);
  assert.match(await page.locator("#png-dimensions").textContent(), /lower scale/);
});



for (const width of [320, 390, 1280]) {
  test("Playground v5 renders, edits, undoes and exports at " + width + "px", async (t) => {
    const page = await browser.newPage({ viewport: { width, height: 844 }, acceptDownloads: true });
    t.after(() => page.close());
    page.setDefaultTimeout(5000);
    const failures = [];
    page.on("pageerror", (error) => failures.push(error.message));
    page.on("response", (response) => {
      if (!response.ok()) failures.push(response.status() + " " + response.url());
    });
    await page.goto(studioURL.replace("ide-mobile-studio.html", "brand/studio/playground-v5.html"));
    assert.ok(await page.locator("#catalog .catalog-item").count() >= 20, "the library lists every asset");
    await page.waitForFunction(() => document.querySelector("#preview").naturalWidth > 0);
    const mobileLayout = await page.evaluate(() => ({
      stageTop: document.querySelector(".stage-col").getBoundingClientRect().top,
      libraryTop: document.querySelector(".rail").getBoundingClientRect().top,
      filterHeight: document.querySelector(".filter").getBoundingClientRect().height,
    }));
    if (width <= 820) assert.ok(mobileLayout.stageTop < mobileLayout.libraryTop, "the live stage precedes the asset library on phones");
    assert.ok(mobileLayout.filterHeight >= 44, "library filters keep 44px touch targets");

    await page.locator("#catalog .catalog-item[data-id=monogram]").click();
    assert.equal(await page.locator("#catalog [aria-pressed=true]").count(), 1);
    await page.locator('[data-key="label"]').fill("iDE <test>");
    await page.locator('.glyph-btn[data-glyph="container"]').click();
    await page.locator('.swatch[data-swatch-key="accent"][data-hex="#38bdf8"]').click();
    const source = await page.locator("#svg-source").inputValue();
    assert.match(source, /iDE &lt;test&gt;/);
    assert.match(source, /stroke="#38bdf8"/);
    assert.match(source, /M8 1 14.5 4.5/);

    await page.locator("#undo").click();
    assert.doesNotMatch(await page.locator("#svg-source").inputValue(), /M8 1 14.5 4.5/);
    await page.locator("#redo").click();
    assert.match(await page.locator("#svg-source").inputValue(), /M8 1 14.5 4.5/);

    await page.locator("#zoom-group [data-zoom='100']").click();
    assert.equal(await page.locator("#zoom-group [data-zoom='100']").getAttribute("aria-pressed"), "true");

    const [svgDownload] = await Promise.all([
      page.waitForEvent("download"), page.locator("#download-svg").click(),
    ]);
    assert.equal(path.extname(svgDownload.suggestedFilename()), ".svg");
    assert.equal((await readFile(await svgDownload.path())).toString(), await page.locator("#svg-source").inputValue());

    await page.locator("#export-scale").selectOption("2");
    const [pngDownload] = await Promise.all([
      page.waitForEvent("download"), page.locator("#download-png").click(),
    ]);
    const png = await readFile(await pngDownload.path());
    assert.equal(png.subarray(1, 4).toString(), "PNG");
    assert.equal(png.readUInt32BE(16), 1024);
    assert.equal(png.readUInt32BE(20), 1024);
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), true);
    assert.deepEqual(failures, []);
  });
}
