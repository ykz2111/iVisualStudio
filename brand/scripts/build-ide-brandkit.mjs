#!/usr/bin/env node
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const BRAND_ROOT = path.resolve(__dirname, "..");
const REPO_ROOT = path.resolve(BRAND_ROOT, "..");
const GROOVE_KIT_ROOT = path.resolve(REPO_ROOT, "../GROOVE-LABS-BRANDKIT");

function loadSharp() {
  const req = createRequire(import.meta.url);
  try {
    return req("sharp");
  } catch {}
  const candidates = [
    process.env.SHARP_SEARCH_PATH,
    path.join(os.tmpdir(), "opencode"),
    BRAND_ROOT,
    REPO_ROOT,
    GROOVE_KIT_ROOT,
    process.cwd(),
  ].filter(Boolean);
  for (const base of candidates) {
    try {
      return req(req.resolve("sharp", { paths: [base] }));
    } catch {}
  }
  throw new Error('Could not resolve "sharp".');
}

function encodeIco(entries) {
  const count = entries.length;
  const headerSize = 6 + count * 16;
  const header = Buffer.alloc(headerSize);
  header.writeUInt16LE(0, 0);
  header.writeUInt16LE(1, 2);
  header.writeUInt16LE(count, 4);

  let offset = headerSize;
  const chunks = [header];
  entries.forEach(({ size, png }, index) => {
    const pos = 6 + index * 16;
    const encodedSize = size >= 256 ? 0 : size;
    header.writeUInt8(encodedSize, pos);
    header.writeUInt8(encodedSize, pos + 1);
    header.writeUInt8(0, pos + 2);
    header.writeUInt8(0, pos + 3);
    header.writeUInt16LE(1, pos + 4);
    header.writeUInt16LE(32, pos + 6);
    header.writeUInt32LE(png.length, pos + 8);
    header.writeUInt32LE(offset, pos + 12);
    offset += png.length;
    chunks.push(png);
  });
  return Buffer.concat(chunks);
}

const SQUIRCLE_PATH =
  "M 320 0 H 704 C 836 0, 908 12, 960 64 C 1012 116, 1024 188, 1024 320 V 704 C 1024 836, 1012 908, 960 960 C 908 1012, 836 1024, 704 1024 H 320 C 188 1024, 116 1012, 64 960 C 12 908, 0 836, 0 704 V 320 C 0 188, 12 116, 64 64 C 116 12, 188 0, 320 0 Z";

const RIM_PATH =
  "M 320 3 H 704 C 834 3, 906 15, 957.5 66.5 C 1009 118, 1021 190, 1021 320 V 704 C 1021 834, 1009 906, 957.5 957.5 C 906 1009, 834 1021, 704 1021 H 320 C 190 1021, 118 1009, 66.5 957.5 C 15 906, 3 834, 3 704 V 320 C 3 190, 15 118, 66.5 66.5 C 118 15, 190 3, 320 3 Z";

// Pure-Vector Architectural Letter Library (Cap Height = 100, Stroke = 20)
// Extended 2026-12-01 with the A/U/V cap forms from the studio's shipped
// A–Z library, so "iVisualStudio" renders in the house lockup language.
const GLYPHS = {
  i: { w: 28, d: "M 4 0 H 24 V 20 H 4 Z M 4 32 H 24 V 100 H 4 Z" },
  I: { w: 36, d: "M 0 0 H 36 V 20 H 28 V 80 H 36 V 100 H 0 V 80 H 8 V 20 H 0 Z" },
  A: { w: 74, d: "M 0 100 L 26 0 H 48 L 74 100 H 54 L 48 78 H 26 L 20 100 Z M 30 60 H 44 L 37 28 Z" },
  D: { w: 74, d: "M 0 0 H 54 L 74 20 V 80 L 54 100 H 0 Z M 20 20 V 80 H 52 V 20 Z" },
  E: { w: 66, d: "M 0 0 H 66 L 56 20 H 20 V 40 H 54 V 60 H 20 V 80 H 66 V 100 H 0 Z" },
  C: { w: 68, d: "M 14 0 H 68 L 58 20 H 20 V 80 H 58 L 68 100 H 14 L 0 86 V 14 Z" },
  O: { w: 74, d: "M 14 0 H 60 L 74 14 V 86 L 60 100 H 14 L 0 86 V 14 Z M 20 20 V 80 H 54 V 20 Z" },
  N: { w: 76, d: "M 0 0 H 20 L 56 64 V 0 H 76 V 100 H 56 L 20 36 V 100 H 0 Z" },
  P: { w: 70, d: "M 0 0 H 56 L 70 14 V 50 L 56 64 H 20 V 100 H 0 Z M 20 20 V 44 H 50 V 20 Z" },
  T: { w: 72, d: "M 0 0 H 72 L 62 20 H 46 V 100 H 26 V 20 H 0 Z" },
  M: { w: 86, d: "M 0 0 H 22 L 43 44 L 64 0 H 86 V 100 H 66 V 42 L 48 76 H 38 L 20 42 V 100 H 0 Z" },
  B: { w: 72, d: "M 0 0 H 56 L 70 14 V 42 L 58 50 L 72 60 V 86 L 58 100 H 0 Z M 20 18 V 41 H 50 V 18 Z M 20 59 V 82 H 52 V 59 Z" },
  L: { w: 64, d: "M 0 0 H 20 V 80 H 64 L 54 100 H 0 Z" },
  S: { w: 72, d: "M 12 0 H 70 L 60 20 H 20 V 40 L 60 46 L 72 58 V 88 L 60 100 H 2 L 12 80 H 52 V 60 L 12 54 L 0 42 V 12 Z" },
  U: { w: 74, d: "M 0 0 H 20 V 80 H 54 V 0 H 74 V 86 L 60 100 H 14 L 0 86 Z" },
  V: { w: 74, d: "M 0 0 H 21 L 37 72 L 53 0 H 74 L 48 100 H 26 Z" },
  "_": { w: 56, d: "M 0 84 H 56 V 100 H 0 Z" },
  "-": { w: 52, d: "M 0 42 H 52 V 60 H 0 Z" },
  " ": { w: 34, d: "" },
};

const WORDMARK_NAME = "iVisualStudio";

function renderVectorWord(text, gap = 12) {
  let x = 0;
  const parts = [];
  for (const raw of String(text)) {
    // House lockup convention (see brand/selected/D1-wordmark-dark.svg):
    // a leading dotted-i carries the cyan accent; the body renders as caps.
    const isLeadingI = x === 0 && (raw === "i" || raw === "I");
    const ch = isLeadingI ? "i" : raw.toUpperCase();
    const g = GLYPHS[ch];
    if (!g) throw new Error(`Unsupported glyph "${raw}" in "${text}"`);
    if (g.d) {
      const fillAttr = isLeadingI || ch === "_" || ch === "-" ? ' fill="#14F1D9"' : "";
      parts.push(`<g transform="translate(${x}, 0)"${fillAttr}><path d="${g.d}"/></g>`);
    }
    x += g.w + gap;
  }
  return { svg: parts.join("\n      "), width: Math.max(0, x - gap) };
}

// ============================================================================
// iVisualStudio MASTER ICON (1024x1024)
// "Pocket VS Code Ribbon + Titanium iPhone Dynamic-Island Chassis"
// ============================================================================
function buildIdeMasterSvg() {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024" role="img" aria-labelledby="ideTitle ideDesc">
  <title id="ideTitle">iVisualStudio — Mobile Codespaces &amp; Cloud IDE for iOS</title>
  <desc id="ideDesc">Titanium-Ice iPhone chassis with an active Dynamic Island tunnel pill framing a folded Electric-Azure and Phosphor-Cyan Visual Studio Code geometric ribbon and thumb-zone command bar on a machined dark obsidian superellipse.</desc>

  <defs>
    <path id="squirclePath" d="${SQUIRCLE_PATH}"/>
    <clipPath id="tileClip"><use href="#squirclePath"/></clipPath>

    <radialGradient id="chassisBg" gradientUnits="userSpaceOnUse" cx="512" cy="220" r="900">
      <stop offset="0%"   stop-color="#132030"/>
      <stop offset="52%"  stop-color="#0A0F18"/>
      <stop offset="100%" stop-color="#04060A"/>
    </radialGradient>

    <radialGradient id="ideAmbient" gradientUnits="userSpaceOnUse" cx="520" cy="512" r="410">
      <stop offset="0%"   stop-color="#007ACC" stop-opacity="0.24"/>
      <stop offset="48%"  stop-color="#14F1D9" stop-opacity="0.12"/>
      <stop offset="100%" stop-color="#8B5CF6" stop-opacity="0"/>
    </radialGradient>

    <radialGradient id="gridFade" gradientUnits="userSpaceOnUse" cx="512" cy="512" r="460">
      <stop offset="0%"   stop-color="#FFFFFF" stop-opacity="1"/>
      <stop offset="65%"  stop-color="#FFFFFF" stop-opacity="0.4"/>
      <stop offset="100%" stop-color="#FFFFFF" stop-opacity="0"/>
    </radialGradient>
    <mask id="gridMask"><rect width="1024" height="1024" fill="url(#gridFade)"/></mask>

    <pattern id="instrumentGrid" width="64" height="64" patternUnits="userSpaceOnUse">
      <path d="M 64 0 H 0 V 64" fill="none" stroke="#7DD3FC" stroke-opacity="0.05" stroke-width="1"/>
    </pattern>

    <linearGradient id="titaniumPhone" gradientUnits="userSpaceOnUse" x1="512" y1="128" x2="512" y2="896">
      <stop offset="0%"   stop-color="#F7FBFE"/>
      <stop offset="55%"  stop-color="#DCE7F2"/>
      <stop offset="100%" stop-color="#B4C6D8"/>
    </linearGradient>

    <linearGradient id="vscodeAzure" gradientUnits="userSpaceOnUse" x1="340" y1="320" x2="720" y2="690">
      <stop offset="0%"   stop-color="#38BDF8"/>
      <stop offset="52%"  stop-color="#007ACC"/>
      <stop offset="100%" stop-color="#0284C7"/>
    </linearGradient>

    <linearGradient id="vscodeCyanBlade" gradientUnits="userSpaceOnUse" x1="340" y1="660" x2="720" y2="330">
      <stop offset="0%"   stop-color="#64FAE7"/>
      <stop offset="50%"  stop-color="#14F1D9"/>
      <stop offset="100%" stop-color="#0EA5E9"/>
    </linearGradient>

    <linearGradient id="bezelRim" gradientUnits="userSpaceOnUse" x1="512" y1="0" x2="512" y2="1024">
      <stop offset="0%"   stop-color="#E2F2FA" stop-opacity="0.24"/>
      <stop offset="50%"  stop-color="#38BDF8" stop-opacity="0.10"/>
      <stop offset="100%" stop-color="#14F1D9" stop-opacity="0.22"/>
    </linearGradient>

    <filter id="glyphShadow" filterUnits="userSpaceOnUse" x="0" y="0" width="1024" height="1024">
      <feDropShadow dx="0" dy="14" stdDeviation="15" flood-color="#020408" flood-opacity="0.68"/>
    </filter>
    <filter id="ribbonGlow" filterUnits="userSpaceOnUse" x="0" y="0" width="1024" height="1024">
      <feGaussianBlur stdDeviation="22"/>
    </filter>

    <!-- Titanium iPhone Handset Frame (Split Left/Right/Top/Bottom with Kerf Aperture for the Code Ribbon) -->
    <path id="phoneShell" fill-rule="evenodd" d="
      M 332 132 H 692 C 748 132, 780 164, 780 220 V 804 C 780 860, 748 892, 692 892 H 332 C 276 892, 244 860, 244 804 V 220 C 244 164, 276 132, 332 132 Z
      M 340 184 C 308 184, 296 196, 296 228 V 796 C 296 828, 308 840, 340 840 H 684 C 716 840, 728 828, 728 796 V 228 C 728 196, 716 184, 684 184 Z
    "/>

    <!-- Folded VS Code / iVisualStudio Geometric Ribbon (Breaking out of the screen with 3D depth) -->
    <!-- Lower-right descending ribbon + right vertical pillar -->
    <path id="ribbonBack" d="M 336 392 L 404 336 L 680 576 V 324 L 764 368 V 656 L 680 700 L 336 404 Z"/>
    <!-- Upper-right ascending Phosphor-Cyan hero blade -->
    <path id="ribbonFront" d="M 336 620 L 680 324 L 764 368 L 404 680 L 336 620 Z"/>
  </defs>

  <g id="iconRoot" clip-path="url(#tileClip)">
    <rect width="1024" height="1024" fill="url(#chassisBg)"/>
    <rect width="1024" height="1024" fill="url(#ideAmbient)"/>
    <rect width="1024" height="1024" fill="url(#instrumentGrid)" mask="url(#gridMask)"/>

    <g id="foregroundMark">
      <!-- Precision corner reticles -->
      <g stroke="#38BDF8" stroke-opacity="0.26" stroke-width="2" fill="none" stroke-linecap="square">
        <path d="M 148 184 V 160 H 172"/><path d="M 876 184 V 160 H 852"/>
        <path d="M 148 840 V 864 H 172"/><path d="M 876 840 V 864 H 852"/>
      </g>

      <!-- Inner OLED Screen Well -->
      <rect x="284" y="172" width="456" height="680" rx="56" fill="#060A10"/>

      <!-- Dynamic Island Live Codespace Tunnel Pill -->
      <rect x="424" y="212" width="176" height="36" rx="18" fill="#111A27" stroke="#14F1D9" stroke-opacity="0.55" stroke-width="2"/>
      <circle cx="452" cy="230" r="7" fill="#34D399"/>
      <circle cx="476" cy="230" r="7" fill="#14F1D9"/>
      <rect x="498" y="225" width="78" height="10" rx="5" fill="#38BDF8" fill-opacity="0.75"/>

      <!-- Subtle Code Lines in Screen Background -->
      <g fill="#38BDF8" fill-opacity="0.18">
        <rect x="336" y="284" width="96" height="12" rx="4"/>
        <rect x="336" y="308" width="148" height="10" rx="4"/>
        <rect x="336" y="704" width="164" height="10" rx="4"/>
        <rect x="516" y="704" width="112" height="10" rx="4" fill="#14F1D9" fill-opacity="0.32"/>
      </g>

      <!-- Titanium iPhone Bezel -->
      <g filter="url(#glyphShadow)">
        <use href="#phoneShell" fill="url(#titaniumPhone)"/>
      </g>

      <!-- Sub-surface glow behind the VS Code ribbon -->
      <use href="#ribbonFront" fill="#14F1D9" opacity="0.34" filter="url(#ribbonGlow)"/>

      <!-- Folded VS Code ribbon -->
      <g filter="url(#glyphShadow)">
        <use href="#ribbonBack" fill="url(#vscodeAzure)"/>
        <use href="#ribbonFront" fill="url(#vscodeCyanBlade)"/>
      </g>

      <!-- Left Touch-Cursor Pillar (the dotted-i of the wordmark) -->
      <g filter="url(#glyphShadow)">
        <rect x="192" y="388" width="68" height="248" rx="20" fill="#14F1D9"/>
        <circle cx="226" cy="328" r="34" fill="#34D399"/>
      </g>

      <!-- Thumb-Zone Coding Key Pill Bar + iOS Home Indicator -->
      <g fill="#162234" stroke="#38BDF8" stroke-opacity="0.35" stroke-width="1.5">
        <rect x="332" y="742" width="76" height="36" rx="8"/>
        <rect x="422" y="742" width="76" height="36" rx="8"/>
        <rect x="512" y="742" width="76" height="36" rx="8"/>
        <rect x="602" y="742" width="88" height="36" rx="8" fill="#0B262A" stroke="#14F1D9" stroke-opacity="0.65"/>
      </g>
      <text x="370" y="765" text-anchor="middle" fill="#9BB0C5" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="16" font-weight="700">TAB</text>
      <text x="460" y="765" text-anchor="middle" fill="#64FAE7" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="16" font-weight="700">{ }</text>
      <text x="550" y="765" text-anchor="middle" fill="#38BDF8" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="16" font-weight="700">⌘P</text>
      <text x="646" y="765" text-anchor="middle" fill="#6EE7B7" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="16" font-weight="700">RUN ▶</text>

      <!-- iOS Home Indicator Bar -->
      <rect x="432" y="806" width="160" height="10" rx="5" fill="#F7FBFE" fill-opacity="0.65"/>
    </g>

    <path id="chassisRim" d="${RIM_PATH}" fill="none" stroke="url(#bezelRim)" stroke-width="3"/>
  </g>
</svg>`;
}

function buildIdeMicroSvg() {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024" role="img" aria-labelledby="ideMicroTitle">
  <title id="ideMicroTitle">iVisualStudio Icon (Optical Micro Master 16-32px)</title>
  <defs>
    <clipPath id="microClip"><rect x="0" y="0" width="1024" height="1024" rx="192"/></clipPath>
    <linearGradient id="microBg" gradientUnits="userSpaceOnUse" x1="512" y1="0" x2="512" y2="1024">
      <stop offset="0%" stop-color="#121E2E"/>
      <stop offset="100%" stop-color="#06090F"/>
    </linearGradient>
  </defs>
  <g clip-path="url(#microClip)">
    <rect width="1024" height="1024" fill="url(#microBg)"/>
    <!-- 64-unit pixel-snapped iPhone Frame + dotted-i Touch Pillar + Code Ribbon -->
    <path fill="#F6FAFE" fill-rule="evenodd" d="M 256 128 H 768 V 896 H 256 Z M 320 192 V 832 H 704 V 192 Z"/>
    <!-- Left 'i' Touch Cursor Pillar -->
    <rect x="128" y="384" width="128" height="320" fill="#1CF5DC"/>
    <rect x="128" y="192" width="128" height="128" fill="#34D399"/>
    <!-- Folded Code Ribbon Inside Screen -->
    <path d="M 384 384 L 768 640 V 320 L 832 320 V 704 L 384 448 Z" fill="#38BDF8"/>
    <path d="M 384 640 L 768 320 H 832 L 448 704 Z" fill="#1CF5DC"/>
  </g>
</svg>`;
}

function buildIdeMonoSvg() {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024" role="img" aria-labelledby="ideMonoTitle">
  <title id="ideMonoTitle">iVisualStudio (Monochrome Stencil Glyph)</title>
  <g fill="currentColor" fill-rule="evenodd">
    <path d="M 332 132 H 692 C 748 132, 780 164, 780 220 V 804 C 780 860, 748 892, 692 892 H 332 C 276 892, 244 860, 244 804 V 220 C 244 164, 276 132, 332 132 Z M 340 184 C 308 184, 296 196, 296 228 V 796 C 296 828, 308 840, 340 840 H 684 C 716 840, 728 828, 728 796 V 228 C 728 196, 716 184, 684 184 Z"/>
    <rect x="424" y="212" width="176" height="36" rx="18"/>
    <rect x="192" y="388" width="68" height="248" rx="20"/>
    <circle cx="226" cy="328" r="34"/>
    <path d="M 336 620 L 680 324 L 764 368 V 656 L 680 700 L 336 404 L 404 336 L 680 576 V 420 L 404 680 Z"/>
    <rect x="432" y="806" width="160" height="12" rx="6"/>
  </g>
</svg>`;
}

const MINI_IDE_INNER = `
  <rect x="284" y="172" width="456" height="680" rx="56" fill="#060A10"/>
  <path fill="#F4F9FD" fill-rule="evenodd" d="M 332 132 H 692 C 748 132, 780 164, 780 220 V 804 C 780 860, 748 892, 692 892 H 332 C 276 892, 244 860, 244 804 V 220 C 244 164, 276 132, 332 132 Z M 340 184 C 308 184, 296 196, 296 228 V 796 C 296 828, 308 840, 340 840 H 684 C 716 840, 728 828, 728 796 V 228 C 728 196, 716 184, 684 184 Z"/>
  <rect x="424" y="212" width="176" height="36" rx="18" fill="#14F1D9"/>
  <path d="M 336 392 L 404 336 L 680 576 V 324 L 764 368 V 656 L 680 700 L 336 404 Z" fill="#007ACC"/>
  <path d="M 336 620 L 680 324 L 764 368 L 404 680 L 336 620 Z" fill="#14F1D9"/>
  <rect x="192" y="388" width="68" height="248" rx="20" fill="#14F1D9"/>
  <circle cx="226" cy="328" r="34" fill="#34D399"/>
`;

function buildWordmarkSvg({ lightMode = false, compact = false }) {
  const wm = renderVectorWord(WORDMARK_NAME, 12);
  if (compact) {
    return `<svg xmlns="http://www.w3.org/2000/svg" width="660" height="112" viewBox="0 0 660 112" role="img" aria-label="iVisualStudio Compact Navbar Lockup">
  <title>iVisualStudio — Compact Navbar Lockup</title>
  <g transform="translate(8, 8)">
    <rect width="96" height="96" rx="22" fill="#0B0F16" stroke="#38BDF8" stroke-opacity="0.36" stroke-width="1.5"/>
    <g transform="scale(0.09375)">${MINI_IDE_INNER}</g>
  </g>
  <g transform="translate(124, 28) scale(0.52)">
    <g fill="currentColor" fill-rule="evenodd">${wm.svg}</g>
  </g>
</svg>`;
  }

  const scale = 0.64;
  const ink = lightMode ? "#0B0F16" : "#F4F9FD";
  const subInk = lightMode ? "#475569" : "#8FA3B8";

  return `<svg xmlns="http://www.w3.org/2000/svg" width="960" height="220" viewBox="0 0 960 220" role="img" aria-label="iVisualStudio Brand Lockup">
  <title>iVisualStudio — ${lightMode ? "Daylight" : "Dark"} Brand Lockup</title>
  <g transform="translate(24, 30)">
    <rect width="160" height="160" rx="36" fill="#0B0F16" stroke="#38BDF8" stroke-opacity="0.4" stroke-width="2"/>
    <g transform="scale(0.15625)">${MINI_IDE_INNER}</g>
  </g>
  <g transform="translate(216, 46)">
    <g transform="scale(${scale})" fill="${ink}" fill-rule="evenodd">${wm.svg}</g>
    <text x="2" y="108" fill="${subInk}" font-family="ui-monospace, SFMono-Regular, Menlo, Consolas, monospace" font-size="13.5" font-weight="600" letter-spacing="2.0">POCKET VS CODE, GITHUB CODESPACES &amp; CLOUD IDE FOR IOS // GROOVE LABS</text>
  </g>
</svg>`;
}

// ============================================================================
// OpenGraph (1200x630), Repo Banner (1280x360), Square Announcement (1080x1080)
// & App Store Vertical Poster (1080x1920)
// ============================================================================
function buildOgSvg() {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="630" viewBox="0 0 1200 630" role="img" aria-label="iVisualStudio GitHub social preview">
  <defs>
    <pattern id="grid" width="64" height="64" patternUnits="userSpaceOnUse">
      <path d="M 64 0 H 0 V 64" fill="none" stroke="#38BDF8" stroke-opacity="0.045" stroke-width="1"/>
    </pattern>
    <radialGradient id="glow" gradientUnits="userSpaceOnUse" cx="940" cy="330" r="460">
      <stop offset="0%" stop-color="#38BDF8" stop-opacity="0.22"/>
      <stop offset="100%" stop-color="#38BDF8" stop-opacity="0"/>
    </radialGradient>
  </defs>

  <!-- Artwork is authored on a 1280x640 grid and scaled to the 1200x630 OpenGraph canvas. -->
  <g transform="scale(0.9375, 0.984375)">
  <rect width="1280" height="640" fill="#05080E"/>
  <rect width="1280" height="640" fill="url(#grid)"/>
  <rect width="1280" height="640" fill="url(#glow)"/>

  <text x="72" y="328" fill="#F4F9FD" font-family="-apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif" font-size="96" font-weight="700" letter-spacing="-2">iVisualStudio</text>
  <g transform="translate(72, 372)">
    <rect width="236" height="44" rx="22" fill="#111A27" stroke="#14F1D9" stroke-opacity="0.5"/>
    <circle cx="24" cy="22" r="5" fill="#34D399"/>
    <text x="40" y="28" fill="#64FAE7" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="17" font-weight="600">codespace · demo</text>
  </g>

  <rect x="805" y="40" width="270" height="560" rx="44" fill="#060A10" stroke="#38BDF8" stroke-opacity="0.35" stroke-width="2"/>
  <rect x="815" y="50" width="250" height="540" rx="36" fill="#0A0F18"/>
  <rect x="881" y="62" width="118" height="24" rx="12" fill="#000000"/>
  <text x="940" y="78" text-anchor="middle" fill="#64FAE7" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="9.5" font-weight="600">codespace · demo</text>

  <rect x="835" y="104" width="104" height="22" rx="7" fill="#131E2E" stroke="#14F1D9" stroke-opacity="0.6"/>
  <rect x="843" y="111" width="8" height="8" rx="1.5" fill="#34D399" fill-opacity="0.8"/>
  <text x="856" y="119" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="9.5" font-weight="700" fill="#F4F9FD">bootstrap.sh</text>
  <rect x="947" y="104" width="96" height="22" rx="7" fill="none" stroke="#38BDF8" stroke-opacity="0.25"/>
  <rect x="955" y="111" width="8" height="8" rx="1.5" fill="#7DD3FC" fill-opacity="0.8"/>
  <text x="968" y="119" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="9.5" font-weight="700" fill="#9BB0C5">README.md</text>

  <g font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="9" fill="#64748B" text-anchor="end">
    <text x="848" y="153">33</text>
    <text x="848" y="177">34</text>
    <text x="848" y="201">35</text>
    <text x="848" y="225">36</text>
    <text x="848" y="249">37</text>
    <text x="848" y="273">38</text>
    <text x="848" y="297">39</text>
    <text x="848" y="321">40</text>
  </g>
  <rect x="854" y="265" width="3" height="14" fill="#34D399"/>
  <g font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="10">
    <text x="860" y="153"><tspan fill="#C4B5FD">if</tspan><tspan fill="#F4F9FD"> ! git clone</tspan></text>
    <text x="872" y="177"><tspan fill="#7DD3FC">echo</tspan><tspan fill="#6EE7B7"> "✗ Failed"</tspan></text>
    <text x="872" y="201"><tspan fill="#C4B5FD">exit</tspan><tspan fill="#FBBF24"> 1</tspan></text>
    <text x="860" y="225" fill="#C4B5FD">fi</text>
    <text x="860" y="273"><tspan fill="#7DD3FC">echo</tspan><tspan fill="#6EE7B7"> "✓ Done"</tspan></text>
    <text x="860" y="321" fill="#64748B"># Run installer</text>
  </g>

  <rect x="835" y="344" width="210" height="96" rx="16" fill="#111926" stroke="#38BDF8" stroke-opacity="0.25"/>
  <rect x="917" y="352" width="46" height="4" rx="2" fill="#64748B"/>
  <g font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="10">
    <text x="851" y="378" fill="#34D399">$ bash install.sh</text>
    <text x="851" y="398" fill="#9BB0C5">✓ installed</text>
    <text x="851" y="418" fill="#FBBF24">▸ ready</text>
  </g>

  <g font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="11" font-weight="700" text-anchor="middle">
    <rect x="835" y="452" width="46" height="40" rx="8" fill="#131E2E" stroke="#38BDF8" stroke-opacity="0.4"/>
    <text x="858" y="477" fill="#F4F9FD">TAB</text>
    <rect x="889" y="452" width="46" height="40" rx="8" fill="#131E2E" stroke="#38BDF8" stroke-opacity="0.4"/>
    <text x="912" y="477" fill="#64FAE7">{ }</text>
    <rect x="943" y="452" width="46" height="40" rx="8" fill="#131E2E" stroke="#38BDF8" stroke-opacity="0.4"/>
    <text x="966" y="477" fill="#C4B5FD">⌘P</text>
    <rect x="997" y="452" width="46" height="40" rx="8" fill="#092420" stroke="#34D399" stroke-opacity="0.6"/>
    <text x="1020" y="477" fill="#6EE7B7">RUN ▶</text>
  </g>
  <rect x="892" y="504" width="96" height="4" rx="2" fill="#F4F9FD" fill-opacity="0.6"/>
  </g>
</svg>`;
}

function buildSquareAnnouncementSvg() {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1080" height="1080" viewBox="0 0 1080 1080" role="img" aria-label="iVisualStudio square social">
  <defs>
    <pattern id="grid" width="64" height="64" patternUnits="userSpaceOnUse">
      <path d="M 64 0 H 0 V 64" fill="none" stroke="#38BDF8" stroke-opacity="0.04" stroke-width="1"/>
    </pattern>
    <radialGradient id="glow" gradientUnits="userSpaceOnUse" cx="540" cy="640" r="520">
      <stop offset="0%" stop-color="#38BDF8" stop-opacity="0.2"/>
      <stop offset="100%" stop-color="#38BDF8" stop-opacity="0"/>
    </radialGradient>
  </defs>
  <rect width="1080" height="1080" fill="#05080E"/>
  <rect width="1080" height="1080" fill="url(#grid)"/>
  <rect width="1080" height="1080" fill="url(#glow)"/>

  <text x="540" y="178" text-anchor="middle" fill="#F4F9FD" font-family="-apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif" font-size="84" font-weight="700" letter-spacing="-2">iVisualStudio</text>

  <rect x="375" y="250" width="330" height="700" rx="56" fill="#060A10" stroke="#38BDF8" stroke-opacity="0.35" stroke-width="2"/>
  <rect x="387" y="262" width="306" height="676" rx="44" fill="#0A0F18"/>
  <rect x="481" y="276" width="118" height="32" rx="16" fill="#000000"/>
  <text x="540" y="297" text-anchor="middle" fill="#64FAE7" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="11" font-weight="600">codespace · demo</text>

  <rect x="405" y="332" width="128" height="26" rx="8" fill="#131E2E" stroke="#14F1D9" stroke-opacity="0.6"/>
  <rect x="414" y="341" width="9" height="9" rx="1.5" fill="#34D399" fill-opacity="0.8"/>
  <text x="429" y="350" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="11" font-weight="700" fill="#F4F9FD">bootstrap.sh</text>
  <rect x="541" y="332" width="118" height="26" rx="8" fill="none" stroke="#38BDF8" stroke-opacity="0.25"/>
  <rect x="550" y="341" width="9" height="9" rx="1.5" fill="#7DD3FC" fill-opacity="0.8"/>
  <text x="565" y="350" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="11" font-weight="700" fill="#9BB0C5">README.md</text>

  <g font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="10" fill="#64748B" text-anchor="end">
    <text x="420" y="394">33</text>
    <text x="420" y="424">34</text>
    <text x="420" y="454">35</text>
    <text x="420" y="484">36</text>
    <text x="420" y="514">37</text>
    <text x="420" y="544">38</text>
    <text x="420" y="574">39</text>
    <text x="420" y="604">40</text>
  </g>
  <rect x="426" y="536" width="3" height="14" fill="#34D399"/>
  <g font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="11">
    <text x="434" y="394"><tspan fill="#C4B5FD">if</tspan><tspan fill="#F4F9FD"> ! git clone</tspan></text>
    <text x="448" y="424"><tspan fill="#7DD3FC">echo</tspan><tspan fill="#6EE7B7"> "✗ Failed"</tspan></text>
    <text x="448" y="454"><tspan fill="#C4B5FD">exit</tspan><tspan fill="#FBBF24"> 1</tspan></text>
    <text x="434" y="484" fill="#C4B5FD">fi</text>
    <text x="434" y="544"><tspan fill="#7DD3FC">echo</tspan><tspan fill="#6EE7B7"> "✓ Done"</tspan></text>
    <text x="434" y="604" fill="#64748B"># Run installer</text>
  </g>

  <rect x="405" y="636" width="270" height="64" rx="14" fill="#111926" stroke="#38BDF8" stroke-opacity="0.25"/>
  <rect x="520" y="642" width="40" height="4" rx="2" fill="#64748B"/>
  <g font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="11">
    <text x="421" y="666" fill="#34D399">$ bash install.sh</text>
    <text x="421" y="686" fill="#9BB0C5">✓ installed</text>
  </g>

  <g font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="14" font-weight="700" text-anchor="middle">
    <rect x="405" y="724" width="60" height="52" rx="10" fill="#131E2E" stroke="#38BDF8" stroke-opacity="0.4"/>
    <text x="435" y="755" fill="#F4F9FD">TAB</text>
    <rect x="475" y="724" width="60" height="52" rx="10" fill="#131E2E" stroke="#38BDF8" stroke-opacity="0.4"/>
    <text x="505" y="755" fill="#64FAE7">{ }</text>
    <rect x="545" y="724" width="60" height="52" rx="10" fill="#131E2E" stroke="#38BDF8" stroke-opacity="0.4"/>
    <text x="575" y="755" fill="#C4B5FD">⌘P</text>
    <rect x="615" y="724" width="60" height="52" rx="10" fill="#092420" stroke="#34D399" stroke-opacity="0.6"/>
    <text x="645" y="755" fill="#6EE7B7">RUN ▶</text>
  </g>
  <rect x="485" y="920" width="110" height="5" rx="2.5" fill="#F4F9FD" fill-opacity="0.6"/>
</svg>`;
}

function buildRepoBannerSvg(lightMode = false) {
  const bg = lightMode ? "#F4F7FA" : "#05080E";
  const border = lightMode ? "rgba(15,23,42,0.14)" : "rgba(56,189,248,0.22)";
  const fg = lightMode ? "#0B0F16" : "#F4F9FD";
  const pillFill = lightMode ? "#FFFFFF" : "#111A27";
  const pillStroke = lightMode ? "#0284C7" : "#14F1D9";
  const pillStrokeOp = lightMode ? "0.4" : "0.5";
  const pillText = lightMode ? "#0284C7" : "#64FAE7";
  const winStroke = lightMode ? "#0284C7" : "#38BDF8";
  const winStrokeOp = lightMode ? "0.35" : "0.3";
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="360" viewBox="0 0 1280 360" role="img" aria-label="iVisualStudio repository banner${lightMode ? " (light)" : ""}">
  <rect width="1280" height="360" rx="18" fill="${bg}"/>
  <rect x="1" y="1" width="1278" height="358" rx="17" fill="none" stroke="${border}" stroke-width="2"/>

  <g transform="translate(64, 64)">
    <rect width="108" height="108" rx="24" fill="#0A0F18" stroke="#38BDF8" stroke-opacity="0.45" stroke-width="1.5"/>
    <g transform="scale(0.10546875)">
      <rect x="284" y="172" width="456" height="680" rx="56" fill="#060A10"/>
      <path fill="#F4F9FD" fill-rule="evenodd" d="M 332 132 H 692 C 748 132, 780 164, 780 220 V 804 C 780 860, 748 892, 692 892 H 332 C 276 892, 244 860, 244 804 V 220 C 244 164, 276 132, 332 132 Z M 340 184 C 308 184, 296 196, 296 228 V 796 C 296 828, 308 840, 340 840 H 684 C 716 840, 728 828, 728 796 V 228 C 728 196, 716 184, 684 184 Z"/>
      <rect x="424" y="212" width="176" height="36" rx="18" fill="#14F1D9"/>
      <path d="M 336 392 L 404 336 L 680 576 V 324 L 764 368 V 656 L 680 700 L 336 404 Z" fill="#007ACC"/>
      <path d="M 336 620 L 680 324 L 764 368 L 404 680 L 336 620 Z" fill="#14F1D9"/>
      <rect x="192" y="388" width="68" height="248" rx="20" fill="#14F1D9"/>
      <circle cx="226" cy="328" r="34" fill="#34D399"/>
    </g>
  </g>
  <text x="64" y="234" fill="${fg}" font-family="-apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif" font-size="48" font-weight="700" letter-spacing="-1">iVisualStudio</text>
  <g transform="translate(64, 260)">
    <rect width="206" height="34" rx="17" fill="${pillFill}" stroke="${pillStroke}" stroke-opacity="${pillStrokeOp}"/>
    <circle cx="20" cy="17" r="4.5" fill="#34D399"/>
    <text x="34" y="22" fill="${pillText}" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="13" font-weight="600">codespace · demo</text>
  </g>

  <g transform="translate(640, 40)">
    <rect width="576" height="280" rx="14" fill="#0A0F18" stroke="${winStroke}" stroke-opacity="${winStrokeOp}" stroke-width="1.5"/>
    <path d="M 0 14 Q 0 0 14 0 H 562 Q 576 0 576 14 V 30 H 0 Z" fill="#111926"/>
    <circle cx="18" cy="15" r="5" fill="#FC6D26"/>
    <circle cx="36" cy="15" r="5" fill="#FBBF24"/>
    <circle cx="54" cy="15" r="5" fill="#34D399"/>
    <rect x="188" y="6" width="170" height="18" rx="9" fill="#0A0F18" stroke="#38BDF8" stroke-opacity="0.25"/>
    <text x="273" y="19" text-anchor="middle" fill="#9BB0C5" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="9.5">github.dev/ykz2111</text>

    <rect x="0" y="30" width="34" height="250" fill="#080D14"/>
    <g fill="none" stroke="#9BB0C5" stroke-width="1.5">
      <rect x="11" y="44" width="12" height="14" rx="2"/>
      <circle cx="17" cy="80" r="6"/>
      <path d="M 17 104 v 12 M 11 110 h 12"/>
      <rect x="11" y="132" width="12" height="12" rx="2"/>
      <path d="M 11 166 h 12 M 11 172 h 8"/>
    </g>
    <circle cx="24" cy="76" r="3" fill="#34D399"/>

    <rect x="34" y="30" width="150" height="250" fill="#0B1220"/>
    <text x="46" y="52" fill="#9BB0C5" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="9" font-weight="700" letter-spacing="1.5">EXPLORER</text>
    <g font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="10">
      <path d="M 46 66 l 4 4 l -4 4" fill="none" stroke="#9BB0C5" stroke-width="1.2"/>
      <rect x="56" y="66" width="10" height="8" rx="1.5" fill="#38BDF8" fill-opacity="0.7"/>
      <text x="72" y="74" fill="#F4F9FD">iVisualStudio</text>
      <rect x="62" y="86" width="8" height="8" rx="1.5" fill="#A855F7" fill-opacity="0.7"/>
      <text x="76" y="94" fill="#9BB0C5">brand</text>
      <rect x="62" y="106" width="8" height="8" rx="1.5" fill="#FBBF24" fill-opacity="0.8"/>
      <text x="76" y="114" fill="#9BB0C5">tokens.css</text>
      <rect x="62" y="126" width="8" height="8" rx="1.5" fill="#34D399" fill-opacity="0.8"/>
      <text x="76" y="134" fill="#6EE7B7">bootstrap.sh</text>
      <text x="168" y="134" fill="#6EE7B7" font-size="9">M</text>
      <rect x="62" y="146" width="8" height="8" rx="1.5" fill="#7DD3FC" fill-opacity="0.8"/>
      <text x="76" y="154" fill="#9BB0C5">README.md</text>
    </g>

    <rect x="184" y="30" width="392" height="26" fill="#080D14"/>
    <rect x="184" y="30" width="120" height="26" fill="#0A0F18"/>
    <rect x="184" y="30" width="120" height="2" fill="#14F1D9"/>
    <rect x="194" y="39" width="8" height="8" rx="1.5" fill="#34D399" fill-opacity="0.8"/>
    <text x="208" y="47" fill="#F4F9FD" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="10">bootstrap.sh</text>
    <text x="292" y="47" fill="#64748B" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="10">×</text>
    <rect x="314" y="39" width="8" height="8" rx="1.5" fill="#7DD3FC" fill-opacity="0.8"/>
    <text x="328" y="47" fill="#9BB0C5" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="10">README.md</text>

    <g font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="10.5">
      <g fill="#64748B" text-anchor="end">
        <text x="212" y="76">33</text>
        <text x="212" y="98">34</text>
        <text x="212" y="120">35</text>
        <text x="212" y="142">36</text>
        <text x="212" y="164">37</text>
        <text x="212" y="186">38</text>
        <text x="212" y="208">39</text>
        <text x="212" y="230">40</text>
        <text x="212" y="252">41</text>
      </g>
      <rect x="218" y="178" width="3" height="14" fill="#34D399"/>
      <text x="224" y="76"><tspan fill="#C4B5FD">if</tspan><tspan fill="#F4F9FD"> ! git clone </tspan><tspan fill="#6EE7B7">"$REPO"</tspan></text>
      <text x="240" y="98"><tspan fill="#7DD3FC">echo</tspan><tspan fill="#6EE7B7"> "✗ Failed"</tspan></text>
      <text x="240" y="120"><tspan fill="#C4B5FD">exit</tspan><tspan fill="#FBBF24"> 1</tspan></text>
      <text x="224" y="142" fill="#C4B5FD">fi</text>
      <text x="224" y="186"><tspan fill="#7DD3FC">echo</tspan><tspan fill="#6EE7B7"> "✓ Done"</tspan></text>
      <text x="224" y="230" fill="#64748B"># Run installer</text>
      <text x="224" y="252"><tspan fill="#C4B5FD">bash</tspan><tspan fill="#F4F9FD"> install.sh</tspan></text>
    </g>
  </g>
</svg>`;
}

function buildWorkspaceBgSvg() {
  return fs.readFileSync(path.join(BRAND_ROOT, "backgrounds", "ide-workspace-bg-dark.svg"), "utf8");
}

function buildIosWallpaperSvg() {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1179" height="2556" viewBox="0 0 1179 2556" role="img" aria-label="iVisualStudio iPhone OLED Lock Screen Wallpaper (1179x2556)">
  <defs>
    <radialGradient id="ipBg" gradientUnits="userSpaceOnUse" cx="590" cy="1278" r="1400">
      <stop offset="0%"   stop-color="#0E1B2A"/>
      <stop offset="50%"  stop-color="#05080E"/>
      <stop offset="100%" stop-color="#000000"/>
    </radialGradient>
    <pattern id="ipGrid" width="64" height="64" patternUnits="userSpaceOnUse">
      <path d="M 64 0 H 0 V 64" fill="none" stroke="#38BDF8" stroke-opacity="0.04" stroke-width="1"/>
    </pattern>
  </defs>
  <rect width="1179" height="2556" fill="url(#ipBg)"/>
  <rect width="1179" height="2556" fill="url(#ipGrid)"/>
  <g transform="translate(282, 970) scale(0.6)" opacity="0.16">${MINI_IDE_INNER}</g>
  <text x="590" y="2420" text-anchor="middle" fill="#38BDF8" fill-opacity="0.45" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="18" letter-spacing="4">GROOVE LABS // iVISUALSTUDIO MOBILE</text>
</svg>`;
}

async function main() {
  const sharp = loadSharp();

  const masterSvg = buildIdeMasterSvg();
  const microSvg = buildIdeMicroSvg();
  const monoSvg = buildIdeMonoSvg();
  const wmDark = buildWordmarkSvg({ lightMode: false });
  const wmLight = buildWordmarkSvg({ lightMode: true });
  const wmCompact = buildWordmarkSvg({ compact: true });
  const ogSvg = buildOgSvg();
  const sqSvg = buildSquareAnnouncementSvg();
  const bannerDark = buildRepoBannerSvg(false);
  const bannerLight = buildRepoBannerSvg(true);
  const wsBg = buildWorkspaceBgSvg();
  const iosWall = buildIosWallpaperSvg();

  const unclipped = masterSvg.replace(' clip-path="url(#tileClip)"', "");
  const fullBleedSvg = unclipped.replace(/<path\s+id="chassisRim"[\s\S]*?\/>/, "");
  const maskableSvg = fullBleedSvg.replace(
    '<g id="foregroundMark">',
    '<g id="foregroundMark" transform="translate(512 512) scale(0.76) translate(-512 -512)">',
  );

  // Canonical output is brand/ only; a sibling GROOVE-LABS-BRANDKIT checkout
  // is written when (and only when) it already exists — never created.
  const dirs = [BRAND_ROOT];
  if (fs.existsSync(GROOVE_KIT_ROOT)) dirs.push(path.join(GROOVE_KIT_ROOT, "ide-concept"));
  for (const outDir of dirs) {
    fs.mkdirSync(path.join(outDir, "backgrounds"), { recursive: true });
    fs.mkdirSync(path.join(outDir, "badges"), { recursive: true });
    fs.mkdirSync(path.join(outDir, "ios", "AppIcon.appiconset"), { recursive: true });

    fs.writeFileSync(path.join(outDir, "ide-icon.svg"), masterSvg);
    fs.writeFileSync(path.join(outDir, "ide-icon-micro.svg"), microSvg);
    fs.writeFileSync(path.join(outDir, "ide-icon-mono.svg"), monoSvg);
    fs.writeFileSync(path.join(outDir, "ide-wordmark-dark.svg"), wmDark);
    fs.writeFileSync(path.join(outDir, "ide-wordmark-light.svg"), wmLight);
    fs.writeFileSync(path.join(outDir, "ide-wordmark-compact.svg"), wmCompact);
    fs.writeFileSync(path.join(outDir, "og-image.svg"), ogSvg);
    fs.writeFileSync(path.join(outDir, "social-announcement-square.svg"), sqSvg);
    fs.writeFileSync(path.join(outDir, "repo-banner-dark.svg"), bannerDark);
    fs.writeFileSync(path.join(outDir, "repo-banner-light.svg"), bannerLight);
    fs.writeFileSync(path.join(outDir, "backgrounds", "ide-workspace-bg-dark.svg"), wsBg);
    fs.writeFileSync(path.join(outDir, "backgrounds", "ide-ios-wallpaper.svg"), iosWall);

    // Squircle PNGs 1024..64
    for (const s of [1024, 512, 256, 128, 64]) {
      await sharp(Buffer.from(masterSvg), { density: 300 })
        .resize(s, s, { kernel: sharp.kernel.lanczos3 })
        .png({ compressionLevel: 9 })
        .toFile(path.join(outDir, `ide-icon-${s}.png`));
    }

    // Micro PNGs 32 & 16 + favicon.ico
    const icoFrames = [];
    for (const s of [32, 16]) {
      const sized = microSvg.replace('width="1024" height="1024"', `width="${s}" height="${s}"`);
      const png = await sharp(Buffer.from(sized), { density: 72 }).png({ compressionLevel: 9 }).toBuffer();
      fs.writeFileSync(path.join(outDir, `ide-icon-${s}.png`), png);
      icoFrames.push({ size: s, png });
    }
    fs.writeFileSync(path.join(outDir, "favicon.ico"), encodeIco(icoFrames.sort((a, b) => a.size - b.size)));

    // Full-bleed & Maskable 24-bit RGB PNGs (for iOS AppIcon.appiconset & PWA)
    for (const { file, size, svg } of [
      { file: "apple-touch-icon.png", size: 180, svg: fullBleedSvg },
      { file: "icon-192.png", size: 192, svg: fullBleedSvg },
      { file: "icon-512.png", size: 512, svg: fullBleedSvg },
      { file: "icon-512-maskable.png", size: 512, svg: maskableSvg },
    ]) {
      await sharp(Buffer.from(svg), { density: 300 })
        .resize(size, size, { kernel: sharp.kernel.lanczos3 })
        .flatten({ background: "#04060A" })
        .png({ compressionLevel: 9 })
        .toFile(path.join(outDir, file));
    }

    // Complete Xcode iOS AppIcon.appiconset (24-bit RGB opaque PNGs per Apple HIG)
    const iosSizes = [1024, 180, 167, 152, 120, 87, 80, 60, 58, 40];
    for (const s of iosSizes) {
      await sharp(Buffer.from(fullBleedSvg), { density: 300 })
        .resize(s, s, { kernel: sharp.kernel.lanczos3 })
        .flatten({ background: "#04060A" })
        .png({ compressionLevel: 9 })
        .toFile(path.join(outDir, "ios", "AppIcon.appiconset", `AppIcon-${s}.png`));
    }
    fs.writeFileSync(
      path.join(outDir, "ios", "AppIcon.appiconset", "Contents.json"),
      JSON.stringify(
        {
          images: [
            { idiom: "ios-marketing", scale: "1x", size: "1024x1024", filename: "AppIcon-1024.png" },
            { idiom: "iphone", scale: "2x", size: "20x20", filename: "AppIcon-40.png" },
            { idiom: "iphone", scale: "3x", size: "20x20", filename: "AppIcon-60.png" },
            { idiom: "iphone", scale: "2x", size: "29x29", filename: "AppIcon-58.png" },
            { idiom: "iphone", scale: "3x", size: "29x29", filename: "AppIcon-87.png" },
            { idiom: "iphone", scale: "2x", size: "40x40", filename: "AppIcon-80.png" },
            { idiom: "iphone", scale: "3x", size: "40x40", filename: "AppIcon-120.png" },
            { idiom: "iphone", scale: "2x", size: "60x60", filename: "AppIcon-120.png" },
            { idiom: "iphone", scale: "3x", size: "60x60", filename: "AppIcon-180.png" },
            { idiom: "ipad", scale: "2x", size: "20x20", filename: "AppIcon-40.png" },
            { idiom: "ipad", scale: "2x", size: "29x29", filename: "AppIcon-58.png" },
            { idiom: "ipad", scale: "2x", size: "40x40", filename: "AppIcon-80.png" },
            { idiom: "ipad", scale: "2x", size: "76x76", filename: "AppIcon-152.png" },
            { idiom: "ipad", scale: "2x", size: "83.5x83.5", filename: "AppIcon-167.png" },
          ],
          info: { author: "xcode", version: 1 },
        },
        null,
        2,
      ) + "\n",
    );

    // Social, Repo & Background PNGs
    await sharp(Buffer.from(ogSvg), { density: 192 })
      .resize(1200, 630, { kernel: sharp.kernel.lanczos3 })
      .flatten({ background: "#04060A" })
      .png({ compressionLevel: 9 })
      .toFile(path.join(outDir, "og-image.png"));

    await sharp(Buffer.from(sqSvg), { density: 192 })
      .resize(1080, 1080, { kernel: sharp.kernel.lanczos3 })
      .flatten({ background: "#04060A" })
      .png({ compressionLevel: 9 })
      .toFile(path.join(outDir, "social-announcement-square.png"));

    await sharp(Buffer.from(bannerDark), { density: 192 })
      .resize(1280, 360, { kernel: sharp.kernel.lanczos3 })
      .png({ compressionLevel: 9 })
      .toFile(path.join(outDir, "repo-banner.png"));

    await sharp(Buffer.from(wsBg), { density: 144 })
      .resize(1920, 1080, { kernel: sharp.kernel.lanczos3 })
      .flatten({ background: "#030508" })
      .png({ compressionLevel: 9 })
      .toFile(path.join(outDir, "backgrounds", "ide-workspace-bg-fhd.png"));

    await sharp(Buffer.from(wsBg), { density: 144 })
      .resize(3840, 2160, { kernel: sharp.kernel.lanczos3 })
      .flatten({ background: "#030508" })
      .png({ compressionLevel: 9 })
      .toFile(path.join(outDir, "backgrounds", "ide-workspace-bg-4k.png"));

    await sharp(Buffer.from(iosWall), { density: 144 })
      .resize(1179, 2556, { kernel: sharp.kernel.lanczos3 })
      .flatten({ background: "#000000" })
      .png({ compressionLevel: 9 })
      .toFile(path.join(outDir, "backgrounds", "ide-ios-wallpaper.png"));

    // Badges
    const badges = [
      { file: "ios-testflight.svg", w: 198, bg: "#091524", stroke: "#38BDF8", fg: "#7DD3FC", label: "iOS 18+ · HIG NATIVE" },
      { file: "codespaces-ready.svg", w: 224, bg: "#091519", stroke: "#14F1D9", fg: "#7CF9E8", label: "CODESPACES + OPENVSCODE" },
      { file: "thumb-zone-ergonomics.svg", w: 214, bg: "#081611", stroke: "#34D399", fg: "#6EE7B7", label: "44PT+ THUMB-ZONE UX" },
      { file: "oled-zero-smear.svg", w: 204, bg: "#101324", stroke: "#8B5CF6", fg: "#C4B5FD", label: "OLED TRUE-BLACK · 60FPS" },
    ];
    for (const b of badges) {
      fs.writeFileSync(
        path.join(outDir, "badges", b.file),
        `<svg xmlns="http://www.w3.org/2000/svg" width="${b.w}" height="26" viewBox="0 0 ${b.w} 26" role="img" aria-label="${b.label}">
  <rect x="0.5" y="0.5" width="${b.w - 1}" height="25" rx="5" fill="${b.bg}" stroke="${b.stroke}" stroke-opacity="0.48"/>
  <circle cx="14" cy="13" r="3.5" fill="${b.stroke}"/>
  <text x="25" y="16.8" fill="${b.fg}" font-family="ui-monospace, SFMono-Regular, Menlo, monospace" font-size="11" font-weight="600" letter-spacing="0.7">${b.label}</text>
</svg>\n`,
      );
    }

    // @ui-design-system & @mobile-design Tokens (CSS + DTCG JSON)
    fs.writeFileSync(
      path.join(outDir, "tokens.css"),
      `/**
 * iVisualStudio — @ui-design-system & @mobile-design Tokens
 * Built for iOS OLED displays, 44pt/48pt Fitts' Law touch targets, and SF Pro / SF Mono Dynamic Type.
 * Semantic aliases (docs/DESIGN-PLAN.md §7) are var() references only — no hex is added here.
 */
:root {
  /* OLED & Machined Obsidian Surfaces (Battery-Conscious Dark Default) */
  --ide-bg-oled-true: #000000;
  --ide-bg-canvas: #05080E;
  --ide-bg-chassis: #0A0F18;
  --ide-bg-elevated: #111926;
  --ide-bg-thumb-bar: #131E2E;

  /* Semantic Inks (measured on #05080E: primary ~18.8:1, secondary ~8.9:1 — AA/AAA;
     muted ~4.2:1 — decorative use only, not body text) */
  --ide-ink-primary: #F4F9FD;
  --ide-ink-secondary: #9BB0C5;
  --ide-ink-muted: #64748B;

  /* Brand & IDE Signals */
  --ide-signal-azure: #38BDF8;
  --ide-signal-vscode: #007ACC;
  --ide-signal-cyan: #14F1D9;
  --ide-signal-emerald: #34D399;
  --ide-signal-violet: #A855F7;
  --ide-signal-amber: #FBBF24;
  --ide-signal-coral: #FC6D26;

  /* Semantic aliases (docs/DESIGN-PLAN.md §7 — adopted 2026-12-01, zero-drift rule) */
  --ide-surface-editor: var(--ide-bg-oled-true);
  --ide-surface-chrome: var(--ide-bg-canvas);
  --ide-surface-sheet: var(--ide-bg-elevated);
  --ide-surface-key: var(--ide-bg-thumb-bar);
  --ide-role-accent: var(--ide-signal-azure);
  --ide-role-live: var(--ide-signal-cyan);
  --ide-role-pass: var(--ide-signal-emerald);
  --ide-role-fail: var(--ide-signal-coral);
  --ide-role-warn: var(--ide-signal-amber);
  --ide-role-ai: var(--ide-signal-violet);
  --ide-role-legacy: var(--ide-signal-vscode);
  --ide-text-primary: var(--ide-ink-primary);
  --ide-text-secondary: var(--ide-ink-secondary);
  --ide-text-disabled: var(--ide-ink-muted);

  /* iOS HIG Touch & Safe-Area Ergonomics (@mobile-design) */
  --ide-hit-min-ios: 44px;
  --ide-hit-recommended: 48px;
  --ide-hit-gap-min: 8px;
  --ide-safe-top-island: 59px;
  --ide-safe-bottom-home: 34px;

  /* 8pt Spatial Grid (@ui-design-system) */
  --ide-space-1: 4px;
  --ide-space-2: 8px;
  --ide-space-3: 12px;
  --ide-space-4: 16px;
  --ide-space-6: 24px;
  --ide-space-8: 32px;

  /* iOS Dynamic Type Scale (SF Pro & SF Mono) */
  --ide-font-sans: "SF Pro Text", "SF Pro Display", -apple-system, BlinkMacSystemFont, sans-serif;
  --ide-font-mono: "SF Mono", "JetBrains Mono", ui-monospace, Menlo, monospace;
  --ide-type-large-title: 34px;
  --ide-type-title-1: 28px;
  --ide-type-title-2: 22px;
  --ide-type-headline: 17px;
  --ide-type-body: 17px;
  --ide-type-code: 13.5px;
  --ide-type-caption: 12px;

  /* Fixed line boxes (DESIGN.md §3 — the 30/16-row arithmetic depends on these) */
  --ide-type-code-leading: 22px;
  --ide-type-body-leading: 24px;
  --ide-type-caption-leading: 16px;

  /* Display tracking (DESIGN.md §3 — track-tight on the two display sizes only) */
  --ide-type-large-title-tracking: -0.022em;
  --ide-type-title-1-tracking: -0.015em;
}
`,
    );

    fs.writeFileSync(
      path.join(outDir, "design-tokens.json"),
      `{
  "$schema": "https://tr.designtokens.org/format/",
  "meta": {
    "project": "iVisualStudio",
    "organization": "Groove Labs // YkZ21",
    "platform": "iOS 18+ (iPhone & iPad)",
    "generator": "brand/scripts/build-ide-brandkit.mjs",
    "skillsApplied": [
      "ui-design-system",
      "mobile-design",
      "claude-design"
    ]
  },
  "color": {
    "oledTrueBlack": { "$value": "#000000", "$type": "color" },
    "obsidianCanvas": { "$value": "#05080E", "$type": "color" },
    "chassis": { "$value": "#0A0F18", "$type": "color" },
    "elevatedSurface": { "$value": "#111926", "$type": "color" },
    "thumbBar": { "$value": "#131E2E", "$type": "color" },
    "inkPrimary": { "$value": "#F4F9FD", "$type": "color" },
    "inkSecondary": { "$value": "#9BB0C5", "$type": "color" },
    "inkMuted": { "$value": "#64748B", "$type": "color" },
    "electricSky": { "$value": "#38BDF8", "$type": "color" },
    "vscodeAzure": { "$value": "#007ACC", "$type": "color" },
    "phosphorCyan": { "$value": "#14F1D9", "$type": "color" },
    "safeEmerald": { "$value": "#34D399", "$type": "color" },
    "irisViolet": { "$value": "#A855F7", "$type": "color" },
    "signalAmber": { "$value": "#FBBF24", "$type": "color" },
    "signalCoral": { "$value": "#FC6D26", "$type": "color" }
  },
  "alias": {
    "surface": {
      "editor": { "$value": "{color.oledTrueBlack}", "$type": "color" },
      "chrome": { "$value": "{color.obsidianCanvas}", "$type": "color" },
      "sheet": { "$value": "{color.elevatedSurface}", "$type": "color" },
      "key": { "$value": "{color.thumbBar}", "$type": "color" }
    },
    "role": {
      "accent": { "$value": "{color.electricSky}", "$type": "color" },
      "live": { "$value": "{color.phosphorCyan}", "$type": "color" },
      "pass": { "$value": "{color.safeEmerald}", "$type": "color" },
      "fail": { "$value": "{color.signalCoral}", "$type": "color" },
      "warn": { "$value": "{color.signalAmber}", "$type": "color" },
      "ai": { "$value": "{color.irisViolet}", "$type": "color" },
      "legacy": { "$value": "{color.vscodeAzure}", "$type": "color" }
    },
    "text": {
      "primary": { "$value": "{color.inkPrimary}", "$type": "color" },
      "secondary": { "$value": "{color.inkSecondary}", "$type": "color" },
      "disabled": { "$value": "{color.inkMuted}", "$type": "color" }
    }
  },
  "ergonomics": {
    "minTouchTarget": { "$value": "44px", "$type": "dimension" },
    "recommendedTouchTarget": { "$value": "48px", "$type": "dimension" },
    "minTargetGap": { "$value": "8px", "$type": "dimension" },
    "safeTopIsland": { "$value": "59px", "$type": "dimension" },
    "safeBottomHome": { "$value": "34px", "$type": "dimension" },
    "primaryThumbZone": { "$value": "bottom-arc-35-percent", "$type": "string" },
    "haptics": {
      "keyTap": { "$value": "UIImpactFeedbackGenerator(.light)", "$type": "string" },
      "commandRun": { "$value": "UIImpactFeedbackGenerator(.medium)", "$type": "string" },
      "buildSuccess": { "$value": "UINotificationFeedbackGenerator(.success)", "$type": "string" },
      "failure": { "$value": "UINotificationFeedbackGenerator(.error)", "$type": "string" }
    }
  },
  "space": {
    "step-1": { "$value": "4px", "$type": "dimension" },
    "step-2": { "$value": "8px", "$type": "dimension" },
    "step-3": { "$value": "12px", "$type": "dimension" },
    "step-4": { "$value": "16px", "$type": "dimension" },
    "step-6": { "$value": "24px", "$type": "dimension" },
    "step-8": { "$value": "32px", "$type": "dimension" }
  },
  "typography": {
    "largeTitle": {
      "$value": { "fontFamily": "\"SF Pro Text\", \"SF Pro Display\", -apple-system, BlinkMacSystemFont, sans-serif", "fontSize": "34px", "fontWeight": 700, "lineHeight": 1.2, "letterSpacing": "-0.022em" },
      "$type": "typography"
    },
    "title1": {
      "$value": { "fontFamily": "\"SF Pro Text\", \"SF Pro Display\", -apple-system, BlinkMacSystemFont, sans-serif", "fontSize": "28px", "fontWeight": 700, "lineHeight": 1.2, "letterSpacing": "-0.015em" },
      "$type": "typography"
    },
    "title2": {
      "$value": { "fontFamily": "\"SF Pro Text\", \"SF Pro Display\", -apple-system, BlinkMacSystemFont, sans-serif", "fontSize": "22px", "fontWeight": 600, "lineHeight": 1.25, "letterSpacing": "0" },
      "$type": "typography"
    },
    "headline": {
      "$value": { "fontFamily": "\"SF Pro Text\", \"SF Pro Display\", -apple-system, BlinkMacSystemFont, sans-serif", "fontSize": "17px", "fontWeight": 600, "lineHeight": 1.35, "letterSpacing": "0" },
      "$type": "typography"
    },
    "body": {
      "$value": { "fontFamily": "\"SF Pro Text\", \"SF Pro Display\", -apple-system, BlinkMacSystemFont, sans-serif", "fontSize": "17px", "fontWeight": 400, "lineHeight": "24px", "letterSpacing": "0" },
      "$type": "typography"
    },
    "code": {
      "$value": { "fontFamily": "\"SF Mono\", \"JetBrains Mono\", ui-monospace, Menlo, monospace", "fontSize": "13.5px", "fontWeight": 400, "lineHeight": "22px", "letterSpacing": "0" },
      "$type": "typography"
    },
    "caption": {
      "$value": { "fontFamily": "\"SF Pro Text\", \"SF Pro Display\", -apple-system, BlinkMacSystemFont, sans-serif", "fontSize": "12px", "fontWeight": 400, "lineHeight": "16px", "letterSpacing": "0" },
      "$type": "typography"
    }
  },
  "brand": {
    "accent": { "$value": "#38BDF8", "$type": "color" },
    "accentBlade": { "$value": "#007ACC", "$type": "color" },
    "pillar": { "$value": "#14F1D9", "$type": "color" },
    "statusDot": { "$value": "#34D399", "$type": "color" },
    "iconTile": { "$value": "#0A0F18", "$type": "color" }
  }
}` + "\n",
    );

    fs.writeFileSync(
      path.join(outDir, "site.webmanifest"),
      JSON.stringify(
        {
          name: "iVisualStudio — Pocket VS Code & Codespaces for iOS",
          short_name: "iVisualStudio",
          description: "Mobile iOS IDE for GitHub Codespaces, OpenVSCode Server, SSH DevContainers, and OpenCode agents.",
          start_url: "./",
          scope: "./",
          display: "standalone",
          background_color: "#05080E",
          theme_color: "#05080E",
          icons: [
            { src: "./icon-192.png", sizes: "192x192", type: "image/png", purpose: "any" },
            { src: "./icon-512.png", sizes: "512x512", type: "image/png", purpose: "any" },
            { src: "./icon-512-maskable.png", sizes: "512x512", type: "image/png", purpose: "maskable" },
          ],
        },
        null,
        2,
      ) + "\n",
    );
  }

  console.log("Built the iVisualStudio full identity pack in", BRAND_ROOT);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
