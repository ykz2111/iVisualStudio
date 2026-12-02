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
| Codespaces OAuth App client ID | `<DEMO-CODESPACES-CLIENT-ID>` | Enter the public client ID of an OAuth App with device flow enabled. |
| Demo Codespace | `<DEMO-CODESPACE-URL>` | Use GitHub device verification to list Codespaces, then open the demo in the Web IDE. Use the separate REST Git demo to edit, diff, commit and push in the native editor. |
| Demo SSH host | `<DEMO-SSH-HOST>` | First-contact SHA-256 fingerprint verification, the mirrored file tree, then an explicit sync or commit. |
| Demo GitHub token | `<DEMO-GITHUB-PAT>` | Fine-grained token with Contents read and write on the demo repo only. |

These are demo accounts, not measured performance values. Do not attach a
round-trip time or speed figure to either demo.

## Privacy and credential checklist

- [ ] `ios/iDE/PrivacyInfo.xcprivacy` is in the app target and declares the
      APIs the app uses.
- [ ] Purpose strings cover Keychain-backed credentials and any Files access
      used for imported folders.
- [ ] Erase stored credentials clears the REST Git token, the Codespaces OAuth
      token, SSH credentials and trust, and the optional model key. It closes
      SSH sessions and leaves the workspace files on device.
- [ ] Secrets are read through `ios/iDE/KeychainStore.swift` only. No token or
      key is bundled, logged or committed.
- [ ] Onboarding says "your code runs on your server" and Skip is always
      available.
- [ ] Haptics have an off switch in Settings.
- [ ] VoiceOver, larger text and appearance checks are recorded before
      submission.

## No code runs on the device

The terminal displays an SSH shell or streamed task output from the user's
server. Compilation and task execution run on that server. Language assistance
uses the configured remote language server. lpBOT sends the selected snippet
and the user's instruction to the configured endpoint.

## Signed build and TestFlight checks

- [ ] Use the shared `iDE` scheme on Xcode 26 and record the commit, version,
      build number, and resolved package revisions.
- [ ] Set the distribution team for the app, task activity widget, and share
      extension. Assign `group.com.groovelabs.ide.shared` to the app and share
      extension identifiers in the signing configuration.
- [ ] Inspect the signed archive for both extensions and the app privacy
      manifest. Verify the Share action, task activity, and credential erasure
      on a physical device.
- [ ] Complete App Store Connect export compliance for the shipped SSH and
      cryptography dependencies.
- [ ] Validate an internal TestFlight build on iPhone and iPad and verify the
      reviewer walkthroughs against disposable demo workspaces.

## Out of scope for this submission

- Native Codespaces transport. Device-flow sign-in supports discovery and opens the Web IDE.
- GitLab API client or native workspace provider.
- A language-aware parser.

Sources: `README.md`, `docs/IOS-PORT-PLAN.md`, `docs/DESIGN-PLAN.md`.
