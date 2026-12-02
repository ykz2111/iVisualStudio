# iOS validation on a Mac

This branch packages the native iDE source, Xcode project, package lock, task activity widget, share extension, and regression suites. Xcode build, physical device, and distribution checks are pending.

## Build and regression suites

Use a Mac with Xcode 26.6 (the version pinned in CI) and an iOS Simulator runtime. The app deployment target is iOS 18. Select Xcode as the developer directory and run from the repository root.

```bash
set -e
xcodebuild -version
swift --version
derived_directory="$(mktemp -d)"
xcodebuild -project ios/iDE.xcodeproj -scheme iDE -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$derived_directory" \
  -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build
app="$derived_directory/Build/Products/Debug-iphonesimulator/iDE.app"
test -f "$app/PrivacyInfo.xcprivacy"
test -d "$app/PlugIns/TaskActivity.appex"
test -d "$app/PlugIns/iDEShare.appex"

swift build --package-path ios --force-resolved-versions
products_directory="$(swift build --package-path ios --show-bin-path)"
for suite in GitHubPullResolverTests PullCallerTests SSHWorkspaceUpgradeTests TrackedFileLookupTests WorkspacePullTests; do
  "$products_directory/$suite"
done
```

Open [the Xcode project](iDE.xcodeproj) and run the shared iDE scheme on iPhone and iPad simulators. Check editing, find and replace, keyboard shortcuts, the iPad side editor, and the share extension. [macOS CI](../.github/workflows/ios.yml) builds and runs the suites for pushes and pull requests targeting main.

## Physical devices and distribution

- Run on an iPhone and iPad. Check editor input and layout, VoiceOver, Dynamic Type, Share inbox import, and Live Activity results for successful, failed, and cancelled tasks.
- On disposable SSH and GitHub workspaces, verify host-key handling, concurrent host edits during sync, selected-file commits, executable mode preservation, interactive shell input and resize, and port forwarding. Verify GitHub device sign-in and Codespaces discovery through the Web IDE.
- In Xcode, configure signing for iDE, TaskActivity, and iDEShare. Enable the group.com.groovelabs.ide.shared app group for the app and share extension. Archive with the shared scheme and inspect the signed app for both extensions and the privacy manifest.
- Follow the [App Review notes](../docs/APP-REVIEW-NOTES.md) for export compliance, reviewer fixtures, and internal TestFlight checks. Record the commit, toolchain, device and OS versions, and results.
