# Web IDE Port Plan — the VS Code web surface inside iVisualStudio

Status: design decision, 2026-12. Companion to `docs/IOS-PORT-PLAN.md` §3 and §5.
This document wins on *how the browser IDE is hosted*; the build plan still wins
on *what gets built*.

The surface it governs is `ios/iDE/WebWorkspaceView.swift` (S14), reached from
`ContentView`'s `.web` case for GitLab Web IDE, OpenVSCode Server, VS Code for
the Web and a Codespace's Web IDE.

---

## 1. What is actually being ported

The thing in the browser is not "a web page". It is the VS Code workbench: a
Monaco editor plus five chrome regions — title bar, activity bar, primary
sidebar, panel, status bar. Porting it means giving those regions a native
shape that survives a 6.1" screen and VoiceOver. It does not mean reimplementing
Monaco.

Three levels exist. Only one is worth building.

| | **L1 · Thin shell** (shipped today) | **L2 · Hybrid workbench** (recommended) | **L3 · Native reconstruction** |
|---|---|---|---|
| Webview | Full-bleed VS Code in WebKit | VS Code keeps Monaco only | none |
| Chrome | native 44 pt host strip, reload | native title/status/utility chrome + keyboard bar + palette | activity bar, tree, tabs, panel all native |
| Touch cost | fights the web UI at 390 pt | tuned per region | tuned, but it is a second editor |
| VoiceOver | web content is one container | every affordance has a native twin | fully accessible |
| Effort | done | days to weeks | months, and it converges on the native app |
| Verdict | stop here | **build this** | reject |

L3 is rejected for the same reason the port plan rejects a webview *wrapper*:
it duplicates the native editor against guideline 4.2 instead of complementing
it. L2 keeps Monaco as the rendering engine for remote workspaces and moves
everything the phone and VoiceOver actually need into SwiftUI.

---

## 2. The accessibility contract

This is the constraint that picks L2, so it comes before the UI.

`WKWebView` exposes its page as a single accessible container. Monaco
virtualizes its text layer, so its caret, gutter and folds are not reliably
reachable by VoiceOver, and Dynamic Type does not reflow content the app does
not own. No amount of work inside the webview fixes that.

Therefore the contract is: **every capability reachable from the web surface
has a native, accessible route within one action.**

| Capability in the web IDE | Native twin |
|---|---|
| Read or change file text | Open in native editor against the same mirror (`ContentView` file route) |
| Run a command | Native command palette (`ios/iDE/CommandPaletteSheet.swift`) posting into the page |
| Find a file | Palette's Files section over `WorkspaceContent.allTextFiles` |
| Type symbols and Mac shortcuts | Keyboard accessory strip (§3) |
| Know what is connected | `ConnectionPill` / host strip, not the web status bar |

Three rules follow:

1. The web surface never becomes the only route to editing text. If the mirror
   cannot be opened natively, the host is not supported for editing, and the app
   says so instead of silently degrading.
2. The strip and the palette are real native accessibility citizens: 44 pt
   minimum targets, 48 pt for the coding bar, 8 pt gaps, `accessibilityLabel` on
   every key, `.isSelected` on an armed modifier, and an announcement when a
   command is sent or refused.
3. Reduce Motion suppresses the strip's press and selection animations; contrast
   comes from `brand/tokens.css` only, never from a literal.

---

## 3. The keyboard accessory strip

### 3.1 Hosting — why it is not an `inputAccessoryView`

The editor strip is a `UIInputView` assigned to `UITextView.inputAccessoryView`
(`ios/iDE/KeyboardAccessoryBar.swift`, installed in `EditorTextView.swift` and
`TerminalSheet.swift`). `WKWebView` does not expose `inputAccessoryView`; its
editable content lives in private subviews.

So over the web surface the strip is a SwiftUI bar anchored to the keyboard:

- `WebWorkspaceView` gains `.safeAreaInset(edge: .bottom)` with the strip, and
  the strip's visibility follows `keyboardLayoutGuide`.
- It is hidden when the keyboard is down, unless the user pinned it.
- It respects `IDESettings.keyboardToolbarEnabled` like the other two contexts.
- Height 48 pt (coding bar), target 44 pt, gap 8 pt — unchanged from the design
  contract.

Hardware keyboards are a separate path: `UIKeyCommand` registrations on the host
view are intended to open the native palette for `⌘⇧P` and `⌘P`. Whether a
hardware ⌘ press reaches the focused `WKWebView` before a host `UIKeyCommand`
is not verified; W2 checks precedence on device. The strip exists for the
software keyboard, where the ⌘ glyph does not exist at all.

### 3.2 Modifier model

`KeyboardModifierState` currently carries `ctrl`, `alt`, `shift`
(`ios/iDE/KeyboardShortcutModels.swift`). Mac shortcuts need meta:

- add `meta` to `KeyboardModifierState`;
- add `KeyboardAccessoryAction.meta`;
- add `.commandCombo(meta:ctrl:alt:shift:character:)`;
- add `.openPalette`.

Sticky semantics stay exactly as they are in
`KeyboardAccessoryController.trigger`: tap a modifier to arm it, tap a key to
spend it, arming is one-shot and clears after use.

### 3.3 Default web keys

Three rows on iPhone portrait, one scrolling row on iPad (where a hardware
keyboard is usually present). `⌘` is drawn, never the word "Command".

| Row | Keys |
|---|---|
| Modifiers | `⌘` `⌃` `⌥` `⇧` `Esc` `Tab` |
| Editing | `⌘C` `⌘V` `⌘X` `⌘Z` `⇧⌘Z` `⌘A` `⌘S` |
| VS Code | `⌘P` `⌘⇧P` `` ⌃` `` `⌘F` `⌘W` `⌘/` `←` `↑` `↓` `→` `Hide` |

`⌘P` and `⌘⇧P` open the **native** palette (quick open and commands), not the
page's own overlay: the page's overlay is not accessible, and the native one can
search files the app already has.

No chord is invented. Every entry above is a real VS Code binding on macOS, and
`⌘/` (toggle line comment) is the one developers miss most in a browser editor.

### 3.4 Reaching the page

A small bridge script is injected on `didFinish` and kept for the life of the
page:

- **Text** — `document.execCommand('insertText', false, text)`, which Monaco's
  hidden textarea is expected to accept (confirmed in W2).
- **Keys** — `KeyboardEvent` dispatched at the focused element with
  `bubbles: true, cancelable: true`, the real `key`/`code`/`keyCode`, and the
  `metaKey`/`ctrlKey`/`altKey`/`shiftKey` flags set. Returns whether anything
  called `preventDefault`.
- **Clipboard** — `⌘C` and `⌘V` do **not** go through the page. They read and
  write `UIPasteboard` natively. `navigator.clipboard` may be gated by a user
  gesture and a permission prompt in `WKWebView`; routing through `UIPasteboard`
  avoids depending on that (unverified until W2).

Order of resolution for a key: a native action if the app can do it better, then
the page event, then nothing plus an announcement.

### 3.5 Stated limits

Synthetic events are `isTrusted: false`. Most workbench bindings accept them;
some hosts and some iOS gestures do not. This is why the strip is a
convenience layer and not the contract: the bridge reports "sent" or "not
handled" per host, and the native editor is the guaranteed path. Each host
(vscode.dev, OpenVSCode Server, Codespaces) is verified once on device and the
result recorded in §6.

---

## 4. One palette, two backends

`CommandPaletteSheet` already lists native commands and files and is presented
from the editor. It gains a backend:

- `native` — as today.
- `web` — commands posted through the bridge, or the palette keystroke when the
  host exposes no command entry point.

Rows carry a small chip naming the backend, so a user never wonders whether a
command touched the local mirror or the remote page. The sheet keeps its
`NavigationStack`, `.searchable` field, 44 pt rows and `.medium` detent.

---

## 5. Out of scope

- Scraping the workbench DOM to rebuild a native tree or tabs.
- An extension host, `.vsix`, or any downloaded code that changes app features
  (guideline 2.5.2).
- Pixel-streaming a remote desktop (4.2.7(e)).
- A native clone of Monaco, or a second syntax engine.

---

## 6. Phasing and acceptance

**W1 — model and chrome (no device).**
`meta` + `.commandCombo` + `.openPalette` in the shortcut model, a `.web` case
in `KeyboardAccessoryContext`, default web keys, the strip hosted in
`WebWorkspaceView`, the palette backend field, Settings context picker gains
"Web IDE", and `describe(_:)` covers the new actions.
*Accept:* the seven SwiftPM suites stay green, and the strip renders with the
documented hit geometry.

**W2 — device verification.**
The shortcut matrix from §3.3 exercised against all three hosts; VoiceOver pass
on the strip and the palette; Reduce Motion; 200 pt Dynamic Type on the bar;
contrast check in every theme.
*Accept:* a recorded table of host × shortcut → sent / not handled.

**W3 — fallbacks.**
Per-host capability probe, the "sent to the page / not handled" announcement,
and the `Open in native editor` hand-off from a web workspace.

---

## 7. Risks

| Risk | Mitigation |
|---|---|
| A host ignores synthetic ⌘ keys | Per-host verification (§6 W2); native palette and native editor stay authoritative |
| Strip fights the web keyboard for focus | Attach to `keyboardLayoutGuide`, never steal first responder; test the iPad floating keyboard |
| Clipboard permission prompts break paste | Route ⌘C/⌘V through `UIPasteboard` only |
| Two palettes confuse users | `⌘P`/`⌘⇧P` always open the native palette; the page overlay is never advertised |
| Scope creep back into L3 | The gate question: does this make editing on a phone better *than the native editor*? If yes, build it natively instead of in the webview |
