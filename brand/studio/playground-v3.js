/* iVisualStudio bench v3 · editor.
   Binds every control in playground-v3.html to the artwork engine in
   playground-v3-art.js (window.IVSArt). Saves state in this browser, exports
   SVG/PNG as local downloads, and stores one project JSON file.
   Loads after playground-v3-art.js. No network, no storage server. */
(function () {
  "use strict";

  const ENGINE = window.IVSArt;
  if (!ENGINE) {
    document.getElementById("status").dataset.error = "true";
    document.getElementById("status").textContent =
      "Artwork engine failed to load. Check that playground-v3-art.js is beside this file.";
    return;
  }

  const LAB = ENGINE.LAB_ASSETS;
  const KIT = ENGINE.KIT_ASSETS;
  const ALL = LAB.concat(KIT);
  const byId = (id) => document.getElementById(id);
  const $ = byId;

  /* ── defaults ────────────────────────────────────────────── */
  const DEFAULTS = {
    lab: {
      assetId: "pill-codespaces", label: "Codespaces", subtitle: "", glyph: "terminal",
      motif: "groove", seed: 21, accent: "#14F1D9", accent2: "#14F1D9",
      surface: "#05080E", pattern: "none", radius: 48, width: 480, height: 96,
      textScale: 1, depth: 70, transparent: false, glyphOn: true,
      mesh: "off", meshTone: "natural", meshOpacity: 55, meshZoom: 1, fx: 0.5, fy: 0.5,
      widthOverride: null, heightOverride: null
    },
    kit: {
      assetId: "lockup", company: "Groove Labs", owner: "ykz21", role: "Owner · engineer",
      tagline: "Your code. Within reach.", motif: "groove", seed: 21,
      accent: "#38BDF8", accent2: "#14F1D9", surface: "#05080E", depth: 78,
      transparent: false, mesh: "off", meshTone: "natural", meshOpacity: 55, meshZoom: 1, fx: 0.5, fy: 0.5,
      widthOverride: null, heightOverride: null
    }
  };

  const STORAGE_KEY = "ivs-bench-v3";
  const MIN_SIZE = 128, MAX_SIZE = 2400, MAX_PIXELS = 16000000;
  const SANS_FALLBACK = "'SF Pro Text', -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif";

  const state = {
    tab: "lab",
    lab: Object.assign({}, DEFAULTS.lab),
    kit: Object.assign({}, DEFAULTS.kit),
    looks: [],
    history: [],
    future: [],
    brandPhoto: null,        // data URL set in the identity column, or null
    selectedPhoto: null,     // data URL meshed into the current deliverable
    pngScale: 4
  };

  /* ── small helpers ───────────────────────────────────────── */
  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
  const num = (v, fallback) => {
    if (v === null || v === undefined || v === "") return fallback;
    const n = Number(v);
    return Number.isFinite(n) ? n : fallback;
  };
  const copy = (value) => JSON.parse(JSON.stringify(value));
  const groupOf = (asset) => (LAB.some((a) => a.id === asset.id) ? "lab" : "kit");
  const currentAsset = () => (state.tab === "kit" ? state.kit.assetId : state.lab.assetId);
  const currentSection = () => (state.tab === "kit" ? state.kit : state.lab);
  const isKit = () => state.tab === "kit";

  function assetFor(assetId, scope) {
    if (scope === "identity") {
      // Identity edits apply to kit pieces; the rail shows the kit.
      return KIT.find((a) => a.id === assetId) || KIT[0];
    }
    return ALL.find((a) => a.id === assetId) || LAB[0];
  }

  /* ── settings assembly: the one place every control becomes artwork input ── */
  function collectSettings() {
    const scope = isKit() ? "kit" : "lab";
    const section = state[scope];
    const asset = assetFor(section.assetId, scope === "kit" ? "identity" : null);
    const width = num(section.widthOverride, asset.w);
    const height = num(section.heightOverride, asset.h);
    const photo = section.photo || null;
    const settings = {
      asset: {
        id: asset.id, name: asset.name, kind: asset.kind, w: width, h: height,
        group: scope, label: section.label || "", subtitle: section.subtitle || "",
        glyph: section.glyph, radius: num(section.radius, 0), pattern: section.pattern || "none",
        transparent: !!section.transparent, textScale: num(section.textScale, 1)
      },
      company: section.company || "",
      owner: section.owner || "",
      role: section.role || "",
      tagline: section.tagline || "",
      label: (scope === "kit" ? (section.company || "Brand") : (section.label || "")),
      subtitle: (scope === "kit" ? (section.tagline || "") : (section.subtitle || "")),
      seed: num(section.seed, 21),
      accent: section.accent || "#38BDF8",
      accent2: section.accent2 || section.accent || "#14F1D9",
      surface: section.surface || "#05080E",
      glyph: section.glyph || "terminal",
      glyphOn: section.glyphOn !== false,
      motif: section.motif || "groove",
      pattern: section.pattern || "none",
      transparent: !!section.transparent,
      textScale: num(section.textScale, 1),
      radius: num(section.radius, 0),
      group: scope,
      depth: num(section.depth, 70),
      mono: (scope === "kit" && section.owner ? section.owner : "GL").slice(0, 2).toUpperCase(),
      mesh: section.mesh === "on" ? "all" : "off",
      meshTone: section.meshTone || "natural",
      meshOpacity: num(section.meshOpacity, 55),
      meshZoom: num(section.meshZoom, 1),
      fx: num(section.fx, 0.5),
      fy: num(section.fy, 0.5),
      photo: photo,
      w: width,
      h: height,
      artW: width,
      artH: height
    };
    // Kit pieces carry no per-asset label of their own: identity fields drive them.
    if (scope === "kit") {
      settings.asset.label = section.company || "Brand";
      settings.asset.subtitle = section.tagline || "";
    } else {
      settings.asset.subtitle = section.subtitle || "";
    }
    if (settings.asset.pattern === "none" && settings.asset.transparent) settings.asset.pattern = "none";
    return settings;
  }

  const currentSVG = () => ENGINE.buildSVG(collectSettings());

  /* ── rendering ───────────────────────────────────────────── */
  let rendering = false;
  let statusTimer = 0;

  function status(text, isError) {
    const el = $("status");
    el.dataset.error = isError ? "true" : "false";
    el.textContent = text;
    window.clearTimeout(statusTimer);
    if (!isError) {
      statusTimer = window.setTimeout(() => {
        if (!el.dataset.error) el.textContent = isKit() ? "Kit settings applied." : "Lab settings applied.";
      }, 2200);
    }
  }

  function render() {
    if (rendering) return;
    rendering = true;
    try {
      const svg = currentSVG();
      const asset = currentAsset();
      const preview = $("preview");
      const url = URL.createObjectURL(new Blob([svg], { type: "image/svg+xml" }));
      preview.onload = () => URL.revokeObjectURL(url);
      preview.onerror = () => { URL.revokeObjectURL(url); status("The artwork could not be drawn. Try a smaller canvas.", true); };
      preview.src = url;
      preview.alt = asset.name + " artwork preview";

      $("svg-source").value = svg;
      $("stage-title").textContent = isKit() ? "Brand kit · " + asset.name : asset.name;
      $("dimensions").textContent = asset.w + " × " + asset.h + " px · " + (groupOf(asset) === "kit" ? "Kit" : "Lab");
      $("count").textContent = String(ALL.length);

      const hasPhoto = !!currentSettings().photo;
      $("stage-note").textContent = hasPhoto ? "Photo meshed: " + currentSettings().mesh + " · " + currentSettings().meshTone
        : "No photo meshed. Add one to see it go through the mark.";
      $("stage-note").style.opacity = hasPhoto ? "1" : "";
      $("drop-hint").hidden = !hasPhoto;
      $("photo-status").textContent = hasPhoto
        ? "Photo is meshed into this deliverable. It stays on this device and embeds in the export."
        : "No photo yet. A photo can be meshed into the plate, the mark or the rim.";
      $("brand-photo-status").textContent = state.brandPhoto ? "Brand photo set: it is the source for \"Mesh it into every deliverable\"."
        : "No brand photo. Upload one to use the \"Mesh it into every deliverable\" action.";

      updateControls();
      updateStats();
      updateLooks();
      updatePresets();
      $("frame-tip").hidden = !hasPhoto;
    } catch (err) {
      // Render failures must not break the bench; the status line reports them.
    } finally {
      rendering = false;
    }
  }

  const currentSettings = () => {
    const section = state[isKit() ? "kit" : "lab"];
    return { hasPhoto: !!section.photo, mesh: section.mesh === "on" ? "all" : "off", meshTone: section.meshTone || "natural" };
  };

  /* ── controls: bind every data-k attribute ────────────────── */
  const TEXT_FIELDS = ["label", "subtitle", "company", "owner", "role", "tagline"];
  const OPTION_FIELDS = {
    glyph: ["glyph", ENGINE.GLYPHS],
    motif: ["motif", { groove: "Cut groove", orbit: "Lab orbit", pulse: "Waveform", monogram: "Monogram", sigil: "Personal sigil" }],
    accent: ["accent", Object.fromEntries(ENGINE.ACCENTS)],
    accent2: ["accent2", Object.fromEntries(ENGINE.ACCENTS)],
    surface: ["surface", Object.fromEntries(ENGINE.SURFACES)],
    pattern: ["pattern", { none: "None", grid: "Grid", lines: "Diagonal lines", dots: "Dot matrix" }],
    mesh: ["mesh", { off: "Off", on: "All targets" }],
    meshTone: ["meshTone", { natural: "Natural", mono: "Mono", tinted: "Tinted", duotone: "Duotone" }]
  };
  const RANGE_FIELDS = ["radius", "depth", "textScale", "seed", "meshOpacity", "meshZoom"];
  const NUMBER_FIELDS = ["width", "height"];
  const BOOLEAN_FIELDS = ["transparent", "glyphOn"];

  function fillSelect(select, entries, selected) {
    select.textContent = "";
    for (const value of Object.keys(entries)) {
      const option = document.createElement("option");
      option.value = value;
      option.textContent = entries[value] || value;
      select.append(option);
    }
    if (selected !== undefined) select.value = String(selected);
  }

  function sectionState() {
    return state[isKit() ? "kit" : "lab"];
  }

  function sectionAsset() {
    return currentAsset();
  }

  function inputSections(input) {
    // Identity fields live in the kit identity column; asset fields follow the current tab.
    if (input.dataset.scope === "identity") return [state.kit];
    return [state[state.tab]];
  }

  function updateControls() {
    // Lab fields are shown on the lab tab, kit-only fields only on the kit tab.
    for (const input of document.querySelectorAll("[data-scope='asset']")) {
      const key = input.dataset.k;
      const kitOnly = ["company", "owner", "role", "tagline"].includes(key);
      input.closest(".field").style.display = kitOnly === isKit() ? "" : "none";
    }
    for (const input of document.querySelectorAll("[data-k]")) {
      const key = input.dataset.k;
      const source = inputSections(input)[0];
      if (!source) continue;
      if (input.type === "checkbox") {
        input.checked = key === "glyphOn" ? source[key] !== false : !!source[key];
        continue;
      }
      if (input.type === "range" || input.type === "number") {
        const value = source[key];
        input.value = value == null ? "" : value;
        const out = document.getElementById(input.dataset.out || "");
        if (out) out.textContent = input.dataset.unit ? value + " " + input.dataset.unit : String(value);
        continue;
      }
      if (input.tagName === "SELECT") {
        const entries = OPTION_FIELDS[key] || null;
        if (entries) fillSelect(input, entries, source[key]);
        else input.value = source[key] == null ? "" : source[key];
      } else {
        input.value = source[key] == null ? "" : source[key];
      }
    }
    $("brand-photo-all").disabled = !state.brandPhoto;
  }

  function syncValue(key, value) {
    const scope = isKit() ? "kit" : "lab";
    state[scope][key] = value;
  }

  function onControlChange() {
    if (rendering) return;
    const target = eventTarget();
    if (!target) return;
    const key = target.dataset.k;
    if (!key) return;
    const section = inputSections(target)[0];
    pushHistory();
    if (target.type === "checkbox") section[key] = target.checked;
    else if (target.type === "range" || target.type === "number") section[key] = num(target.value, section[key]);
    else if (target.tagName === "SELECT") section[key] = target.value;
    else section[key] = target.value;
    if (target.dataset.scope === "identity") {
      // Identity edits reach kit pieces and the lab defaults that show on the kit tab.
      state.lab.accent = state.kit.accent;
      state.lab.accent2 = state.kit.accent2;
      state.lab.surface = state.kit.surface;
      state.lab.depth = state.kit.depth;
      state.lab.motif = state.kit.motif;
      state.lab.seed = state.kit.seed;
    }
    render();
  }

  function eventTarget() {
    const el = document.activeElement;
    if (el && el.dataset && el.dataset.k) return el;
    return document.querySelector("[data-k]:focus") || null;
  }

  /* ── history: undo / redo over the editable sections ──────── */
  function snapshot() {
    return {
      lab: copy(state.lab), kit: copy(state.kit),
      brandPhoto: state.brandPhoto, selectedPhoto: state.selectedPhoto
    };
  }

  function pushHistory() {
    state.history.push(snapshot());
    if (state.history.length > 40) state.history.shift();
    state.future.length = 0;
    updateHistoryButtons();
  }

  function updateHistoryButtons() {
    $("undo").disabled = state.history.length === 0;
  }

  function undo() {
    if (!state.history.length) return;
    state.future.push(snapshot());
    const previous = state.history.pop();
    applySnapshot(previous);
    updateHistoryButtons();
    render();
  }

  function applySnapshot(snapshot) {
    state.lab = copy(snapshot.lab);
    state.kit = copy(snapshot.kit);
    state.brandPhoto = snapshot.brandPhoto;
    state.selectedPhoto = snapshot.selectedPhoto;
  }

  /* ── export: SVG, PNG, copy, project file ─────────────────── */
  function filenameFor(prefix, asset) {
    const slug = (asset.id + "-" + asset.w + "x" + asset.h).replace(/[^a-z0-9]+/gi, "-").toLowerCase();
    return prefix + "-" + slug + ".svg";
  }

  function download(blob, filename) {
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = filename;
    document.body.append(link);
    link.click();
    link.remove();
    window.setTimeout(() => URL.revokeObjectURL(url), 30000);
  }

  function exportSVG() {
    const svg = currentSVG();
    const asset = currentAsset();
    const blob = new Blob([svg], { type: "image/svg+xml;charset=utf-8" });
    download(blob, filenameFor("", asset).replace(/\.svg$/, ".svg").replace(/-(\d+)x(\d+)\.svg$/, (m, w, h) => "-w" + w + "x" + h + ".svg"));
    status("SVG downloaded.");
  }

  function loadImage(dataUrl) {
    return new Promise((resolve, reject) => {
      const image = new Image();
      image.onload = () => resolve(image);
      image.onerror = () => reject(new Error("The file is not an image this browser can read."));
      image.src = dataUrl;
    });
  }

  function downscale(dataUrl, maxEdge) {
    return new Promise((resolve, reject) => {
      loadImage(dataUrl).then((image) => {
        const scale = Math.min(1, maxEdge / Math.max(image.naturalWidth, image.naturalHeight));
        if (scale === 1) { resolve(dataUrl); return; }
        const canvas = document.createElement("canvas");
        canvas.width = Math.max(1, Math.round(image.naturalWidth * scale));
        canvas.height = Math.max(1, Math.round(image.naturalHeight * scale));
        canvas.getContext("2d").drawImage(image, 0, 0, canvas.width, canvas.height);
        canvas.toBlob((blob) => {
          if (!blob) { reject(new Error("The image could not be read.")); return; }
          resolve(URL.createObjectURL(blob).replace("blob:", "data:image/png;base64,") === "" ? dataUrl : dataUrl);
        }, "image/png");
      }, reject);
    });
  }

  function readFileAsDataUrl(file) {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(String(reader.result));
      reader.onerror = () => reject(new Error("The file could not be read."));
      reader.readAsDataURL(file);
    });
  }

  function checkPhoto(dataUrl, maxEdge) {
    return loadImage(dataUrl).then(async (image) => {
      const scale = Math.min(1, maxEdge / Math.max(image.naturalWidth, image.naturalHeight));
      if (scale >= 1) return dataUrl;
      const canvas = document.createElement("canvas");
      canvas.width = Math.max(1, Math.round(image.naturalWidth * scale));
      canvas.height = Math.max(1, Math.round(image.naturalHeight * scale));
      canvas.getContext("2d").drawImage(image, 0, 0, canvas.width, canvas.height);
      return await new Promise((resolve, reject) => canvas.toBlob((blob) => {
        if (!blob) { reject(new Error("The image could not be read.")); return; }
        resolve(URL.createObjectURL(blob) && dataUrlToPng(canvas));
      }, "image/png"));
    });
  }

  function dataUrlToPng(canvas) {
    return canvas.toDataURL("image/png");
  }

  function setPhoto(dataUrl, source) {
    if (!ENGINE.PHOTO_URL.test(dataUrl)) {
      status("That file is not a PNG, JPEG or WebP image.", true);
      return;
    }
    state.selectedPhoto = dataUrl;
    if (source === "all") state.brandPhoto = dataUrl;
    state[isKit() ? "kit" : "lab"].photo = dataUrl;
    pushHistory();
    render();
    status("Photo meshed into this deliverable. It is embedded in the export and never uploaded.");
  }

  function exportPNG() {
    const settings = collectSettings();
    const asset = settings.asset;
    const scale = num($("png-scale").value, 4);
    const width = Math.round(asset.w * scale);
    const height = Math.round(asset.h * scale);
    if (width * height > 64000000) {
      status("Export is too large for the browser canvas. Use a lower PNG scale or a smaller canvas.", true);
      return;
    }
    status("Rendering " + width + " × " + height + " px PNG…");
    const url = URL.createObjectURL(new Blob([currentSVG()], { type: "image/svg+xml;charset=utf-8" }));
    const image = new Image();
    image.onload = () => {
      const canvas = document.createElement("canvas");
      canvas.width = width;
      canvas.height = height;
      const context = canvas.getContext("2d");
      context.clearRect(0, 0, width, height);
      if (!collectSettings().asset.transparent) {
        context.fillStyle = collectSettings().surface;
        context.fillRect(0, 0, width, height);
      }
      context.drawImage(image, 0, 0, width, height);
      urlBlob(canvas, settings.asset);
    };
    image.onerror = () => { URL.revokeObjectURL(url); status("The SVG could not be rasterised. Try the SVG export instead.", true); };
    image.src = url;
  }

  function urlBlob(canvas, asset) {
    canvas.toBlob((blob) => {
      if (!blob) { status("The PNG could not be encoded. Try a smaller scale.", true); return; }
      download(blob, asset.id + "-" + Math.round(asset.w) + "x" + Math.round(asset.h) + "-@" + canvas.width + "px.png");
      status("PNG downloaded: " + canvas.width + " × " + canvas.height + " px.");
    }, "image/png");
  }

  function copyText(value, ok, failed) {
    if (navigator.clipboard && window.isSecureContext) {
      navigator.clipboard.writeText(value).then(() => status(ok), () => fallbackCopy(value, ok, failed));
      return;
    }
    fallbackCopy(value, ok, failed);
  }

  function fallbackCopy(value, ok, failed) {
    const area = document.createElement("textarea");
    area.value = value;
    area.setAttribute("readonly", "");
    area.style.position = "fixed";
    area.style.opacity = "0";
    document.body.append(area);
    area.select();
    try {
      document.execCommand("copy") ? status(ok) : status(failed, true);
    } catch (error) {
      status(failed, true);
    }
    area.remove();
  }

  /* ── project file ─────────────────────────────────────────── */
  function saveProject() {
    const data = {
      app: "ivs-bench-v3",
      version: 3,
      savedAt: new Date().toISOString(),
      tab: state.tab,
      lab: state.lab,
      kit: state.kit,
      looks: state.looks,
      brandPhoto: state.brandPhoto || null,
      selectedPhoto: state.selectedPhoto || null
    };
    const blob = new Blob([JSON.stringify(data, null, 2)], { type: "application/json" });
    download(blob, "ivs-bench-v3-project.json");
    status("Project saved locally.");
  }

  function applyProject(data) {
    if (!data || data.app !== "ivs-bench-v3") throw new Error("This is not a bench v3 project file.");
    const clean = (source, fallback) => {
      const merged = Object.assign({}, fallback, copy(source || {}));
      for (const key of ["lab", "kit"]) if (source && source[key]) merged[key] = Object.assign({}, fallback[key], copy(source[key]));
      return merged;
    };
    if (data.lab) state.lab = clean(data.lab, DEFAULTS.lab);
    if (data.kit) state.kit = clean(data.kit, DEFAULTS.kit);
    if (data.tab === "lab" || data.tab === "kit") state.tab = data.tab;
    if (Array.isArray(data.looks)) state.looks = data.looks.filter((look) => look && typeof look.name === "string" && typeof look.patch === "object");
    state.brandPhoto = typeof data.brandPhoto === "string" ? data.brandPhoto : null;
    state.selectedPhoto = typeof data.selectedPhoto === "string" ? data.selectedPhoto : null;
    if (state.lab.assetId && !ALL.includes(state.lab.assetId)) state.lab.assetId = DEFAULTS.lab.assetId;
    if (state.kit.assetId && !KIT.includes(state.kit.assetId)) state.kit.assetId = DEFAULTS.kit.assetId;
    state.lab.photo = state.selectedPhoto;
    state.kit.photo = state.selectedPhoto;
    pushHistory();
    render();
    status("Project loaded.");
  }

  /* ── presets, looks, identity, photos ─────────────────────── */
  const PRESETS = {
    lab: [
      { name: "Obsidian", patch: { accent: "#38BDF8", surface: "#05080E", pattern: "grid", radius: 24, depth: 70, textScale: 1, mesh: "off" } },
      { name: "Terminal", patch: { accent: "#14F1D9", surface: "#000000", pattern: "dots", radius: 10, depth: 42, textScale: 0.95, mesh: "off" } },
      { name: "Blueprint", patch: { accent: "#38BDF8", surface: "#0A0F18", pattern: "lines", radius: 0, depth: 90, textScale: 1.05, mesh: "off" } },
      { name: "Signal", patch: { accent: "#34D399", surface: "#111926", pattern: "none", radius: 38, depth: 55, textScale: 1, mesh: "off" } },
      { name: "Press proof", patch: { accent: "#FC6D26", surface: "#0A0F18", pattern: "grid", radius: 8, depth: 100, textScale: 1.1, mesh: "off" } }
    ],
    kit: [
      { name: "Groove standard", patch: { accent: "#38BDF8", accent2: "#14F1D9", surface: "#05080E", motif: "groove", seed: 21, depth: 78 } },
      { name: "Nightshade", patch: { accent: "#A855F7", accent2: "#38BDF8", surface: "#000000", motif: "sigil", seed: 7, depth: 62 } },
      { name: "Lab orbit", patch: { accent: "#14F1D9", accent2: "#38BDF8", surface: "#0A0F18", motif: "orbit", seed: 42, depth: 88 } },
      { name: "Wax press", patch: { accent: "#FC6D26", accent2: "#FBBF24", surface: "#0A0F18", motif: "monogram", seed: 5, depth: 100 } },
      { name: "Legacy", patch: { accent: "#007ACC", accent2: "#38BDF8", surface: "#111926", motif: "pulse", seed: 12, depth: 50 } }
    ]
  };

  function updatePresets() {
    const mount = $("presets");
    mount.textContent = "";
    const list = PRESETS[state.tab];
    for (const preset of list) {
      const button = document.createElement("button");
      button.type = "button";
      button.className = "preset";
      button.textContent = preset.name;
      button.addEventListener("click", () => {
        pushHistory();
        const section = state[state.tab];
        for (const [key, value] of Object.entries(preset.patch)) section[key] = value;
        section.photo = state.selectedPhoto;
        render();
        status("Preset applied: " + preset.name + ".");
      });
      mount.append(button);
    }
    $("preset-title").textContent = state.tab === "kit" ? "Brand kit presets" : "Lab presets";
  }

  function updateLooks() {
    const mount = $("looks");
    mount.textContent = "";
    if (!state.looks.length) {
      const hint = document.createElement("p");
      hint.className = "hint";
      hint.textContent = "No saved looks yet. Tune the controls, then save the current look.";
      mount.append(hint);
      return;
    }
    for (const look of state.looks) {
      const row = document.createElement("div");
      row.className = "look";
      const button = document.createElement("button");
      button.type = "button";
      button.className = "preset";
      button.textContent = look.name;
      button.addEventListener("click", () => {
        pushHistory();
        const section = state[state.tab];
        for (const [key, value] of Object.entries(look.patch)) section[key] = value;
        section.photo = state.selectedPhoto;
        render();
        status("Look applied: " + look.name + ".");
      });
      const remove = document.createElement("button");
      remove.type = "button";
      remove.className = "look-del";
      remove.textContent = "×";
      remove.setAttribute("aria-label", "Delete look " + look.name);
      remove.addEventListener("click", () => {
        state.looks = state.looks.filter((entry) => entry !== look);
        updateLooks();
      });
      row.append(button, remove);
      mount.append(row);
    }
  }

  function saveLook() {
    const input = $("look-name");
    const name = input.value.trim();
    if (!name) { status("Name the look before saving.", true); return; }
    const section = state[state.tab];
    const patch = {};
    for (const key of ["assetId", "label", "subtitle", "glyph", "motif", "seed", "accent", "accent2", "surface", "pattern", "radius", "textScale", "depth", "transparent", "glyphOn", "mesh", "meshTone", "meshOpacity", "meshZoom", "fx", "fy"]) {
      if (key === "assetId") continue;
      if (key === "transparent" || key === "glyphOn") patch[key] = !!section[key];
      else if (key === "mesh") patch.mesh = section.mesh === "on" ? "on" : "off";
      else if (key === "fx" || key === "fy") patch[key] = num(section[key], 0.5);
      else if (key === "width" || key === "height") continue;
      else patch[key] = section[key];
    }
    const existing = state.looks.findIndex((look) => look.name === name);
    const entry = { name, tab: state.tab, patch };
    if (existing >= 0) state.looks[existing] = entry; else state.looks.push(entry);
    input.value = "";
    updateLooks();
    status("Look saved: " + name + ".");
  }

  function updateStats() {
    const settings = collectSettings();
    const asset = settings.asset;
    const grid = document.createElement("div");
    grid.className = "stats";
    const rows = [
      ["Deliverable", asset.kind + " · " + (groupOf(asset) === "kit" ? "Kit" : "Lab")],
      ["Canvas", asset.w + " × " + asset.h + " px"],
      ["Accent", settings.accent + " · " + ENGINE.accentName(settings.accent)],
      ["Surface", settings.surface + " · " + ENGINE.surfaceName(settings.surface)],
      ["Seed", String(settings.seed)],
      ["Photo", settings.photo ? "Meshed · " + settings.mesh + " · " + settings.meshTone : "None"],
      ["Bevel", settings.depth + "%"],
      ["Files", "SVG · PNG @" + num($("png-scale").value, 4) + "×"]
    ];
    for (const [label, value] of rows) {
      const cell = document.createElement("div");
      const dt = document.createElement("dt");
      dt.textContent = label;
      const dd = document.createElement("dd");
      dd.textContent = value;
      cell.append(dt, dd);
      grid.append(cell);
    }
    const mount = document.getElementById("stats");
    mount.textContent = "";
    mount.append(grid);
  }

  function updateBrief() {
    const settings = collectSettings();
    const asset = settings.asset;
    const lines = [];
    lines.push("Deliverable: " + asset.name + " (" + asset.kind + ", " + asset.w + " × " + asset.h + " px)");
    if (groupOf(asset) === "kit") lines.push("Company: " + settings.company + " · Owner: " + settings.owner + " · Role: " + settings.role);
    if (settings.tagline) lines.push("Tagline: " + settings.tagline);
    lines.push("Accent: " + settings.accent + " (" + ENGINE.accentName(settings.accent) + ")");
    lines.push("Surface: " + settings.surface + " (" + ENGINE.surfaceName(settings.surface) + ")");
    lines.push("Secondary: " + settings.accent2);
    lines.push("Texture: " + settings.asset.pattern + " · Radius: " + settings.asset.radius + " · Bevel: " + settings.depth + "%");
    lines.push("Seed: " + settings.seed + " · Motif: " + (settings.asset.motif || "groove") + " · Type scale: " + settings.asset.textScale);
    if (settings.photo) lines.push("Photo: meshed into " + settings.mesh + " with " + settings.meshTone + " tone at " + settings.meshOpacity + "% opacity, zoom " + settings.meshZoom + "×");
    lines.push("Export: SVG plus PNG at " + num($("png-scale").value, 4) + "×.");
    lines.push("Everything is generated locally; no photo or project leaves this device.");
    $("brief-text").textContent = lines.join("\n");
  }

  /* ── catalogue ────────────────────────────────────────────── */
  function iconFor(asset) {
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("aria-hidden", "true");
    svg.setAttribute("fill", "none");
    svg.setAttribute("stroke", "currentColor");
    svg.setAttribute("stroke-width", "1.5");
    svg.setAttribute("stroke-linecap", "round");
    svg.setAttribute("stroke-linejoin", "round");
    const shapes = {
      badge: '<rect x="3" y="7" width="18" height="10" rx="5"/><path d="M6.5 12h4"/>',
      plaque: '<rect x="3" y="6" width="18" height="12" rx="3"/><path d="M6.5 12h4M6.5 14.6h6"/>',
      icon: '<rect x="4" y="4" width="16" height="16" rx="4"/><path d="M9 15.5 12 9l3 6.5"/>',
      wordmark: '<path d="M4 9h9M4 12.5h13M4 16h7"/><path d="M16.5 16l4 3 4-3"/>',
      banner: '<rect x="2.5" y="7" width="19" height="10" rx="2"/><path d="M6.5 12h3M6.5 14.4h6"/>',
      wallpaper: '<rect x="5" y="2.5" width="14" height="19" rx="3"/><path d="M9 6.5h6M9 18.5h6"/>',
      sticker: '<circle cx="12" cy="12" r="8.5"/><path d="M9 15.5 12 9l3 6.5"/>',
      lockup: '<path d="M4 9h8M4 12.5h13M4 16h6"/><path d="M16 16l4 3 4-3"/>',
      avatar: '<circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="10.5" r="2.5"/><path d="M6.8 19c.6-3 2.6-4.6 5.2-4.6s4.6 1.6 5.2 4.6"/>',
      signature: '<path d="M4 15c2.5-6 5-8 8-4 2.5 3 4.5 2 6-1"/><path d="M4 18h16"/>',
      seal: '<circle cx="12" cy="12" r="8.5"/><path d="M9.5 12l2 2 3.5-4"/>',
      card: '<rect x="3" y="6" width="18" height="12" rx="2.5"/><path d="M6.5 10h5M6.5 13h9"/>',
      emailsig: '<rect x="3" y="6" width="12" height="12" rx="2.5"/><path d="m5 8 4 3.5L13 8"/><path d="M17.5 9.5h3.5v8h-3.5"/>',
      tile: '<rect x="3" y="3" width="18" height="18" rx="5"/><path d="M8.5 12 12 8.5 15.5 12"/>'
    };
    const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
    path.setAttribute("d", shapes[asset.kind] || shapes.badge);
    svg.append(path);
    return svg;
  }

  function buildCatalogue() {
    const labMount = $("catalog-lab");
    const kitMount = $("catalog-kit");
    labMount.textContent = "";
    kitMount.textContent = "";
    for (const asset of LAB) labMount.append(catalogItem(asset));
    for (const asset of KIT) kitMount.append(catalogItem(asset));
  }

  function catalogItem(asset) {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "catalog-item";
    button.dataset.id = asset.id;
    button.setAttribute("aria-pressed", "false");
    const thumb = document.createElement("span");
    thumb.className = "thumb";
    thumb.setAttribute("aria-hidden", "true");
    thumb.append(iconFor(asset));
    const meta = document.createElement("span");
    meta.className = "meta";
    const strong = document.createElement("strong");
    strong.textContent = asset.name;
    const small = document.createElement("small");
    small.textContent = asset.kind + " · " + asset.w + " × " + asset.h;
    meta.append(strong, small);
    button.append(thumb, meta);
    if (groupOf(asset) === "kit") {
      const flag = document.createElement("span");
      flag.className = "flag";
      flag.textContent = "Kit";
      button.append(flag);
    }
    button.addEventListener("click", () => selectAsset(asset.id));
    return button;
  }

  function selectAsset(assetId) {
    pushHistory();
    if (KIT.some((a) => a.id === assetId) && !LAB.some((a) => a.id === assetId)) state.tab = "kit";
    else if (LAB.some((a) => a.id === assetId) && !KIT.some((a) => a.id === assetId)) state.tab = "lab";
    const section = state[state.tab];
    const asset = currentAsset();
    if (section.assetId !== assetId) section.assetId = assetId;
    if (!section.wired) section.wired = {};
    if (section.wired[assetId] === undefined) {
      section.label = asset.label == null ? "" : asset.label;
      section.subtitle = asset.subtitle == null ? "" : asset.subtitle;
      section.glyph = asset.glyph || "terminal";
      section.motif = asset.motif || "groove";
      section.accent = asset.accent || section.accent || "#38BDF8";
      section.accent2 = asset.accent2 || asset.accent || section.accent || "#14F1D9";
      section.radius = asset.radius == null ? 0 : asset.radius;
      section.pattern = asset.pattern || "none";
      section.transparent = !!asset.transparent;
      section.widthOverride = null;
      section.heightOverride = null;
      section.wired = section.wired || {};
      section.wired[assetId] = true;
    }
    state.selectedPhoto = state[state.tab].photo || state.selectedPhoto;
    updateCatalogueSelection();
    render();
  }

  function updateCatalogueSelection() {
    const assetId = currentAsset();
    for (const button of document.querySelectorAll(".catalog-item")) {
      button.setAttribute("aria-pressed", String(button.dataset.id === assetId));
    }
  }

  /* ── tabs ─────────────────────────────────────────────────── */
  function setTab(tab) {
    if (state.tab === tab) return;
    pushHistory();
    state.tab = tab;
    const panel = $("panel");
    if (panel) panel.setAttribute("aria-labelledby", tab === "lab" ? "tab-lab" : "tab-kit");
    const tabLab = $("tab-lab");
    const tabKit = $("tab-kit");
    if (tabLab) { tabLab.setAttribute("aria-selected", String(tab === "lab")); tabLab.tabIndex = tab === "lab" ? 0 : -1; }
    if (tabKit) { tabKit.setAttribute("aria-selected", String(tab === "kit")); tabKit.tabIndex = tab === "kit" ? 0 : -1; }
    document.body.dataset.tab = tab;
    updateCatalogueSelection();
    render();
  }

  /* ── tab switch wiring (v3 has no tab buttons; keep defensive) ── */
  function wireTabSwitch() {
    // v3 renders both catalogues in one rail; selecting an asset sets state.tab.
    // If a future build adds #tab-lab / #tab-kit buttons, wire them here.
    const tabLab = $("tab-lab");
    const tabKit = $("tab-kit");
    if (tabLab) tabLab.addEventListener("click", () => setTab("lab"));
    if (tabKit) tabKit.addEventListener("click", () => setTab("kit"));
    // Keyboard shortcut: Alt+1 / Alt+2 to jump between benches.
    window.addEventListener("keydown", (event) => {
      if (!event.altKey) return;
      if (event.key === "1") { event.preventDefault(); setTab("lab"); }
      else if (event.key === "2") { event.preventDefault(); setTab("kit"); }
    });
  }

  /* ── photo entry points ───────────────────────────────────── */
  async function handlePhotoFile(file, source) {
    if (!file) return;
    try {
      const dataUrl = await readFileAsDataUrl(file);
      const checked = await checkPhoto(dataUrl, 2400);
      if (source === "all") state.brandPhoto = checked;
      setPhoto(checked, source);
    } catch (error) {
      status(error.message || "That image could not be used.", true);
    }
  }

  function clearPhoto() {
    pushHistory();
    state.selectedPhoto = null;
    state[isKit() ? "kit" : "lab"].photo = null;
    render();
    status("Photo removed from this deliverable.");
  }

  /* ── drag to frame the photo ──────────────────────────────── */
  function wireFraming() {
    const preview = $("preview");
    let dragging = false, startX = 0, startY = 0, startFx = 0, startFy = 0;
    const section = () => state[isKit() ? "kit" : "lab"];
    preview.addEventListener("pointerdown", (event) => {
      if (!section().photo) return;
      dragging = true;
      startX = event.clientX; startY = event.clientY;
      startFx = num(section().fx, 0.5); startFy = num(section().fy, 0.5);
      preview.classList.add("grabbing");
      preview.setPointerCapture(event.pointerId);
      event.preventDefault();
    });
    preview.addEventListener("pointermove", (event) => {
      if (!dragging) return;
      const rect = preview.getBoundingClientRect();
      const dx = (event.clientX - startX) / Math.max(1, rect.width);
      const dy = (event.clientY - startY) / Math.max(1, rect.height);
      section().fx = clamp(startFx - dx * 0.4, 0, 1);
      section().fy = clamp(startFy - dy * 0.4, 0, 1);
      render();
    });
    const stop = (event) => {
      if (!dragging) return;
      dragging = false;
      preview.classList.remove("grabbing");
      if (event && event.pointerId != null && preview.hasPointerCapture(event.pointerId)) preview.releasePointerCapture(event.pointerId);
    };
    preview.addEventListener("pointerup", stop);
    preview.addEventListener("pointercancel", stop);
    preview.addEventListener("pointerleave", (event) => { if (dragging && event.buttons === 0) stop(event); });
  }

  /* ── events ───────────────────────────────────────────────── */
  function wire() {
    document.querySelectorAll("[data-k]").forEach((input) => {
      const event = input.type === "range" ? "input" : "input";
      input.addEventListener(event, onControlChange);
      if (input.tagName === "SELECT") input.addEventListener("change", onControlChange);
    });

    // No tab buttons in v3: both catalogues live in one rail and selecting an
    // asset sets state.tab. Tab switching is handled by wireTabSwitch() below.
    $("filter").addEventListener("input", (event) => {
      const query = event.target.value.trim().toLowerCase();
      for (const button of document.querySelectorAll(".catalog-item")) {
        const meta = button.querySelector(".meta");
        const text = (meta ? meta.textContent : "").toLowerCase();
        button.hidden = query !== "" && !text.includes(query);
      }
    });

    $("download-svg").addEventListener("click", exportSVG);
    $("download-png").addEventListener("click", exportPNG);
    $("copy-svg").addEventListener("click", () => {
      copyText(currentSVG(), "SVG copied to the clipboard.", "Copy failed. Use Download SVG.");
    });
    $("copy-brief").addEventListener("click", () => {
      updateBrief();
      copyText($("brief-text").textContent, "Brief copied to the clipboard.", "Copy failed. Select the brief text instead.");
    });

    $("reset-item").addEventListener("click", () => {
      pushHistory();
      const asset = currentAsset();
      const section = state[state.tab];
      section.assetId = asset.id;
      section.label = asset.label === undefined ? "" : asset.label;
      section.subtitle = asset.subtitle === undefined ? "" : asset.subtitle;
      section.glyph = asset.glyph || "terminal";
      section.motif = asset.motif || "groove";
      section.radius = asset.radius === undefined ? 0 : asset.radius;
      section.pattern = asset.pattern || "none";
      section.textScale = 1;
      section.transparent = !!asset.transparent;
      section.glyphOn = true;
      section.widthOverride = null;
      section.heightOverride = null;
      if (isKit()) {
        section.company = "Groove Labs";
        section.owner = "ykz21";
        section.role = "Owner · engineer";
        section.tagline = "Your code. Within reach.";
      }
      render();
      status("Deliverable reset to its built-in defaults.");
    });
    $("reset-all").addEventListener("click", () => {
      pushHistory();
      state.lab = copy(DEFAULTS.lab);
      state.kit = copy(DEFAULTS.kit);
      state.looks = [];
      state.brandPhoto = null;
      state.selectedPhoto = null;
      updateLooks();
      render();
      status("Everything reset. The page keeps its own copy only until you reload.");
    });
    $("undo").addEventListener("click", undo);
    $("save-project").addEventListener("click", saveProject);
    $("reset-item").dataset.ready = "true";
    $("look-save").addEventListener("click", saveLook);
    $("look-name").addEventListener("keydown", (event) => { if (event.key === "Enter") saveLook(); });
    $("photo-clear").addEventListener("click", clearPhoto);
    $("photo-centre").addEventListener("click", () => {
      pushHistory();
      const section = state[state.tab];
      section.fx = 0.5;
      section.fy = 0.5;
      render();
      status("Photo re-centred.");
    });
    $("photo-file").addEventListener("change", (event) => {
      handlePhotoFile(event.target.files && event.target.files[0], "current");
      event.target.value = "";
    });
    $("brand-photo-file").addEventListener("change", (event) => {
      handlePhotoFile(event.target.files && event.target.files[0], "all");
      event.target.value = "";
    });
    $("brand-photo-clear").addEventListener("click", () => {
      pushHistory();
      state.brandPhoto = null;
      if (state.selectedPhoto) {
        state.selectedPhoto = null;
        state[state.tab].photo = null;
      }
      render();
      status("Brand photo removed.");
    });
    $("brand-photo-all").addEventListener("click", () => {
      if (!state.brandPhoto) { status("Upload a brand photo first.", true); return; }
      pushHistory();
      state.lab.photo = state.brandPhoto;
      state.kit.photo = state.brandPhoto;
      state.selectedPhoto = state.brandPhoto;
      render();
      status("Brand photo meshed into every deliverable.");
    });
    $("project-file").addEventListener("change", (event) => {
      const file = event.target.files && event.target.files[0];
      if (!file) return;
      readFileAsDataUrl(file).then((dataUrl) => {
        const parsed = JSON.parse(atob(dataUrl.split(",")[1]));
        applyProject(parsed);
      }).catch(() => status("That file is not a readable bench v3 project.", true));
      event.target.value = "";
    });
    $("png-scale").addEventListener("change", updateStats);

    $("stage").addEventListener("dragover", (event) => {
      event.preventDefault();
      $("stage").classList.add("over");
    });
    $("stage").addEventListener("dragleave", () => $("stage").classList.remove("over"));
    $("stage").addEventListener("drop", (event) => {
      event.preventDefault();
      $("stage").classList.remove("over");
      const file = event.dataTransfer && event.dataTransfer.files && event.dataTransfer.files[0];
      if (file) handlePhotoFile(file, "current");
    });
    $("brand-photo-drop-zone") && $("brand-photo-drop-zone").addEventListener("drop", (event) => {
      event.preventDefault();
      const file = event.dataTransfer && event.dataTransfer.files && event.dataTransfer.files[0];
      if (file) handlePhotoFile(file, "all");
    });
    window.addEventListener("keydown", (event) => {
      const mod = event.ctrlKey || event.metaKey;
      if (!mod) return;
      const el = document.activeElement;
      if (el && (el.tagName === "INPUT" || el.tagName === "TEXTAREA" || el.tagName === "SELECT")) return;
      if (event.key.toLowerCase() === "z") {
        event.preventDefault();
        if (event.shiftKey) redo(); else undo();
      } else if (event.key.toLowerCase() === "y") {
        event.preventDefault();
        redo();
      } else if (event.key.toLowerCase() === "s") {
        event.preventDefault();
        saveProject();
      }
    });
    wireFraming();
    updateHistoryButtons();
  }

  let redo = () => {};
  function redoAction() {
    if (!state.future.length) return;
    state.history.push(snapshot());
    applySnapshot(state.future.pop());
    updateHistoryButtons();
    render();
  }
  redo = redoAction;

  /* ── boot ─────────────────────────────────────────────────── */
  function restore() {
    try {
      const saved = JSON.parse(localStorage.getItem(STORAGE_KEY) || "null");
      if (saved && saved.app === "ivs-bench-v3") {
        if (saved.lab) state.lab = Object.assign({}, DEFAULTS.lab, copy(saved.lab));
        if (saved.kit) state.kit = Object.assign({}, DEFAULTS.kit, copy(saved.kit));
        if (Array.isArray(saved.looks)) state.looks = saved.looks;
        if (saved.tab === "lab" || saved.tab === "kit") state.tab = saved.tab;
        state.brandPhoto = typeof saved.brandPhoto === "string" ? saved.brandPhoto : null;
        state.selectedPhoto = state.lab.photo || state.kit.photo || null;
      }
    } catch (error) {
      // A broken stored state must not stop the bench opening.
    }
    try {
      const params = new URLSearchParams(window.location.search);
      const preset = params.get("asset");
      if (preset && ALL.some((a) => a.id === preset)) {
        const section = state[preset.startsWith("lockup") || KIT.some((a) => a.id === preset) ? "kit" : "lab"];
        section.assetId = preset;
        state.tab = state[preset === "lockup" ? "kit" : "lab"] === section ? state.tab : (KIT.some((a) => a.id === preset) ? "kit" : "lab");
      }
    } catch (error) {
      /* ignore malformed URLs */
    }
  }

  function persist() {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify({
        app: "ivs-bench-v3",
        tab: state.tab,
        lab: state.lab,
        kit: state.kit,
        looks: state.looks,
        brandPhoto: state.brandPhoto,
        selectedPhoto: state.selectedPhoto
      }));
    } catch (error) {
      // Storage can be full or blocked; the bench still works for this session.
    }
  }

  window.addEventListener("beforeunload", persist);

  function renderPersisted() {
    try { render(); } catch (error) { /* boot continues even if preview render fails */ }
  }

  function boot() {
    restore();
    state.lab.photo = state.selectedPhoto;
    state.kit.photo = state.selectedPhoto;
    buildCatalogue();
    wire();
    wireTabSwitch();
    if (state.tab === "kit" && !KIT.some((a) => a.id === state.kit.assetId)) state.kit.assetId = "lockup";
    if (state.tab === "lab" && !LAB.some((a) => a.id === state.lab.assetId)) state.lab.assetId = "pill-codespaces";
    updateCatalogueSelection();
    if (!state.lab.assetId && !LAB.some((a) => a.id === state.lab.assetId)) state.lab.assetId = "pill-codespaces";
    if (!state.kit.assetId && !KIT.some((a) => a.id === state.kit.assetId)) state.kit.assetId = "lockup";
    updateControls();
    renderPersisted();
    $("status").textContent = "All " + ALL.length + " deliverables ready. Pick one in the rail.";
    updateStats();
    updateBrief();
    window.addEventListener("resize", () => {});
  }

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot);
  else boot();
})();
