# Releasing to TestFlight

The Mac app's other channel, Homebrew, is described in [Homebrew.md](Homebrew.md).

The iOS app is listed in App Store Connect as **Graphite Note** (the names "Graphite" and "Graphite Notes" were taken), with bundle identifier `com.graphite.study`, SKU `graphite`, and team `JDP856P5D5`. The App Store name is what TestFlight shows; on the device the app is still called Graphite (`CFBundleDisplayName`). The record lists iOS and macOS. Its "iPhone and iPad Apps on Apple Silicon Macs" setting is off (2026-10-20), so a Mac gets the native Mac build, never the iPad one.

## Uploading a build

```bash
scripts/archive-for-testflight.sh /tmp/graphite-testflight
```

```bash
scripts/archive-for-testflight.sh /tmp/graphite-testflight --macos
```

The script archives the `Graphite` scheme in Release for `generic/platform=iOS`, or `generic/platform=macOS` with `--macos`, and uploads it with `App/ExportOptions.plist` (method `app-store-connect`, automatic signing). The checkout sits in iCloud's Desktop, where codesign fails, so the folder it is given must be outside it. Xcode must be signed in to the team's Apple account. `--archive-only` stops before the upload. It refuses to start while another build or test run is going, because parallel builds starve the machine.

Archive from a clean export of a pushed commit (`git archive <commit> | tar -x -C <folder outside iCloud>`, then that folder's script): the script builds whatever the working tree holds, uncommitted edits included.

After archiving, the script runs `scripts/app-size-budget.py`, which lists the app's parts (binary, asset catalog and its largest assets, resource bundles) and compares them with `scripts/app-size-budget.json`. A part more than 1 % over its budget stops the script before the upload, so growth is a decision: move new resources into an add-on pack, or pass `--allow-size-growth` and record the new budget with `python3 scripts/app-size-budget.py <archive> --record`.

Each upload needs a higher build number than the last. The script passes the date and time (`20261020.1530`) as `CURRENT_PROJECT_VERSION`, which `Info.plist` reads as `CFBundleVersion`; nothing in the repository changes per upload. The version people see is `MARKETING_VERSION` in the project (1.0.3 since 2026-11-04; 1.0.2 from 2026-10-22; 1.0.1 from 2026-10-21; 1.0 before). Raise it for a new release: a version with three numbers at most, since App Store Connect refuses a fourth.

## What's New

Every upload adds its lines to `Sources/GraphiteUI/Resources/ReleaseNotes.md` in a commit pushed before the archive, so the build carries them: a `### YYYY-MM-DD HH:MM` group (the time of the commit, earlier than the build number the script then takes) under the `## <version>` section of `MARKETING_VERSION`, with one line per change, `- Added: …`, `- Changed: …` or `- Fixed: …`, and `[Mac]`, `[iPad]` or `[iPhone]` after the kind when a change is limited to some devices. They are the build's What to Test lines, written for testers: what they will notice, in one sentence each, without type names, issue numbers or measurements. The groups go newest first, one per heading. A heading with a date alone (the history written before 2026-11-28) counts as the last minute of its day, so an upload's group always carries its time. A new version gets its `## <version>` section in the commit that raises `MARKETING_VERSION`; the script refuses to archive while the newest version in the file is not the build's. `ReleaseHistoryTests` and `WhatsNewTests` refuse a line the page could not read.

The app opens What's New once after every update, also when a link or a file launched it, with the groups written after the build last seen marked New (`Docs/Whats-new-todo.md`).

Xcode's Organizer works too (Product › Archive, then Distribute App › TestFlight & App Store), but it uses build number 1 from the project unless it is raised by hand.

## What the upload declares

- `LSApplicationCategoryType` is Productivity: App Store Connect refuses a Mac build without a category, and iOS ignores it.
- `ITSAppUsesNonExemptEncryption` is `false` in `App/Info.plist`: Graphite only uses HTTPS and Apple's own cryptography, so builds skip the export compliance question.
- `App/PrivacyInfo.xcprivacy` declares no tracking and no collected data, and the reasons for the APIs Apple asks about: UserDefaults (`CA92.1`, the app's own settings), file timestamps (`C617.1` and `3B52.1`, files in the container and in the vault the person chose), time since boot (`35F9.1`, measuring elapsed time) and free disk space (`E174.1`, checked before a recording is written). Packages bring their own manifests (GRDB, swift-crypto). Update it when code starts using another API in Apple's required-reason list.

`InfoPropertyListDeclarationsTests` checks these values and that the manifest is copied into the app.

## Testers

Internal testers (members of the App Store Connect team, up to 100) can install a build once processing finishes. External testers (by email or a public link) need Beta App Review for the first build of a version; the community plugin runtime, which runs JavaScript the person downloads, may draw questions under guideline 2.5.2.

## The description testers read

TestFlight shows one Beta App Description on the app's page, kept in App Store Connect (TestFlight, Test Information) and shared by the iOS and Mac builds. It had fallen behind GitHub, so its text is kept here: the GitHub repository's description with "open source" added, then what to test. A change to that description or to this text changes the other, and every upload compares App Store Connect with this text and replaces the description when they differ.

```text
A fast, open source, native note-taking app for your Markdown notes and PDFs, on iPad, iPhone and Mac, with Apple Pencil drawing and PDF annotation on the iPad. Ordinary files, so an Obsidian vault opens as it is.

WHAT TO TEST
Open or create a vault (any folder in Files or iCloud Drive), write and edit notes, handwrite on iPad with Apple Pencil, annotate PDFs, and record a lecture. Please report anything slow, confusing, or that damages a file, using TestFlight's screenshot feedback or the feedback email.
```
