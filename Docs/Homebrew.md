# Releasing the Mac app through Homebrew

The Mac app is offered twice, and people choose: the App Store (TestFlight during the beta, `Docs/TestFlight.md`) and Homebrew. Both get the same commit, version, features and sandbox. Only the signature and the packaging differ. What is done and what is open is in `Docs/Homebrew-todo.md`.

## How it works

- **Homebrew** is a program that installs software from recipes. A recipe for a Mac app is called a **cask**: a short text file with the app's version, its download address and the download's checksum.
- A **tap** is a GitHub repository with recipes. Graphite's is `Graphite-Note/homebrew-tap`. Homebrew drops the `homebrew-` part, so people write `graphite-note/tap`.
- The **app itself** is a zip attached to a GitHub release of `Graphite-Note/Graphite`. The tap holds only the recipe.
- **Developer ID** is Apple's signature for apps outside the App Store. It says who made the app.
- **Notarization** is Apple's automatic malware check. The result, a ticket, is **stapled** to the app, so it opens without a warning even offline.

Homebrew's own list of casks asks for 75 stars, 30 forks or 30 watchers, and three times that when the app's author submits it (checked 2026-12-22: 21 stars). A tap has no such limit.

## Signing and notarizing

Nothing has to be set up on a Mac whose Xcode is signed in to the Apple account of the team's Account Holder (Xcode › Settings › Accounts). It is the sign-in the TestFlight uploads use.

- **The certificate** is managed by Apple: Apple made "Developer ID Application: Bahey Shalash (JDP856P5D5)" on 2026-12-22, when `xcodebuild -exportArchive` first asked for it, and signs with it on its own servers. Its private key never reaches a Mac, so there is nothing to back up and nothing to leak, and the keychain does not list it.
- **The provisioning profile**, which iCloud Drive needs, is made by the same export. iCloud Documents is one of the capabilities Apple allows with Developer ID ([list](https://developer.apple.com/help/account/reference/supported-capabilities-macos/)).
- **Notarizing** goes through Xcode's sign-in as well: the export uploads the app, and `xcodebuild -exportNotarizedApp` returns it stapled. No app-specific password and no `notarytool` profile are needed.

If the export says that no account is found or the session has expired, sign in again in Xcode's settings. Only the owner of the Apple account can do that.

## Once: the tap

```bash
gh repo create Graphite-Note/homebrew-tap --public --add-readme --description "Homebrew tap of Graphite, a native note-taking app for Markdown and PDFs"
```

The release script fills it.

## Every release

1. Raise `MARKETING_VERSION` and add its section to `ReleaseNotes.md`, as for TestFlight, and push. Homebrew sees an update only when the version changes, so builds between two versions reach TestFlight alone.
2. Prepare it. This archives, signs, notarizes, staples, zips and fills in the cask, and publishes nothing:

```bash
scripts/release-mac-homebrew.sh /tmp/graphite-homebrew
```

3. Publish it. The same command with `--publish` reuses the archive, creates the GitHub release and then updates the tap:

```bash
scripts/release-mac-homebrew.sh /tmp/graphite-homebrew --publish
```

The second command does everything on its own if the first is skipped. `--dry-run` sends nothing to anyone, and keeps the development signature.

The script builds `origin/main` from a clean export, or the pushed commit given with `--commit`. Use the commit of the App Store upload to give both channels the same code. It stops when the app is over its size budget (see below), when the signature, sandbox, hardened runtime or an entitlement is not as expected, when Apple refuses the app, and when GitHub serves a file with another checksum than the one built. If the release was created but the tap was not updated, `--publish` again updates the tap alone.

The first release is over the size budget, and that is accepted for it alone (decided 2026-12-22, `Docs/Homebrew-todo.md`). Add `--allow-size-growth` to both commands above for that release. The script takes the option up to 88.8 MB, measured on the archive and again on the signed app, and refuses it once a GitHub release has the app's zip. TestFlight's check and `scripts/app-size-budget.json` are unchanged.

Do not replace the zip of a published release: everybody's checksum check would fail. Release a new version instead.

## Trying a build without touching the installed Graphite

Do not open the Homebrew build in the account that uses Graphite: it has the same bundle identifier, so it would read and write the same settings, drafts and Guide vault. A second macOS account on the same Mac has a container of its own and never had Graphite, so it also shows what a new person sees.

1. In System Settings › Users & Groups, add a Standard user named "Graphite Test".
2. Put the zip where both accounts can read it. The zip has to carry the mark a browser gives a download, so that macOS checks it as it would for anyone (`xattr -p com.apple.quarantine <zip>` prints it):

```bash
cp <release folder>/run-…/Graphite-1.0.3.zip /Users/Shared/
```

3. Change to the new user (Apple menu › Lock Screen, or the fast user switching menu). Skip the Apple Account during setup: with the usual account signed in, iCloud Drive would show the real vaults.
4. In Finder, choose Go › Go to Folder, enter `/Users/Shared`, copy the zip to Downloads and open it. Open the Graphite that appears in Downloads, not the one in Applications, which is the installed copy.
5. Expected: macOS says that Graphite was downloaded from the internet and that Apple checked it for malicious software, and offers Open. A message without Open, or one about an unidentified developer, is a failure.
6. In Graphite: Create New Vault in Documents, write a note, close Graphite and open it again. The vault and the note are back. Then open the Guide and a PDF.
7. Log out, delete the user in Users & Groups with its home folder, and remove `/Users/Shared/Graphite-1.0.3.zip`.

This does not try iCloud Drive, or the change from TestFlight to Homebrew.

## The recipe

`Homebrew/Casks/graphite.rb` is the template, with version 0.0.0, and `Homebrew/README.md` is the tap's README. Both are copied to the tap at each release, so edit them here.

- `--zap` removes settings and caches only. The app's container also holds the Guide vault, unsaved drafts, recovery copies and signatures, and the iCloud folder holds vaults. Those paths must never be added.
- `uninstall quit:` makes Homebrew quit Graphite before an update and open it again.
- `depends_on macos:` follows `MACOSX_DEPLOYMENT_TARGET`, and `depends_on arch:` follows `ARCHS`.

## The command-line tool

The `graphite` command (`Docs/Agent-CLI.md`) is a separate download, so it works beside either copy of the app and without one. Its recipe is a **formula**, `Homebrew/Formula/graphite-cli.rb`, because it has no window.

It has a version of its own, `CommandLineTool.version`, and GitHub releases of its own, tagged `graphite-cli-<version>`. They are never marked as the repository's latest release: that is the app's, and its cask finds new versions by it.

1. Raise `CommandLineTool.version` and push.
2. Prepare it. This builds, signs, notarizes and zips the command and fills in the formula, and publishes nothing:

```bash
scripts/release-command-line-homebrew.sh /tmp/graphite-command-line
```

3. Try the zip it names, with a generated vault. Then publish that same zip:

```bash
scripts/release-command-line-homebrew.sh /tmp/graphite-command-line --publish
```

`--publish` uses the prepared zip only for the same commit. If `main` has moved on, add `--commit <commit>` with the one that was prepared.

Apple's cloud signs only through Xcode, and Xcode exports apps, not bare programs. The script therefore puts the command inside a small carrier app, has Apple sign and notarize that, and takes the command out again. Its signature is its own and stays valid. A bare program cannot carry the notarization ticket, so a Mac asks Apple for it the first time a copy downloaded with a browser runs. Homebrew does not mark what a formula downloads, so nothing is asked there.
