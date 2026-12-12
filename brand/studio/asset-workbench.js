(function () {
  "use strict";

  const E = (function () {
    try { return window.AssetWorkbenchEngine || AssetWorkbenchEngine; } catch (err) { return null; }
  })();
  if (!E || !E.ASSETS || !E.buildSVG || !E.defaultsFor) return;

  const ASSETS = E.ASSETS;
  const GLYPHS = E.GLYPHS || {};
  const GLYPH_NAMES = E.GLYPH_NAMES || {};
  const LOOKS = E.LOOKS || {};
  const PALETTE = E.PALETTE || { accent: [], surface: [], ink: [] };
  const GROUP_LABELS = E.GROUP_LABELS || { badges: "Badge", icons: "Icon", banners: "Banner", wallpapers: "Wallpaper" };

  const $ = function (sel, root) { return (root || document).querySelector(sel); };
  const $$ = function (sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); };
  const clamp = function (value, min, max) { return Math.min(max, Math.max(min, Number(value) || min)); };
  const esc = function (value) {
    return String(value).replace(/[&<>"']/g, function (ch) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&apos;" }[ch];
    });
  };
  const uid = (function () {
    let n = 0;
    return function () { n += 1; return "aw" + n.toString(36); };
  })();

  const state = {
    selectedId: ASSETS[0].id,
    values: {},
    markup: {},
    tab: "tweak",
    query: "",
    filter: "all",
    zoom: "fit",
    imagineLook: "",
    imaginePrompt: "",
    directions: [],
    promptHistory: [],
    promptTarget: "svg",
    past: [],
    future: [],
    pendingSnapshot: null,
    pendingTimer: 0
  };

  ASSETS.forEach(function (asset) {
    state.values[asset.id] = E.defaultsFor(asset);
  });

  function cleanValues(raw, asset) {
    const next = E.defaultsFor(asset);
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return next;
    for (const key of Object.keys(next)) {
      const value = raw[key];
      if (E.RANGES[key]) { if (typeof value === 'number' && Number.isFinite(value)) next[key] = clamp(value, ...E.RANGES[key]); }
      else if (E.ENUMS[key]) { if (E.ENUMS[key].includes(value)) next[key] = value; }
      else if (E.COLOUR_KEYS.includes(key)) { if (typeof value === 'string' && /^#[0-9a-f]{6}$/i.test(value)) next[key] = value; }
      else if (typeof next[key] === 'string' && typeof value === 'string') next[key] = value.slice(0, 160);
      else if (typeof next[key] === 'boolean' && typeof value === 'boolean') next[key] = value;
    }
    return next;
  }
  function cleanProject(saved) {
    if (!saved || typeof saved !== 'object' || Array.isArray(saved)) throw new Error('Invalid Workbench project.');
    const next = { values: {}, markup: {}, selectedId: ASSETS[0].id, promptHistory: [] };
    for (const asset of ASSETS) {
      next.values[asset.id] = cleanValues(saved.values && saved.values[asset.id], asset);
      const source = saved.markup && saved.markup[asset.id];
      if (source !== undefined) { PlaygroundSuite.svgInfo(source, true); next.markup[asset.id] = source; }
    }
    if (ASSETS.some((a) => a.id === saved.selectedId)) next.selectedId = saved.selectedId;
    if (Array.isArray(saved.promptHistory)) next.promptHistory = saved.promptHistory.filter((item) => item && typeof item.text === 'string').slice(0, 20).map((item) => ({ text: item.text.slice(0, 4000) }));
    return next;
  }
  try {
    const raw = localStorage.getItem('ivs-aw-v1');
    if (raw) Object.assign(state, cleanProject(JSON.parse(raw)));
  } catch (error) { PlaygroundSuite.warning('Workbench backup could not be restored: ' + error.message + ' The stored copy was kept.'); }

  function save() {
    try {
      localStorage.setItem("ivs-aw-v1", JSON.stringify({
        values: state.values,
        markup: state.markup,
        selectedId: state.selectedId,
        promptHistory: state.promptHistory
      }));
    } catch (err) { PlaygroundSuite.warning('Workbench autosave is unavailable. Download a project backup.'); }
  }

  function currentAsset() {
    return ASSETS.find(function (a) { return a.id === state.selectedId; }) || ASSETS[0];
  }

  function currentValues() {
    return state.values[currentAsset().id];
  }

  function currentSource() {
    const asset = currentAsset();
    return state.markup[asset.id] || E.buildSVG(asset, state.values[asset.id]);
  }

  function uniquify(svg, token) {
    return String(svg)
      .replace(/id="glow"/g, 'id="glow-' + token + '"')
      .replace(/url\(#glow\)/g, "url(#glow-" + token + ")")
      .replace(/id="texture"/g, 'id="texture-' + token + '"')
      .replace(/url\(#texture\)/g, "url(#texture-" + token + ")");
  }

  function svgData(svg) {
    return "data:image/svg+xml;charset=utf-8," + encodeURIComponent(svg);
  }

  function downloadBlob(blob, filename) {
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(function () { URL.revokeObjectURL(url); }, 1000);
  }

  let toastTimer = 0;
  function toast(message, isError) {
    let el = document.getElementById("awToast");
    if (!el) {
      el = document.createElement("div");
      el.id = "awToast";
      el.className = "aw-toast";
      document.body.appendChild(el);
    }
    el.textContent = message;
    el.classList.toggle("is-error", Boolean(isError));
    el.classList.add("is-visible");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { el.classList.remove("is-visible"); }, 2600);
  }

  /* ------------------------------------------------------------------ */
  /* History                                                             */
  /* ------------------------------------------------------------------ */

  function snapshot() {
    return JSON.stringify({ values: state.values, markup: state.markup, selectedId: state.selectedId });
  }

  function updateHistoryButtons() {
    const undo = $("#awUndo");
    const redo = $("#awRedo");
    if (undo) undo.disabled = state.past.length === 0;
    if (redo) redo.disabled = state.future.length === 0;
  }

  function commitEditNow() {
    clearTimeout(state.pendingTimer);
    if (state.pendingSnapshot !== null && state.pendingSnapshot !== snapshot()) {
      state.past.push(state.pendingSnapshot);
      if (state.past.length > 100) state.past.shift();
      state.future = [];
    }
    state.pendingSnapshot = null;
    updateHistoryButtons();
    save();
  }

  function beginEdit() {
    if (state.pendingSnapshot === null) state.pendingSnapshot = snapshot();
    clearTimeout(state.pendingTimer);
    state.pendingTimer = setTimeout(commitEditNow, 650);
  }

  function applyEdit(mutator) {
    commitEditNow();
    const before = snapshot();
    mutator();
    if (before !== snapshot()) {
      state.past.push(before);
      if (state.past.length > 100) state.past.shift();
      state.future = [];
      updateHistoryButtons();
      save();
    }
  }

  function restore(json) {
    let data;
    try { data = JSON.parse(json); } catch (err) { return; }
    state.values = data.values && typeof data.values === "object" ? data.values : {};
    state.markup = data.markup && typeof data.markup === "object" ? data.markup : {};
    state.selectedId = data.selectedId && ASSETS.some(function (a) { return a.id === data.selectedId; })
      ? data.selectedId
      : ASSETS[0].id;
    ASSETS.forEach(function (asset) {
      if (!state.values[asset.id]) state.values[asset.id] = E.defaultsFor(asset);
    });
    renderAll();
  }

  function undo() {
    commitEditNow();
    if (!state.past.length) return;
    state.future.push(snapshot());
    restore(state.past.pop());
    toast("Undone.");
  }

  function redo() {
    commitEditNow();
    if (!state.future.length) return;
    state.past.push(snapshot());
    restore(state.future.pop());
    toast("Redone.");
  }

  /* ------------------------------------------------------------------ */
  /* Shell                                                               */
  /* ------------------------------------------------------------------ */

  const overlay = document.createElement("div");
  overlay.className = "aw-backdrop";
  overlay.hidden = true;
  overlay.innerHTML =
    '<div class="aw-shell" role="dialog" aria-modal="true" aria-labelledby="awTitle">' +
      '<aside class="aw-library">' +
        '<div class="aw-lib-head">' +
          '<div><span class="aw-eyebrow">Asset library</span><h2 id="awTitle">iDE Asset Workbench</h2></div>' +
          '<div class="aw-lib-actions">' +
            '<button type="button" class="aw-btn aw-btn-small aw-library-back" id="awLibraryBack">Back to stage</button>' +
            '<button type="button" class="aw-icon-btn" id="awClose" aria-label="Close Asset Workbench">&#215;</button>' +
          '</div>' +
        '</div>' +
        '<input class="aw-input" id="awSearch" type="search" placeholder="Search assets…" aria-label="Search assets" />' +
        '<div class="aw-filters" id="awFilters"></div>' +
        '<div class="aw-lib-count" id="awLibCount"></div>' +
        '<div class="aw-lib-list" id="awLibList"></div>' +
      '</aside>' +
      '<main class="aw-stage-col">' +
        '<header class="aw-stage-head">' +
          '<div class="aw-stage-id"><span id="awAssetName"></span><span id="awAssetMeta" class="aw-muted"></span></div>' +
          '<div class="aw-stage-actions">' +
            '<button type="button" class="aw-btn aw-btn-small" id="awClose2">Close</button>' +
            '<button type="button" class="aw-btn aw-btn-small aw-library-toggle" id="awLibraryToggle">Assets</button>' +
            '<button type="button" class="aw-btn aw-btn-small" id="awUndo">Undo</button>' +
            '<button type="button" class="aw-btn aw-btn-small" id="awRedo">Redo</button>' +
            '<button type="button" class="aw-btn aw-btn-small" id="awCopySvg">Copy SVG</button>' +
            '<button type="button" class="aw-btn aw-btn-small" id="awDownloadSvg">SVG</button>' +
            '<button type="button" class="aw-btn aw-btn-small" id="awDownloadPng">PNG</button>' +
          '</div>' +
        '</header>' +
        '<div class="aw-stage" id="awStage">' +
          '<div class="aw-canvas" id="awCanvas"></div>' +
          '<div class="aw-stage-badge" id="awMarkupBadge" hidden>Custom markup</div>' +
        '</div>' +
        '<footer class="aw-stage-foot">' +
          '<span id="awDims"></span>' +
          '<span id="awSource" class="aw-muted"></span>' +
          '<div class="aw-zoom" id="awZoom">' +
            '<button type="button" data-zoom="fit">Fit</button>' +
            '<button type="button" data-zoom="50">50%</button>' +
            '<button type="button" data-zoom="100">100%</button>' +
            '<button type="button" data-zoom="200">200%</button>' +
          '</div>' +
        '</footer>' +
      '</main>' +
      '<aside class="aw-workflow">' +
        '<div class="aw-tabs" role="tablist" aria-label="Asset workflow">' +
          '<button type="button" role="tab" data-tab="imagine" aria-selected="false">Imagine</button>' +
          '<button type="button" role="tab" data-tab="tweak" aria-selected="true">Tweak</button>' +
          '<button type="button" role="tab" data-tab="customise" aria-selected="false">Customise</button>' +
          '<button type="button" role="tab" data-tab="edit" aria-selected="false">Edit</button>' +
          '<button type="button" role="tab" data-tab="prompt" aria-selected="false">Prompt</button>' +
        '</div>' +
        '<div class="aw-panel" id="awPanelImagine" role="tabpanel"></div>' +
        '<div class="aw-panel" id="awPanelTweak" role="tabpanel"></div>' +
        '<div class="aw-panel" id="awPanelCustomise" role="tabpanel"></div>' +
        '<div class="aw-panel" id="awPanelEdit" role="tabpanel"></div>' +
        '<div class="aw-panel" id="awPanelPrompt" role="tabpanel"></div>' +
      '</aside>' +
    '</div>';

  document.body.appendChild(overlay);

  /* ------------------------------------------------------------------ */
  /* Library                                                             */
  /* ------------------------------------------------------------------ */

  function renderFilters() {
    const filters = ["all", "brand"].concat(ASSETS.map(function (a) { return a.group; }).filter(function (group, i, arr) {
      return arr.indexOf(group) === i;
    }));
    $("#awFilters").innerHTML = filters.map(function (group) {
      const label = group === "all" ? "All" : group === "brand" ? "Brand kit" : (GROUP_LABELS[group] || group);
      return '<button type="button" class="aw-chip aw-chip-filter' + (state.filter === group ? " is-active" : "") + '" data-filter="' + esc(group) + '" aria-pressed="' + (state.filter === group) + '">' + esc(label) + '</button>';
    }).join("");
  }

  function renderLibrary() {
    const query = state.query.trim().toLowerCase();
    const shown = ASSETS.filter(function (asset) {
      const matchesGroup = state.filter === "all" || (state.filter === "brand" ? asset.collection === "brand" : asset.group === state.filter);
      const matchesQuery = !query || (asset.name + " " + asset.group + " " + (asset.collection || "") + " " + asset.label + " " + (asset.sub || "")).toLowerCase().indexOf(query) !== -1;
      return matchesGroup && matchesQuery;
    });
    $("#awLibList").innerHTML = shown.map(function (asset, index) {
      const svg = uniquify(E.buildSVG(asset, state.values[asset.id]), "lib" + index);
      const selected = asset.id === state.selectedId;
      return '<button type="button" class="aw-lib-item' + (selected ? " is-selected" : "") + '" data-id="' + esc(asset.id) + '" aria-pressed="' + selected + '">' +
        '<span class="aw-lib-thumb"><img alt="" loading="lazy" src="' + svgData(svg) + '" /></span>' +
        '<span class="aw-lib-meta"><strong>' + esc(asset.name) + '</strong><small>' + asset.width + ' × ' + asset.height + ' · ' + esc(GROUP_LABELS[asset.group] || asset.group) + '</small></span>' +
      '</button>';
    }).join("");
    $("#awLibCount").textContent = shown.length + " of " + ASSETS.length + " assets";
  }

  function selectAsset(id) {
    if (!ASSETS.some(function (a) { return a.id === id; })) return;
    state.selectedId = id;
    state.zoom = "fit";
    state.directions = [];
    renderLibrary();
    renderStage();
    renderWorkflow();
    save();
    setLibraryOpen(false);
  }

  /* ------------------------------------------------------------------ */
  /* Stage                                                               */
  /* ------------------------------------------------------------------ */

  function renderStage() {
    const asset = currentAsset();
    const values = currentValues();
    const raw = state.markup[asset.id] || E.buildSVG(asset, values);
    const svg = uniquify(raw, "stage");
    $("#awCanvas").innerHTML = '<img alt="' + esc(asset.name) + ' preview" src="' + svgData(svg) + '" />';

    const img = $("#awCanvas img");
    if (img) {
      if (state.zoom === "fit") {
        img.style.width = "";
        img.style.height = "";
        img.style.maxWidth = "100%";
        img.style.maxHeight = "100%";
      } else {
        const scale = Number(state.zoom) / 100;
        img.style.width = Math.round(values.width * scale) + "px";
        img.style.height = Math.round(values.height * scale) + "px";
        img.style.maxWidth = "none";
        img.style.maxHeight = "none";
      }
    }

    $("#awAssetName").textContent = asset.name;
    $("#awAssetMeta").textContent = (GROUP_LABELS[asset.group] || asset.group) + " · " + asset.kind + " · " + asset.width + " × " + asset.height;
    $("#awDims").textContent = values.width + " × " + values.height + " px";
    $("#awSource").textContent = state.markup[asset.id]
      ? "custom markup · replaces generated source"
      : "v5 engine · brand/generated/" + asset.id + ".svg";
    $("#awMarkupBadge").hidden = !state.markup[asset.id];

    $$("#awZoom button").forEach(function (button) {
      button.setAttribute("aria-pressed", String(button.dataset.zoom === state.zoom));
    });
  }

  /* ------------------------------------------------------------------ */
  /* Form helpers                                                        */
  /* ------------------------------------------------------------------ */

  function rangeField(label, key, min, max, step, value) {
    return '<div class="aw-field"><div class="aw-field-head"><label class="aw-label" for="tw-' + esc(key) + '">' + esc(label) + '</label><output class="aw-out" data-out="' + esc(key) + '">' + esc(value) + '</output></div>' +
      '<input class="aw-range" id="tw-' + esc(key) + '" type="range" data-key="' + esc(key) + '" min="' + min + '" max="' + max + '" step="' + step + '" value="' + esc(value) + '" /></div>';
  }

  function numberField(label, key, min, max, step, value) {
    return '<div class="aw-field"><label class="aw-label" for="tw-' + esc(key) + '">' + esc(label) + '</label>' +
      '<input class="aw-input" id="tw-' + esc(key) + '" type="number" data-key="' + esc(key) + '" min="' + min + '" max="' + max + '" step="' + step + '" value="' + esc(value) + '" /></div>';
  }

  function selectField(label, key, options, value) {
    return '<div class="aw-field"><label class="aw-label" for="tw-' + esc(key) + '">' + esc(label) + '</label>' +
      '<select class="aw-select" id="tw-' + esc(key) + '" data-key="' + esc(key) + '">' +
      options.map(function (option) {
        const text = typeof option === "object" ? option.label : option;
        const val = typeof option === "object" ? option.value : option;
        return '<option value="' + esc(val) + '"' + (String(val) === String(value) ? " selected" : "") + '>' + esc(text) + '</option>';
      }).join("") +
      '</select></div>';
  }

  function textField(label, key, value, multiline) {
    if (multiline) {
      return '<div class="aw-field"><label class="aw-label" for="tw-' + esc(key) + '">' + esc(label) + '</label>' +
        '<textarea class="aw-input" id="tw-' + esc(key) + '" data-key="' + esc(key) + '" rows="3">' + esc(value) + '</textarea></div>';
    }
    return '<div class="aw-field"><label class="aw-label" for="tw-' + esc(key) + '">' + esc(label) + '</label>' +
      '<input class="aw-input" id="tw-' + esc(key) + '" data-key="' + esc(key) + '" value="' + esc(value) + '" /></div>';
  }

  function checkboxField(label, key, checked) {
    return '<label class="aw-check"><input type="checkbox" data-key="' + esc(key) + '"' + (checked ? " checked" : "") + ' /> <span>' + esc(label) + '</span></label>';
  }

  function colorRow(key, label, value) {
    const swatches = (PALETTE[key] || []).map(function (entry) {
      const hex = entry[0];
      const name = entry[1] || hex;
      return '<button type="button" class="aw-swatch' + (String(value).toLowerCase() === hex.toLowerCase() ? " is-active" : "") + '" data-color-key="' + esc(key) + '" data-hex="' + esc(hex) + '" style="--swatch:' + esc(hex) + '" aria-label="' + esc(name) + '" aria-pressed="' + (String(value).toLowerCase() === hex.toLowerCase()) + '"></button>';
    }).join("");
    return '<div class="aw-field"><span class="aw-label">' + esc(label) + '</span>' +
      '<div class="aw-color-row"><input class="aw-color" type="color" data-color-input="' + esc(key) + '" value="' + esc(value) + '" aria-label="' + esc(label) + '" />' +
      '<span class="aw-swatches">' + swatches + '</span></div></div>';
  }

  function glyphGrid(current) {
    return '<div class="aw-field"><span class="aw-label">Glyph</span><div class="aw-glyph-grid">' +
      Object.keys(GLYPHS).map(function (glyph) {
        const active = glyph === current;
        return '<button type="button" class="aw-glyph' + (active ? " is-active" : "") + '" data-glyph="' + esc(glyph) + '" aria-label="' + esc(GLYPH_NAMES[glyph] || glyph) + '" aria-pressed="' + active + '">' +
          '<svg viewBox="0 0 16 16" width="20" height="20" aria-hidden="true"><g fill="none" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" stroke-linejoin="round">' + (GLYPHS[glyph] || "") + '</g></svg>' +
        '</button>';
      }).join("") +
      '</div></div>';
  }

  function svgGlyph(glyph) {
    return '<svg viewBox="0 0 16 16" width="20" height="20" aria-hidden="true"><g fill="none" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" stroke-linejoin="round">' + (GLYPHS[glyph] || "") + '</g></svg>';
  }

  /* ------------------------------------------------------------------ */
  /* TWEAK                                                               */
  /* ------------------------------------------------------------------ */

  function renderTweak() {
    const asset = currentAsset();
    const values = currentValues();
    const panel = $("#awPanelTweak");
    if (!panel) return;

    panel.innerHTML =
      '<div class="aw-group">' +
        '<div class="aw-group-title">Look</div>' +
        '<div class="aw-row">' +
          '<select class="aw-select aw-grow" id="twLook">' +
            Object.keys(LOOKS).map(function (key) { return '<option value="' + esc(key) + '">' + esc(key) + '</option>'; }).join("") +
          '</select>' +
          '<button type="button" class="aw-btn aw-btn-small" id="twApplyLook">Apply look</button>' +
        '</div>' +
      '</div>' +

      '<div class="aw-group">' +
        '<div class="aw-group-title">Colour</div>' +
        colorRow("accent", "Accent", values.accent) +
        colorRow("surface", "Surface", values.surface) +
        colorRow("ink", "Ink", values.ink) +
      '</div>' +

      '<div class="aw-group">' +
        '<div class="aw-group-title">Shape</div>' +
        rangeField("Radius", "radius", 0, 120, 1, values.radius) +
        rangeField("Stroke", "stroke", 0, 8, 0.5, values.stroke) +
        selectField("Pattern", "pattern", ["none", "grid", "lines", "dots", "cross", "rings"], values.pattern) +
        rangeField("Pattern opacity", "patternOpacity", 0, 40, 1, values.patternOpacity) +
        '<div class="aw-checks">' +
          checkboxField("Glow", "glow", !!values.glow) +
          checkboxField("Inner frame", "innerFrame", !!values.innerFrame) +
        '</div>' +
      '</div>' +

      '<div class="aw-group">' +
        '<div class="aw-group-title">Type</div>' +
        selectField("Font family", "fontFamily", ["system", "mono"], values.fontFamily) +
        selectField("Font weight", "fontWeight", [500, 650, 800], values.fontWeight) +
        rangeField("Font size", "fontSize", 12, 160, 1, values.fontSize) +
        textField("Label", "label", values.label) +
        textField("Subtitle", "subtitle", values.subtitle) +
        selectField("Align", "align", ["left", "center"], values.align) +
        '<div class="aw-checks">' + checkboxField("Show glyph", "showGlyph", values.showGlyph !== false) + '</div>' +
        glyphGrid(values.glyph) +
      '</div>' +

      '<div class="aw-group">' +
        '<div class="aw-group-title">Geometry</div>' +
        numberField("Width", "width", 16, 4000, 1, values.width) +
        numberField("Height", "height", 16, 4000, 1, values.height) +
        '<div class="aw-checks">' + checkboxField("Transparent", "transparent", !!values.transparent) + '</div>' +
      '</div>' +

      '<div class="aw-row aw-row-end">' +
        '<button type="button" class="aw-btn" id="twReset">Reset asset</button>' +
        '<button type="button" class="aw-btn aw-btn-primary" id="twDone">Done</button>' +
      '</div>';

    panel.querySelector("#twApplyLook").addEventListener("click", function () {
      const look = LOOKS[panel.querySelector("#twLook").value];
      if (!look) return;
      applyEdit(function () {
        Object.assign(state.values[asset.id], look, { transparent: !!state.values[asset.id].transparent });
      });
      renderStage();
      renderTweak();
      toast("Look applied.");
    });

    panel.querySelector("#twReset").addEventListener("click", function () {
      applyEdit(function () {
        state.values[asset.id] = E.defaultsFor(asset);
        delete state.markup[asset.id];
      });
      renderStage();
      renderTweak();
      toast("Asset reset.");
    });

    panel.querySelector("#twDone").addEventListener("click", function () {
      commitEditNow();
      closeWorkbench();
    });

    const numericKeys = new Set(["fontWeight", "fontSize", "glyphSize", "radius", "patternOpacity", "stroke", "width", "height"]);
    panel.querySelectorAll("[data-key]").forEach(function (input) {
      input.addEventListener("input", function () {
        if (input.type === "checkbox" || input.type === "color") return;
        beginEdit();
        if (input.type === "range" || input.type === "number" || numericKeys.has(input.dataset.key)) {
          const value = Number(input.value);
          if (!Number.isFinite(value)) return;
          state.values[asset.id][input.dataset.key] = value;
        } else {
          state.values[asset.id][input.dataset.key] = input.value;
        }
        updateOutput(input);
        renderStage();
        save();
      });
      input.addEventListener("change", function () {
        if (input.type === "checkbox") {
          beginEdit();
          state.values[asset.id][input.dataset.key] = input.checked;
          renderStage();
          save();
        }
      });
    });

    panel.querySelectorAll("[data-color-input]").forEach(function (input) {
      input.addEventListener("input", function () {
        beginEdit();
        state.values[asset.id][input.dataset.colorInput] = input.value;
        paintColorRow(input.dataset.colorInput, input.value);
        renderStage();
        save();
      });
    });

    panel.querySelectorAll("[data-color-key]").forEach(function (button) {
      button.addEventListener("click", function () {
        const key = button.dataset.colorKey;
        const hex = button.dataset.hex;
        applyEdit(function () {
          state.values[asset.id][key] = hex;
        });
        paintColorRow(key, hex);
        renderStage();
        renderTweak();
        save();
      });
    });

    panel.querySelectorAll("[data-glyph]").forEach(function (button) {
      button.addEventListener("click", function () {
        applyEdit(function () {
          state.values[asset.id].glyph = button.dataset.glyph;
        });
        renderTweak();
        renderStage();
        save();
      });
    });
  }

  function updateOutput(input) {
    const key = input.dataset.key;
    if (!key) return;
    const output = document.querySelector('[data-out="' + CSS.escape(key) + '"]');
    if (output) output.textContent = input.value;
  }

  function paintColorRow(key, hex) {
    $$('.aw-color-row').forEach(function (row) {
      const input = row.querySelector("[data-color-input]");
      if (!input || input.dataset.colorInput !== key) return;
      input.value = hex;
      row.querySelectorAll("[data-color-key]").forEach(function (swatch) {
        const active = swatch.dataset.hex.toLowerCase() === hex.toLowerCase();
        swatch.classList.toggle("is-active", active);
        swatch.setAttribute("aria-pressed", String(active));
      });
    });
  }

  /* ------------------------------------------------------------------ */
  /* IMAGINE                                                             */
  /* ------------------------------------------------------------------ */

  function cuePatch(text) {
    const src = String(text || "").toLowerCase();
    const patch = {};
    const set = function (key, value) { if (value !== undefined) patch[key] = value; };

    if (/\b(dark|obsidian|oled|black|night)\b/.test(src)) { set("surface", "#05080E"); set("ink", "#F4F9FD"); }
    if (/\b(paper|light|day|ivory)\b/.test(src)) { set("surface", "#F4F9FD"); set("ink", "#05080E"); }

    if (/\b(azure|blue|sky)\b/.test(src)) set("accent", "#38BDF8");
    if (/\b(cyan|teal)\b/.test(src)) set("accent", "#14F1D9");
    if (/\b(emerald|green)\b/.test(src)) set("accent", "#34D399");
    if (/\b(amber|gold|yellow)\b/.test(src)) set("accent", "#FBBF24");
    if (/\b(coral|orange)\b/.test(src)) set("accent", "#FC6D26");
    if (/\b(violet|purple)\b/.test(src)) set("accent", "#A855F7");
    if (/\b(legacy|azure-blue)\b/.test(src)) set("accent", "#007ACC");

    if (/\b(grid)\b/.test(src)) set("pattern", "grid");
    if (/\b(dots|dot)\b/.test(src)) set("pattern", "dots");
    if (/\b(lines|line|stripe)\b/.test(src)) set("pattern", "lines");
    if (/\b(rings|circle)\b/.test(src)) set("pattern", "rings");
    if (/\b(cross|plus)\b/.test(src)) set("pattern", "cross");
    if (/\b(none|plain|clean|minimal|simple)\b/.test(src)) set("pattern", "none");

    if (/\b(minimal|clean|simple|quiet)\b/.test(src)) {
      set("pattern", "none");
      set("glow", false);
      set("innerFrame", false);
    }
    if (/\b(bold|heavy|strong)\b/.test(src)) set("fontWeight", 800);
    if (/\b(light|thin|hairline)\b/.test(src)) set("fontWeight", 500);
    if (/\b(mono|monospace)\b/.test(src)) set("fontFamily", "mono");
    if (/\b(rounded|soft|round)\b/.test(src)) set("radius", 40);
    if (/\b(sharp|square|hard)\b/.test(src)) set("radius", 0);
    if (/\b(glow|neon|bloom)\b/.test(src) && !/\b(no\s+glow|flat)\b/.test(src)) set("glow", true);
    if (/\b(no\s+glow|flat|glowless)\b/.test(src)) set("glow", false);
    if (/\b(big|large)\b/.test(src)) set("fontSize", 80);
    if (/\b(small|tiny)\b/.test(src)) set("fontSize", 36);
    if (/\b(centered|centre|centered)\b/.test(src)) set("align", "center");

    return patch;
  }

  function generateDirections() {
    const asset = currentAsset();
    const base = Object.assign({}, currentValues());
    const prompt = $("#imPrompt") ? $("#imPrompt").value : "";
    const cues = cuePatch(prompt);
    const look = state.imagineLook && LOOKS[state.imagineLook] ? LOOKS[state.imagineLook] : null;
    const basePatch = look ? Object.assign({}, look) : {};
    const accents = ["#38BDF8", "#14F1D9", "#34D399", "#FBBF24", "#FC6D26", "#A855F7", "#007ACC", "#F4F9FD"];
    const patterns = ["none", "grid", "dots", "lines", "rings", "cross"];
    const glyphKeys = Object.keys(GLYPHS);
    const baseAccentIndex = Math.max(0, accents.findIndex(function (accent) {
      return accent.toLowerCase() === String(base.accent || "").toLowerCase();
    }));
    const variants = [];

    for (let i = 0; i < 4; i += 1) {
      const values = Object.assign({}, base, basePatch, cues);
      if (!cues.accent && !basePatch.accent) values.accent = accents[(i + baseAccentIndex) % accents.length];
      if (i === 1) {
        const flipSurface = values.surface === "#F4F9FD" ? "#05080E" : "#F4F9FD";
        values.surface = flipSurface;
        values.ink = flipSurface === "#F4F9FD" ? "#05080E" : "#F4F9FD";
      }
      if (i === 2) {
        const current = patterns.indexOf(values.pattern || "none");
        values.pattern = patterns[(current + 1 + i) % patterns.length];
      }
      if (i === 3) {
        const current = glyphKeys.indexOf(values.glyph);
        values.glyph = glyphKeys[(current + 2) % glyphKeys.length];
        values.fontWeight = 800;
      }
      if (asset.kind === "icon") values.glyphSize = 30 + ((i * 13) % 35);
      values.radius = clamp(Number(values.radius || 0) + (i - 1.5) * 6, 0, 120);
      variants.push(values);
    }

    state.directions = variants;
    const results = $("#imResults");
    if (!results) return;
    results.innerHTML = variants.map(function (values, index) {
      const svg = uniquify(E.buildSVG(asset, values), "dir" + index);
      const lookName = state.imagineLook || (cues.accent ? "Prompt cue" : "Current look");
      return '<div class="aw-result">' +
        '<img alt="Direction ' + (index + 1) + '" src="' + svgData(svg) + '" />' +
        '<div class="aw-result-meta"><strong>Direction 0' + (index + 1) + '</strong><span>' + esc(lookName) + ' · ' + esc(values.pattern) + ' · ' + esc(GLYPH_NAMES[values.glyph] || values.glyph) + '</span></div>' +
        '<button type="button" class="aw-btn aw-btn-small aw-btn-primary" data-apply-direction="' + index + '">Apply</button>' +
      '</div>';
    }).join("");
  }

  function renderImagine() {
    const panel = $("#awPanelImagine");
    if (!panel) return;
    panel.innerHTML =
      '<div class="aw-group">' +
        '<div class="aw-group-title">Imagine</div>' +
        '<p class="aw-hint">Generate four directions from the current asset. Apply one to make it current.</p>' +
        '<label class="aw-label" for="imPrompt">Direction / prompt</label>' +
        '<textarea class="aw-textarea" id="imPrompt" rows="3" placeholder="dark, minimal, single accent, grid texture"></textarea>' +
        '<div class="aw-chip-row" id="imLookChips">' +
          Object.keys(LOOKS).map(function (key) {
            return '<button type="button" class="aw-chip' + (state.imagineLook === key ? " is-active" : "") + '" data-look="' + esc(key) + '" aria-pressed="' + (state.imagineLook === key) + '">' + esc(key) + '</button>';
          }).join("") +
        '</div>' +
        '<div class="aw-row">' +
          '<button type="button" class="aw-btn aw-btn-primary" id="imGenerate">Generate 4 directions</button>' +
          '<button type="button" class="aw-btn" id="imClear">Clear</button>' +
        '</div>' +
      '</div>' +
      '<div class="aw-results" id="imResults"></div>' +
      '<div class="aw-note">Directions are previews. Apply one to make it the current asset; undo restores the previous state.</div>';

    const prompt = panel.querySelector("#imPrompt");
    if (prompt) {
      prompt.value = state.imaginePrompt;
      prompt.addEventListener("input", function () { state.imaginePrompt = prompt.value; });
    }

    panel.querySelectorAll("[data-look]").forEach(function (button) {
      button.addEventListener("click", function () {
        state.imagineLook = state.imagineLook === button.dataset.look ? "" : button.dataset.look;
        renderImagine();
      });
    });

    panel.querySelector("#imGenerate").addEventListener("click", generateDirections);
    panel.querySelector("#imClear").addEventListener("click", function () {
      if (prompt) prompt.value = "";
      state.imagineLook = "";
      state.imaginePrompt = "";
      renderImagine();
    });

    panel.querySelector("#imResults").addEventListener("click", function (event) {
      const button = event.target.closest("[data-apply-direction]");
      if (!button) return;
      const values = state.directions[Number(button.dataset.applyDirection)];
      if (!values) return;
      const asset = currentAsset();
      applyEdit(function () {
        state.values[asset.id] = Object.assign({}, E.defaultsFor(asset), values);
        delete state.markup[asset.id];
      });
      renderStage();
      renderTweak();
      renderLibrary();
      toast("Direction applied.");
    });
  }

  /* ------------------------------------------------------------------ */
  /* CUSTOMISE                                                           */
  /* ------------------------------------------------------------------ */

  const PRESETS = {
    badges: [
      { name: "Pill", note: "Fully rounded, single accent, quiet.", values: { radius: 48, pattern: "none", patternOpacity: 0, glow: false, innerFrame: false, fontWeight: 650, align: "left" } },
      { name: "Split tag", note: "Clipped technical tag with a dot.", values: { radius: 6, pattern: "cross", patternOpacity: 18, glow: true, innerFrame: true, fontWeight: 500, align: "left" } },
      { name: "Minimal strip", note: "Light paper strip, no border.", values: { surface: "#F4F9FD", ink: "#05080E", radius: 4, pattern: "none", patternOpacity: 0, glow: false, innerFrame: false, fontWeight: 500 } },
      { name: "Status dot", note: "Signal dot with a generous accent field.", values: { radius: 32, pattern: "none", patternOpacity: 0, glow: true, innerFrame: false, fontWeight: 650 } },
      { name: "Technical tag", note: "Monospace, sharp corners, cross texture.", values: { fontFamily: "mono", radius: 0, pattern: "cross", patternOpacity: 20, glow: false, innerFrame: true, fontWeight: 500 } },
      { name: "Soft plaque", note: "Large radius, ring texture, measured weight.", values: { radius: 48, pattern: "rings", patternOpacity: 12, glow: false, innerFrame: true, fontWeight: 500, fontFamily: "system" } }
    ],
    icons: [
      { name: "Store 1024", note: "1024 master, squircle, generous glow.", values: { width: 1024, height: 1024, radius: 228, pattern: "none", patternOpacity: 0, glow: true, innerFrame: true, glyphSize: 44, fontSize: 64 } },
      { name: "Monochrome", note: "Ink on ink, one accent, no glow.", values: { surface: "#F4F9FD", ink: "#05080E", accent: "#05080E", radius: 120, pattern: "none", patternOpacity: 0, glow: false, innerFrame: false } },
      { name: "Maskable safe", note: "Full-bleed safe zone with an inner frame.", values: { width: 512, height: 512, radius: 0, pattern: "none", patternOpacity: 0, glow: false, innerFrame: true, glyphSize: 58 } },
      { name: "Squircle", note: "iOS continuous corner, current palette.", values: { radius: 228, pattern: "none", patternOpacity: 0, glow: true, innerFrame: true } },
      { name: "Rounded", note: "Softer 112px corner for app tiles.", values: { radius: 112, pattern: "none", patternOpacity: 0, glow: true, innerFrame: true } },
      { name: "Favicon", note: "32px legibility pass, no glow, tight glyph.", values: { width: 32, height: 32, radius: 8, glyphSize: 80, pattern: "none", patternOpacity: 0, glow: false, innerFrame: false, fontSize: 12 } }
    ],
    banners: [
      { name: "OG 1200×630", note: "OpenGraph card proportions.", values: { width: 1200, height: 630 } },
      { name: "Repo 1280×360", note: "Repository banner proportions.", values: { width: 1280, height: 360 } },
      { name: "README 1280×400", note: "README hero proportions.", values: { width: 1280, height: 400 } },
      { name: "Square 1080", note: "Social post, 1:1.", values: { width: 1080, height: 1080 } },
      { name: "Story 1080×1920", note: "Full-height story.", values: { width: 1080, height: 1920 } },
      { name: "Email header 600×200", note: "Email header proportions.", values: { width: 600, height: 200 } },
      { name: "Profile 1500×500", note: "Profile header proportions.", values: { width: 1500, height: 500 } },
      { name: "Wordmark 1000×240", note: "Horizontal wordmark proportions.", values: { width: 1000, height: 240 } },
      { name: "Lockup 960×240", note: "Brand lockup proportions.", values: { width: 960, height: 240 } }
    ],
    wallpapers: [
      { name: "Phone 1179×2400", note: "iPhone portrait wallpaper.", values: { width: 1179, height: 2400 } },
      { name: "Splash 1179×2556", note: "iOS launch screen proportions.", values: { width: 1179, height: 2556 } },
      { name: "Desktop 1920×1080", note: "FHD desktop wallpaper.", values: { width: 1920, height: 1080 } },
      { name: "iPad 2048×2732", note: "iPad Pro portrait wallpaper.", values: { width: 2048, height: 2732 } },
      { name: "Dark gradient", note: "No texture, accent bloom, deep canvas.", values: { surface: "#05080E", pattern: "none", patternOpacity: 0, glow: true, innerFrame: false } },
      { name: "Light paper", note: "Paper surface, ink, fine lines.", values: { surface: "#F4F9FD", ink: "#05080E", accent: "#007ACC", pattern: "lines", patternOpacity: 8, glow: false, innerFrame: true } }
    ]
  };

  function renderCustomise() {
    const asset = currentAsset();
    const panel = $("#awPanelCustomise");
    if (!panel) return;
    const presets = PRESETS[asset.group] || [];
    const isIcon = asset.kind === "icon";

    panel.innerHTML =
      '<div class="aw-group">' +
        '<div class="aw-group-title">Asset presets</div>' +
        '<p class="aw-hint">Shaped for this asset group. Dimensions and geometry are part of the preset.</p>' +
        '<div class="aw-preset-grid">' +
          presets.map(function (preset) {
            return '<button type="button" class="aw-preset" data-preset="' + esc(preset.name) + '"><strong>' + esc(preset.name) + '</strong><span>' + esc(preset.note) + '</span></button>';
          }).join("") +
        '</div>' +
      '</div>' +

      '<div class="aw-group">' +
        '<div class="aw-group-title">Export profile</div>' +
        '<div class="aw-field"><label class="aw-label" for="exFormat">Format</label><select class="aw-select" id="exFormat"><option value="svg">SVG</option><option value="png">PNG</option></select></div>' +
        '<div class="aw-field"><label class="aw-label" for="exScale">Scale</label><select class="aw-select" id="exScale"><option value="1">1×</option><option value="2">2×</option><option value="3">3×</option><option value="4">4×</option></select></div>' +
        '<div class="aw-checks"><label class="aw-check"><input type="checkbox" id="exTransparent" /> <span>Transparent background</span></label></div>' +
        (isIcon ? '<div class="aw-field"><label class="aw-label" for="exSize">Icon export set</label><select class="aw-select" id="exSize"><option value="ios">iOS set</option><option value="favicon">Favicon set</option><option value="pwa">PWA set</option></select></div>' : '') +
        '<div class="aw-row">' +
          '<button type="button" class="aw-btn aw-btn-small" id="exSvg">Export SVG</button>' +
          '<button type="button" class="aw-btn aw-btn-small" id="exPng">Export PNG</button>' +
          (isIcon ? '<button type="button" class="aw-btn aw-btn-small aw-btn-primary" id="exSet">Export set</button>' : '') +
        '</div>' +
      '</div>' +

      '<div class="aw-note">Exports use the current values and the selected profile. Markup overrides are included in SVG and PNG exports.</div>';

    panel.querySelectorAll("[data-preset]").forEach(function (button) {
      button.addEventListener("click", function () {
        const preset = presets.find(function (item) { return item.name === button.dataset.preset; });
        if (!preset) return;
        applyEdit(function () {
          Object.assign(state.values[asset.id], preset.values);
          delete state.markup[asset.id];
        });
        renderStage();
        renderTweak();
        renderCustomise();
        renderLibrary();
        toast("Preset applied: " + preset.name);
      });
    });

    panel.querySelector("#exSvg").addEventListener("click", exportSvg);
    panel.querySelector("#exPng").addEventListener("click", function () {
      const scale = Number(panel.querySelector("#exScale").value) || 1;
      exportPng(scale);
    });

    const transparent = panel.querySelector("#exTransparent");
    if (transparent) {
      transparent.checked = !!currentValues().transparent;
      transparent.addEventListener("change", function () {
        applyEdit(function () {
          currentValues().transparent = transparent.checked;
        });
        renderStage();
        renderCustomise();
      });
    }

    const sizeSelect = panel.querySelector("#exSize");
    if (sizeSelect) {
      sizeSelect.addEventListener("change", function () {
        const sizes = sizeSelect.value === "favicon"
          ? [32, 16]
          : sizeSelect.value === "pwa"
            ? [512, 192, 128, 64, 32]
            : [1024, 180, 120, 87, 60, 40, 32, 16];
        const setButton = panel.querySelector("#exSet");
        if (setButton) setButton.dataset.sizes = sizes.join(",");
      });
      sizeSelect.dispatchEvent(new Event("change"));
    }

    const setButton = panel.querySelector("#exSet");
    if (setButton) {
      setButton.addEventListener("click", function () {
        const sizes = String(setButton.dataset.sizes || "1024,180,120,87,60,40,32,16").split(",").map(Number).filter(function (size) { return size > 0; });
        exportSizeSet(sizes);
      });
    }
  }

  /* ------------------------------------------------------------------ */
  /* EDIT                                                                */
  /* ------------------------------------------------------------------ */

  function renderEdit() {
    const asset = currentAsset();
    const panel = $("#awPanelEdit");
    if (!panel) return;
    const source = state.markup[asset.id] || E.buildSVG(asset, currentValues());
    panel.innerHTML =
      '<div class="aw-group">' +
        '<div class="aw-group-title">Text</div>' +
        '<div class="aw-field"><label class="aw-label" for="edLabel">Label</label><input class="aw-input" id="edLabel" value="' + esc(currentValues().label) + '" /></div>' +
        '<div class="aw-field"><label class="aw-label" for="edSubtitle">Subtitle</label><input class="aw-input" id="edSubtitle" value="' + esc(currentValues().subtitle) + '" /></div>' +
        '<div class="aw-note">Text updates the stage. Refresh the SVG source before applying markup if you want both.</div>' +
      '</div>' +
      '<div class="aw-group">' +
        '<div class="aw-group-title">SVG source</div>' +
        '<textarea class="aw-textarea aw-svg-source" id="edSvg" rows="14" spellcheck="false">' + esc(source) + '</textarea>' +
        '<div class="aw-row">' +
          '<button type="button" class="aw-btn aw-btn-small aw-btn-primary" id="edApply">Apply markup</button>' +
          '<button type="button" class="aw-btn aw-btn-small" id="edRefresh">Refresh source</button>' +
          '<button type="button" class="aw-btn aw-btn-small" id="edClear">Clear markup</button>' +
        '</div>' +
        '<div class="aw-error" id="edError" hidden></div>' +
      '</div>' +
      '<div class="aw-group">' +
        '<div class="aw-group-title">Export</div>' +
        '<div class="aw-row">' +
          '<button type="button" class="aw-btn aw-btn-small" id="edCopy">Copy SVG</button>' +
          '<button type="button" class="aw-btn aw-btn-small" id="edDownloadSvg">Download SVG</button>' +
          '<button type="button" class="aw-btn aw-btn-small" id="edDownloadPng">Download PNG</button>' +
        '</div>' +
      '</div>' +
      '<div class="aw-note">' + (state.markup[asset.id] ? "Custom markup is active. Parameter controls will regenerate and replace it." : "Generated from the current parameters.") + '</div>';

    const editorSource = panel.querySelector("#edSvg");
    const label = panel.querySelector("#edLabel");
    const subtitle = panel.querySelector("#edSubtitle");
    const error = panel.querySelector("#edError");

    label.addEventListener("input", function () {
      beginEdit();
      currentValues().label = label.value;
      renderStage();
      save();
    });
    subtitle.addEventListener("input", function () {
      beginEdit();
      currentValues().subtitle = subtitle.value;
      renderStage();
      save();
    });

    panel.querySelector("#edRefresh").addEventListener("click", function () {
      editorSource.value = state.markup[asset.id] || E.buildSVG(asset, currentValues());
      error.hidden = true;
      toast("SVG source refreshed.");
    });

    panel.querySelector("#edApply").addEventListener("click", function () {
      const next = editorSource.value.trim();
      try { PlaygroundSuite.svgInfo(next, true); }
      catch (err) {
        error.hidden = false;
        error.setAttribute('role', 'alert');
        error.textContent = err.message + ' Your previous artwork was kept.';
        editorSource.setAttribute('aria-invalid', 'true');
        editorSource.setAttribute('aria-describedby', 'edError');
        return;
      }
      editorSource.removeAttribute('aria-invalid');
      const matchesGenerated = next === (state.markup[asset.id] || E.buildSVG(asset, currentValues()));
      applyEdit(function () {
        if (matchesGenerated) {
          delete state.markup[asset.id];
        } else {
          state.markup[asset.id] = next;
        }
      });
      toast(matchesGenerated ? "Markup matches the generated asset; cleared override." : "Custom markup applied.");
      renderStage();
      renderEdit();
      renderLibrary();
      save();
    });

    panel.querySelector("#edClear").addEventListener("click", function () {
      applyEdit(function () {
        delete state.markup[asset.id];
      });
      editorSource.value = E.buildSVG(asset, currentValues());
      error.hidden = true;
      renderStage();
      renderEdit();
      toast("Markup cleared.");
    });

    panel.querySelector("#edCopy").addEventListener("click", copySvg);
    panel.querySelector("#edDownloadSvg").addEventListener("click", exportSvg);
    panel.querySelector("#edDownloadPng").addEventListener("click", function () {
      exportPng(Number($("#exScale") ? $("#exScale").value : 2) || 2);
    });
  }

  /* ------------------------------------------------------------------ */
  /* PROMPT                                                              */
  /* ------------------------------------------------------------------ */

  function buildPrompt(asset, values, target) {
    const look = Object.keys(LOOKS).filter(function (key) {
      const look = LOOKS[key];
      return look.accent === values.accent && look.surface === values.surface && look.ink === values.ink;
    })[0] || "custom";
    const targetLine = target === "appstore"
      ? "Deliver a 1024×1024 App Store icon with no alpha unless the platform requires it."
      : target === "og"
        ? "Deliver a 1200×630 OpenGraph card with safe margins."
        : target === "badge"
          ? "Deliver a 32px-high badge that still reads at favicon size."
          : target === "wallpaper"
            ? "Deliver a full-bleed wallpaper with no critical detail near the home indicator."
            : "Deliver an optimized SVG with accessible text and clean paths.";
    return "Create a " + asset.kind + " for " + asset.name + " at " + values.width + "×" + values.height + " for iVisualStudio / Groove Labs.\n\n" +
      "Style: " + look + ". Accent " + values.accent + ", surface " + values.surface + ", ink " + values.ink + ", " + values.pattern + " texture at " + values.patternOpacity + "% opacity, " + values.fontFamily + " type at weight " + values.fontWeight + ", radius " + values.radius + ", glow " + (values.glow ? "on" : "off") + ", inner frame " + (values.innerFrame ? "on" : "off") + ".\n\n" +
      "Content: \"" + values.label + "\"" + (values.subtitle ? " — " + values.subtitle : "") + ". Glyph: " + (GLYPH_NAMES[values.glyph] || values.glyph) + ". Glyph size " + (values.glyphSize || 22) + ".\n\n" +
      "Constraints: iOS-native geometry, brand token palette only, 8pt spacing, 44pt minimum touch targets, legible at 16px, true-black OLED canvas where appropriate, no third-party logos, no fake store badges, no illegible text, no off-palette hex values.\n\n" +
      targetLine + "\n\nOutput: SVG " + values.width + "×" + values.height + ", optimized paths, accessible title, transparent=" + (values.transparent ? "true" : "false") + ".";
  }

  function renderPrompt() {
    const asset = currentAsset();
    const values = currentValues();
    const panel = $("#awPanelPrompt");
    if (!panel) return;
    const prompt = buildPrompt(asset, values, state.promptTarget);
    panel.innerHTML =
      '<div class="aw-group">' +
        '<div class="aw-group-title">Prompt</div>' +
        '<p class="aw-hint">Asset-aware brief. Edit it, copy it, or apply the cues back to the parameters.</p>' +
        '<div class="aw-chip-row" id="promptTargets">' +
          Object.keys({ svg: 1, appstore: 1, og: 1, badge: 1, wallpaper: 1 }).map(function (target) {
            const label = { svg: "SVG", appstore: "App Store", og: "OG card", badge: "Badge 32px", wallpaper: "Wallpaper" }[target];
            return '<button type="button" class="aw-chip' + (state.promptTarget === target ? " is-active" : "") + '" data-target="' + target + '" aria-pressed="' + (state.promptTarget === target) + '">' + label + '</button>';
          }).join("") +
        '</div>' +
        '<label class="aw-label" for="promptText">Prompt</label>' +
        '<textarea class="aw-textarea" id="promptText" rows="10" spellcheck="false">' + esc(prompt) + '</textarea>' +
        '<label class="aw-label" for="promptNegative">Negative prompt</label>' +
        '<textarea class="aw-textarea" id="promptNegative" rows="3">no third-party logos, no fake app-store badges, no illegible text, no off-palette hex, no gradients outside the accent, no glow at small sizes</textarea>' +
        '<div class="aw-row">' +
          '<button type="button" class="aw-btn aw-btn-small" id="promptCopy">Copy prompt</button>' +
          '<button type="button" class="aw-btn aw-btn-small" id="promptApply">Apply to studio</button>' +
          '<button type="button" class="aw-btn aw-btn-small aw-btn-primary" id="promptSave">Save prompt</button>' +
        '</div>' +
      '</div>' +
      '<div class="aw-group">' +
        '<div class="aw-group-title">Saved prompts</div>' +
        '<div id="promptHistory" class="aw-history"></div>' +
      '</div>' +
      '<div class="aw-note">“Apply to studio” reads direction and palette cues from the prompt and updates the current asset. It is a deterministic parameter mapper, not a model call.</div>';

    panel.querySelectorAll("[data-target]").forEach(function (button) {
      button.addEventListener("click", function () {
        state.promptTarget = button.dataset.target;
        panel.querySelectorAll("[data-target]").forEach(function (other) {
          other.classList.toggle("is-active", other === button);
          other.setAttribute("aria-pressed", String(other === button));
        });
        $("#promptText").value = buildPrompt(asset, currentValues(), state.promptTarget);
        toast("Prompt target: " + state.promptTarget);
      });
    });

    panel.querySelector("#promptCopy").addEventListener("click", function () {
      copyText($("#promptText").value);
    });
    panel.querySelector("#promptApply").addEventListener("click", function () {
      const patch = cuePatch($("#promptText").value);
      const keys = Object.keys(patch);
      if (!keys.length) {
        toast("No recognised cues in that prompt.", true);
        return;
      }
      applyEdit(function () {
        Object.assign(currentValues(), patch);
        delete state.markup[asset.id];
      });
      renderStage();
      renderTweak();
      renderPrompt();
      toast("Applied cues: " + keys.join(", "));
    });
    panel.querySelector("#promptSave").addEventListener("click", function () {
      state.promptHistory.unshift({ text: $("#promptText").value, target: state.promptTarget || "svg", at: Date.now() });
      state.promptHistory = state.promptHistory.slice(0, 20);
      save();
      renderPromptHistory();
      toast("Prompt saved.");
    });

    const historyHost = panel.querySelector("#promptHistory");
    historyHost.addEventListener("click", function (event) {
      const use = event.target.closest("[data-use-prompt]");
      if (use) {
        const item = state.promptHistory[Number(use.dataset.usePrompt)];
        if (item) {
          $("#promptText").value = item.text;
          state.promptTarget = item.target || "svg";
          toast("Prompt loaded.");
        }
        return;
      }
      const del = event.target.closest("[data-delete-prompt]");
      if (del) {
        state.promptHistory.splice(Number(del.dataset.deletePrompt), 1);
        save();
        renderPromptHistory();
      }
    });

    renderPromptHistory();
  }

  function renderPromptHistory() {
    const host = $("#promptHistory");
    if (!host) return;
    if (!state.promptHistory.length) {
      host.innerHTML = '<p class="aw-hint">No saved prompts yet.</p>';
      return;
    }
    host.innerHTML = state.promptHistory.map(function (item, index) {
      return '<div class="aw-history-item"><p class="aw-history-text">' + esc(item.text.slice(0, 220)) + '</p><div class="aw-row"><button type="button" class="aw-btn aw-btn-small" data-use-prompt="' + index + '">Use</button><button type="button" class="aw-btn aw-btn-small" data-delete-prompt="' + index + '" aria-label="Delete prompt">&#215;</button></div></div>';
    }).join("");
  }

  /* ------------------------------------------------------------------ */
  /* Workflow shell                                                      */
  /* ------------------------------------------------------------------ */

  const RENDERERS = {
    imagine: renderImagine,
    tweak: renderTweak,
    customise: renderCustomise,
    edit: renderEdit,
    prompt: renderPrompt
  };

  function renderWorkflow() {
    $$(".aw-tabs [role=tab]").forEach(function (button) {
      const active = button.dataset.tab === state.tab;
      button.setAttribute('aria-selected', String(active));
      button.tabIndex = active ? 0 : -1;
      button.id = 'aw-tab-' + button.dataset.tab;
      button.setAttribute('aria-controls', 'awPanel' + button.dataset.tab.charAt(0).toUpperCase() + button.dataset.tab.slice(1));
    });
    Object.keys(RENDERERS).forEach(function (name) {
      const panel = $("#awPanel" + name.charAt(0).toUpperCase() + name.slice(1));
      if (panel) { panel.hidden = name !== state.tab; panel.setAttribute('aria-labelledby', 'aw-tab-' + name); }
    });
    const renderer = RENDERERS[state.tab];
    if (renderer) renderer();
  }

  function renderAll() {
    renderFilters();
    renderLibrary();
    renderStage();
    renderWorkflow();
    updateHistoryButtons();
  }

  function setLibraryOpen(open) {
    const visible = Boolean(open) && window.matchMedia("(max-width: 760px)").matches;
    overlay.classList.toggle("aw-library-open", visible);
    const library = $(".aw-library", overlay);
    if (library) library.setAttribute("aria-hidden", String(!visible && window.matchMedia("(max-width: 760px)").matches));
    if (visible && library) {
      const back = $("#awLibraryBack", library);
      if (back) back.focus();
    } else if (overlay.hidden === false && window.matchMedia("(max-width: 760px)").matches) {
      const toggle = $("#awLibraryToggle");
      if (toggle) toggle.focus();
    }
  }

  function openWorkbench() {
    renderAll();
    overlay.hidden = false;
    document.body.classList.add("aw-open");
    setLibraryOpen(false);
    const mobile = window.matchMedia("(max-width: 760px)").matches;
    const initial = mobile ? $("#awLibraryToggle") : $("#awClose");
    if (initial) initial.focus();
  }

  function closeWorkbench() {
    overlay.hidden = true;
    document.body.classList.remove("aw-open");
    setLibraryOpen(false);
    commitEditNow();
    const trigger = $("#awOpenBtn");
    if (trigger) trigger.focus();
  }

  /* ------------------------------------------------------------------ */
  /* Export                                                              */
  /* ------------------------------------------------------------------ */

  function exportSvg() {
    try {
      const asset = currentAsset(), svg = currentSource();
      PlaygroundSuite.svgInfo(svg, Boolean(state.markup[asset.id]));
      downloadBlob(new Blob([svg], { type: 'image/svg+xml' }), asset.id + '.svg');
      toast('SVG download prepared.');
    } catch (error) { toast(error.message, true); }
  }

  let exportBusy = false;
  async function exportPng(scale) {
    if (exportBusy) { toast('An export is already running.'); return; }
    exportBusy = true;
    try {
      const id = currentAsset().id;
      const source = currentSource();
      const info = PlaygroundSuite.svgInfo(source, Boolean(state.markup[id]));
      const width = Math.round(info.width * scale), height = Math.round(info.height * scale);
      toast('Rendering ' + width + ' × ' + height + ' PNG…');
      const blob = await PlaygroundSuite.rasterise(source, width, height);
      downloadBlob(blob, id + '@' + scale + 'x.png');
      toast('PNG download prepared · ' + width + ' × ' + height + '.');
    } catch (error) { toast(error.message, true); }
    finally { exportBusy = false; }
  }

  async function exportSizeSet(sizes) {
    if (exportBusy) { toast('An export is already running.'); return; }
    exportBusy = true;
    try {
      const id = currentAsset().id, source = currentSource();
      const info = PlaygroundSuite.svgInfo(source, Boolean(state.markup[id]));
      const entries = [];
      for (const size of sizes) {
        const height = Math.max(1, Math.round(size * info.height / info.width));
        toast('Rendering ' + size + ' × ' + height + '…');
        const blob = await PlaygroundSuite.rasterise(source, size, height);
        entries.push({ name: id + '-' + size + '.png', data: new Uint8Array(await blob.arrayBuffer()) });
      }
      downloadBlob(PlaygroundSuite.zip(entries), id + '-sizes.zip');
      toast('Size-set ZIP download prepared.');
    } catch (error) { toast(error.message, true); }
    finally { exportBusy = false; }
  }

  function copySvg() {
    copyText(currentSource());
  }

  function copyText(text) {
    PlaygroundSuite.copy(text).then(function (ok) { toast(ok ? 'Copied.' : 'Clipboard blocked. Copy the selected text manually.', !ok); });
  }

  function fallbackCopy(text) {
    const area = document.createElement("textarea");
    area.value = text;
    area.setAttribute("readonly", "");
    area.style.position = "fixed";
    area.style.opacity = "0";
    document.body.appendChild(area);
    area.select();
    try { document.execCommand("copy"); toast("Copied."); } catch (err) { toast("Copy failed.", true); }
    area.remove();
  }

  /* ------------------------------------------------------------------ */
  /* Wiring                                                              */
  /* ------------------------------------------------------------------ */

  $("#awFilters").addEventListener("click", function (event) {
    const button = event.target.closest("[data-filter]");
    if (!button) return;
    state.filter = button.dataset.filter;
    renderFilters();
    renderLibrary();
  });

  $("#awSearch").addEventListener("input", function (event) {
    state.query = event.target.value;
    renderLibrary();
  });

  $("#awLibList").addEventListener("click", function (event) {
    const button = event.target.closest("[data-id]");
    if (button) selectAsset(button.dataset.id);
  });

  $$("#awZoom button").forEach(function (button) {
    button.addEventListener("click", function () {
      state.zoom = button.dataset.zoom;
      renderStage();
    });
  });

  $(".aw-tabs").addEventListener("click", function (event) {
    const button = event.target.closest("[role=tab]");
    if (!button) return;
    state.tab = button.dataset.tab;
    renderWorkflow();
  });

  $("#awClose").addEventListener("click", closeWorkbench);
  $("#awClose2").addEventListener("click", closeWorkbench);
  $("#awLibraryToggle").addEventListener("click", function () { setLibraryOpen(true); });
  $("#awLibraryBack").addEventListener("click", function () { setLibraryOpen(false); });
  overlay.addEventListener("click", function (event) {
    if (event.target === overlay) closeWorkbench();
  });

  $("#awUndo").addEventListener("click", undo);
  $("#awRedo").addEventListener("click", redo);
  $("#awCopySvg").addEventListener("click", copySvg);
  $("#awDownloadSvg").addEventListener("click", exportSvg);
  $("#awDownloadPng").addEventListener("click", function () {
    exportPng(2);
  });

  const trigger = document.getElementById("awOpenBtn");
  if (trigger) trigger.addEventListener("click", openWorkbench);

  document.addEventListener("keydown", function (event) {
    if (event.key === "Escape" && !overlay.hidden) {
      if (overlay.classList.contains("aw-library-open")) setLibraryOpen(false);
      else closeWorkbench();
      return;
    }
    if (overlay.hidden) return;
    const target = event.target;
    const typing = target && (target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.tagName === "SELECT");
    // Tab must remain trapped even when the last control is an input.
    if (event.key === "Tab") {
      const focusable = $$('button, [href], input, select, textarea, [tabindex]:not([tabindex="-1"])', overlay).filter(function (el) {
        return !el.disabled && el.offsetParent !== null && getComputedStyle(el).visibility !== "hidden";
      });
      if (!focusable.length) return;
      const first = focusable[0];
      const last = focusable[focusable.length - 1];
      if (event.shiftKey && document.activeElement === first) {
        event.preventDefault();
        last.focus();
      } else if (!event.shiftKey && document.activeElement === last) {
        event.preventDefault();
        first.focus();
      }
    }
  });

  document.addEventListener("keydown", function (event) {
    if (overlay.hidden) return;
    const target = event.target;
    const typing = target && (target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.tagName === "SELECT");
    if (typing) return;
    if ((event.key === "ArrowLeft" || event.key === "ArrowRight") && document.activeElement && document.activeElement.getAttribute("role") === "tab") {
      const tabs = $$(".aw-tabs [role=tab]");
      const index = tabs.indexOf(document.activeElement);
      const next = tabs[(index + (event.key === "ArrowRight" ? 1 : tabs.length - 1)) % tabs.length];
      event.preventDefault();
      next.focus();
      next.click();
    }
  });

  document.addEventListener("keydown", function (event) {
    if (!overlay.hidden) return;
    const target = event.target;
    const typing = target && (target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.tagName === "SELECT");
    if (typing) return;
    if (event.metaKey || event.ctrlKey || event.altKey) return;
    if (event.key.toLowerCase() === "w") {
      event.preventDefault();
      event.stopImmediatePropagation();
      openWorkbench();
    }
  });

  document.addEventListener("keydown", function (event) {
    if (overlay.hidden) return;
    if (event.target && (event.target.tagName === "INPUT" || event.target.tagName === "TEXTAREA" || event.target.tagName === "SELECT")) return;
    if (event.metaKey || event.ctrlKey || event.altKey) return;
    if (event.key.toLowerCase() === "w") {
      event.preventDefault();
      closeWorkbench();
    }
  });

  PlaygroundSuite.project({ id: 'ivs-workbench', snapshot: () => ({ values: state.values, markup: state.markup, selectedId: state.selectedId, promptHistory: state.promptHistory }), validate: cleanProject, restore(next) {
    commitEditNow();
    applyEdit(() => Object.assign(state, next));
    renderAll(); save();
  } });

  // Expose a small handle for debugging and for the smoke test.
  window.assetWorkbench = {
    open: openWorkbench,
    close: closeWorkbench,
    select: selectAsset,
    state: state
  };
})();