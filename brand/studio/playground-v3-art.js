/* iVisualStudio bench v3 · artwork engine.
   Pure rendering: one resolved settings object in, one SVG string out.
   Exposes window.IVSArt for playground-v3.js. Loads before it. */
(function () {
  "use strict";

  const T = {
    canvas: "#05080E", chassis: "#0A0F18", elevated: "#111926", thumb: "#131E2E", oled: "#000000",
    ink: "#F4F9FD", ink2: "#9BB0C5", muted: "#64748B",
    azure: "#38BDF8", vscode: "#007ACC", cyan: "#14F1D9", emerald: "#34D399", violet: "#A855F7", amber: "#FBBF24", coral: "#FC6D26"
  };
  const ACCENTS = [
    ["#38BDF8", "Electric sky"], ["#14F1D9", "Live cyan"], ["#34D399", "Pass emerald"],
    ["#FC6D26", "Fail coral"], ["#A855F7", "AI violet"], ["#FBBF24", "Warn amber"], ["#007ACC", "Legacy azure"]
  ];
  const SURFACES = [
    ["#05080E", "Obsidian"], ["#0A0F18", "Chassis"], ["#111926", "Elevated"], ["#131E2E", "Thumb bar"], ["#000000", "OLED black"]
  ];
  const SANS = "'SF Pro Text','SF Pro Display',-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif";
  const MONO = "'SF Mono','JetBrains Mono',ui-monospace,Menlo,monospace";
  const MICRO = "GROOVE LABS // YKZ21";
  const PHOTO_URL = /^data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$/;

  const GLYPHS = {
    terminal: '<rect x="1" y="2" width="14" height="12" rx="2.5"/><path d="m4.2 5.2 2.8 2.8-2.8 2.8M9 10.8h3"/>',
    code: '<rect x="1" y="2" width="14" height="12" rx="2.5"/><path d="m5.4 6.2-2.2 1.8 2.2 1.8M10.6 6.2l2.2 1.8-2.2 1.8M8.6 4.6 7.4 11.4"/>',
    brackets: '<path d="m5 3.4-4 4.6 4 4.6M11 3.4l4 4.6-4 4.6M9.2 2.4l-2.4 11.2"/>',
    container: '<path d="M8 1 14.6 4.6v6.8L8 15 1.4 11.4V4.6z"/><path d="M1.4 4.6 8 8.2l6.6-3.6M8 8.2V15"/>',
    desktop: '<rect x="1" y="2" width="14" height="12" rx="2.5"/><path d="M1 6.2h14M4.4 9.2l2 2-2 2M8.8 13.2h3.2"/>'
  };

  /* ── asset catalogue ─────────────────────────────────────── */
  const LAB_ASSETS = [
    { id: "pill-codespaces", name: "Codespaces pill", kind: "badge", w: 480, h: 96, label: "Codespaces", subtitle: "", glyph: "terminal", accent: "#14F1D9", radius: 48, pattern: "none" },
    { id: "pill-gitlab", name: "GitLab IDE pill", kind: "badge", w: 480, h: 96, label: "GitLab IDE", subtitle: "", glyph: "code", accent: "#FC6D26", radius: 48, pattern: "none" },
    { id: "pill-openvscode", name: "OpenVSCode pill", kind: "badge", w: 480, h: 96, label: "OpenVSCode Server", subtitle: "", glyph: "brackets", accent: "#38BDF8", radius: 48, pattern: "none" },
    { id: "pill-ssh", name: "SSH DevContainers", kind: "badge", w: 520, h: 96, label: "SSH DevContainers", subtitle: "", glyph: "container", accent: "#34D399", radius: 48, pattern: "none" },
    { id: "pill-visualstudio", name: "Visual Studio pill", kind: "badge", w: 480, h: 96, label: "Visual Studio", subtitle: "", glyph: "desktop", accent: "#007ACC", radius: 48, pattern: "none" },
    { id: "app-icon", name: "App icon", kind: "icon", w: 512, h: 512, label: "iV", subtitle: "Pocket IDE", glyph: "terminal", accent: "#38BDF8", radius: 112, pattern: "none" },
    { id: "monogram", name: "Monogram", kind: "icon", w: 512, h: 512, label: "GL", subtitle: "Groove Labs", glyph: "code", accent: "#A855F7", radius: 120, pattern: "none", motif: "monogram" },
    { id: "wordmark", name: "Wordmark", kind: "wordmark", w: 1000, h: 240, label: "iVisualStudio", subtitle: "Your code. Within reach.", glyph: "terminal", accent: "#38BDF8", radius: 20, pattern: "none" },
    { id: "name-badge", name: "Name badge", kind: "plaque", w: 640, h: 240, label: "YkZ21", subtitle: "Owner · Groove Labs", glyph: "container", accent: "#14F1D9", radius: 26, pattern: "none" },
    { id: "team-badge", name: "Team badge", kind: "plaque", w: 640, h: 240, label: "Groove Labs", subtitle: "Four hands, one bench", glyph: "brackets", accent: "#34D399", radius: 26, pattern: "grid" },
    { id: "repo-banner", name: "Repository banner", kind: "banner", w: 1280, h: 360, label: "iVisualStudio", subtitle: "Pocket iOS IDE for Codespaces, OpenVSCode and SSH", glyph: "code", accent: "#38BDF8", radius: 28, pattern: "grid" },
    { id: "social-card", name: "Social card", kind: "banner", w: 1200, h: 630, label: "Your code. Within reach.", subtitle: "Groove Labs // YkZ21", glyph: "terminal", accent: "#14F1D9", radius: 32, pattern: "lines" },
    { id: "square-post", name: "Square announcement", kind: "banner", w: 1080, h: 1080, label: "One thumb. Whole workspace.", subtitle: "iVisualStudio · TestFlight", glyph: "desktop", accent: "#38BDF8", radius: 40, pattern: "dots" },
    { id: "phone-wallpaper", name: "Phone wallpaper", kind: "wallpaper", w: 1179, h: 2400, label: "iVisualStudio", subtitle: "Your code. Within reach.", glyph: "terminal", accent: "#14F1D9", radius: 0, pattern: "dots" },
    { id: "desktop-wallpaper", name: "Desktop wallpaper", kind: "wallpaper", w: 1920, h: 1080, label: "iVisualStudio", subtitle: "Your code. Within reach.", glyph: "code", accent: "#38BDF8", radius: 0, pattern: "grid" },
    { id: "profile-header", name: "Profile header", kind: "banner", w: 1500, h: 500, label: "ykz21", subtitle: "Groove Labs · building in the pocket", glyph: "container", accent: "#A855F7", radius: 28, pattern: "lines" },
    { id: "release-card", name: "Release card", kind: "banner", w: 1200, h: 630, label: "v1.0 · TestFlight", subtitle: "Terminal, palette, lpBOT, thumb bar", glyph: "brackets", accent: "#34D399", radius: 32, pattern: "grid" },
    { id: "sticker", name: "Sticker", kind: "sticker", w: 700, h: 700, label: "Groove Labs", subtitle: "Ideas in rhythm", glyph: "terminal", accent: "#FC6D26", radius: 0, pattern: "none" },
    { id: "avatar", name: "Avatar", kind: "sticker", w: 512, h: 512, label: "GL", subtitle: "", glyph: "code", accent: "#38BDF8", radius: 0, pattern: "none", motif: "monogram" }
  ].map((a) => ({ ...a, group: "lab" }));

  const KIT_ASSETS = [
    { id: "lockup", name: "Company lockup", kind: "lockup", w: 1200, h: 420, radius: 28 },
    { id: "owner-avatar", name: "Owner avatar", kind: "avatar", w: 512, h: 512, radius: 0 },
    { id: "signature", name: "Signature", kind: "signature", w: 1000, h: 320, radius: 0, transparent: true },
    { id: "seal", name: "Monogram seal", kind: "seal", w: 640, h: 640, radius: 0, transparent: true },
    { id: "card", name: "Calling card", kind: "card", w: 1050, h: 600, radius: 28 },
    { id: "email-sig", name: "Email signature", kind: "emailsig", w: 820, h: 220, radius: 0, transparent: true },
    { id: "app-tile", name: "App tile", kind: "tile", w: 640, h: 640, radius: 0 }
  ].map((a) => ({ ...a, group: "kit" }));

  /* ── helpers ─────────────────────────────────────────────── */
  let uid = 0;
  const nid = (p) => p + (++uid);
  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
  const esc = (v) => String(v).replace(/[\x00-\x08\x0B\x0C\x0E-\x1F\uD800-\uDFFF\uFFFE\uFFFF]/gu, "\uFFFD")
    .replace(/[&<>"']/g, (ch) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&apos;" })[ch]);
  function mulberry32(a) {
    return function () {
      a |= 0; a = a + 0x6D2B79F5 | 0;
      let t = Math.imul(a ^ a >>> 15, 1 | a);
      t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t;
      return ((t ^ t >>> 14) >>> 0) / 4294967296;
    };
  }
  const measureCtx = document.createElement("canvas").getContext("2d");
  function textWidth(str, size, weight, family, italic) {
    if (!measureCtx) return String(str).length * size * 0.58;
    measureCtx.font = (italic ? "italic " : "") + weight + " " + size + "px " + family;
    return Math.max(1, measureCtx.measureText(String(str)).width);
  }
  function text(str, o) {
    const value = String(str == null ? "" : str);
    if (!value) return "";
    const size = o.size, weight = o.weight == null ? 600 : o.weight, family = o.family || SANS;
    const measured = textWidth(value, size, weight, family, o.italic);
    const max = o.max == null ? Infinity : o.max;
    const fit = max < Infinity && measured > max ? ' textLength="' + max.toFixed(1) + '" lengthAdjust="spacingAndGlyphs"' : "";
    return '<text x="' + o.x.toFixed(1) + '" y="' + o.y.toFixed(1) + '" font-family="' + family + '" font-size="' + size.toFixed(1) +
      '" font-weight="' + weight + '" fill="' + (o.fill || T.ink) + '"' +
      (o.anchor && o.anchor !== "start" ? ' text-anchor="' + o.anchor + '"' : "") +
      (o.italic ? ' font-style="italic"' : "") +
      (o.tracking ? ' letter-spacing="' + o.tracking + '"' : "") +
      (o.opacity != null && o.opacity !== 1 ? ' opacity="' + o.opacity + '"' : "") +
      ' xml:space="preserve"' + fit + ">" + esc(value) + "</text>";
  }
  function polar(cx, cy, r, deg) {
    const a = (deg - 90) * Math.PI / 180;
    return [cx + r * Math.cos(a), cy + r * Math.sin(a)];
  }
  function arcPath(cx, cy, r, a0, a1) {
    const p0 = polar(cx, cy, r, a0), p1 = polar(cx, cy, r, a1);
    const large = Math.abs(a1 - a0) > 180 ? 1 : 0;
    return "M" + p0[0].toFixed(1) + " " + p0[1].toFixed(1) + "A" + r.toFixed(1) + " " + r.toFixed(1) +
      " 0 " + large + " 1 " + p1[0].toFixed(1) + " " + p1[1].toFixed(1);
  }
  function initialsOf(value, n) {
    const clean = String(value || "").trim();
    const words = clean.split(/\s+/).filter(Boolean);
    if (words.length > 1) return words.map((w) => w[0]).join("").slice(0, n || 2).toUpperCase();
    return (clean.replace(/[^A-Za-z0-9]/g, "") || "GL").slice(0, n || 2).toUpperCase();
  }
  function rgb(hex) {
    const n = parseInt(hex.slice(1), 16);
    return [((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255];
  }
  const accentName = (hex) => (ACCENTS.find((a) => a[0] === hex) || [hex, hex])[1];
  const surfaceName = (hex) => (SURFACES.find((s) => s[0] === hex) || [hex, hex])[1];
  const meshTargets = (mesh) => mesh === "all" ? "the plate, the mark and the rim"
    : mesh === "plate" ? "the plate behind the artwork" : mesh === "mark" ? "the mark" : "the meshed rim";

  /* ── photo meshing ───────────────────────────────────────── */
  // One photo sits over the whole artwork; each target only shows it through its own shape.
  function shapeEl(s, extra) {
    if (s.kind === "circle") return '<circle cx="' + s.cx + '" cy="' + s.cy + '" r="' + s.r + '"' + (extra || "") + "/>";
    return '<rect x="' + s.x + '" y="' + s.y + '" width="' + s.w + '" height="' + s.h + '" rx="' + (s.rx || 0) + '"' + (extra || "") + "/>";
  }
  function toneDefs(c) {
    if (c.meshTone === "natural") return { attr: "", defs: "" };
    const id = nid("mt"), a = rgb(c.accent), s = rgb(c.surface);
    const from = c.meshTone === "tinted" ? [0, 0, 0] : s;
    const table = (i) => '<feFunc' + "RGB"[i] + ' type="table" tableValues="' + from[i].toFixed(3) + " " + a[i].toFixed(3) + '"/>';
    const grey = '<feColorMatrix type="saturate" values="0"/>';
    const map = c.meshTone === "mono" ? "" : '<feComponentTransfer>' + table(0) + table(1) + table(2) + "</feComponentTransfer>";
    return {
      attr: ' filter="url(#' + id + ')"',
      defs: '<filter id="' + id + '" x="0" y="0" width="1" height="1" color-interpolation-filters="sRGB">' + grey + map + "</filter>"
    };
  }
  function photoImage(c, attr) {
    const W = c.artW, H = c.artH, z = c.meshZoom;
    const x = c.fx * W - ((z - 1) * W) / 2, y = c.fy * H - ((z - 1) * H) / 2;
    return '<image href="' + c.photo + '" x="' + x.toFixed(1) + '" y="' + y.toFixed(1) + '" width="' + (W * z).toFixed(1) +
      '" height="' + (H * z).toFixed(1) + '" preserveAspectRatio="xMidYMid slice" opacity="' + (c.meshOpacity / 100).toFixed(2) + '"' + attr + "/>";
  }
  function meshLayer(c, target, shape) {
    if (!c.hasPhoto || !(c.mesh === "all" || c.mesh === target)) return "";
    const tone = toneDefs(c), W = c.artW, H = c.artH;
    if (target === "rim") {
      const mask = nid("mk"), sw = Math.max(3, Math.min(W, H) * 0.05);
      return tone.defs +
        '<defs><mask id="' + mask + '" maskUnits="userSpaceOnUse" x="0" y="0" width="' + W + '" height="' + H + '"><rect width="' + W + '" height="' + H + '" fill="#000"/>' +
        shapeEl(shape, ' fill="none" stroke="#fff" stroke-width="' + (sw * 2).toFixed(1) + '"') + "</mask></defs>" +
        '<g mask="url(#' + mask + ')">' + photoImage(c, tone.attr) + "</g>";
    }
    const clip = nid("mc");
    const scrim = target === "plate" ? shapeEl(shape, ' fill="' + c.surface + '" fill-opacity=".28"') : "";
    return tone.defs + '<defs><clipPath id="' + clip + '">' + shapeEl(shape, "") + "</clipPath></defs>" +
      '<g clip-path="url(#' + clip + ')">' + photoImage(c, tone.attr) + scrim + "</g>";
  }

  /* ── surfaces, texture, mark ─────────────────────────────── */
  function plate(c, radius, under) {
    const w = c.w, h = c.h, d = clamp(c.depth / 100, 0, 1);
    const g = nid("pl"), s = nid("sp");
    return '<defs>' +
      '<linearGradient id="' + g + '" x1="0" y1="0" x2="0" y2="1">' +
        '<stop offset="0" stop-color="' + T.ink + '" stop-opacity="' + (0.05 + 0.09 * d).toFixed(3) + '"/>' +
        '<stop offset="0.44" stop-color="' + T.ink + '" stop-opacity="0"/>' +
        '<stop offset="1" stop-color="' + T.oled + '" stop-opacity="' + (0.24 + 0.34 * d).toFixed(3) + '"/>' +
      '</linearGradient>' +
      '<linearGradient id="' + s + '" x1="0" y1="0" x2="1" y2="1">' +
        '<stop offset="0" stop-color="' + c.accent + '" stop-opacity="' + (0.035 + 0.065 * d).toFixed(3) + '"/>' +
        '<stop offset="0.58" stop-color="' + c.accent + '" stop-opacity="0"/>' +
        '<stop offset="1" stop-color="' + T.oled + '" stop-opacity="' + (0.18 + 0.26 * d).toFixed(3) + '"/>' +
      '</linearGradient>' +
      '</defs>' +
      '<rect width="' + w + '" height="' + h + '" rx="' + radius + '" fill="' + c.surface + '"/>' +
      (under || "") +
      '<rect width="' + w + '" height="' + h + '" rx="' + radius + '" fill="url(#' + g + ')"/>' +
      '<rect width="' + w + '" height="' + h + '" rx="' + radius + '" fill="url(#' + s + ')"/>' +
      '<rect x="0.75" y="0.75" width="' + (w - 1.5) + '" height="' + (h - 1.5) + '" rx="' + Math.max(0, radius - 0.75) +
        '" fill="none" stroke="' + c.accent + '" stroke-opacity="0.34" stroke-width="1.5"/>';
  }
  function patternLayer(c, radius) {
    if (c.transparent || !c.pattern || c.pattern === "none") return "";
    const w = c.w, h = c.h, id = nid("pat"), clip = nid("cl");
    let shape = "";
    if (c.pattern === "grid") shape = '<path d="M40 0H0V40" fill="none" stroke="' + c.accent + '" stroke-opacity=".5" stroke-width="1"/>';
    else if (c.pattern === "lines") shape = '<path d="M-10 40 40 -10M10 50 50 10" fill="none" stroke="' + c.accent + '" stroke-opacity=".45" stroke-width="1"/>';
    else shape = '<circle cx="4" cy="4" r="1.4" fill="' + c.accent + '" fill-opacity=".55"/>';
    const unit = c.pattern === "dots" ? 28 : 40;
    return '<defs><pattern id="' + id + '" width="' + unit + '" height="' + unit + '" patternUnits="userSpaceOnUse">' + shape + "</pattern>" +
      '<clipPath id="' + clip + '"><rect width="' + w + '" height="' + h + '" rx="' + radius + '"/></clipPath></defs>' +
      '<rect width="' + w + '" height="' + h + '" fill="url(#' + id + ')" opacity=".30" clip-path="url(#' + clip + ')"/>';
  }
  function frame(c, radius) {
    const shape = { kind: "rect", x: 0, y: 0, w: c.artW, h: c.artH, rx: radius };
    const under = c.transparent ? "" : meshLayer(c, "plate", shape) + meshLayer(c, "rim", shape);
    return plate(c, radius, under) + patternLayer(c, radius);
  }

  function motifContent(c) {
    const A = c.accent, B = c.accent2 || T.cyan, mono = c.mono || "GL";
    const rnd = mulberry32((c.seed || 1) * 977 + mono.length * 13);
    if (c.motif === "orbit") {
      return '<circle cx="50" cy="50" r="29" fill="none" stroke="' + A + '" stroke-width="5"/>' +
        '<ellipse cx="50" cy="50" rx="45" ry="16" fill="none" stroke="' + B + '" stroke-width="4" transform="rotate(-24 50 50)"/>' +
        '<circle cx="50" cy="50" r="8" fill="' + B + '"/>' +
        '<circle cx="' + (50 + 45 * Math.cos(-24 * Math.PI / 180)).toFixed(1) + '" cy="' + (50 + 45 * Math.sin(-24 * Math.PI / 180)).toFixed(1) + '" r="5" fill="' + A + '"/>';
    }
    if (c.motif === "pulse") {
      return '<circle cx="50" cy="50" r="32" fill="none" stroke="' + A + '" stroke-width="5"/>' +
        '<path d="M17 50h11l7-17 8 34 8-24 5 7h17" fill="none" stroke="' + B + '" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>';
    }
    if (c.motif === "monogram") {
      return (c.bare ? "" : '<rect x="11" y="11" width="78" height="78" rx="23" fill="none" stroke="' + A + '" stroke-width="4"/>' +
        '<rect x="19" y="19" width="62" height="62" rx="16" fill="none" stroke="' + B + '" stroke-opacity=".35" stroke-width="1.5"/>') +
        text(mono.slice(0, 2), { x: 50, y: 63, size: 40, weight: 700, fill: T.ink, anchor: "middle", max: 66, tracking: -1 });
    }
    if (c.motif === "sigil") {
      let spokes = "";
      const n = 6 + Math.floor(rnd() * 5);
      for (let i = 0; i < n; i++) {
        const ang = (Math.PI * 2 / n) * i + rnd() * 0.32 - 0.16;
        const r1 = 14 + rnd() * 10, r2 = 33 + rnd() * 15;
        const x1 = 50 + Math.cos(ang) * r1, y1 = 50 + Math.sin(ang) * r1;
        const x2 = 50 + Math.cos(ang) * r2, y2 = 50 + Math.sin(ang) * r2;
        spokes += '<line x1="' + x1.toFixed(1) + '" y1="' + y1.toFixed(1) + '" x2="' + x2.toFixed(1) + '" y2="' + y2.toFixed(1) +
          '" stroke="' + (i % 2 ? A : B) + '" stroke-opacity="' + (0.55 + rnd() * 0.45).toFixed(2) +
          '" stroke-width="' + (2.4 + rnd() * 2.4).toFixed(1) + '" stroke-linecap="round"/>';
      }
      return '<circle cx="50" cy="50" r="44" fill="none" stroke="' + A + '" stroke-opacity=".55" stroke-width="2"/>' +
        '<circle cx="50" cy="50" r="10" fill="none" stroke="' + B + '" stroke-width="3"/>' + spokes +
        '<circle cx="50" cy="50" r="3.6" fill="' + A + '"/>';
    }
    return (c.bare ? "" : '<rect x="13" y="13" width="74" height="74" rx="19" fill="none" stroke="' + A + '" stroke-width="5"/>') +
      '<path d="M27 63c6-16 14-24 23-24s17 8 23 24" fill="none" stroke="' + B + '" stroke-width="5" stroke-linecap="round"/>' +
      '<path d="M34 73h32" stroke="' + A + '" stroke-width="5" stroke-linecap="round"/>' +
      (c.bare ? "" : '<circle cx="50" cy="24" r="4" fill="' + B + '"/>');
  }
  function markIn(c, x, y, size, tile) {
    let out = "";
    if (tile) {
      const g = nid("tl"), r = size * 0.26;
      out += '<defs><linearGradient id="' + g + '" x1="0" y1="0" x2="0" y2="1">' +
        '<stop offset="0" stop-color="' + T.ink + '" stop-opacity=".14"/>' +
        '<stop offset="1" stop-color="' + T.oled + '" stop-opacity=".42"/></linearGradient></defs>' +
        '<rect x="' + x + '" y="' + y + '" width="' + size + '" height="' + size + '" rx="' + r + '" fill="' + (c.surface === T.canvas ? T.elevated : c.surface) + '"/>' +
        meshLayer(c, "mark", { kind: "rect", x, y, w: size, h: size, rx: r }) +
        '<rect x="' + x + '" y="' + y + '" width="' + size + '" height="' + size + '" rx="' + r + '" fill="url(#' + g + ')"/>' +
        '<rect x="' + (x + 0.75) + '" y="' + (y + 0.75) + '" width="' + (size - 1.5) + '" height="' + (size - 1.5) + '" rx="' + r +
          '" fill="none" stroke="' + c.accent + '" stroke-opacity=".52" stroke-width="1.5"/>';
    } else {
      out += meshLayer(c, "mark", { kind: "rect", x, y, w: size, h: size, rx: size * 0.26 });
    }
    out += '<g transform="translate(' + x.toFixed(1) + ' ' + y.toFixed(1) + ') scale(' + (size / 100).toFixed(4) + ')">' + motifContent(c) + "</g>";
    return out;
  }
  function glyphIn(c, x, y, size) {
    const g = GLYPHS[c.glyph] || GLYPHS.terminal;
    return '<g transform="translate(' + x.toFixed(1) + ' ' + y.toFixed(1) + ') scale(' + (size / 16).toFixed(3) + ')" fill="none" stroke="' +
      c.accent + '" stroke-width="1.35" stroke-linecap="round" stroke-linejoin="round">' + g + "</g>";
  }

  /* ── art: asset lab ──────────────────────────────────────── */
  function badgeArt(c) {
    const w = c.w, h = c.h, radius = Math.min(c.radius, h / 2), pad = Math.max(12, h * 0.24);
    const gs = h * 0.44, two = !!c.subtitle.trim();
    const size = h * 0.30 * c.textScale;
    let out = frame(c, radius);
    const x = pad + (c.glyphOn ? gs + h * 0.20 : 0);
    const avail = w - x - pad - h * 0.34;
    if (c.glyphOn) {
      out += meshLayer(c, "mark", { kind: "rect", x: pad, y: (h - gs) / 2, w: gs, h: gs, rx: gs * 0.26 });
      out += glyphIn(c, pad, (h - gs) / 2, gs);
    }
    out += text(c.label, { x: x, y: two ? h * 0.47 : h / 2 + size * 0.35, size: size, weight: 650, max: avail });
    if (two) out += text(c.subtitle, { x: x, y: h * 0.71, size: h * 0.155, weight: 400, family: MONO, fill: T.ink2, max: avail });
    out += '<circle cx="' + (w - pad * 0.85).toFixed(1) + '" cy="' + (h / 2).toFixed(1) + '" r="' + (h * 0.055).toFixed(1) +
      '" fill="' + c.accent + '" fill-opacity=".9"/><circle cx="' + (w - pad * 0.85).toFixed(1) + '" cy="' + (h / 2).toFixed(1) +
      '" r="' + (h * 0.115).toFixed(1) + '" fill="' + c.accent + '" fill-opacity=".14"/>';
    return out;
  }
  function plaqueArt(c) {
    const w = c.w, h = c.h, pad = h * 0.15, tile = h * 0.52;
    let out = frame(c, c.radius);
    out += '<rect x="0" y="0" width="' + (w * 0.012).toFixed(1) + '" height="' + h + '" rx="' + c.radius + '" fill="' + c.accent + '" fill-opacity=".85"/>';
    out += markIn(c, pad, (h - tile) / 2, tile, true);
    const tx = pad + tile + h * 0.16, avail = w - tx - pad;
    out += text(c.label, { x: tx, y: h * 0.46, size: h * 0.165 * c.textScale, weight: 700, max: avail, tracking: -h * 0.003 });
    out += text(c.subtitle, { x: tx, y: h * 0.63, size: h * 0.068, weight: 400, family: MONO, fill: T.ink2, max: avail });
    out += '<path d="M' + tx + ' ' + (h * 0.76).toFixed(1) + 'H' + (tx + Math.min(avail, h * 1.5)).toFixed(1) + '" stroke="' + c.accent +
      '" stroke-opacity=".55" stroke-width="' + (h * 0.008).toFixed(2) + '"/>';
    out += text(MICRO, { x: w - pad, y: h * 0.90, size: h * 0.045, weight: 500, family: MONO, fill: T.ink2, anchor: "end" });
    return out;
  }
  function iconArt(c) {
    const w = c.w, h = c.h, u = Math.min(w, h), size = u * 0.46;
    let out = frame(c, c.radius);
    out += markIn(c, (w - size) / 2, u * 0.15, size);
    out += text(c.label, { x: w / 2, y: h * 0.75, size: u * 0.15 * c.textScale, weight: 700, anchor: "middle", max: w * 0.78 });
    if (c.subtitle) out += text(c.subtitle, { x: w / 2, y: h * 0.83, size: u * 0.048, weight: 400, family: MONO, fill: T.ink2, anchor: "middle", max: w * 0.78 });
    return out;
  }
  function wordmarkArt(c) {
    const w = c.w, h = c.h, pad = w * 0.055, tile = h * 0.56;
    let out = frame(c, c.radius);
    out += markIn(c, pad, (h - tile) / 2, tile, true);
    const tx = pad + tile + h * 0.18, avail = w - tx - pad;
    out += text(c.label, { x: tx, y: h * 0.52, size: h * 0.30 * c.textScale, weight: 700, max: avail, tracking: -h * 0.006 });
    out += text(c.subtitle, { x: tx, y: h * 0.72, size: h * 0.065, weight: 400, family: MONO, fill: T.ink2, max: avail });
    out += '<path d="M' + tx + ' ' + (h * 0.82).toFixed(1) + 'H' + (tx + Math.min(avail, h * 1.45)).toFixed(1) + '" stroke="' + c.accent +
      '" stroke-opacity=".6" stroke-width="' + (h * 0.010).toFixed(2) + '"/>';
    return out;
  }
  function bannerArt(c) {
    const w = c.w, h = c.h, pad = Math.min(w, h) * 0.095;
    if (w / h < 1.3) return stackedArt(c, c.radius, 0.30);
    let out = frame(c, c.radius);
    const tile = h * 0.30;
    out += markIn(c, pad, pad, tile, true);
    out += text(c.label, { x: pad, y: h * 0.66, size: h * 0.185 * c.textScale, weight: 700, max: w - pad * 2, tracking: -h * 0.004 });
    out += text(c.subtitle, { x: pad, y: h * 0.78, size: h * 0.055, weight: 400, family: MONO, fill: T.ink2, max: w - pad * 2 });
    out += text(MICRO, { x: w - pad, y: pad + h * 0.055, size: h * 0.038, weight: 500, family: MONO, fill: T.ink2, anchor: "end" });
    out += '<path d="M' + pad + ' ' + (h * 0.875).toFixed(1) + 'H' + (w * 0.42).toFixed(1) + '" stroke="' + c.accent + '" stroke-opacity=".75" stroke-width="' + (h * 0.008).toFixed(2) + '"/>';
    out += '<circle cx="' + (w * 0.42 + h * 0.03).toFixed(1) + '" cy="' + (h * 0.875).toFixed(1) + '" r="' + (h * 0.011).toFixed(2) + '" fill="' + c.accent + '"/>';
    return out;
  }
  function stackedArt(c, radius, top) {
    const w = c.w, h = c.h, u = Math.min(w, h), pad = u * 0.09;
    let out = frame(c, radius);
    const size = w / h < 1 ? u * 0.34 : u * 0.44;
    out += markIn(c, (w - size) / 2, h * (top == null ? 0.30 : top) - size / 2, size);
    const ls = u * 0.115 * c.textScale;
    out += text(c.label, { x: w / 2, y: h * 0.66, size: ls, weight: 700, anchor: "middle", max: w - pad * 2, tracking: -ls * 0.02 });
    if (c.subtitle) out += text(c.subtitle, { x: w / 2, y: h * 0.725, size: u * 0.042, weight: 400, family: MONO, fill: T.ink2, anchor: "middle", max: w - pad * 2 });
    out += text(MICRO, { x: w / 2, y: h * 0.895, size: u * 0.028, weight: 500, family: MONO, fill: T.ink2, anchor: "middle", tracking: u * 0.002 });
    return out;
  }
  function wallpaperArt(c) {
    const w = c.w, h = c.h, u = Math.min(w, h), vg = nid("vg");
    let out = frame(c, c.radius);
    out += '<defs><radialGradient id="' + vg + '" cx="50%" cy="45%" r="72%"><stop offset=".55" stop-color="' + T.oled + '" stop-opacity="0"/><stop offset="1" stop-color="' + T.oled + '" stop-opacity=".55"/></radialGradient></defs>';
    out += '<rect width="' + w + '" height="' + h + '" fill="url(#' + vg + ')" pointer-events="none"/>';
    const size = u * 0.44;
    out += markIn(c, (w - size) / 2, h * 0.42 - size / 2, size);
    const ls = u * 0.115 * c.textScale;
    out += text(c.label, { x: w / 2, y: h * 0.665, size: ls, weight: 700, anchor: "middle", max: w * 0.84, tracking: -ls * 0.02 });
    out += text(c.subtitle, { x: w / 2, y: h * 0.715, size: u * 0.038, weight: 400, family: MONO, fill: T.ink2, anchor: "middle", max: w * 0.8 });
    out += text(MICRO, { x: w / 2, y: h * 0.94, size: u * 0.024, weight: 500, family: MONO, fill: T.ink2, anchor: "middle", tracking: u * 0.002 });
    return out;
  }
  function stickerArt(c) {
    const w = c.w, h = c.h, u = Math.min(w, h), R = u / 2 - u * 0.02, cx = w / 2, cy = h / 2;
    const sg = nid("sg"), disc = { kind: "circle", cx, cy, r: R };
    let out = '<defs><radialGradient id="' + sg + '" cx="36%" cy="26%" r="80%"><stop offset="0" stop-color="' + T.ink + '" stop-opacity=".14"/><stop offset=".55" stop-color="' + T.ink + '" stop-opacity=".02"/><stop offset="1" stop-color="' + T.oled + '" stop-opacity=".52"/></radialGradient></defs>';
    if (!c.transparent) {
      out += '<circle cx="' + cx + '" cy="' + cy + '" r="' + R + '" fill="' + c.surface + '"/>' + meshLayer(c, "plate", disc) + meshLayer(c, "rim", disc);
    }
    out += '<circle cx="' + cx + '" cy="' + cy + '" r="' + R + '" fill="url(#' + sg + ')"/>';
    const size = u * 0.46;
    out += markIn(c, cx - size / 2, cy - size * 0.62, size);
    out += '<circle cx="' + cx + '" cy="' + cy + '" r="' + R + '" fill="none" stroke="' + c.accent + '" stroke-opacity=".7" stroke-width="' + (u * 0.012).toFixed(1) + '"/>';
    out += '<circle cx="' + cx + '" cy="' + cy + '" r="' + (R - u * 0.035) + '" fill="none" stroke="' + T.ink + '" stroke-opacity=".16" stroke-width="' + (u * 0.006).toFixed(1) + '"/>';
    out += text(c.label, { x: cx, y: cy + u * 0.235, size: u * 0.094 * c.textScale, weight: 700, anchor: "middle", max: u * 0.72 });
    if (c.subtitle) out += text(c.subtitle, { x: cx, y: cy + u * 0.300, size: u * 0.030, weight: 400, family: MONO, fill: T.ink2, anchor: "middle", max: u * 0.66 });
    return out;
  }

  /* ── art: brand kit ──────────────────────────────────────── */
  function lockupArt(c) {
    const w = c.w, h = c.h, pad = h * 0.10, tile = Math.min(h * 0.34, w * 0.17);
    let out = frame(c, c.radius);
    out += '<rect x="' + (pad * 0.45).toFixed(1) + '" y="' + (h * 0.18).toFixed(1) + '" width="' + (h * 0.011).toFixed(1) +
      '" height="' + (h * 0.64).toFixed(1) + '" rx="' + (h * 0.006).toFixed(1) + '" fill="' + c.accent + '"/>';
    out += markIn(c, pad, (h - tile) / 2, tile, true);
    const tx = pad + tile + h * 0.075, avail = w - tx - pad;
    const nameSize = Math.min(h * 0.25, avail * 0.17);
    out += text(c.company, { x: tx, y: h * 0.455, size: nameSize, weight: 700, max: avail, tracking: -nameSize * 0.02 });
    out += text("// " + c.owner, { x: tx, y: h * 0.575, size: h * 0.072, weight: 500, family: MONO, fill: c.accent, max: avail });
    out += text(c.tagline, { x: tx, y: h * 0.695, size: h * 0.052, weight: 400, fill: T.ink2, max: avail });
    out += '<path d="M' + pad + ' ' + (h * 0.835).toFixed(1) + 'H' + (w - pad) + '" stroke="' + T.ink + '" stroke-opacity=".16"/>';
    out += text("BRAND KIT · SEED " + String(c.seed).padStart(2, "0") + " · " + c.motif.toUpperCase(), { x: pad, y: h * 0.905, size: h * 0.034, weight: 500, family: MONO, fill: T.ink2 });
    out += text("COMPANY / OWNER", { x: w - pad, y: h * 0.905, size: h * 0.034, weight: 500, family: MONO, fill: T.ink2, anchor: "end" });
    return out;
  }
  function avatarArt(c) {
    const w = c.w, h = c.h, R = Math.min(w, h) / 2, r = R * 0.94, cx = w / 2, cy = h / 2;
    const grad = nid("ag"), clip = nid("ac"), disc = { kind: "circle", cx, cy, r };
    let out = '<defs><radialGradient id="' + grad + '" cx="34%" cy="28%" r="82%">' +
      '<stop offset="0" stop-color="' + c.accent + '" stop-opacity=".34"/>' +
      '<stop offset=".55" stop-color="' + c.accent + '" stop-opacity=".06"/>' +
      '<stop offset="1" stop-color="' + T.oled + '" stop-opacity=".55"/></radialGradient>' +
      '<clipPath id="' + clip + '"><circle cx="' + cx + '" cy="' + cy + '" r="' + r + '"/></clipPath></defs>' +
      '<circle cx="' + cx + '" cy="' + cy + '" r="' + r + '" fill="' + c.surface + '"/>' +
      meshLayer(c, "plate", disc) + meshLayer(c, "rim", disc) +
      '<circle cx="' + cx + '" cy="' + cy + '" r="' + r + '" fill="url(#' + grad + ')"/>' +
      '<g clip-path="url(#' + clip + ')">';
    const rnd = mulberry32(c.seed * 131 + 7);
    for (let i = 0; i < 4; i++) {
      const rr = r * (0.34 + i * 0.19), a0 = rnd() * 360;
      out += '<path d="' + arcPath(cx, cy, rr, a0, a0 + 55 + rnd() * 150) + '" fill="none" stroke="' + (i % 2 ? c.accent2 : c.accent) +
        '" stroke-opacity="' + (0.16 + rnd() * 0.26).toFixed(2) + '" stroke-width="' + Math.max(1, r * 0.013).toFixed(1) + '" stroke-linecap="round"/>';
    }
    out += "</g>";
    out += meshLayer(c, "mark", { kind: "circle", cx, cy, r: r * 0.62 });
    const fs = r * 0.62;
    out += text(c.mono || "YK", { x: cx, y: cy + fs * 0.35, size: fs, weight: 700, anchor: "middle", max: r * 1.32, tracking: -fs * 0.02 });
    out += '<circle cx="' + cx + '" cy="' + cy + '" r="' + r + '" fill="none" stroke="' + c.accent + '" stroke-opacity=".55" stroke-width="' + Math.max(1.5, r * 0.018).toFixed(1) + '"/>';
    out += '<circle cx="' + cx + '" cy="' + cy + '" r="' + (r * 0.975) + '" fill="none" stroke="' + T.ink + '" stroke-opacity=".14" stroke-width="' + Math.max(1, r * 0.008).toFixed(1) + '"/>';
    out += '<path d="' + arcPath(cx, cy, r * 0.90, -148, -58) + '" fill="none" stroke="' + T.ink + '" stroke-opacity=".34" stroke-width="' + Math.max(1, r * 0.012).toFixed(1) + '" stroke-linecap="round"/>';
    out += '<circle cx="' + (cx + r * 0.60).toFixed(1) + '" cy="' + (cy + r * 0.60).toFixed(1) + '" r="' + (r * 0.13).toFixed(1) + '" fill="' + T.emerald +
      '" stroke="' + c.surface + '" stroke-width="' + (r * 0.04).toFixed(1) + '"/>';
    return out;
  }
  // Letterform classes: tall ascenders, descending loops and rounded x-height letters.
  function signaturePath(c) {
    const rnd = mulberry32(c.seed * 97 + c.owner.length * 31 + 7);
    const chars = Array.from(c.owner.replace(/\s+/g, ""));
    if (!chars.length) chars.push("y");
    const left = c.w * 0.075, right = c.w * 0.895, cw = (right - left) / chars.length;
    const base = c.h * 0.54, xh = c.h * 0.135, asc = c.h * 0.27, dsc = c.h * 0.11;
    const tall = /[bdfhklt]/i, desc = /[gjpqyz]/i;
    const f = (n) => n.toFixed(1);
    let d = "M" + f(left) + " " + f(base + c.h * 0.02), x = left;
    for (const ch of chars) {
      const j = (rnd() - 0.5) * 0.18;
      if (tall.test(ch)) {
        d += "C" + f(x + cw * 0.05) + " " + f(base - asc * 0.88) + " " + f(x + cw * 0.11) + " " + f(base - asc * 1.04) + " " + f(x + cw * 0.21) + " " + f(base - asc * 0.94);
        d += "C" + f(x + cw * 0.29) + " " + f(base - asc * 0.84) + " " + f(x + cw * 0.25) + " " + f(base - xh * 0.9) + " " + f(x + cw * 0.41) + " " + f(base - xh * (0.85 + j));
      } else if (desc.test(ch)) {
        d += "C" + f(x + cw * 0.10) + " " + f(base - xh) + " " + f(x + cw * 0.30) + " " + f(base - xh * 1.15) + " " + f(x + cw * 0.44) + " " + f(base - xh * 0.45);
        d += "C" + f(x + cw * 0.54) + " " + f(base + dsc * 0.35) + " " + f(x + cw * 0.47) + " " + f(base + dsc * 1.1) + " " + f(x + cw * 0.35) + " " + f(base + dsc * 0.95);
        d += "C" + f(x + cw * 0.24) + " " + f(base + dsc * 0.82) + " " + f(x + cw * 0.33) + " " + f(base + dsc * 0.15) + " " + f(x + cw * 0.53) + " " + f(base - xh * 0.15);
      } else {
        d += "C" + f(x + cw * 0.09) + " " + f(base - xh * (1.0 + j)) + " " + f(x + cw * 0.31) + " " + f(base - xh * 1.18) + " " + f(x + cw * 0.47) + " " + f(base - xh * 0.55);
        d += "C" + f(x + cw * 0.58) + " " + f(base - xh * 0.10) + " " + f(x + cw * 0.50) + " " + f(base - xh * 0.62) + " " + f(x + cw * 0.63) + " " + f(base - xh * (0.72 + j));
      }
      d += "C" + f(x + cw * 0.77) + " " + f(base + xh * 0.30) + " " + f(x + cw * 0.92) + " " + f(base + xh * 0.22) + " " + f(x + cw) + " " + f(base - xh * 0.06);
      x += cw;
    }
    d += "C" + f(x - cw * 0.05) + " " + f(base + dsc * 1.7) + " " + f(c.w * 0.58) + " " + f(base + dsc * 2.6) + " " + f(c.w * 0.90) + " " + f(base + dsc * 0.15);
    return d;
  }
  function signatureArt(c) {
    const w = c.w, h = c.h, d = signaturePath(c), stroke = h * 0.022;
    let out = c.transparent ? "" : frame(c, c.radius);
    out += '<path d="' + d + '" fill="none" stroke="' + T.ink + '" stroke-opacity=".12" stroke-width="' + (stroke * 1.45).toFixed(1) + '" stroke-linecap="round" stroke-linejoin="round"/>';
    out += '<path d="' + d + '" fill="none" stroke="' + T.ink + '" stroke-width="' + stroke.toFixed(1) + '" stroke-linecap="round" stroke-linejoin="round"/>';
    out += '<path d="M' + (w * 0.10).toFixed(1) + " " + (h * 0.80).toFixed(1) + "C" + (w * 0.30).toFixed(1) + " " + (h * 0.75).toFixed(1) + " " + (w * 0.56).toFixed(1) + " " + (h * 0.86).toFixed(1) + " " + (w * 0.80).toFixed(1) + " " + (h * 0.78).toFixed(1) +
      '" fill="none" stroke="' + c.accent + '" stroke-opacity=".8" stroke-width="' + (h * 0.008).toFixed(1) + '" stroke-linecap="round"/>';
    out += text(c.owner, { x: w * 0.10, y: h * 0.93, size: h * 0.048, weight: 400, family: MONO, fill: T.ink2, italic: true, tracking: h * 0.006 });
    out += text(c.company.toUpperCase() + " // " + c.role.toUpperCase(), { x: w * 0.90, y: h * 0.93, size: h * 0.042, weight: 500, family: MONO, fill: T.ink2, anchor: "end" });
    return out;
  }
  function sealArt(c) {
    const w = c.w, h = c.h, cx = w / 2, cy = h / 2, R = Math.min(w, h) / 2 * 0.95;
    const disc = { kind: "circle", cx, cy, r: R * 1.02 };
    let out = "";
    if (!c.transparent) {
      const g = nid("sl");
      out += '<defs><radialGradient id="' + g + '" cx="36%" cy="26%" r="78%"><stop offset="0" stop-color="' + T.ink + '" stop-opacity=".13"/><stop offset=".58" stop-color="' + T.ink + '" stop-opacity=".02"/><stop offset="1" stop-color="' + T.oled + '" stop-opacity=".52"/></radialGradient></defs>' +
        '<circle cx="' + cx + '" cy="' + cy + '" r="' + (R * 1.02).toFixed(1) + '" fill="' + c.surface + '"/>' +
        meshLayer(c, "plate", disc) + meshLayer(c, "rim", disc) +
        '<circle cx="' + cx + '" cy="' + cy + '" r="' + (R * 1.02).toFixed(1) + '" fill="url(#' + g + ')"/>';
    }
    out += '<circle cx="' + cx + '" cy="' + cy + '" r="' + R.toFixed(1) + '" fill="none" stroke="' + c.accent + '" stroke-opacity=".65" stroke-width="' + (R * 0.018).toFixed(1) + '"/>';
    out += '<circle cx="' + cx + '" cy="' + cy + '" r="' + (R * 0.80).toFixed(1) + '" fill="none" stroke="' + T.ink + '" stroke-opacity=".18" stroke-width="1.5"/>';
    let ticks = "";
    for (let i = 0; i < 72; i++) {
      const a = i * 5, long = i % 6 === 0;
      const p0 = polar(cx, cy, R * 0.84, a), p1 = polar(cx, cy, R * (long ? 0.91 : 0.875), a);
      ticks += '<line x1="' + p0[0].toFixed(1) + '" y1="' + p0[1].toFixed(1) + '" x2="' + p1[0].toFixed(1) + '" y2="' + p1[1].toFixed(1) +
        '" stroke="' + c.accent + '" stroke-opacity="' + (long ? 0.55 : 0.24) + '" stroke-width="' + (long ? 2 : 1) + '" stroke-linecap="round"/>';
    }
    out += ticks;
    const Rt = R * 0.695, Rb = R * 0.655, top = nid("tp"), bottom = nid("bp");
    out += '<defs><path id="' + top + '" d="M' + (cx - Rt).toFixed(1) + " " + cy + "A" + Rt.toFixed(1) + " " + Rt.toFixed(1) + " 0 1,1 " + (cx + Rt).toFixed(1) + " " + cy + '" fill="none"/>' +
      '<path id="' + bottom + '" d="M' + (cx - Rb).toFixed(1) + " " + cy + "A" + Rb.toFixed(1) + " " + Rb.toFixed(1) + " 0 1,0 " + (cx + Rb).toFixed(1) + " " + cy + '" fill="none"/></defs>';
    out += '<text font-family="' + MONO + '" font-size="' + (R * 0.085).toFixed(1) + '" font-weight="600" fill="' + T.ink + '" letter-spacing="' + (R * 0.006).toFixed(1) + '">' +
      '<textPath href="#' + top + '" startOffset="50%" text-anchor="middle">' + esc(c.company.toUpperCase()) + "</textPath></text>";
    out += '<text font-family="' + MONO + '" font-size="' + (R * 0.055).toFixed(1) + '" font-weight="500" fill="' + T.ink2 + '" letter-spacing="' + (R * 0.003).toFixed(1) + '">' +
      '<textPath href="#' + bottom + '" startOffset="50%" text-anchor="middle">' + esc("OWNER · " + c.owner.toUpperCase()) + "</textPath></text>";
    out += '<circle cx="' + (cx - Rt).toFixed(1) + '" cy="' + cy + '" r="' + (R * 0.016).toFixed(1) + '" fill="' + c.accent + '"/>';
    out += '<circle cx="' + (cx + Rt).toFixed(1) + '" cy="' + cy + '" r="' + (R * 0.016).toFixed(1) + '" fill="' + c.accent + '"/>';
    out += meshLayer(c, "mark", { kind: "circle", cx, cy, r: R * 0.52 });
    const fs = R * 0.30;
    out += text(c.mono || "GL", { x: cx, y: cy + fs * 0.34, size: fs, weight: 700, anchor: "middle", max: R * 0.9, tracking: -fs * 0.02 });
    out += '<path d="M' + (cx - R * 0.24).toFixed(1) + " " + (cy + R * 0.30).toFixed(1) + "H" + (cx + R * 0.24).toFixed(1) + '" stroke="' + c.accent + '" stroke-opacity=".5"/>';
    out += text("EST · MMXXVI", { x: cx, y: cy + R * 0.40, size: R * 0.058, weight: 500, family: MONO, fill: T.ink2, anchor: "middle", tracking: R * 0.004 });
    return out;
  }
  function cardArt(c) {
    const w = c.w, h = c.h, pad = w * 0.065, tile = h * 0.175;
    let out = frame(c, c.radius);
    out += '<rect x="0" y="0" width="' + (w * 0.010).toFixed(1) + '" height="' + h + '" rx="' + c.radius + '" fill="' + c.accent + '"/>';
    out += markIn(c, pad, pad, tile, true);
    out += text(c.company.toUpperCase(), { x: w - pad, y: pad + tile * 0.52, size: h * 0.030, weight: 600, family: MONO, fill: T.ink2, anchor: "end", tracking: h * 0.003 });
    out += text("EST · OWNER", { x: w - pad, y: pad + tile * 0.86, size: h * 0.026, weight: 500, family: MONO, fill: c.accent, anchor: "end", tracking: h * 0.002 });
    out += '<path d="M' + pad + " " + (h * 0.44).toFixed(1) + "H" + (w - pad) + '" stroke="' + T.ink + '" stroke-opacity=".14"/>';
    out += '<circle cx="' + (pad + h * 0.012).toFixed(1) + '" cy="' + (h * 0.44).toFixed(1) + '" r="' + (h * 0.010).toFixed(1) + '" fill="' + c.accent + '"/>';
    out += text(c.owner, { x: pad, y: h * 0.60, size: h * 0.098, weight: 700, max: w * 0.72, tracking: -h * 0.003 });
    out += text(c.role, { x: pad, y: h * 0.675, size: h * 0.038, weight: 500, family: MONO, fill: c.accent, max: w * 0.55 });
    const contacts = ["hello@groovelabs.dev", "@" + c.owner.toLowerCase().replace(/\s+/g, ""), "groovelabs.dev"];
    contacts.forEach((row, i) => {
      out += text(row, { x: pad, y: h * (0.785 + i * 0.062), size: h * 0.033, weight: 400, family: MONO, fill: T.ink2 });
    });
    out += text("SEED " + String(c.seed).padStart(2, "0") + " · " + c.motif.toUpperCase(), { x: w - pad, y: h * 0.905, size: h * 0.026, weight: 500, family: MONO, fill: T.ink2, anchor: "end" });
    out += '<rect x="0" y="0" width="' + w + '" height="' + h + '" rx="' + c.radius + '" fill="none" stroke="' + T.ink + '" stroke-opacity=".10"/>';
    return out;
  }
  function emailsigArt(c) {
    const w = c.w, h = c.h, av = h * 0.46, pad = h * 0.16;
    let out = c.transparent ? "" : frame(c, c.radius);
    const clip = nid("ec"), grad = nid("eg"), disc = { kind: "circle", cx: pad + av / 2, cy: h / 2, r: av / 2 };
    out += '<defs><clipPath id="' + clip + '"><circle cx="' + (pad + av / 2) + '" cy="' + (h / 2) + '" r="' + (av / 2) + '"/></clipPath>' +
      '<radialGradient id="' + grad + '" cx="34%" cy="28%" r="80%"><stop offset="0" stop-color="' + c.accent + '" stop-opacity=".32"/><stop offset="1" stop-color="' + T.oled + '" stop-opacity=".5"/></radialGradient></defs>' +
      '<circle cx="' + (pad + av / 2) + '" cy="' + (h / 2) + '" r="' + (av / 2) + '" fill="' + T.elevated + '"/>' +
      meshLayer(c, "mark", disc) +
      '<circle cx="' + (pad + av / 2) + '" cy="' + (h / 2) + '" r="' + (av / 2) + '" fill="url(#' + grad + ')"/>' +
      '<g clip-path="url(#' + clip + ')">' +
      '<path d="' + arcPath(pad + av / 2, h / 2, av * 0.34, 20, 200) + '" fill="none" stroke="' + c.accent2 + '" stroke-opacity=".4" stroke-width="' + (av * 0.02).toFixed(1) + '"/>' +
      "</g>" +
      text(c.mono || "YK", { x: pad + av / 2, y: h / 2 + av * 0.16, size: av * 0.42, weight: 700, anchor: "middle", max: av * 0.8 }) +
      '<circle cx="' + (pad + av / 2) + '" cy="' + (h / 2) + '" r="' + (av / 2) + '" fill="none" stroke="' + c.accent + '" stroke-opacity=".5" stroke-width="2"/>';
    const rx = pad + av + h * 0.16;
    out += '<rect x="' + (rx - h * 0.07).toFixed(1) + '" y="' + (h * 0.22).toFixed(1) + '" width="' + (h * 0.008).toFixed(1) + '" height="' + (h * 0.56).toFixed(1) +
      '" rx="' + (h * 0.004).toFixed(1) + '" fill="' + c.accent + '"/>';
    out += text(c.owner, { x: rx, y: h * 0.38, size: h * 0.115, weight: 700, max: w - rx - pad, tracking: -h * 0.003 });
    out += text(c.role, { x: rx, y: h * 0.50, size: h * 0.056, weight: 500, family: MONO, fill: c.accent, max: w - rx - pad });
    out += text(c.company + " · hello@groovelabs.dev", { x: rx, y: h * 0.62, size: h * 0.050, weight: 400, family: MONO, fill: T.ink2, max: w - rx - pad });
    out += text(c.tagline, { x: rx, y: h * 0.73, size: h * 0.050, weight: 400, fill: T.ink2, max: w - rx - pad });
    out += '<path d="M' + rx + " " + (h * 0.84).toFixed(1) + "H" + (w - pad) + '" stroke="' + c.accent + '" stroke-opacity=".35"/>';
    return out;
  }
  function tileArt(c) {
    const w = c.w, h = c.h, u = Math.min(w, h), r = u * 0.225, size = u * 0.60;
    const bare = { ...c, bare: true, w: u, h: u };
    const g = nid("tg"), gl = nid("tgo"), shape = { kind: "rect", x: 0, y: 0, w, h, rx: r };
    let out = '<defs><linearGradient id="' + g + '" x1="0" y1="0" x2="0" y2="1">' +
      '<stop offset="0" stop-color="' + T.ink + '" stop-opacity=".16"/><stop offset=".5" stop-color="' + T.ink + '" stop-opacity="0"/>' +
      '<stop offset="1" stop-color="' + T.oled + '" stop-opacity=".50"/></linearGradient>' +
      '<radialGradient id="' + gl + '" cx="32%" cy="22%" r="72%"><stop offset="0" stop-color="' + c.accent + '" stop-opacity=".30"/><stop offset="1" stop-color="' + c.accent + '" stop-opacity="0"/></radialGradient></defs>' +
      '<rect width="' + w + '" height="' + h + '" rx="' + r + '" fill="' + c.surface + '"/>' +
      meshLayer(c, "plate", shape) + meshLayer(c, "rim", shape) +
      '<rect width="' + w + '" height="' + h + '" rx="' + r + '" fill="url(#' + gl + ')"/>' +
      '<rect width="' + w + '" height="' + h + '" rx="' + r + '" fill="url(#' + g + ')"/>';
    out += markIn(bare, (w - size) / 2, (h - size) / 2, size);
    out += '<rect x="2" y="2" width="' + (w - 4) + '" height="' + (h - 4) + '" rx="' + (r - 2) + '" fill="none" stroke="' + c.accent + '" stroke-opacity=".34" stroke-width="2"/>';
    return out;
  }

  const ART = {
    badge: badgeArt, plaque: plaqueArt, icon: iconArt, wordmark: wordmarkArt, banner: bannerArt,
    wallpaper: wallpaperArt, sticker: stickerArt, lockup: lockupArt, avatar: avatarArt,
    signature: signatureArt, seal: sealArt, card: cardArt, emailsig: emailsigArt, tile: tileArt
  };

  function buildSVG(c) {
    uid = 0;
    c.hasPhoto = typeof c.photo === "string" && PHOTO_URL.test(c.photo);
    const body = (ART[c.asset.kind] || badgeArt)(c);
    const title = c.asset.name + " — " + (c.group === "kit" ? c.company + " / " + c.owner : c.label);
    const meshed = c.hasPhoto && c.mesh !== "off" ? " A supplied photo is meshed into " + meshTargets(c.mesh) + "." : "";
    const desc = c.asset.name + ", " + c.w + " × " + c.h + " px. " + accentName(c.accent) + " accent on a " +
      surfaceName(c.surface) + " surface, " + c.pattern + " texture, seed " + c.seed + "." + meshed + " Generated vector artwork.";
    return '<svg xmlns="http://www.w3.org/2000/svg" width="' + c.w + '" height="' + c.h + '" viewBox="0 0 ' + c.w + " " + c.h +
      '" role="img" aria-labelledby="art-title art-desc"><title id="art-title">' + esc(title) + '</title><desc id="art-desc">' +
      esc(desc) + "</desc>" + body + "</svg>";
  }

  window.IVSArt = {
    LAB_ASSETS, KIT_ASSETS, GLYPHS, ACCENTS, SURFACES, PHOTO_URL,
    buildSVG, accentName, surfaceName, meshTargets, initialsOf
  };
})();
