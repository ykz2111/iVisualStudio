# Team lead handoff — connection badges, native app, and site

## Decision and scope

The product is a native iOS workspace first, not a remote-desktop wrapper. The current editor is a `UITextView`-based implementation; the Runestone architecture in `IOS-PORT-PLAN.md` is a proposal, not the current editor. Native GitHub and SSH workspaces, the editor, and the task/terminal surfaces are described in the implementation-status section of `README.md`. `docs/DESIGN-PLAN.md` is the screen contract; `docs/APP-REVIEW-NOTES.md` is the release checklist. The interactive HTML studio is a prototype, not proof of native functionality.

**Current instruction: skip JetBrains.** There is no JetBrains badge or connection added by this work. Older roadmap/marketing text still mentions Gateway as a possible browser fallback; this is inaccurate: [JetBrains describes Gateway as a desktop app](https://www.jetbrains.com/remote-development/gateway/). Do not advertise a Gateway connection in the iOS app or add back the badge. Schedule a separate copy/roadmap correction if the exclusion is permanent.

## What this change provides

- `brand/buttons/`: five original geometric SVG badges (Codespaces, GitLab Web IDE, OpenVSCode Server, SSH DevContainers, Visual Studio) and `playground.html`. The editor changes text, geometric glyph, canonical palette colour, background and width; SVG and 2×/4×/8× PNG exports are generated in the browser. Exports are downloads, not writes into the repository; no pre-rendered PNGs are checked in. `mapicons.md` records exactly where the badges are used.
- `ios/iDE/ConnectScreen.swift`: Codespaces and GitLab headers remain; an OpenVSCode section opens an existing **HTTPS** browser editor, and an informational Visual Studio section explains that the Windows IDE is unavailable on iOS. Its button opens the separate VS Code for the Web product, not Visual Studio. The SSH section can connect to an existing SSH-enabled container but does not create one. Section headers now have accessible labels. Assets are in `ios/iDE/Assets.xcassets`.
- `site/index.html` links to the button editor. `scripts/build-pages.py` copies the editor and its five SVGs into `public/brand/buttons` for both GitHub and GitLab Pages. `README.md` and `brand/README.md` link to the source editor.
- `.github/workflows/brand-smoke.yml` runs the existing Playwright studio tests plus the new editor preview/export tests on Ubuntu for `appalpha`/`main` pushes and PRs to `main`. The iOS workflow (`ios.yml`) and Pages workflow (`pages.yml`) run on `main`, not on `appalpha` pushes.

## Evidence and known limits

- The `iDE` simulator scheme built successfully after the Connection screen changes. That is a compilation gate, **not** a device interaction, live provider, or visual QA result.
- `python3 scripts/build-pages.py` built the site on the remote build Mac. A static check parsed all five published SVGs, compared them byte-for-byte with sources, verified the landing-page link, and `node --check` accepted the playground script.
- The existing Playwright Chromium binary crashed when started on the remote build Mac (SIGSEGV before any test ran). The Linux GitHub Actions job is the browser gate; check its result after pushing. Do not mark the visual/export tests as passed until that check is green. Inspect exported PNG dimensions, glyph alignment, text clipping, and both dark/light iOS appearances on an actual viewer.
- Source assets use generic glyphs, not provider logos. Read [GitHub brand guidance](https://brand.github.com/foundations/logo), [GitLab trademark guidance](https://handbook.gitlab.com/handbook/marketing/brand-experience/trademark-guidelines/), and [Microsoft brand guidance](https://www.microsoft.com/en-us/legal/intellectualproperty/trademarks) before shipping. This is a risk reduction, not a legal clearance. Especially review GitLab's required trademark notice and whether names and colours suggest endorsement.
- The live GitHub Pages site deploys only from `main`. Pushing `appalpha` makes source available for review but **does not publish the editor to the public site**. Do not give the public editor URL as working until deployment succeeds. GitLab CI likewise deploys the default branch. The brand kit generator (`brand/scripts/build-ide-brandkit.mjs`) does not generate these buttons; editing/regenerating the kit does not replace them.

## Instructions to the team lead — next development gates

1. **Own the branch and release scope.** Review the badge/Connect/site diff separately from the prior `7339c01` connection-flow/architecture change. Ask for review/merge of `appalpha` into `main` only after CI and QA; make sure both Pages mirrors publish `brand/buttons/playground.html` and the SVGs. Coordinate changes to the iOS app and website so product claims never outrun actual functionality.
2. **Require a browser QA pass.** Run the Linux `Brand studio smoke` check, then manually test the editor at 320, 390 and desktop widths; select all five buttons, change each field, reset, export SVG and 2×/4×/8× PNG, inspect the files and keyboard/VoiceOver accessibility. Check Safari/iOS, where SVG-to-canvas download behaviour can differ from Chromium. If static PNGs are required for distribution, explicitly commission and check in approved exports; the current source provides on-demand export only.
3. **Require native connection QA.** On iPhone and iPad, inspect section headers under VoiceOver, Dynamic Type and both appearances; test valid/invalid HTTPS URLs; open an existing OpenVSCode Server; verify Visual Studio copy/VS Code for the Web destination; test existing Codespaces, GitLab and SSH flows (including first-use fingerprint) with disposable accounts. Do not promise JetBrains, native OpenVSCode transport, or container provisioning.
4. **Protect secrets and auth.** Review device-flow OAuth permissions, Keychain and session lifetime, clipboard handling, WebKit sign-in persistence, provider redirects, HTTPS enforcement and remote-host trust. Never put demo credentials, client secrets or access tokens in source, reports or CI logs. Audit the existing remotes' credential storage separately from product features.
5. **Resolve release claims.** Work through `docs/APP-REVIEW-NOTES.md`: native-first experience, privacy manifest, iPhone/iPad interaction, extensions/signing, App Review demo and export compliance. Update the older planning text that currently implies Gateway works in a mobile webview. Obtain a human brand/legal sign-off before public promotion or App Store submission.

## Roles and ownership (people can hold more than one role)

| Role | Immediate assignment and exit criterion |
|---|---|
| Team lead / product owner | Set the exclusion policy, decide when the branch is ready for main, track the four gates above, approve public claims. |
| iOS engineer | Own `ConnectScreen.swift`, WebKit/SSH/OAuth behaviour and VoiceOver; native simulator + real-device acceptance with disposable remote hosts. |
| Web/brand engineer | Own `brand/buttons/`, `site/index.html`, Pages build and exports; responsive Safari/Chromium check and approved artwork asset inventory. |
| QA and accessibility engineer | Reproduce URL/sign-in/download flows, test at phone/iPad widths and Dynamic Type, report evidence and regressions rather than only build success. |
| Security/provider engineer | Review OAuth scopes, token/key lifecycle, HTTPS/host validation, untrusted key flow and WebKit isolation; sign off on threat boundaries. |
| Release/DevOps engineer | Own `brand-smoke.yml`, existing iOS CI and both Pages pipelines; verify deployment of main and signed build checklist. |
| Brand/legal reviewer | Confirm provider naming, attribution, non-affiliation and the generic glyphs do not mislead; approve storefront/README presentation. |

**Handoff rule:** Do not merge or ship based on a successful compile alone; record browser CI, native interaction, security and brand decisions with the reviewed commit.
