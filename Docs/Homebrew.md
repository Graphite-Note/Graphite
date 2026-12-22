# Releasing the Mac app through Homebrew

The Mac app is offered twice, and people choose: the App Store (TestFlight during the beta, `Docs/TestFlight.md`) and Homebrew. Both get the same commit, version, features and sandbox. Only the signature and the packaging differ. What is done and what is open is in `Docs/Homebrew-todo.md`.

## How it works

- **Homebrew** is a program that installs software from recipes. A recipe for a Mac app is called a **cask**: a short text file with the app's version, its download address and the download's checksum.
- A **tap** is a GitHub repository with recipes. Graphite's is `Graphite-Note/homebrew-tap`. Homebrew drops the `homebrew-` part, so people write `graphite-note/tap`.
- The **app itself** is a zip attached to a GitHub release of `Graphite-Note/Graphite`. The tap holds only the recipe.
- **Developer ID** is Apple's signature for apps outside the App Store. It says who made the app.
- **Notarization** is Apple's automatic malware check. The result, a ticket, is **stapled** to the app, so it opens without a warning even offline.

Homebrew's own list of casks asks for 75 stars, 30 forks or 30 watchers, and three times that when the app's author submits it (checked 2026-12-22: 21 stars). A tap has no such limit.

## Once: the certificate

Only the Account Holder of the Apple Developer account can do this.

1. Open Xcode, then Xcode › Settings › Accounts (called Apple Accounts in some versions).
2. Choose the Apple account, then the team JDP856P5D5, then Manage Certificates.
3. Press + at the bottom left and choose **Developer ID Application**. "Developer ID Installer" is a different one and is not needed.
4. Check that it arrived:

```bash
security find-identity -v -p codesigning
```

The list has a line with `Developer ID Application: … (JDP856P5D5)`.

Apple allows five of these certificates. Its private key exists only in this Mac's keychain, so export it once as a backup (Keychain Access › My Certificates › right-click › Export) and keep the file and its password in a password manager. Never put it in the repository.

The app uses iCloud Drive, so the Developer ID signature also needs a provisioning profile. Xcode makes it during the export. iCloud Documents is one of the capabilities Apple allows with Developer ID ([list](https://developer.apple.com/help/account/reference/supported-capabilities-macos/)).

## Once: the notary credentials

The script sends the app to Apple with an app-specific password, which works for this purpose only and can be revoked at any time.

1. Sign in at [account.apple.com](https://account.apple.com), open Sign-In and Security › App-Specific Passwords, and make one named "Graphite notarization".
2. Run the following, with the Apple account's address. It asks for the password without showing it and saves it in the keychain:

```bash
xcrun notarytool store-credentials graphite-notary --team-id JDP856P5D5 --apple-id <address>
```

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

The second command does everything on its own if the first is skipped. `--dry-run` sends nothing to anyone, and works without the certificate.

The script builds `origin/main` from a clean export, or the pushed commit given with `--commit`. Use the commit of the App Store upload to give both channels the same code. It stops when the app is over its size budget (see below), when the signature, sandbox, hardened runtime or an entitlement is not as expected, when Apple refuses the app, and when GitHub serves a file with another checksum than the one built. If the release was created but the tap was not updated, `--publish` again updates the tap alone.

The first release is over the size budget, and that is accepted for it alone (decided 2026-12-22, `Docs/Homebrew-todo.md`). Add `--allow-size-growth` to both commands above for that release. The script takes the option up to 88.8 MB, measured on the archive and again on the signed app, and refuses it once a GitHub release has the app's zip. TestFlight's check and `scripts/app-size-budget.json` are unchanged.

Do not replace the zip of a published release: everybody's checksum check would fail. Release a new version instead.

## The recipe

`Homebrew/Casks/graphite.rb` is the template, with version 0.0.0, and `Homebrew/README.md` is the tap's README. Both are copied to the tap at each release, so edit them here.

- `--zap` removes settings and caches only. The app's container also holds the Guide vault, unsaved drafts, recovery copies and signatures, and the iCloud folder holds vaults. Those paths must never be added.
- `uninstall quit:` makes Homebrew quit Graphite before an update and open it again.
- `depends_on macos:` follows `MACOSX_DEPLOYMENT_TARGET`, and `depends_on arch:` follows `ARCHS`.

## The command-line tool

It is a separate download (section 6 of `Docs/Homebrew-todo.md`), so it works beside either copy of the app.
