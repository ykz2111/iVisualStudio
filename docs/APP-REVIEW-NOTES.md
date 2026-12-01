# App Review Notes — iVisualStudio

Use these notes with the App Store submission. They answer the "is this a thin
client for cloud-based apps" question before a reviewer has to ask it. Claims
here follow `README.md` ("Current Implementation Status") and
`docs/IOS-PORT-PLAN.md` §5.

## Native editor first

iVisualStudio is a SwiftUI app with its own editor. The default surface is a native
`UITextView` editor with a line-number gutter, find and replace, undo/redo,
indent helpers and a thumb coding bar. Files are edited on the device or in a
local mirror of a GitHub or SSH workspace, then synced or committed by an
explicit action.

Guideline 4.2.7(e) rules out thin clients for cloud-based apps. iVisualStudio does not
stream a remote screen and does not wrap a website. Remote VS Code is an
opt-in web view, never the launch screen or the default editor. No
pixel-streaming remote desktop ships in this build.

## WebKit stays behind Advanced

`ios/iDE/WebWorkspaceView.swift` hosts the web view. A user reaches it only by
turning on the Advanced setting in `ios/iDE/SettingsScreen.swift`, or by
choosing an explicit Codespaces or GitLab Web IDE link in
`ios/iDE/ConnectScreen.swift`. The web view never takes over silently and is
not the first screen after launch.

Before submission, confirm the web-view strip names itself as Advanced, gives
a route back to the native editor, and that the Advanced toggle starts off.

## Demo material for the reviewer

The entries below are placeholders. Supply working demo accounts before
submission and remove this warning. No credential belongs in this document or
in the repository.

| Item | Placeholder | What to show |
|---|---|---|
| Demo Codespace | `<DEMO-CODESPACE-URL>` | Open a public repo from the Connect screen; edit, diff, commit and push in the native editor. |
| Demo SSH host | `<DEMO-SSH-HOST>` | First-contact SHA-256 fingerprint verification, the mirrored file tree, then an explicit sync or commit. |
| Demo GitHub token | `<DEMO-GITHUB-PAT>` | Fine-grained token with Contents read and write on the demo repo only. |

These are demo accounts, not measured performance values. Do not attach a
round-trip time or speed figure to either demo.

## Privacy and credential checklist

- [ ] `ios/iDE/PrivacyInfo.xcprivacy` is in the app target and declares the
      APIs the app uses.
- [ ] Purpose strings cover Keychain-backed credentials and any Files access
      used for imported folders.
- [ ] `ios/iDE/SettingsScreen.swift` clears the GitHub token and the SSH key or
      password from the Keychain on request. Workspaces stay on device. The app
      has no account, so there is nothing else to delete under 5.1.1(v).
- [ ] Secrets are read through `ios/iDE/KeychainStore.swift` only. No token or
      key is bundled, logged or committed.
- [ ] Onboarding says "your code runs on your server" and Skip is always
      available.
- [ ] Haptics have an off switch in Settings.
- [ ] VoiceOver, larger text and appearance checks are recorded before
      submission.

## No code runs on the device

Nothing compiles or executes on the iPhone. The terminal is a streamed remote
`exec` surface, not a local shell or an interpreter. Under guideline 2.5.2 the
app does not download, install or run code on device. Language assistance is a
small LSP client that talks to a server the user configures. lpBOT sends only a
selected snippet to an endpoint the user names and stays off until configured.

## Out of scope for this submission

- Native Codespaces tunnel and device-flow OAuth.
- GitLab API client or native workspace provider.
- Port forwarding. The ports sheet lists listening sockets and offers a URL
  to copy or open.
- Full terminal emulation or a language-aware parser.

Sources: `README.md`, `docs/IOS-PORT-PLAN.md`, `docs/DESIGN-PLAN.md`.
