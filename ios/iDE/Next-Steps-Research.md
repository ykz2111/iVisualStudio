# iVisualStudio — Next Steps Research (revision 2)

Revision 1 set the plan's shape. This revision keeps what survived a second
pass, corrects three claims that did not, and re-ranks the release gates by
what would actually stop an upload or a reviewer.

Method: every anchor below was read in `ios/` or `.github/` at commit
`380c57f` and then confirmed a second time, by symbol across the whole tree
before reading the lines around the hit. A file-scoped search returned a
false negative during this pass, so an anchor is only quoted here once two
methods agree.

The guideline quotes are carried over from revision 1's read of Apple's App
Review pages; they are not re-fetched here. Treat the wording as a claim to
re-check once before it reaches a reviewer, and the conclusions as the part
that changed.

Every list item below is one line of source on purpose: the in-app parser
starts a new paragraph at an indented continuation, so a wrapped bullet
renders as a bullet plus a stray paragraph.

---

## 1. What revision 1 got wrong

| Claim in revision 1 | Verdict | Evidence |
|---|---|---|
| The hardcoded client ID ships in CodespacesHubView line 19 | Understated fourfold | Four copies of Ov23litUTLB4dT0LQiBE: CodespacesHubView.swift 19, ConnectScreen.swift 34, ProviderHubView.swift 10, CodespaceWorkspaceView.swift 12 |
| The Codespaces client has zero test coverage | Overstated | CodespaceViewTests.swift covers lifecycle states, port URLs, pinned ports, devcontainer and task parsing, formatting and route payload, and ios.yml 57-64 runs it in the same loop as the pull suites |
| The manifest is missing 1C8F.1 for App Group UserDefaults | Wrong | The App Group carries a file, not defaults: ShareInbox.swift 6 and 100 write into the shared container, while every UserDefaults call site is UserDefaults.standard (IDESettings.swift, LanguageClient.swift 557) |
| The manifest may need E174.1 and DDA9.1 | Unsupported | No volumeAvailableCapacity, systemFreeSize, fileModificationDate or creationDate key exists anywhere in ios/; the file walk reads only isDirectoryKey and contentTypeKey |
| Erase may or may not revoke OAuth grants | Resolved: it does not | SettingsScreen.swift 203-219 calls OAuthSessionStore.signOut; OAuthSessionStore.swift 63-68 cancels a refresh and removes Keychain items, and nothing in ios/ calls a revocation endpoint |
| The roadmap over-reads 4.2.7(e) | Right conclusion, weak nail | IOS-PORT-PLAN.md 15-18 rejects a webview wrapper on 4.2 and 4.2.7(e); 4.2 is the clause that decides a reviewer, so it belongs first and 4.2.7(e) should not be the headline |

Revision 1 also missed drift inside the very section it quoted.
IOS-PORT-PLAN.md 174 says CI pins Xcode 26.6, builds the simulator app and
runs five suites. The workflow selects the newest installed Xcode
(ios.yml 90-99), builds destination generic/platform=iOS (ios.yml 127) and
runs seven suites (ios.yml 57-64 against ios/Package.swift 35-84).
README.md 147 repeats the five-suite figure. ios.yml 18-22 still says the
app job cannot run on this machine, while GitHub reports job 146219508078
(iDE app build, 3m45s) as passed on that commit.

APP-REVIEW-NOTES.md is stale twice over, not once. Line 89 calls the native
Codespaces transport out of scope, and line 41 sends the reviewer to the Web
IDE for the demo Codespace, which is now the fallback rather than the path.

---

## 2. Verified state at 380c57f

- CI: five checks passed on that commit. Pull regression harness 1m06s, iDE app build 3m45s, build, browser, deploy.
- A native Codespaces stack ships: CodespacesClient.swift, CodespacesHubView, CodespaceWorkspaceView, and the lifecycle, port and devcontainer models in CodespaceModels.swift.
- The privacy manifest declares two reasons, C617.1 (file timestamps in the app container) and CA92.1 (UserDefaults). NSPrivacyCollectedDataTypes is an empty array and NSPrivacyTracking is false.
- Erase is local only and deliberately so: workspace library, host trust, three OAuth credentials, all Keychain items, WebKit data, SSH sessions and the model key, with workspace files left on device.
- No privacy policy link or URL exists in the app source: searching ios/ for privacy and policy finds only log-privacy modifiers, the manifest keys and this document.
- lpBOT has no consent gate. The sheet posts as soon as an endpoint, a model name and a selection exist (LanguageClient.swift 1084-1086 and 1090-1120), over an ephemeral URLSession (1130) that sends only the selection. The only disclosure is a Settings footer (SettingsScreen.swift 129).
- A Codespace with no matching SSH workspace degrades to tasks plus a web terminal link (CodespaceSheets.swift 692-700). That is a defensible limit; it is just not shown as one.
- Three docs understate the shipped Codespaces stack: README.md 141, APP-REVIEW-NOTES.md 41 and 89, IOS-PORT-PLAN.md 181-182 and 202.

---

## 3. Submission gates, re-ranked

| Order | Gate | Why it stops a submission | Size |
|---|---|---|---|
| 1 | Privacy policy link in the app | 5.1.1(i) wants the link in the metadata field and in the app, and there is nothing to link to | One Settings row and a page you host |
| 2 | Manifest reason 3B52.1 | Upload validation rejects a required-reason API with no declared reason, and imported folders are walked and probed outside the container (WorkspaceStorage.swift 292, WorkspaceModels.swift 183, 224, 256) | One dict, six lines |
| 3 | lpBOT consent | 5.1.2(i) wants explicit permission before text goes to third-party AI, and today a footer is the only disclosure | A first-send sheet naming the host, plus the App Privacy answer |
| 4 | Age rating questionnaire | The app hosts arbitrary web content behind Advanced, so Unrestricted Web Access is yes | Metadata only, no code |
| 5 | Client ID ownership | Four files ship one OAuth App ID, and the app then asks GitHub for repo-capable tokens, including on link sign-in (CodespaceWorkspaceView.swift 1354) | Product decision, then one shared default |
| 6 | Reviewer demo material | The demo table is still placeholders, and a reviewer cannot walk the Codespaces path without an account that has Codespaces | Disposable accounts, never committed |
| 7 | Signed build and TestFlight | No distribution team, no App Group assignment to both extension identifiers, no export compliance answer, no device QA | Devices and a paid team |

Only gate 2 fails mechanically at upload. Gates 1 and 3 fail at human
review. Gate 4 is one form and the cheapest item on the list, which is why
it sits above a week of device work rather than after it.

---

## 4. Suggestions worth keeping

### First, hours, no device

- Settle the client ID in one place: four copies of one literal drift apart, and a fifth site would silently keep the old value. Whatever the decision, collapse the four into one shared default and one Settings field, and make the field copy say whose App ID it is.
- One truth pass, one commit: README.md 141 and 147, APP-REVIEW-NOTES.md 41 and 89, IOS-PORT-PLAN.md 174 and 181-202, and the stale NOTE at ios.yml 18-22. The handoff's own rule applies here: claims must not outrun functionality, and these now run behind it.
- Say why the Shell slot degrades. The fallback at CodespaceSheets.swift 692-700 is a reasonable limit; one line of empty-state copy would make it a documented one.

### Next, one day

- Privacy policy screen: a Settings row and a hosted page. The page also has to describe Keychain credential storage for 5.1.1(i), which is the same paragraph that justifies the erase button.
- Add 3B52.1 beside C617.1 in the manifest. Do not add 1C8F.1, E174.1 or DDA9.1: a declaration with no call site behind it is its own review risk, and none of those three has one.
- First-send consent for lpBOT, naming the host that will receive the selection, with a decline that leaves the feature off. Pair it with the App Privacy answers for user content sent to a third-party endpoint and for the account identifier used at sign-in.
- Revoke on erase. GitHub and GitLab both have a token revocation endpoint, and deleting only the local copy is the weak half of the promise. Make the call best-effort so an offline erase still clears the device.
- Answer the four App Store Connect forms that need no code: age rating, privacy nutrition label, export compliance for HTTPS and standard crypto (with the annual self-classification report), and the review notes.

### With a device, one week

- A signed archive with the App Group assigned to the app and both extension identifiers, then an internal TestFlight build on iPhone and iPad.
- The handoff's QA list: VoiceOver on section headers, Dynamic Type at 200 percent, both appearances, fingerprint verification on first contact, the Share extension and the Live Activity.
- One device test decides the local-network key. If SSH to a LAN host raises the prompt, set INFOPLIST_KEY_NSLocalNetworkUsageDescription as a build setting: this project generates its Info.plist (project.pbxproj 382-388), so no plist file has to change.

### After release

- Offline tests for the pure parts of CodespacesClient: OAuth reply decoding, Link-header pagination, polling and slow-down maths, and the redirect-off URL guard. Those helpers can leave the network path the way PullCallerTests already does for the transports.
- A Files provider that exposes workspaces directly (IOS-PORT-PLAN.md 206), and a GitLab native transport only if it earns its keep.

---

## 5. Suggestions to drop

- Do not build a native Codespaces transport to satisfy a doc line. The transport shipped; the line is what is wrong.
- Do not lead the review notes with 4.2.7(e). Lead with 4.2: the native editor, Git, SSH, terminal and tasks work without the webview, and it sits behind Advanced and off at launch.
- Do not promise account deletion for 5.1.1(v). Accounts are created at GitHub, not in the app, so sign-out plus erase is the honest analogue; say that in the notes instead of adding a delete flow that cannot delete.
- Do not describe the Codespaces stack as unreleased. Understating it is now the larger risk: a reviewer who opens a Codespace sees a native workspace that the notes call out of scope.
- Do not add a purpose string for Keychain. None exists for it, and the obligations that do apply are the privacy policy sentence and the manifest reason above.

---

## 6. Order of work (revised)

- P0, hours: client ID decision and one shared default, the four-file truth pass, the Shell fallback copy.
- P1, one day: privacy policy screen and link, manifest 3B52.1, lpBOT consent, revocation on erase, the four App Store Connect forms.
- P2, one week with devices: signed archive, App Group, export compliance, device QA, demo accounts, internal TestFlight.
- P3, after release: the client's offline tests, a Files provider, GitLab native.

Non-goals stay non-goals: no on-device execution, no extension loading, no
pixel-streamed desktop, and no JetBrains Gateway connection (handoff, skip
JetBrains).

---

## 7. Decisions only the owner can make

1. Is Ov23litUTLB4dT0LQiBE an OAuth App the project controls? If yes, keep it and say so in the field copy. If not, ship the field empty.
2. Does lpBOT ship in the first release? A consent sheet costs a day, and removing the feature from the build costs nothing and removes a 5.1.2(i) question.
3. Is a Codespace without an SSH twin an accepted limit, or does it need a documented workaround before a reviewer meets it?
