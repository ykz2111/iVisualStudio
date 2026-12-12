# iVisualStudio — Brand, Xcode AppIcon, Workspace & Announcement Kit

Complete identity and design-system asset pack for **iVisualStudio**, built in the **Groove Labs // YkZ21** visual system and engineered with `@ui-design-system` + `@mobile-design`.

## Asset Inventory (`iVisualStudio/brand/`)

| File / Directory | Dimensions / Format | Purpose |
|---|---|---|
| `ide-icon.svg` | Vector (`1024×1024`) | Architectural master icon — Titanium iPhone bezel + Dynamic Island + 3D folded VS Code Azure/Cyan ribbon + `i` touch-cursor pillar. |
| `ide-icon-micro.svg` | Vector (`64u` lattice) | Pixel-snapped micro master (`16px` & `32px`) — integer grid alignment, zero blur filters. |
| `ide-icon-mono.svg` | Vector (`currentColor`) | Single-ink stencil mark for CLI headers, docs, and SF Symbol-style masks. |
| `ios/AppIcon.appiconset/` | Xcode Asset Catalog | Complete iOS/iPadOS `Contents.json` covering every iPhone and iPad slot + opaque 24-bit RGB PNGs (`1024`, `180`, `167`, `152`, `120`, `87`, `80`, `60`, `58`, `40`). |
| `ide-wordmark-dark.svg` | Vector (`960×220`) | Horizontal lockup for dark UI & docs (pure vector wordmark outlines). |
| `ide-wordmark-light.svg` | Vector (`960×220`) | Horizontal lockup for daylight/paper surfaces. |
| `ide-wordmark-compact.svg` | Vector (`660×112`) | Compact navbar header lockup (`currentColor` wordmark). |
| `og-image.svg` / `og-image.png` | Vector & `1200×630` RGB PNG | OpenGraph link preview card featuring an iPhone 16 Pro running a live Codespace + thumb bar. |
| `social-announcement-square.svg` / `.png` | Vector & `1080×1080` RGB PNG | 1:1 launch announcement post for X/Twitter, LinkedIn, and Discord. |
| `repo-banner-dark.svg` / `repo-banner-dark.png` | Vector & `1280×360` PNG | Dark GitLab / GitHub README hero masthead. |
| `repo-banner-light.svg` / `repo-banner-light.png` | Vector & `1280×360` PNG | Daylight paper README hero masthead for `<picture>` switching. |
| `repo-banner.png` | `1280×360` PNG | Generated dark masthead used by the repository README. |
| `backgrounds/ide-workspace-bg-dark.svg` / `-4k.png` / `-fhd.png` | Vector, `3840×2160` 4K & `1920×1080` FHD PNG | Desktop & Codespace workspace background wallpaper. |
| `backgrounds/ide-ios-wallpaper.svg` / `.png` | Vector & `1179×2556` PNG | Native iPhone OLED lock/home screen wallpaper. |
| `badges/*.svg` | Vector (`26px` height) | `ios-testflight.svg`, `codespaces-ready.svg`, `thumb-zone-ergonomics.svg`, `oled-zero-smear.svg`. |
| `buttons/*.svg` + `buttons/playground.html` | Vector (`2×` SVG) + standalone editor | Five original line-glyph connection badges. Edit labels, glyphs, palette and width, then export scalable SVG or 2×/4×/8× PNG in the [button playground](./buttons/playground.html). See [button status and trademark notes](./buttons/mapicons.md). |
| `badges/alternatives/` | 12 SVG + 12 PNG variants, `manifest.json` | Badge set `B1` Codespaces, `B2` TestFlight, `B3` OLED, `B4` Thumb zone × families `a` outline, `b` split, `c` minimal. The repository README uses `B2a`, `B1a`, `B4a`, `B3a`. |
| `tokens.css` & `design-tokens.json` | CSS & W3C DTCG JSON | 8pt spacing scale, iOS Dynamic Type scale, 44pt/48pt touch tokens, OLED color tokens, and haptic mapping. |
| `studio/playground-v2.html` | Standalone HTML, no network | The bench: a modernised rebuild of `studio/playground.html` with depth on every panel — an **Asset lab** for the 19 marks, banners and wallpapers, and a **Brand kit** bench that derives the company lockup, owner avatar, signature, monogram seal, calling card, email signature and app tile from one seed and motif. Live brief with copy, SVG and 2×/4×/8× PNG export. |
| `studio/playground-v5.html` | Standalone HTML, no network | The 47-asset control bench: 34 original marks, banners and wallpapers plus a 13-item iVisualStudio collection. Every control is live; projects, looks, undo/redo and SVG/PNG/kit exports stay local. This is also the source for the Asset Workbench embedded in `ide-mobile-studio.html`. |
| `studio/asset-forge.html` | Standalone HTML, no network | The asset forge, v6. Every visual the app and its launch need in one bench: 26 assets, including App Store and Play store art, with four Apple system typefaces (SF Pro Display, SF Pro Text, SF Pro Rounded, SF Mono) set separately for title and caption. Each asset shows its WCAG text contrast and whether it uses brand tokens only. Exports SVG, PNG, a per-asset kit ZIP (for the app icon, a complete iOS AppIcon set and web icons), a ZIP of every asset with its brief, and a design-generator brief. Opens v5 projects. |
| `studio/playground-v4.html` | Standalone HTML, no network | The bench, all-in-one: one **Brand identity** panel drives all 26 marks, banners and kit pieces, and each item can detach a single style field. **Every element takes a photo** — meshed into the plate, into its mark, or both, with fit, zoom, focal point, opacity, blend mode and a brand duotone. Save the whole bench (identity, photo, per-item overrides) as a project JSON and open it again; export SVG, 2×/4×/8× PNG and a live brief. |
| `studio/surface-kit.html` | Standalone HTML, no network | The **surface kit**: one seed (name, initials or glyph, palette, type, texture) draws 27 surfaces at once — iOS/Android/maskable icons, favicon, monogram, avatar, menu-bar glyph, wordmark, lockup, release pill, email header, repository banner, GitHub social preview, docs header, Open Graph card, square post, story, profile header, App Store shot, Play feature and icon, launch screen, empty state, onboarding card, tab glyph and desktop wallpaper. Each surface shows its platform size, WCAG contrast, safe-zone and stroke checks, with platform-crop and safe-zone overlays and a 16/32/64/128 legibility ladder. Exports SVG, 1×/2×/3× PNG, or one kit ZIP (every SVG, the complete iOS AppIcon set with `Contents.json`, web icons and manifest, head/README/Xcode snippets, brief and seed). Serves as the landing page on GitHub and GitLab Pages. |
| `design-system-samples.html` | Standalone HTML, no network | Specimen sheet for the 54 `popular-web-designs` reference systems. Each card is themed from that system's own template spec — real palette swatches, real accent, and the real font named on the card. The page chrome follows the Intercom template: warm cream canvas, oat borders, Fin Orange accent, 4px buttons, no shadows. Filter by category or search by name. Self-contained: no external fonts, scripts, or requests. |

The connection pill in the announcement artwork reads `codespace · demo`. It is a demo label, not a measured latency.

The sample sheet shows *other products'* colours on purpose, as reference. Those hexes are not iVisualStudio tokens and must never be copied into `tokens.css`, `design-tokens.json`, the Swift theme, or the studio — those stay bound to the 15 canonical brand values.

## Rebuilding All Assets

```bash
node brand/scripts/build-ide-brandkit.mjs
python3 brand/scripts/build-design-system-samples.py
```

## Testing the Studio

From the repository root with Node.js 24, build the deployment artifact first, then install the browser test dependencies and run the smoke suite.

```bash
cd brand
npm ci
npx playwright install chromium
npm test
```

Set `STUDIO_CHROMIUM_PATH` to an existing Chromium executable to use that browser. The suite checks the simulator at 320, 390, and 1280 px, including terminal feedback, the studio sheets, browser persistence, and asset downloads.


## Public playground suite

The web-suite primary is BASE-2 optical micro, recorded separately from native selections in `selected/selection.json`. The build regenerates the web identity from the micro generator; never patch generated assets manually.

From the repository root, run `npm install` then `npm run build`. Sharp 0.35.6 is a build-only dependency for identity rasterization. The published output contains no npm packages, accounts or backend. `scripts/build-pages.py` remains a compatibility entry point to this same Node build.

The build checks JavaScript syntax and internal resources, extracts page scripts, applies a local-only CSP, and regenerates the Workbench engine from the v5 source. Shared runtime, navigation and accessibility styles are in `studio/shared/`. Surface Kit and SVG Bones have portable project backups; the benches retain their legacy JSON formats.

To test the actual deployment artifact: install the existing `brand/` test dependencies, run `npx playwright install --with-deps chromium firefox webkit` there, then `STUDIO_ROOT=dist PW_BROWSER=chromium npm --prefix brand test` from the root (repeat with firefox and webkit). CI gates Pages deployment on these checks. Device download and screen-reader acceptance remains a manual release check; see `docs/PLAYGROUND-RELEASE.md` in the repository root.
