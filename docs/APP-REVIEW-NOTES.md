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
and lpBOT are gated off in this beta (`ios/iDE/IDESettings.swift`), so no
selection or snippet leaves the device for a model endpoint. If they are
enabled later, lpBOT sends the selected snippet and the user's instruction to
the configured endpoint, and needs a first-send consent sheet first.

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

## Capability labels for this beta

Every capability the listing or the reviewer may test carries one label.

| Capability | Label | Notes |
|---|---|---|
| Native editor, find and replace, crash-recovery drafts | Native | Default surface. |
| GitHub clone, pull, diff, commit and push (REST Git Data API) | Native | Needs a GitHub OAuth sign-in. Text files only. |
| SSH workspace mirror, diff, push-back, terminal and tasks | Native | Host key verified on first contact. Text mirror only. |
| SSH port preview | Native | Loopback only, closes with the session. |
| Codespaces discovery, lifecycle controls, local mirror | Native | Device-flow sign-in and listing run in the app. |
| Codespaces execution (Web IDE, browser terminal) | Browser fallback | Opens the Codespace's Web IDE in WebKit. |
| GitLab Web IDE links | Browser fallback | Opens GitLab in WebKit from a project path. |
| OpenVSCode Server, VS Code for the Web | Browser fallback | Opens an existing HTTPS server or vscode.dev. |
| Native GitLab OAuth, GitLab API and Git transport | Gated (off) | `BetaScope.nativeGitLabEnabled = false`. The sign-in UI is hidden, and a stored GitLab credential is neither refreshed nor used. |
| lpBOT assist and language-server tools | Gated (off) | `BetaScope.aiAndLanguageEnabled = false`. Settings shows the endpoint, model and language-server fields only when enabled. |
| Native Codespaces terminal, tasks and container files | Unsupported in beta | Shell-slot fallback opens the matching SSH workspace or a browser terminal link. |
| Files provider, on-device build and run, Visual Studio | Unsupported | Not in the beta promise. |

## Out of scope for this submission

- Native Codespaces execution, terminal and container files. Device-flow sign-in supports discovery, lifecycle controls and the local mirror; execution opens the Web IDE.
- Native GitLab OAuth sign-in, GitLab API client and GitLab workspace provider. Gated off, not removed.
- lpBOT and the language server. Gated off until the consent and outbound-data review is approved.
- A language-aware parser.

Sources: `README.md`, `docs/IOS-PORT-PLAN.md`, `docs/DESIGN-PLAN.md`.
