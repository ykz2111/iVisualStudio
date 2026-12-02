#!/usr/bin/env python3
"""Build the 54-system design specimen sheet as a standalone HTML file.

Reads the popular-web-designs template specs and writes
brand/design-system-samples.html — a self-contained page (no network, no
external fonts or scripts) showing one themed card per system.

Usage:  python3 brand/scripts/build-design-system-samples.py
"""

import colorsys
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[2]
TEMPLATES = pathlib.Path(
    "~/.config/opencode/skills/creative/popular-web-designs/templates"
).expanduser()
OUT = ROOT / "brand" / "design-system-samples.html"

# Category per system, from the catalog table in the skill.
CATEGORIES = {
    "AI & Machine Learning": [
        "Claude (Anthropic)",
        "Cohere",
        "ElevenLabs",
        "MiniMax",
        "Mistral AI",
        "Ollama",
        "OpenCode",
        "Replicate",
        "Runway",
        "Together AI",
        "xAI",
        "VoltAgent",
    ],
    "Developer Tools": [
        "Cursor",
        "Expo",
        "Linear",
        "Lovable",
        "Mintlify",
        "PostHog",
        "Raycast",
        "Resend",
        "Sentry",
        "Supabase",
        "Superhuman",
        "Vercel",
        "Warp",
        "Zapier",
    ],
    "Infrastructure & Cloud": [
        "ClickHouse",
        "Composio",
        "HashiCorp",
        "MongoDB",
        "Sanity",
        "Stripe",
    ],
    "Design & Productivity": [
        "Airtable",
        "Cal.com",
        "Clay",
        "Figma",
        "Framer",
        "Intercom",
        "Miro",
        "Notion",
        "Pinterest",
        "Webflow",
    ],
    "Fintech & Crypto": ["Coinbase", "Kraken", "Revolut", "Wise"],
    "Enterprise & Consumer": [
        "Airbnb",
        "Apple",
        "BMW",
        "IBM",
        "NVIDIA",
        "SpaceX",
        "Spotify",
        "Uber",
    ],
}

# One-line character per system, from the catalog table in the skill.
STYLES = {
    "Airbnb": "Warm coral accent, photography-driven, rounded UI",
    "Airtable": "Colorful, friendly, structured data aesthetic",
    "Apple": "Premium white space, SF Pro, cinematic imagery",
    "BMW": "Dark premium surfaces, precise engineering aesthetic",
    "Cal.com": "Clean neutral UI, developer-oriented simplicity",
    "Claude (Anthropic)": "Warm terracotta accent, clean editorial layout",
    "Clay": "Organic shapes, soft gradients, art-directed layout",
    "ClickHouse": "Yellow-accented, technical documentation style",
    "Cohere": "Vibrant gradients, data-rich dashboard aesthetic",
    "Coinbase": "Clean blue identity, trust-focused, institutional feel",
    "Composio": "Modern dark with colorful integration icons",
    "Cursor": "Sleek dark interface, gradient accents",
    "ElevenLabs": "Dark cinematic UI, audio-waveform aesthetics",
    "Expo": "Dark theme, tight letter-spacing, code-centric",
    "Figma": "Vibrant multi-color, playful yet professional",
    "Framer": "Bold black and blue, motion-first, design-forward",
    "HashiCorp": "Enterprise-clean, black and white",
    "IBM": "Carbon design system, structured blue palette",
    "Intercom": "Friendly blue palette, conversational UI patterns",
    "Kraken": "Purple-accented dark UI, data-dense dashboards",
    "Linear": "Ultra-minimal dark-mode, precise, purple accent",
    "Lovable": "Playful gradients, friendly dev aesthetic",
    "MiniMax": "Bold dark interface with neon accents",
    "Mintlify": "Clean, green-accented, reading-optimized",
    "Miro": "Bright yellow accent, infinite canvas aesthetic",
    "Mistral AI": "French-engineered minimalism, purple-toned",
    "MongoDB": "Green leaf branding, developer documentation focus",
    "Notion": "Warm minimalism, serif headings, soft surfaces",
    "NVIDIA": "Green-black energy, technical power aesthetic",
    "Ollama": "Terminal-first, monochrome simplicity",
    "OpenCode": "Developer-centric dark theme, full monospace",
    "Pinterest": "Red accent, masonry grid, image-first",
    "PostHog": "Playful branding, developer-friendly dark UI",
    "Raycast": "Sleek dark chrome, vibrant gradient accents",
    "Replicate": "Clean white canvas, code-forward",
    "Resend": "Minimal dark theme, monospace accents",
    "Revolut": "Sleek dark interface, gradient cards, fintech precision",
    "Runway": "Cinematic dark UI, media-rich layout",
    "Sanity": "Red accent, content-first editorial layout",
    "Sentry": "Dark dashboard, data-dense, pink-purple accent",
    "SpaceX": "Stark black and white, full-bleed imagery, futuristic",
    "Spotify": "Vibrant green on dark, bold type, album-art-driven",
    "Stripe": "Signature purple gradients, weight-300 elegance",
    "Supabase": "Dark emerald theme, code-first developer tool",
    "Superhuman": "Premium dark UI, keyboard-first, purple glow",
    "Together AI": "Technical, blueprint-style design",
    "Uber": "Bold black and white, tight type, urban energy",
    "Vercel": "Black and white precision, Geist font system",
    "VoltAgent": "Void-black canvas, emerald accent, terminal-native",
    "Warp": "Dark IDE-like interface, block-based command UI",
    "Webflow": "Blue-accented, polished marketing site aesthetic",
    "Wise": "Bright green accent, friendly and clear",
    "xAI": "Stark monochrome, futuristic minimalism, full monospace",
    "Zapier": "Warm orange, friendly illustration-driven",
}

# Template file stem -> display name, where they differ.
FILE_TO_NAME = {
    "cal": "Cal.com",
    "claude": "Claude (Anthropic)",
    "linear.app": "Linear",
    "mistral.ai": "Mistral AI",
    "opencode.ai": "OpenCode",
    "runwayml": "Runway",
    "together.ai": "Together AI",
    "voltagent": "VoltAgent",
    "x.ai": "xAI",
}

# The brand accent for each system, read from its template file and verified
# by hand. A "most saturated hex" heuristic is not used: several templates
# list data-visualisation colours ahead of the brand accent, and some
# (Figma, xAI, SpaceX) are genuinely near-monochrome.
ACCENTS = {
    "Airbnb": "#ff385c",
    "Airtable": "#1b61c9",
    "Apple": "#0071e3",
    "BMW": "#1c69d4",
    "Cal.com": "#0099ff",
    "Claude (Anthropic)": "#c96442",
    "Clay": "#84e7a5",
    "ClickHouse": "#faff69",
    "Cohere": "#1863dc",
    "Coinbase": "#0052ff",
    "Composio": "#0007cd",
    "Cursor": "#cf2d56",
    "ElevenLabs": "#7fffff",
    "Expo": "#0d74ce",
    "Figma": "#0acf83",
    "Framer": "#0099ff",
    "HashiCorp": "#7b42bc",
    "IBM": "#0f62fe",
    "Intercom": "#ff5600",
    "Kraken": "#7132f5",
    "Linear": "#5e6ad2",
    "Lovable": "#3b82f6",
    "MiniMax": "#1456f0",
    "Mintlify": "#18e299",
    "Miro": "#5b76fe",
    "Mistral AI": "#fa520f",
    "MongoDB": "#00ed64",
    "NVIDIA": "#76b900",
    "Notion": "#0075de",
    "Ollama": "#ffffff",
    "OpenCode": "#007aff",
    "Pinterest": "#e60023",
    "PostHog": "#f54e00",
    "Raycast": "#ff6363",
    "Replicate": "#ea2804",
    "Resend": "#ff5900",
    "Revolut": "#e23b4a",
    "Runway": "#7d848e",
    "Sanity": "#0052ef",
    "Sentry": "#c2ef4e",
    "SpaceX": "#f0f0fa",
    "Spotify": "#1ed760",
    "Stripe": "#533afd",
    "Supabase": "#3ecf8e",
    "Superhuman": "#714cb6",
    "Together AI": "#ef2cc1",
    "Uber": "#0000ee",
    "Vercel": "#0070f3",
    "VoltAgent": "#00d992",
    "Warp": "#353534",
    "Webflow": "#146ef5",
    "Wise": "#9fe870",
    "Zapier": "#ff4f00",
    "xAI": "#ffffff",
}

# Extra swatches for templates whose palette is expressed in rgb() rather
# than hex, so the card still shows a representative range.
EXTRA_SWATCHES = {
    "Figma": ["#000000", "#ffffff", "#0acf83", "#f24e1e", "#a259ff", "#1abcfe"],
}


def _rel_lum(hex_str):
    h = hex_str.lstrip("#")
    out = []
    for i in (0, 2, 4):
        v = int(h[i : i + 2], 16) / 255
        out.append(v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4)
    return 0.2126 * out[0] + 0.7152 * out[1] + 0.0722 * out[2]


def _hexes(text):
    """Hex colours in document order, plus rgb()/rgba() literals.

    rgb() values are only used when the template has no hex palette at all,
    otherwise they append stray greys to an otherwise correct palette.
    """
    seen, order = set(), []
    for m in re.finditer(r"#([0-9a-fA-F]{6})\b", text):
        h = "#" + m.group(1).lower()
        if h not in seen:
            seen.add(h)
            order.append(h)
    if order:
        return order
    for m in re.finditer(r"rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})", text):
        r, g, b = (int(m.group(i)) for i in (1, 2, 3))
        if not all(v <= 255 for v in (r, g, b)):
            continue
        h = "#%02x%02x%02x" % (r, g, b)
        if h not in seen:
            seen.add(h)
            order.append(h)
    return order


def _fonts(text):
    primary = re.search(r"\*\*Primary:\*\*\s*`([^`]+)`", text)
    mono = re.search(r"\*\*Mono:\*\*\s*`([^`]+)`", text)
    return (
        primary.group(1) if primary else "system-ui",
        mono.group(1) if mono else "system monospace stack",
    )


def _accent(candidates):
    """Most chromatic hex that is neither near-white nor near-black."""
    best, best_score = None, 0.0
    for h in candidates[:24]:
        hh = h.lstrip("#")
        r, g, b = (int(hh[i : i + 2], 16) / 255 for i in (0, 2, 4))
        _, l, s = colorsys.rgb_to_hls(r, g, b)
        if s < 0.30 or l < 0.12 or l > 0.90:
            continue
        score = s * (1.0 - abs(l - 0.5))
        if score > best_score:
            best, best_score = h, score
    return best


def _display_name(stem):
    """Map a template file stem to its catalogue display name."""
    if stem in FILE_TO_NAME:
        return FILE_TO_NAME[stem]
    known = {n.lower(): n for n in STYLES}
    return known.get(stem.lower(), stem)


def extract():
    systems = []
    for path in sorted(TEMPLATES.glob("*.md")):
        stem = path.stem
        name = _display_name(stem)
        text = path.read_text(encoding="utf-8")
        swatches = _hexes(text)
        if not swatches:
            continue
        primary, mono = _fonts(text)
        swatches = EXTRA_SWATCHES.get(name) or swatches[:8]
        accent = ACCENTS.get(name) or _accent(swatches) or swatches[0]
        category = next(
            (c for c, names in CATEGORIES.items() if name in names), "Uncategorised"
        )
        systems.append(
            {
                "n": name,
                "c": category,
                "s": STYLES.get(name, ""),
                "f": primary,
                "m": mono,
                "w": swatches[:8],
                "a": accent,
            }
        )
    return systems


# Real font name -> local stack that approximates it (no network in the sheet).
FONT_STACKS = {
    "Inter": '-apple-system, BlinkMacSystemFont, "Segoe UI", system-ui, sans-serif',
    "DM Sans": '"DM Sans", -apple-system, BlinkMacSystemFont, "Segoe UI", system-ui, sans-serif',
    "Geist": '"Geist", -apple-system, BlinkMacSystemFont, system-ui, sans-serif',
    "Geist Mono": '"Geist Mono", ui-monospace, SFMono-Regular, Menlo, monospace',
    "JetBrains Mono": '"JetBrains Mono", ui-monospace, SFMono-Regular, Menlo, monospace',
    "IBM Plex Sans": '"IBM Plex Sans", -apple-system, BlinkMacSystemFont, system-ui, sans-serif',
    "IBM Plex Mono": '"IBM Plex Mono", ui-monospace, SFMono-Regular, Menlo, monospace',
    "Space Grotesk": '"Space Grotesk", -apple-system, BlinkMacSystemFont, system-ui, sans-serif',
    "Rubik": '"Rubik", -apple-system, BlinkMacSystemFont, system-ui, sans-serif',
    "Source Sans 3": '"Source Sans 3", -apple-system, BlinkMacSystemFont, system-ui, sans-serif',
    "Source Code Pro": '"Source Code Pro", ui-monospace, SFMono-Regular, Menlo, monospace',
    "system-ui": '-apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif',
}
MONO_DEFAULT = "ui-monospace, SFMono-Regular, Menlo, monospace"


def stack_for(name):
    if not name:
        return FONT_STACKS["system-ui"]
    return FONT_STACKS.get(
        name, f'"{name}", -apple-system, BlinkMacSystemFont, system-ui, sans-serif'
    )


def mono_stack_for(name):
    if not name or "system" in name.lower():
        return MONO_DEFAULT
    if "Mono" in name:
        return FONT_STACKS.get(name, f'"{name}", {MONO_DEFAULT}')
    return MONO_DEFAULT


systems = extract()

payload = []
for s in systems:
    payload.append(
        {
            "n": s["n"],
            "c": s["c"],
            "s": s["s"],
            "f": s["f"],
            "m": s.get("m") or "",
            "w": s["w"],
            "a": s["a"],
            "fs": stack_for(s["f"]),
            "ms": mono_stack_for(s.get("m") or s["f"]),
        }
    )

# Category order is fixed so the sheet reads consistently between builds.
CATEGORY_ORDER = [
    "AI & Machine Learning",
    "Developer Tools",
    "Infrastructure & Cloud",
    "Design & Productivity",
    "Fintech & Crypto",
    "Enterprise & Consumer",
]
payload.sort(
    key=lambda p: (
        CATEGORY_ORDER.index(p["c"]) if p["c"] in CATEGORY_ORDER else 99,
        p["n"],
    )
)

data_json = json.dumps(payload, separators=(",", ":"))
n = len(payload)

html = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>54 design systems, sampled</title>
<style>
  /* Chrome follows the Intercom template: warm cream canvas, off-black text,
     oat borders, Fin Orange as the single accent, sharp geometry, no shadows.
     The sample cards inside still wear each catalogued system's own palette. */
  :root {
    --foreground: #111111;
    --muted-foreground: #7b7b78;
    --border: #dedbd6;
    --primary: #ff5600;
    --card: #faf9f6;
    --paper: #faf9f6;
    --ink-80: #313130;
    --ink-60: #626260;
    --sand: #d3cec6;
  }
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html { -webkit-text-size-adjust: 100%; }
  body {
    background: var(--paper);
    color: var(--foreground);
    font-family: 'Inter', system-ui, -apple-system, 'Segoe UI', Roboto, sans-serif;
    line-height: 1.5;
    -webkit-font-smoothing: antialiased;
  }
  header.page { padding: 56px 40px 8px; max-width: 1280px; margin: 0 auto; }
  h1 {
    font-size: 56px; font-weight: 400; line-height: 1.00;
    letter-spacing: -1.6px; color: var(--foreground);
  }
  .lede { color: var(--ink-60); font-size: 16px; max-width: 66ch; margin-top: 16px; line-height: 1.5; }
  .lede + .lede { margin-top: 8px; }
  .scope { max-width: 66ch; color: var(--muted-foreground); font-size: 14px; line-height: 1.4; }
  .scope code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 13px; }
  .controls { display: flex; flex-wrap: wrap; gap: 12px; align-items: center; margin: 32px 0 4px; }
  .chips { display: flex; flex-wrap: wrap; gap: 6px; }
  .chip {
    background: transparent; color: var(--foreground);
    border: 1px solid var(--border); border-radius: 6px;
    padding: 6px 12px; font-size: 14px; font-family: inherit;
    cursor: pointer; letter-spacing: normal;
  }
  .chip:hover { border-color: var(--ink-60); }
  .chip[aria-pressed="true"] {
    background: var(--foreground); color: var(--card); border-color: var(--foreground);
  }
  .chip .count { opacity: .55; margin-left: 6px; font-variant-numeric: tabular-nums; font-size: 13px; }
  .chip, .search { transition: border-color 120ms ease, background-color 120ms ease, color 120ms ease; }
  .search {
    background: transparent; color: var(--foreground);
    border: 1px solid var(--border); border-radius: 6px;
    padding: 6px 12px; font-size: 14px; width: 220px; font-family: inherit;
  }
  .search::placeholder { color: var(--muted-foreground); }
  .search:hover { border-color: var(--ink-60); }
  .chip:focus-visible, .search:focus-visible { outline: 2px solid var(--primary); outline-offset: 2px; }
  main { max-width: 1280px; margin: 0 auto; padding: 0 40px 80px; }
  .group { margin-top: 48px; }
  .group-head {
    display: flex; align-items: baseline; gap: 12px;
    border-bottom: 1px solid var(--border); padding-bottom: 12px;
  }
  .group-head h2 {
    font-size: 24px; font-weight: 400; line-height: 1.00;
    letter-spacing: -0.48px; color: var(--foreground);
  }
  .group-head .n {
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 12px; color: var(--muted-foreground);
    text-transform: uppercase; letter-spacing: 0.8px;
  }
  .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(272px, 1fr)); gap: 16px; margin-top: 20px; }
  .sys {
    border-radius: 8px; padding: 20px;
    display: flex; flex-direction: column; gap: 12px;
    border: 1px solid rgba(128,128,128,.20);
  }
  .sys:hover { border-color: rgba(128,128,128,.42); }
  .sys .name {
    font-size: 32px; font-weight: 400; line-height: 1.00;
    letter-spacing: -0.96px;
  }
  .sys .style { font-size: 14px; font-weight: 300; line-height: 1.40; opacity: .72; }
  .swatches { display: flex; gap: 4px; flex-wrap: wrap; }
  .sw { width: 24px; height: 24px; border-radius: 4px; border: 1px solid rgba(128,128,128,.25); }
  .specimen { display: flex; align-items: baseline; gap: 10px; }
  .specimen .aa { font-size: 28px; font-weight: 400; line-height: 1.00; letter-spacing: -0.4px; }
  .fonts {
    font-size: 12px; font-weight: 400; line-height: 1.30; opacity: .78;
    text-transform: uppercase; letter-spacing: 0.6px;
  }
  .btnrow { display: flex; gap: 8px; align-items: center; margin-top: auto; flex-wrap: wrap; }
  .btn {
    font-size: 14px; font-weight: 400; font-family: inherit; line-height: 1.43;
    padding: 8px 14px; border-radius: 4px; cursor: default; border: 1px solid transparent;
    white-space: nowrap; transition: transform 120ms ease;
  }
  .btn.ghost { background: transparent; border-color: currentColor; opacity: .55; }
  .btn:hover { transform: scale(1.1); }
  .btn:active { transform: scale(0.85); }
  .accent-hex {
    font-size: 12px; opacity: .55; font-variant-numeric: tabular-nums;
    text-transform: uppercase; letter-spacing: 0.6px;
    margin-top: 10px;
  }
  .empty { color: var(--muted-foreground); font-size: 16px; padding: 48px 0; }
  footer { max-width: 1280px; margin: 0 auto; padding: 0 40px 64px; }
  footer p {
    color: var(--muted-foreground); font-size: 12px;
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    text-transform: uppercase; letter-spacing: 0.8px;
    border-top: 1px solid var(--border); padding-top: 16px;
  }
  @media (max-width: 640px) {
    header.page, main, footer { padding-left: 20px; padding-right: 20px; }
    h1 { font-size: 36px; letter-spacing: -1px; }
    .sys .name { font-size: 24px; letter-spacing: -0.6px; }
    .search { width: 100%; }
  }
  @media (prefers-reduced-motion: reduce) {
    .chip, .search, .sys, .btn { transition: none; }
    .btn:hover, .btn:active { transform: none; }
  }
</style>
</head>
<body>
<header class="page">
  <h1>54 design systems, sampled</h1>
  <p class="lede">Palette and type specimens from the popular-web-designs catalog. Every swatch and accent is read from that system&rsquo;s own template spec file.</p>
  <p class="lede">Fonts are approximated with local stacks, so a card shows the nearest installed face while naming the real one. Two honest limits: the sheet has no network access, and near-monochrome systems (SpaceX, xAI, Ollama) sample as exactly what they are.</p>
  <p class="lede scope">These are other products&rsquo; colours, shown on purpose as reference. The hexes here are not iVisualStudio tokens and must never be copied into <code>tokens.css</code>, <code>design-tokens.json</code>, the Swift theme, or the studio &mdash; those stay bound to the 15 canonical brand values.</p>
  <div class="controls">
    <div class="chips" id="chips" role="group" aria-label="Filter by category"></div>
    <input class="search" id="q" type="search" placeholder="Search systems" aria-label="Search systems">
  </div>
</header>
<main id="root"></main>
<footer>
  <p id="summary"></p>
</footer>
<script>
const DATA = __DATA__;

const CATS = [];
DATA.forEach(function (s) { if (CATS.indexOf(s.c) === -1) CATS.push(s.c); });

function relLum(hex) {
  const h = hex.replace("#", "");
  const c = [0, 2, 4].map(function (i) {
    const v = parseInt(h.slice(i, i + 2), 16) / 255;
    return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
  });
  return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
}
function contrast(a, b) {
  const l1 = relLum(a), l2 = relLum(b);
  return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05);
}
// Pick the best-contrast foreground from white, near-black, and pure black.
// Pure black is included because a few mid-tone accents (Replicate #ea2804,
// Revolut #e23b4a) fall in the dead zone where neither white nor #111114
// reaches WCAG AA 4.5:1.
function on(bg) {
  const candidates = ["#ffffff", "#111114", "#000000"];
  let best = candidates[0], bestRatio = 0;
  candidates.forEach(function (c) {
    const r = contrast(bg, c);
    if (r > bestRatio) { bestRatio = r; best = c; }
  });
  return best;
}

function esc(str) {
  return String(str).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function card(s) {
  const bg = s.w[0];
  const fg = on(bg);
  const accFg = on(s.a);
  const sw = s.w.map(function (h) {
    return '<span class="sw" style="background:' + h + '" title="' + h + '"></span>';
  }).join("");
  const monoName = s.m && s.m.indexOf("system") !== 0 ? s.m : "";
  const fontLine = esc(s.f) + (monoName ? " &middot; " + esc(monoName) : "");
  return '<article class="sys" style="background:' + bg + ';color:' + fg + ';font-family:' + s.fs + '">'
    + '<h3 class="name">' + esc(s.n) + '</h3>'
    + '<p class="style">' + esc(s.s) + '</p>'
    + '<div class="swatches">' + sw + '</div>'
    + '<div class="specimen"><span class="aa">Aa</span><span class="fonts" style="font-family:' + s.ms + '">' + fontLine + '</span></div>'
    + '<div class="btnrow">'
      + '<span class="btn" style="background:' + s.a + ';color:' + accFg + '">Get started</span>'
      + '<span class="btn ghost">Sign in</span>'
    + '</div>'
    + '<span class="accent-hex" style="font-family:' + s.ms + '">' + s.a + '</span>'
    + '</article>';
}

let filter = "All";
let query = "";
const root = document.getElementById("root");
const summary = document.getElementById("summary");

function render() {
  const q = query.trim().toLowerCase();
  const visible = DATA.filter(function (s) {
    const inCat = filter === "All" || s.c === filter;
    const hit = !q || s.n.toLowerCase().indexOf(q) !== -1 || s.s.toLowerCase().indexOf(q) !== -1 || s.c.toLowerCase().indexOf(q) !== -1;
    return inCat && hit;
  });
  const cats = filter === "All" ? CATS : [filter];
  let html = "";
  let shown = 0;
  cats.forEach(function (cat) {
    const rows = visible.filter(function (s) { return s.c === cat; });
    if (!rows.length) return;
    shown += rows.length;
    html += '<section class="group"><div class="group-head"><h2>' + esc(cat) + '</h2><span class="n">' + rows.length + ' system' + (rows.length === 1 ? '' : 's') + '</span></div>'
      + '<div class="grid">' + rows.map(card).join("") + '</div></section>';
  });
  if (!shown) html = '<p class="empty">No system matches that search.</p>';
  root.innerHTML = html;
  summary.textContent = shown + " of " + DATA.length + " systems shown"
    + (filter === "All" ? " across " + CATS.length + " categories" : " in " + filter)
    + ". Source: " + "popular-web-designs" + " template files.";
}

const chips = document.getElementById("chips");
chips.innerHTML = [["All", DATA.length]].concat(CATS.map(function (c) {
  return [c, DATA.filter(function (s) { return s.c === c; }).length];
})).map(function (pair) {
  const c = pair[0], n = pair[1];
  return '<button type="button" class="chip" data-cat="' + esc(c) + '" aria-pressed="' + (c === "All") + '">'
    + esc(c) + '<span class="count">' + n + '</span></button>';
}).join("");

chips.addEventListener("click", function (e) {
  const b = e.target.closest(".chip");
  if (!b) return;
  filter = b.dataset.cat;
  chips.querySelectorAll(".chip").forEach(function (c) { c.setAttribute("aria-pressed", String(c === b)); });
  render();
});
document.getElementById("q").addEventListener("input", function (e) { query = e.target.value; render(); });

render();
</script>
</body>
</html>
""".replace("__DATA__", data_json)

OUT.write_text(html)
print(f"wrote {OUT} ({len(html):,} bytes, {n} systems)")
