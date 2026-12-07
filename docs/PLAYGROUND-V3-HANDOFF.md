# Playground v3 handoff

Status: **in progress, not runnable yet.** `brand/studio/playground-v3.html` loads `./playground-v3.js`, which does not exist yet, so the page shows no working UI until that file is written.

## Request

Take `brand/studio/playground-v2.html` as the source and build a better, more customisable, all-in-one playground using the `ui-design`, `design-an-interface`, `apple-design` and `ui-ux-pro-max` skills. Follow-up requirements:

- Every element should offer image incorporation: a photo can be meshed into the critical parts of each graphic deliverable.

## Done

- Read the v2 source (`brand/studio/playground-v2.html`, 1283 lines), the button playground, the smoke test (`brand/scripts/studio-smoke.test.cjs`), the brand README, `brand/tokens.css`, the Pages workflow and `scripts/build-pages.py`.
- Confirmed Pages copies the whole `brand/studio` folder, so v3 publishes at `/brand/studio/playground-v3.html` with no build change.
- Loaded the `ui-design`, `design-an-interface`, `apple-design` and `ui-ux-pro-max` skills and read their guidance.
- Created `brand/studio/playground-v3.html`: masthead, project bar (undo, save, load, reset all), deliverables rail with filter, editor stage with drop hint, collapsible inspector sections (Content, Style, Photo meshing, Presets and saved looks, Export), a brand-identity column, and the brief panel. Built on the `tokens.css` variables. Has a reduced-motion block, 44px touch targets, labelled controls and an SVG source view.
- Created `brand/studio/playground-v3-art.js`: the artwork engine, exposed as `window.IVSArt`. It ports every v2 renderer (badges, plaques, icons, wordmark, banners, wallpapers, sticker, lockup, avatar, signature, seal, card, email signature, app tile) and adds photo meshing (see below).

## Photo meshing (in `playground-v3-art.js`)

One photo can be placed under any deliverable, shown only through a chosen target:

- `plate`: the background behind the artwork, with a surface scrim.
- `mark`: the glyph, tile, monogram or avatar shape.
- `rim`: a meshed edge on the outline, using a mask.
- `all`: all three.

Tone options are natural, mono, tinted (ramp from black to the accent) and duotone (ramp from the surface to the accent), applied as SVG filters. Opacity and zoom are set per deliverable. The photo is embedded as a data URL, so exported SVG and PNG files stay self-contained. Only `data:image/png|jpeg|webp;base64` URLs pass the check.

## Not done

- `brand/studio/playground-v3-js` editor script: state, bindings, catalogue and presets, looks, undo, photo loading (FileReader, downscale), drag to frame, project save and load, SVG and PNG export, brief, and the call to `selectAsset`.
- Setting `c.artW`, `c.artH`, `c.fx`, `c.fy`, `c.photo`, `c.meshZoom`, `c.meshOpacity`, `c.mesh`, `c.meshTone`, `c.hasPhoto` on the resolved settings object. The art engine reads these but nothing sets them yet.
- The `ui-ux-pro-max` search script. It needs a shell, which this chat does not have, so its checklist was applied by hand, not by the script. Its `--design-system` output was not persisted.
- `ui-design` UX Pilot step. The UX Pilot MCP tools are not connected in this chat, so no canvas designs or mockups were made.
- `design-an-interface` step. The skill calls for 3+ radically different designs compared side by side. Only one direction was built, so no comparison was made.
- Smoke tests for v3 in `brand/scripts/studio-smoke.test.cjs` (320, 390 and 1280 px: renders, no overflow, every deliverable exports valid SVG at the right size, photo mesh appears in output, project round trip, PNG transparency).
- Adding a v3 entry to `brand/README.md`.
- Running anything. No build, test or browser run has happened; nothing here is verified.

## Extras (beyond the request)

- A "Bench v2" link in the v3 masthead, so v2 stays reachable.
- A project file format for saving and restoring every deliverable plus the brand identity.
- Saved looks (named presets stored in the project).
- Per-control reset that shows only when a value differs from its default.

## Yet to do (in order)

1. Write `brand/studio/playground-v3.js` covering the list above.
2. Set the missing `c.*` fields in one `resolveSettings()` function, then call `IVSArt.buildSVG`.
3. Open the page in a browser at 320, 390 and 1280 px and fix layout and console errors. Use `inspect_website` or `npm test` in `brand/` through the brand-smoke CI workflow.
4. Add v3 cases to `studio-smoke.test.cjs` and run CI (`.github/workflows/brand-smoke.yml`).
5. Update `brand/README.md` with the v3 entry.
6. Optionally run the `ui-ux-pro-max` search and `design-an-interface` comparison once a shell or UX Pilot is available.

## Risks

- `main` is the Pages branch (`.github/workflows/pages.yml`). Pushing this commit publishes an incomplete `playground-v3.html` that fails to load its script. v2 is untouched.
- `playground-v3-art.js` has not been executed. Its SVG output is unchecked.
