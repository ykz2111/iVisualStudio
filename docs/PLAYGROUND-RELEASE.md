# Playground release checks

## Scope

Public, local-only HTML playground suite. Surface Kit is the landing route on FreeMilk and both Pages hosts. BASE-2 optical micro is the web identity. No credentials, uploads, AI service or changes to the native iOS product. Legacy editors and project formats remain available. Archived sources and the large untracked regenerated Studio are not the release source.

## Build and verification

- Root: `npm install` and `npm run build` produce `dist/` and run the Chromium suite in the build environment. `npm run build:static` produces only the artifact; CI runs each browser separately after this step.
- Build-time only: pinned Sharp 0.35.6. Browser runtime has no third-party dependency.
- Build gates: classic JavaScript syntax, internal HTML resources, regenerated v5 Workbench engine, script extraction and CSP.
- Tests: `npm --prefix brand ci`, then install Playwright browsers in `brand/`. Run `STUDIO_ROOT=dist PW_BROWSER=chromium npm --prefix brand test`; repeat with Firefox/WebKit.
- Existing smoke tests plus suite tests cover starts at 320/390/768/1280 px, new-page rendering, SVG validity, unsafe-markup rejection, custom PNG dimensions, kit snapshots, JSON restoration and landing navigation. CI failures block both Pages deploy jobs.

## Runtime guarantees

- Drawing, imports and exports remain in the browser. CSP permits local blob/data reads but blocks HTTP API calls, frames and plugins.
- Raw Workbench SVGs are parsed and checked before applying, restoring or exporting. Scripts, foreign content and external resources are rejected. Only the supported SVG subset is accepted; unsupported content is not silently stripped.
- Shared rasterizer bounds exports to 16 million pixels and 8192 px per side, handles missing canvas/encoder support and times out after 15 seconds.
- Surface Kit takes a snapshot before its cancellable ZIP operation; later edits are not reverted. The kit includes raster social previews and versioned seed JSON.
- The prompt mapper is deterministic, not an AI model. IDE connectivity/build indicators are demonstrations, not live service measurements.
- Browser storage is not a permanent backup. Save project JSON before clearing data or moving to a different host. Storage is isolated by origin; switching from GitHub to GitLab or FreeMilk does not carry drafts automatically.
- Offline reload/installability and guaranteed cross-platform font identity are not promised. System-font SVG text remains editable and may render differently on another OS.

## Manual release acceptance

Do not infer these from a successful static build:

- [ ] iPhone Safari / FreeMilk: SVG, PNG and ZIP downloads open in Files; repeated/cancelled exports leave the editor usable.
- [ ] iPad portrait/landscape: keyboard navigation and focused controls stay visible above toolbars.
- [ ] VoiceOver: sensible reading order, labelled controls, useful errors and no modal focus escape.
- [ ] Text zoom: primary flows remain operable at 200%; reduced-motion settings are respected.
- [ ] Inspect BASE-2 at 16, 32, 64 and 128 px on light/dark surroundings.
- [ ] Validate actual iOS asset catalogs and Android layers in the target platform tools before store submission. A safe-zone hint is not platform certification.
- [ ] Run long/unbroken/non-Latin labels and each legacy project's import fixtures.

## Deployment

GitHub and GitLab default-branch pipelines build the same artifact and deploy only after browser checks. FreeMilk Run/publish_preview builds that artifact for the private preview. Publish in FreeMilk Project Details updates the public FreeMilk link. Do not equate a pushed commit or built preview with a passing device acceptance checklist.
