/* Generated from playground-v5.html by extract-workbench-engine.mjs. Do not edit. */
"use strict";
const AssetWorkbenchEngine = (() => {
      const clamp = (value, min, max) => Math.min(max, Math.max(min, value));
      const esc = (value) => String(value).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&apos;" })[c]);
      const slug = (value) => String(value).toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") || "asset";
      const pick = (source, keys) => Object.fromEntries(keys.map((key) => [key, source[key]]));
      const blobURL = (svg) => URL.createObjectURL(new Blob([svg], { type: "image/svg+xml" }));
      const MAX_PIXELS = 16000000;
      const LOOK_KEY = "ivs.bench.looks.v5";

      /* ── vocabulary ──────────────────────────────────────────── */
      const GLYPHS = {
        terminal: '<rect x="1" y="2" width="14" height="12" rx="2"/><path d="m4 5 3 3-3 3m5 0h3"/>',
        code: '<rect x="1" y="2" width="14" height="12" rx="2"/><path d="m5 6-2 2 2 2m6-4 2 2-2 2m-2-4-2 6"/>',
        brackets: '<path d="m5 4-4 4 4 4m6-8 4 4-4 4m-2-10-2 12"/>',
        container: '<path d="M8 1 14.5 4.5v7L8 15 1.5 11.5v-7z"/><path d="M1.5 4.5 8 8l6.5-3.5M8 8v7"/>',
        desktop: '<rect x="1" y="2" width="14" height="12" rx="2"/><path d="M1 6h14m-11 3 2 2-2 2m4 0h3"/>',
        branch: '<circle cx="4" cy="3.5" r="1.6"/><circle cx="4" cy="12.5" r="1.6"/><circle cx="12" cy="5.5" r="1.6"/><path d="M4 5.1v5.8M12 7.1c0 2.6-8 1.6-8 3.8"/>',
        spark: '<path d="M8 1.5 9.6 6.4 14.5 8 9.6 9.6 8 14.5 6.4 9.6 1.5 8 6.4 6.4z"/>',
        cube: '<path d="M8 1.5 14 4.5 8 7.5 2 4.5z"/><path d="M2 4.5v7L8 14.5v-7M14 4.5v7L8 14.5"/>',
        bolt: '<path d="M9 1.5 3.5 9h4l-1 5.5L12.5 7h-4z"/>',
        shield: '<path d="M8 1.5 13.5 3.5v4.5c0 3.2-2.4 5.6-5.5 6.5-3.1-.9-5.5-3.3-5.5-6.5V3.5z"/>',
        ix: '<circle cx="2.5" cy="2.5" r="1.1"/><rect x="1.5" y="5.5" width="2.5" height="9" rx="1.2"/><path d="M7 5.5 13.5 11.5M13.5 5.5 7 11.5"/>'
      };
      const GLYPH_NAMES = { terminal: "Terminal", code: "Code window", brackets: "Brackets", container: "Container", desktop: "Desktop", branch: "Branch", spark: "Spark", cube: "Cube", bolt: "Bolt", shield: "Shield", ix: "iVisualStudio mark" };
      const PATTERNS = {
        none: null,
        grid: (c) => `<path d="M40 0H0V40" fill="none" stroke="${c}" stroke-width="1"/>`,
        lines: (c) => `<path d="M0 40 40 0" fill="none" stroke="${c}" stroke-width="1"/>`,
        dots: (c) => `<circle cx="4" cy="4" r="1.6" fill="${c}"/>`,
        cross: (c) => `<path d="M20 16v8M16 20h8" fill="none" stroke="${c}" stroke-width="1.2"/>`,
        rings: (c) => `<circle cx="20" cy="20" r="11" fill="none" stroke="${c}" stroke-width="1"/>`
      };
      const FONTS = {
        system: '-apple-system, BlinkMacSystemFont, "SF Pro Display", system-ui, sans-serif',
        mono: '"SF Mono", ui-monospace, Menlo, monospace'
      };
      const RANGES = { width: [16, 4000], height: [16, 4000], radius: [0, 120], fontSize: [12, 160], glyphSize: [5, 90], stroke: [0, 8], patternOpacity: [0, 40] };
      const COLOUR_KEYS = ["accent", "surface", "ink"];
      const STYLE_KEYS = ["accent", "surface", "ink", "radius", "stroke", "pattern", "patternOpacity", "fontFamily", "fontWeight", "glow", "innerFrame"];
      const ENUMS = {
        glyph: Object.keys(GLYPHS),
        pattern: Object.keys(PATTERNS),
        fontFamily: Object.keys(FONTS),
        align: ["left", "center"],
        fontWeight: [500, 650, 800]
      };
      const LOOKS = {
        Obsidian: { accent: "#38bdf8", surface: "#05080e", ink: "#f4f9fd", radius: 24, stroke: 1.5, pattern: "none", patternOpacity: 12, fontFamily: "system", fontWeight: 650, glow: true, innerFrame: true },
        Paper: { accent: "#007acc", surface: "#f4f9fd", ink: "#05080e", radius: 24, stroke: 1.5, pattern: "lines", patternOpacity: 8, fontFamily: "system", fontWeight: 650, glow: false, innerFrame: true },
        "Coral launch": { accent: "#fc6d26", surface: "#0a0f18", ink: "#f4f9fd", radius: 40, stroke: 2, pattern: "dots", patternOpacity: 22, fontFamily: "system", fontWeight: 800, glow: true, innerFrame: true },
        "Emerald grid": { accent: "#34d399", surface: "#000000", ink: "#f4f9fd", radius: 12, stroke: 1, pattern: "grid", patternOpacity: 14, fontFamily: "mono", fontWeight: 650, glow: true, innerFrame: true },
        "Amber rings": { accent: "#fbbf24", surface: "#111926", ink: "#f4f9fd", radius: 6, stroke: 0.5, pattern: "rings", patternOpacity: 10, fontFamily: "system", fontWeight: 500, glow: false, innerFrame: false },
        "Mono signal": { accent: "#14f1d9", surface: "#05080e", ink: "#9bb0c5", radius: 0, stroke: 1, pattern: "cross", patternOpacity: 16, fontFamily: "mono", fontWeight: 500, glow: false, innerFrame: true },
        iVisualStudio: { accent: "#38bdf8", surface: "#131e2e", ink: "#f4f9fd", radius: 24, stroke: 1.5, pattern: "none", patternOpacity: 12, fontFamily: "system", fontWeight: 650, glow: false, innerFrame: true }
      };
      const PALETTE = {
        accent: [["#38BDF8", "Azure"], ["#14F1D9", "Cyan"], ["#34D399", "Emerald"], ["#FBBF24", "Amber"], ["#FC6D26", "Coral"], ["#A855F7", "Violet"], ["#007ACC", "Legacy blue"], ["#F4F9FD", "Ink"]],
        surface: [["#000000", "OLED"], ["#05080E", "Obsidian"], ["#0A0F18", "Chassis"], ["#111926", "Elevated"], ["#131E2E", "Thumb bar"], ["#F4F9FD", "Paper"]],
        ink: [["#F4F9FD", "Ink"], ["#9BB0C5", "Slate"], ["#05080E", "Night"], ["#000000", "Black"]]
      };
      const GROUP_LABELS = { badges: "Badge", icons: "Icon", banners: "Banner", wallpapers: "Wallpaper", custom: "Custom canvas" };

      /* kind: "icon" centres the glyph and label; "card" sets them left (or centred) */
      const def = (id, name, group, kind, width, height, label, sub, glyph, extra = {}) => ({ id, name, group, kind, width, height, label, sub, glyph, ...extra });
      const ASSETS = [
        def("connection-codespaces", "Codespaces", "badges", "card", 480, 96, "Codespaces", "Connection design · original glyph", "terminal", { size: 28, layout: "pill" }),
        def("connection-gitlab", "GitLab IDE", "badges", "card", 480, 96, "GitLab IDE", "Connection design · original glyph", "code", { size: 28, layout: "pill" }),
        def("connection-openvscode", "OpenVSCode Server", "badges", "card", 480, 96, "OpenVSCode Server", "Connection design · original glyph", "brackets", { size: 28, layout: "pill" }),
        def("connection-ssh", "SSH DevContainers", "badges", "card", 480, 96, "SSH DevContainers", "Connection design · original glyph", "container", { size: 28, layout: "pill" }),
        def("connection-visualstudio", "Visual Studio note", "badges", "card", 480, 96, "Visual Studio", "Windows desktop IDE · not a browser link", "desktop", { size: 28, layout: "pill" }),
        def("name-badge", "Name badge", "badges", "card", 640, 240, "iVisualStudio", "Your code. Within reach.", "desktop", { size: 44 }),
        def("team-badge", "Team badge", "badges", "card", 640, 240, "Team", "Groove Labs // ykz21", "branch", { size: 44 }),
        def("email-sig", "Email signature", "badges", "card", 520, 140, "ykz21 · Groove Labs", "iVisualStudio · Pocket iOS IDE", "code", { size: 26, layout: "pill" }),
        def("changelog-badge", "Changelog pill", "badges", "card", 320, 64, "v1.0 Alpha", "iOS · Codespaces · SSH", "bolt", { size: 20, layout: "pill", radius: 32 }),
        def("app-icon", "App icon", "icons", "icon", 512, 512, "iV", "", "code", { radius: 112 }),
        def("app-tile", "App tile", "icons", "icon", 512, 512, "iDE", "", "terminal", { radius: 88, layout: "ring" }),
        def("monogram", "Monogram", "icons", "icon", 512, 512, "iV", "", "brackets"),
        def("sticker", "Sticker", "icons", "icon", 512, 512, "ship it", "", "spark", { radius: 120 }),
        def("avatar", "Avatar", "icons", "icon", 512, 512, "iV", "", "shield", { radius: 120 }),
        def("owner-avatar", "Owner avatar", "icons", "icon", 512, 512, "ykz21", "", "terminal", { radius: 120 }),
        def("seal", "Groove Labs seal", "icons", "icon", 512, 512, "GROOVE LABS", "", "cube", { radius: 120, layout: "ring", size: 36 }),
        def("watch-complication", "Watch badge", "icons", "icon", 256, 256, "iV", "", "bolt", { radius: 120, layout: "ring", size: 36 }),
        def("menubar-icon", "Menu bar icon", "icons", "icon", 64, 64, "", "", "terminal", { glyphSize: 70, radius: 16, glow: false, innerFrame: false }),
        def("favicon", "Favicon", "icons", "icon", 32, 32, "", "", "code", { glyphSize: 80, radius: 8, glow: false, innerFrame: false }),
        def("wordmark", "Wordmark", "banners", "card", 1000, 240, "iVisualStudio", "", "code", { size: 96, glyphSize: 30 }),
        def("lockup", "Brand lockup", "banners", "card", 960, 240, "iVisualStudio", "Groove Labs · Pocket iOS IDE", "code", { size: 64, glyphSize: 28 }),
        def("repo-banner", "Repository banner", "banners", "card", 1280, 360, "iVisualStudio", "Your code. Within reach.", "code", { size: 64, pattern: "grid", patternOpacity: 10 }),
        def("readme-header", "README hero", "banners", "card", 1280, 400, "iVisualStudio", "Pocket iOS IDE for VS Code, Codespaces & SSH.", "terminal", { size: 68, pattern: "dots", patternOpacity: 16 }),
        def("social-card", "Social card", "banners", "card", 1200, 630, "iVisualStudio", "Your code. Within reach.", "terminal", { size: 60, pattern: "grid", patternOpacity: 8 }),
        def("card", "Feature card", "banners", "card", 1200, 630, "Code anywhere.", "Native iOS workspace with 48pt thumb bar.", "brackets", { size: 62, pattern: "lines", patternOpacity: 8 }),
        def("square-post", "Square announcement", "banners", "card", 1080, 1080, "New in iVisualStudio", "Edit, build and ship from the iPhone.", "spark", { size: 84, pattern: "rings", patternOpacity: 10 }),
        def("story", "Story", "banners", "card", 1080, 1920, "Your code.", "Within reach.", "desktop", { size: 96, pattern: "grid", patternOpacity: 8 }),
        def("profile-header", "Profile header", "banners", "card", 1500, 500, "Groove Labs", "ykz21 · iVisualStudio", "cube", { size: 72, pattern: "dots", patternOpacity: 14 }),
        def("release-card", "Release card", "banners", "card", 1200, 630, "Release notes", "What shipped this week", "bolt", { size: 64, pattern: "cross", patternOpacity: 12 }),
        def("email-header", "Email header", "banners", "card", 600, 200, "iVisualStudio", "Your code. Within reach.", "code", { size: 40 }),
        def("phone-wallpaper", "Phone wallpaper", "wallpapers", "card", 1179, 2400, "Your code.", "Within reach.", "spark", { size: 96, pattern: "rings", patternOpacity: 8 }),
        def("ios-splash", "iOS launch screen", "wallpapers", "card", 1179, 2556, "iVisualStudio", "Loading workspace…", "code", { size: 84, align: "center" }),
        def("desktop-wallpaper", "Desktop wallpaper", "wallpapers", "card", 1920, 1080, "iVisualStudio", "Your code. Within reach.", "cube", { size: 84, pattern: "grid", patternOpacity: 7 }),
        def("ipad-wallpaper", "iPad Pro wallpaper", "wallpapers", "card", 2048, 2732, "iVisualStudio", "Pocket IDE · Groove Labs", "terminal", { size: 104, pattern: "dots", patternOpacity: 8 }),
        def("ix-mark", "ix mark", "icons", "icon", 1024, 1024, "", "", "ix", { collection: "brand", radius: 224, glyphSize: 62, innerFrame: false }),
        def("ix-maskable", "Maskable icon", "icons", "icon", 512, 512, "", "", "ix", { collection: "brand", radius: 0, glyphSize: 52, glow: false, innerFrame: false }),
        def("ix-round", "Round icon", "icons", "icon", 512, 512, "", "", "ix", { collection: "brand", radius: 256, glyphSize: 52, innerFrame: false }),
        def("ix-tray", "Menu bar glyph", "icons", "icon", 32, 32, "", "", "ix", { collection: "brand", radius: 0, glyphSize: 90, glow: false, innerFrame: false, pattern: "none" }),
        def("ix-repo-social", "Social preview", "banners", "card", 1280, 640, "iVisualStudio", "Pocket iOS IDE · Groove Labs", "ix", { collection: "brand", size: 72, glyphSize: 40, pattern: "grid", patternOpacity: 8 }),
        def("ix-story", "Story", "banners", "card", 1080, 1920, "iVisualStudio", "Your code. Within reach.", "ix", { collection: "brand", size: 96, glyphSize: 30, pattern: "grid", patternOpacity: 8 }),
        def("ix-square", "Square post", "banners", "card", 1080, 1080, "iVisualStudio", "Your code. Within reach.", "ix", { collection: "brand", size: 84, glyphSize: 30, pattern: "dots", patternOpacity: 10 }),
        def("ix-app-store", "App Store shot", "wallpapers", "card", 1290, 2796, "iVisualStudio", "Your code. Within reach.", "ix", { collection: "brand", size: 96, glyphSize: 34 }),
        def("ix-play-feature", "Play feature", "banners", "card", 1024, 500, "iVisualStudio", "Pocket iOS IDE for Codespaces, OpenVSCode and SSH", "ix", { collection: "brand", size: 64, glyphSize: 34 }),
        def("ix-launch", "Launch screen", "wallpapers", "card", 1179, 2556, "iVisualStudio", "Loading workspace…", "ix", { collection: "brand", size: 84, align: "center", glyphSize: 40 }),
        def("ix-empty-state", "Empty state", "wallpapers", "card", 640, 640, "No workspace yet", "Open a repository to start", "ix", { collection: "brand", size: 40, align: "center", glyphSize: 40 }),
        def("ix-onboarding", "Onboarding card", "banners", "card", 1080, 1350, "Three steps, one idea", "Connect. Edit. Ship.", "ix", { collection: "brand", size: 72, glyphSize: 30 }),
        def("ix-tab", "Tab bar glyph", "icons", "icon", 96, 96, "", "", "ix", { collection: "brand", radius: 0, glyphSize: 80, glow: false, innerFrame: false, pattern: "none" })
      ];

      function defaultsFor(a) {
        return {
          ...LOOKS.iVisualStudio,
          label: a.label,
          subtitle: a.sub || "",
          glyph: a.glyph,
          showGlyph: a.show !== false,
          align: a.align || "left",
          glyphSize: a.glyphSize || (a.kind === "icon" ? 44 : 22),
          fontSize: a.size || (a.kind === "icon" ? 64 : 44),
          width: a.width,
          height: a.height,
          radius: a.radius ?? LOOKS.iVisualStudio.radius,
          pattern: a.pattern ?? LOOKS.iVisualStudio.pattern,
          patternOpacity: a.patternOpacity ?? LOOKS.iVisualStudio.patternOpacity,
          glow: a.glow ?? LOOKS.iVisualStudio.glow,
          innerFrame: a.innerFrame ?? LOOKS.iVisualStudio.innerFrame,
          transparent: false
        };
      }
      function valuesFor(id) {
        if (!items[id]) items[id] = defaultsFor(findAsset(id));
        return items[id];
      }
      /* clamps numbers for drawing; the stored values stay exactly as typed */
      function norm(v) {
        const out = { ...v };
        for (const [key, [min, max]] of Object.entries(RANGES)) out[key] = clamp(Number(out[key]) || min, min, max);
        out.width = Math.round(out.width);
        out.height = Math.round(out.height);
        return out;
      }
      function sanitise(raw, base) {
        const out = { ...base };
        if (!raw || typeof raw !== "object") return out;
        for (const key of Object.keys(base)) {
          const value = raw[key];
          if (value === undefined) continue;
          if (key in RANGES) {
            if (typeof value === "number" && Number.isFinite(value)) out[key] = clamp(value, ...RANGES[key]);
          } else if (COLOUR_KEYS.includes(key)) {
            if (typeof value === "string" && /^#[0-9a-f]{6}$/i.test(value)) out[key] = value.toLowerCase();
          } else if (ENUMS[key]) {
            if (ENUMS[key].includes(value)) out[key] = value;
          } else if (typeof base[key] === "boolean") {
            if (typeof value === "boolean") out[key] = value;
          } else if (typeof base[key] === "string") {
            if (typeof value === "string") out[key] = value.slice(0, 90);
          }
        }
        return out;
      }
      function cleanCustom(c) {
        if (!c || typeof c.id !== "string" || !/^custom-[a-z0-9]{1,30}$/i.test(c.id)) return null;
        return {
          id: c.id,
          name: String(c.name || "Custom canvas").slice(0, 40),
          group: "custom",
          kind: c.kind === "icon" ? "icon" : "card",
          width: clamp(Math.round(Number(c.width)) || 640, 16, 4000),
          height: clamp(Math.round(Number(c.height)) || 360, 16, 4000),
          label: String(c.label ?? "").slice(0, 48),
          sub: String(c.sub ?? "").slice(0, 90),
          glyph: ENUMS.glyph.includes(c.glyph) ? c.glyph : "code",
          show: c.show !== false,
          align: c.align === "center" ? "center" : "left",
          size: clamp(Number(c.size) || 44, 12, 160)
        };
      }

      /* ── drawing ─────────────────────────────────────────────── */
      const measuring = document.createElement("canvas").getContext("2d");
      function measure(text, px, weight, family) {
        measuring.font = `${weight} ${px}px ${FONTS[family]}`;
        return measuring.measureText(text).width;
      }
      function fitSize(text, size, weight, family, maxWidth) {
        if (!text) return size;
        const perPixel = measure(text, 100, weight, family) / 100;
        return perPixel > 0 ? Math.max(8, Math.min(size, maxWidth / perPixel)) : size;
      }

      function buildSVG(a, raw) {
        const v = norm(raw);
        const w = v.width;
        const h = v.height;
        const icon = a.kind === "icon";
        const pill = a.layout === "pill" && !icon && v.align !== "center";
        const ring = a.layout === "ring" && icon;
        const centre = icon || v.align === "center";
        const side = Math.min(w, h);
        const pad = icon ? 0 : Math.min(48, Math.max(16, w * 0.06));
        const gs = pill
          ? Math.min(h * 0.44, side * (v.glyphSize / 100) * 1.4)
          : icon
            ? side * v.glyphSize / 100
            : Math.min(side * v.glyphSize / 100, h * 0.46);
        const wellPad = pill ? Math.max(8, gs * 0.34) : 0;
        const wellSize = pill ? gs + wellPad * 2 : 0;
        const gx = pill ? pad + wellPad : centre ? (w - gs) / 2 : pad;
        const gy = pill
          ? (h - gs) / 2
          : icon
            ? (v.label.trim() ? h * 0.16 : (h - gs) / 2)
            : Math.max(14, h * 0.22 - gs / 2);
        const tx = pill ? pad + (v.showGlyph ? wellSize + Math.max(14, h * 0.16) : 0) : centre ? w / 2 : pad;
        const anchor = pill ? "start" : centre ? "middle" : "start";
        const maxWidth = pill ? Math.max(40, w - tx - pad - 18) : icon ? w * 0.8 : w - pad * 2;
        const fs = fitSize(v.label, v.fontSize, v.fontWeight, v.fontFamily, maxWidth);
        const subText = icon ? "" : v.subtitle;
        const hasSub = subText.trim().length > 0;
        const subFs = fitSize(subText, Math.max(12, v.fontSize * 0.38), 500, v.fontFamily, maxWidth);
        const titleY = pill
          ? (hasSub ? h * 0.48 : h * 0.5 + fs * 0.34)
          : icon
            ? h * 0.8
            : Math.min(Math.max(fs + 16, h * 0.58), h - 16 - (hasSub ? subFs * 1.85 : 0));
        const subY = pill ? titleY + subFs * 1.45 : titleY + subFs * 1.85;
        const family = esc(FONTS[v.fontFamily]);
        const frame = v.transparent ? "none" : v.surface;
        const outline = v.stroke > 0 ? ` stroke="${v.accent}" stroke-width="${v.stroke}"` : ' stroke="none"';
        const pattern = PATTERNS[v.pattern];
        const glowCx = ((gx + gs / 2) / w * 100).toFixed(1);
        const glowCy = ((gy + gs / 2) / h * 100).toFixed(1);
        const useGlow = v.glow && !v.transparent && w >= 64 && h >= 64;
        const defs = [
          pattern ? `<pattern id="texture" width="40" height="40" patternUnits="userSpaceOnUse">${pattern(v.accent)}</pattern>` : "",
          useGlow ? `<radialGradient id="glow" cx="${glowCx}%" cy="${glowCy}%" r="55%"><stop offset="0%" stop-color="${v.accent}" stop-opacity=".18"/><stop offset="100%" stop-color="${v.accent}" stop-opacity="0"/></radialGradient>` : ""
        ].filter(Boolean).join("");
        const defsBlock = defs ? `<defs>${defs}</defs>` : "";
        const glowRect = useGlow ? `<rect x="1" y="1" width="${w - 2}" height="${h - 2}" rx="${v.radius}" fill="url(#glow)"/>` : "";
        const patternRect = pattern ? `<rect x="1" y="1" width="${w - 2}" height="${h - 2}" rx="${v.radius}" fill="url(#texture)" opacity="${v.patternOpacity / 100}"/>` : "";
        const innerInset = Math.min(10, Math.max(5, side * 0.025));
        const innerRx = Math.max(0, v.radius - innerInset);
        const innerFrame = v.innerFrame && w >= 96 && h >= 64
          ? `<rect x="${innerInset}" y="${innerInset}" width="${w - innerInset * 2}" height="${h - innerInset * 2}" rx="${innerRx}" fill="none" stroke="${v.ink}" stroke-opacity=".08" stroke-width="1"/>`
          : "";
        const ringEl = ring
          ? `<circle cx="${w / 2}" cy="${h / 2}" r="${(side * 0.42).toFixed(1)}" fill="none" stroke="${v.accent}" stroke-opacity=".24" stroke-width="1.5" stroke-dasharray="4 6"/>`
          : "";
        const pillWell = pill && v.showGlyph
          ? `<rect x="${pad}" y="${(h - wellSize) / 2}" width="${wellSize}" height="${wellSize}" rx="${Math.min(14, wellSize * 0.24)}" fill="${v.accent}" fill-opacity=".10" stroke="${v.accent}" stroke-opacity=".35" stroke-width="1"/>`
          : "";
        const pillDot = pill && w >= 240
          ? `<circle cx="${w - pad}" cy="${h / 2}" r="4" fill="${v.accent}" fill-opacity=".85"/>`
          : "";
        const glyph = v.showGlyph ? `<g transform="translate(${gx} ${gy}) scale(${gs / 16})" fill="none" stroke="${v.accent}" stroke-width="1.2" stroke-linecap="round" stroke-linejoin="round">${GLYPHS[v.glyph]}</g>` : "";
        const title = v.label.trim() ? `<text x="${tx}" y="${titleY}" text-anchor="${anchor}" fill="${v.ink}" font-family="${family}" font-size="${fs.toFixed(2)}" font-weight="${v.fontWeight}">${esc(v.label)}</text>` : "";
        const sub = hasSub ? `<text x="${tx}" y="${subY}" text-anchor="${anchor}" fill="${v.ink}" fill-opacity=".72" font-family="${family}" font-size="${subFs.toFixed(2)}" font-weight="500">${esc(subText)}</text>` : "";
        return `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" role="img"><title>${esc(v.label || a.name)}</title>${defsBlock}<rect x="1" y="1" width="${w - 2}" height="${h - 2}" rx="${v.radius}" fill="${frame}"${outline}/>${glowRect}${patternRect}${innerFrame}${ringEl}${pillWell}${pillDot}${glyph}${title}${sub}</svg>`;
      }


return { ASSETS, defaultsFor, norm, sanitise, buildSVG, GLYPHS, GLYPH_NAMES, PATTERNS, FONTS, RANGES, COLOUR_KEYS, STYLE_KEYS, ENUMS, LOOKS, PALETTE, GROUP_LABELS };
})();
