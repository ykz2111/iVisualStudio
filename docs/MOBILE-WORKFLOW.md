# Mobile Workflow — editing iVisualStudio from an iPad

The repository is hosted on two remotes so that any device with a git client
can read, edit, and push without depending on Dropbox:

- **GitHub**: `https://github.com/ykz2111/iVisualStudio.git`
- **GitLab**: `https://gitlab.com/groovelabzzz/iVisual-Studio.git`

(The old README URL `gitlab.com/ykz2111/codespaced` is a typo. The configured
project path is `groovelabzzz/iVisual-Studio`.)

## What this replaces

Previously, the only iPad-accessible copy was a Dropbox file mirror. Two
problems with that:

1. iPad has no git client that bridges through a Dropbox folder.
2. The Dropbox cloud-shim filesystem (`~/Library/CloudStorage/Dropbox-…`)
   breaks POSIX atomic-rename, so a real `.git` directory will not survive
   there — see `bin/refresh-dropbox` for the rationale.

This document covers the Working Copy flow that replaces it.

## Recommended iOS client: Working Copy

> [App Store — Working Copy](https://apps.apple.com/app/working-copy-git-client/id896694807)

Working Copy supports cloning, in-place editing, and authenticated push
without a desktop relay. Publishing commits requires unlocking push in the app.
See the [Working Copy user guide](https://workingcopyapp.com/users-guide).

### One-time install

1. Install **Working Copy** from the App Store.
2. Open it. It registers itself as a Files-provider location (you will see
   "Working Copy" inside the iOS Files app under Locations).
3. Configure credentials for each host you plan to push to. Create a
   **Personal Access Token** for each host when using HTTPS.

   - **GitHub**: Settings → Developer settings → Personal access tokens →
     Fine-grained tokens → generate. Grant `Contents: Read and write` on
     this repository.
   - **GitLab**: User Settings → Access Tokens → generate. Scope:
     `write_repository` for Git over HTTPS.

   Treat the token like a password. It will only display once. Paste it
   into Working Copy when prompted for the remote URL — Working Copy stores
   it in the iOS Keychain.

### Clone the repo on the iPad

In Working Copy:

1. **+** → **Clone repository**.
2. URL: `https://github.com/ykz2111/iVisualStudio.git`
3. Branch: `main`.
4. Authentication: paste the GitHub PAT.

The first clone pulls the whole repository, including the brand assets.
After that, Working Copy works fully offline:
you can browse `brand/`, preview `ide-mobile-studio.html` in Safari via the
share sheet, edit `tokens.css` in any text editor that supports Files
providers, and run `git log` / `git diff` natively.

### Push back from the iPad

After making changes and committing in Working Copy:

- **Pull** before you push, if you have not pulled in a while.
- **Push** to the remote you authenticated with.

To publish to the second host from your iPad, add it as a separate remote in
Working Copy, configure its credentials, and push there too. You can also
publish to both from a Mac after bringing the commit into that checkout.

## On the Mac

Use one checkout with the GitHub remote named `origin` and the GitLab
remote named `gitlab`. In a GitHub clone with only `origin` configured, add
GitLab once.

```bash
git remote add gitlab https://gitlab.com/groovelabzzz/iVisual-Studio.git
```

Fetch both histories and reconcile any differences before publishing.

```bash
git fetch --multiple origin gitlab
git log --oneline --left-right origin/main...gitlab/main
```

Commit locally, then run the publishing helper when you intend to update
both hosts.

```bash
bin/double-push --dry-run
bin/double-push
```

The helper checks both destinations before publishing the current commit
to the current branch name on each host. Each push includes the branch and
eligible annotated tags in one update on that host. If a push fails after
the other succeeded, the output reports the completed destination. Check
the remote refs, fix the failure, and rerun. Git rejects non-fast-forward
branch updates.

### Validate the iOS app

The GitHub workflow builds the `iDE` scheme for the iOS Simulator and runs
all five SwiftPM regression executables on pushes and pull requests
targeting `main`. On a Mac with Xcode 26 or newer, run the same checks from
the repository root.

```bash
xcodebuild -project ios/iDE.xcodeproj -scheme iDE -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build
swift build --package-path ios --force-resolved-versions
products_directory="$(swift build --package-path ios --show-bin-path)"
for suite in GitHubPullResolverTests PullCallerTests SSHWorkspaceUpgradeTests TrackedFileLookupTests WorkspacePullTests; do
  "$products_directory/$suite" || exit 1
done
```

### Optional: mirror into Dropbox

If you also want the brand assets to appear in the Mac's Dropbox folder for
casual browsing:

```bash
bin/refresh-dropbox
```

This is **best-effort, one-way, files-only**. It does not put a `.git` in
the Dropbox folder (the filesystem can't host one). The remote repos
remain the source of truth. If you push on the Mac and then forget to
refresh, the Dropbox mirror is stale until you run the script again —
that is the only acceptable behavior on this filesystem.

## Failure modes

| Symptom | Cause | Fix |
|---|---|---|
| `git push` failed: 403 / PAT scope missing | Token scope wrong | Regenerate token with Contents Read+Write |
| `bin/double-push` reports a failed destination | Connectivity, permission or branch update rejected | Check both remote refs, fix the reported error, then rerun |
| Dropbox mirror files missing | Mid-flight rsync + Dropbox sync collision | Re-run `bin/refresh-dropbox` |
| Packfile errors in Dropbox-side `.git` | The filesystem refused a rename | Move `.git` to APFS; only mirror files via `bin/refresh-dropbox` |
| iPad cannot push | Push is locked, or the host rejected the credentials | Verify the Working Copy purchase and the host's write permissions |

## Why two remotes?

Publishing to both hosts gives the code and history two independent copies.
The mirror reflects the last successful push to each host.
