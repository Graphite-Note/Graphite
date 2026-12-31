# The Mac app through Homebrew: TODO

Created: 2026-12-22.

Status, 2026-12-31: the app's first release, Graphite 1.0.3, and the `graphite` command 0.1.1 are published and install with Homebrew. Open: the app opened in an account that never had Graphite, with iCloud Drive (sections 1 and 3), changing between the copies (section 4) and a second version.

## Request

Requested 2026-12-22: people choose freely between the App Store and Homebrew for the Mac app. Both channels get the same commit, version, features and sandbox. Only signing and packaging differ. How a release is made is in `Homebrew.md`.

## Scope

### 1. Signing with Developer ID and notarizing

Issue: [#512](https://github.com/Graphite-Note/Graphite/issues/512)

- [x] A Developer ID Application certificate of team JDP856P5D5.
  Done 2026-12-22: Apple manages it in the cloud and made it at the first export (`Homebrew.md`, "Signing and notarizing"). There is no private key to back up.
- ~~Notary credentials saved in the keychain as `graphite-notary`.~~ Dropped 2026-12-22: Xcode's sign-in notarizes, see Decisions.
- [x] A build signed with Developer ID keeps every entitlement of `App/Graphite.entitlements`, iCloud Drive's included, and `spctl -a -vv` and `stapler validate` accept it.
  Done 2026-12-22 with a stand-in: an empty program with Graphite's bundle identifier and entitlements, signed, notarized and stapled by the script. `spctl` answers "accepted, source=Notarized Developer ID". Graphite itself passed the same day (section 2).
- [ ] The notarized app opens, and its iCloud Drive folder works. The first half is tried in a second macOS account (`Homebrew.md`, "Trying a build without touching the installed Graphite").
  Partly 2026-12-31: macOS accepts the published app at its start, with its entitlements and its provisioning profile. The app was held before its first instruction, so its window was not seen. A program that claims iCloud without a profile is refused by the same check.

### 2. The release script and the cask

Issue: [#513](https://github.com/Graphite-Note/Graphite/issues/513)

- [x] `App/ExportOptions-DeveloperID.plist` and `scripts/release-mac-homebrew.sh`, which reuses `scripts/archive-for-testflight.sh --archive-only` for the archive and leaves that script as it is.
  Done 2026-12-22: a Release archive of main e9fbbde8 went through `--dry-run` with the development signature, as there is no certificate yet: signature, version, hardened runtime, sandbox and every entitlement checked, a 34 MB zip, its checksum, and a cask that `brew style` accepts. Also tried: the stops for a missing certificate, a missing tap, a folder in iCloud, an unpushed commit, a released version and the size budget. The tap update was tried with a stand-in for `gh` and a local tap, a second run included. Creating the release, the Developer ID export and notarizing have not run yet.
- [x] `Homebrew/Casks/graphite.rb`: version, checksum, release address, `livecheck`, Apple silicon, macOS 26, and a `zap` that never touches a vault.
  Done 2026-12-22, with Homebrew 7.0.22 in a separate copy and a separate `--appdir`: `brew style` and `brew audit --cask --strict` pass. A stand-in app was installed, upgraded from 1.0.3 to 1.0.4 with `brew upgrade --cask graphite`, and removed. `--zap` moved the listed folders to the Trash and left a made-up vault in `Data/Documents`, a draft in `Application Support` and a vault in the iCloud folder. The development-signed Graphite was installed and removed the same way, and its signature was still valid. It was not opened, because it shares its bundle identifier, and so its settings, with the installed copy.
- [x] A complete run with the certificate: signed, notarized, stapled and zipped.
  Done 2026-12-22: Graphite 1.0.3 from main b91f7267 with this script, in 9 minutes. The signed app has 87.9 MB, the zip 34 MB. Unzipped, it is accepted as "Notarized Developer ID", its ticket validates, and the cask has the zip's checksum. It was not opened and not published.
- [x] The filled-in cask installs the notarized app.
  Done 2026-12-22 in a separate Homebrew and `--appdir`, with only the download address changed to the local zip: the checksum matched, the installed app carries the download mark, and `spctl` and `stapler validate` accept it. It was not opened. It was not removed with Homebrew either, because the cask's `quit:` would have closed the Graphite in use.
- [ ] `brew uninstall --zap` against the app's real container. macOS protects containers, so it may ask to let the terminal at the data. The trial used made-up folders.

### 3. The tap and the first release

Issue: [#514](https://github.com/Graphite-Note/Graphite/issues/514)

- [x] The size of the app: accepted for this release, or reduced first (`App-size-todo.md` section 3).
  Done 2026-12-22: accepted for the first release only, see Decisions. Tried with `--dry-run`, made-up apps and a stand-in for `gh`: 50 MB passes without the option, 87.6 MB stops without it and passes with it, 90 MB stops with it, and the option is refused when a release has the app's zip or GitHub does not answer. The signed and notarized app has 87.9 MB.
- [x] The repository `Graphite-Note/homebrew-tap`.
  Done 2026-12-22: https://github.com/Graphite-Note/homebrew-tap, public, with the README of `Homebrew/README.md` and a note that the first release is not out yet. The first `--publish` replaces that README and adds the cask.
- [x] The first GitHub release with the notarized zip, and the cask in the tap. The note in `Homebrew/README.md` that the app is not out yet goes first: the script stops while it is there.
  Done 2026-12-31: https://github.com/Graphite-Note/Graphite/releases/tag/v1.0.3, from 3544a4b7, the code of TestFlight's version 72. The app has 57.4 MB and the zip 27 MB. The program has 52.5 MB against its budget of 46.6 MB, so the first release's exception was used. The public zip has the checksum of the cask and is accepted as "Notarized Developer ID".
- [ ] `brew audit --cask --online graphite-note/tap/graphite` passes against the published release.
  Partly 2026-12-31: `brew audit --cask --strict` passes without `--online`, which asks the keychain for a GitHub token (section 6).
- [ ] A Mac or a macOS account that never had Graphite installs it with `brew install --cask graphite-note/tap/graphite`, and it opens without a warning.
  Partly 2026-12-31: installed with this command in a separate Homebrew with a separate `--appdir`. The installed app carries the download mark and `spctl` accepts it. It was not opened.
- [ ] A second version arrives with `brew upgrade --cask graphite`.

### 4. Changing between Homebrew, the App Store and TestFlight

Issue: [#515](https://github.com/Graphite-Note/Graphite/issues/515)

- [x] What Homebrew does when a copy is already installed.
  Done 2026-12-22, with a stand-in app in a separate Homebrew and a separate `--appdir`: the install stops with "It seems there is already an App" and leaves the copy alone. `--adopt` refuses a copy with another build number. `--force` replaces it. The App Store's and TestFlight's copies belong to the administrator (root), so `--force` would also ask for the Mac's password there, which was not tried. The documents therefore say to remove the old copy first.
- [ ] Settings, the list of vaults, saved passwords and access to the vaults' folders survive a change from TestFlight to Homebrew and back. This needs a Developer ID build. TestFlight's signature names TestFlight's own certificate in its designated requirement, so macOS may ask whether the other copy may use the container's data, and the security-scoped bookmarks may have to be renewed with Open Folder as Vault.
- [ ] The same from the App Store's copy, once the app is on the App Store.

### 5. Installing, updating and removing, explained

Issue: [#516](https://github.com/Graphite-Note/Graphite/issues/516)

- [x] The tap's README (`Homebrew/README.md`) explains installing, updating, removing and changing between the copies.
  Done 2026-12-22: each command was run with the stand-in app.
- [x] Graphite's own README offers Homebrew beside TestFlight. Its Install section has the command since 2026-12-22 and says that it works once the first release is out: remove that sentence, and "Not published yet" at the end of the README, with the release.
  Done 2026-12-31, with the release.
- [ ] The section on changing between the copies is corrected with what section 4 finds.

### 6. The command-line tool

Issue: [#517](https://github.com/Graphite-Note/Graphite/issues/517)

- [x] How it is packaged.
  Decided 2026-12-22, see Decisions: a formula `graphite-cli` in the same tap with a prebuilt, signed and notarized binary.
- [x] `Homebrew/Formula/graphite-cli.rb`, and a script that builds, signs, notarizes and attaches the tool.
  Done 2026-12-24: `scripts/release-command-line-homebrew.sh`, a script of its own, ran completely without `--publish` for version 0.1.0. Apple notarized the command; the program has 19 MB and the zip 7 MB. A copy with a browser's download mark ran `check`, `move`, `attach` and `pdf` on a generated vault, and `spctl` answers "accepted, source=Notarized Developer ID". In a separate Homebrew the formula, with only the address changed to the local zip, was installed, tested with `brew test` and removed, the installed program is the notarized one byte for byte, and `brew audit --strict` passes. `--publish` was tried with a stand-in for GitHub and a local tap: the release, a file with another checksum, which stops it, the formula alone after that, and a second run. Not tried: the download mark set by a real browser, a Mac without network, another Mac.
- [x] The release `graphite-cli-0.1.0` with the zip, and the formula in the tap.
  Done 2026-12-24: https://github.com/Graphite-Note/Graphite/releases/tag/graphite-cli-0.1.0, from main 2562d08d. GitHub serves the zip that was tested, by its checksum. As long as the app has no release, GitHub names this one the latest although it was not marked so; the app's first release takes that place.
- [x] `brew install graphite-note/tap/graphite-cli` from the published tap.
  Done 2026-12-24 in a separate Homebrew: installed with the public command, `brew test` and `brew audit --strict` pass, the installed program is notarized, and it was removed again.
- [ ] `brew audit --online` and `brew livecheck` against the release. Without a token for GitHub's interface Homebrew asks the keychain for one, and both wait for an answer to its window. By hand, the download and the homepage answer without signing in, and the formula's pattern finds 0.1.0 in the list of releases.
- [x] Graphite's README and `Agent-CLI.md` say how to install it. Done 2026-12-24.
- [x] A second version arrives with `brew upgrade graphite-cli`.
  Done 2026-12-25: https://github.com/Graphite-Note/Graphite/releases/tag/graphite-cli-0.1.1, from main a0b14c49. In a separate Homebrew the published 0.1.0 became the published 0.1.1 through the skill's `update-skill.sh --now`, which runs that command, and the copied skill was replaced too. `brew test` and `brew audit --strict` pass.
- [x] Shell completions, if the tool can print them.
  Done 2026-12-31: `graphite completions zsh|bash|fish`, written from the same declarations of commands and options the parser reads, and `generate_completions_from_executable` in the formula. The command is 0.1.2, and people get the completions with that release, which is not made yet. `ShellCompletionTests` (10): every declared command and option is offered and named by the help, and Tab completes commands, options, fixed words and paths in `zsh -f` and in macOS's bash 3.2 without a configuration. Not checked: fish, which was not installed, and the formula in Homebrew (only `ruby -c`).

## Decisions

- 2026-12-22, signing and notarizing with Xcode's sign-in: the first plan was a certificate in the keychain and an app-specific password for `notarytool`. `xcodebuild` does both with the account the TestFlight uploads already use and a certificate Apple keeps, so there is no key and no password to store. A Mac that releases needs Xcode signed in as the Account Holder.
- 2026-12-22, one command instead of two: the plan was `brew tap graphite-note/tap` and then `brew install --cask graphite`. Since version 6, Homebrew refuses to load a cask from a tap that is not trusted ([Tap Trust](https://docs.brew.sh/Tap-Trust)), and this was seen with Homebrew 7.0.22: "Refusing to load cask graphite-note/tap/graphite from untrusted tap". `brew install --cask graphite-note/tap/graphite` adds the tap and trusts this cask alone. With two commands, a `brew trust --cask graphite-note/tap/graphite` between them is needed.
- 2026-12-22, the size of the first release: the bigger app is accepted for that release alone. The Mac app has 87.9 MB against a budget of 61.5 MB. The exception is one use of `--allow-size-growth` in `scripts/release-mac-homebrew.sh`, up to 88.8 MB (the accepted size and the 1 % the budget check tolerates). A larger signed app needs a new decision. Later releases must fit the budget again. `scripts/app-size-budget.json` and TestFlight's check stay as they are.
- 2026-12-22, an own tap: Homebrew's list asks for 75 stars, 30 forks or 30 watchers, and 225, 90 or 90 when the author submits ([policy](https://docs.brew.sh/Package-Acceptance-Policy)). The repository has 21 stars and 2 forks.
- 2026-12-22, a zip: Homebrew unpacks it without anyone seeing it, so a disk image adds nothing. A zip cannot carry the notarization ticket, so the app is stapled and then zipped.
- 2026-12-22, one Homebrew release per `MARKETING_VERSION`: Homebrew compares versions, and TestFlight's several builds a day are for testers.
- 2026-12-22, `zap` lists settings and caches, not the whole container as many casks do: on the Mac the container also holds the Guide vault (`Data/Documents`), and unsaved drafts, drawing drafts, file and recording recovery and signatures (`Data/Library/Application Support`).
- 2026-12-22, the sandbox stays on in both channels, and the app does not update itself.
- 2026-12-22, the command-line tool:
  - A formula, not a cask, because it has no window. Homebrew's own guidance puts command-line tools in formulas.
  - Prebuilt rather than built on the person's Mac. Building needs all of Xcode 27 (many gigabytes), downloads every Swift package and takes minutes, and a new Xcode can break it. The prebuilt one is a small download with the same signature as the app. Homebrew does not mark a formula's download as quarantined, and a single binary cannot be stapled, so notarization matters mostly for people who download the zip with a browser.
  - Named `graphite-cli`. Neither `graphite` nor `graphite-cli` is in Homebrew's own lists (checked 2026-12-22). Graphite.dev, an unrelated company, has a formula `graphite` in `withgraphite/tap`. It installs only `gt`, so the two can be installed together. Its npm package `@withgraphite/graphite-cli` does install a command named `graphite` as well as `gt`: with both, the first in the shell's `PATH` runs. The documents always use the full names `graphite-note/tap/graphite` and `graphite-note/tap/graphite-cli`.
  - ~~The same version as the app, attached to the same GitHub release.~~ Changed 2026-12-24: the command counts its own versions (`CommandLineTool.version`, 0.1.0 first) and gets its own release `graphite-cli-<version>`. It changes at another pace than the app, and one can be released without the other. These releases are not marked as latest, since the app's cask looks there for its new version.
  - 2026-12-24, signed inside a carrier app: the certificate is in Apple's cloud, and `xcodebuild` signs with it only what it can export, which a bare program is not. A certificate in the keychain and a password for `notarytool` would be the other way, with a key to protect.
