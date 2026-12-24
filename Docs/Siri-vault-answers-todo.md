# Siri answers from the vault: TODO

Created: 2026-10-19. Rewritten 2026-12-22 after three independent reviews: Apple's rules, fit for any vault, and Graphite's code.

Status: the search action of section 2 (`SearchNotesIntent`) and Graphite's own answers of section 3 ("Ask Graphite") are built (2026-12-24). Siri's own answers from the notes are not: Graphite has no App Entities or Core Spotlight code.

Each section says when it can reach everyone who has Graphite: *now*, or in *spring*, when Apple opens the App Store to custom Siri actions. The issues carry the labels `now` and `spring`. Recording by voice and transcripts have their own plan, [Recordings-todo.md](Recordings-todo.md).

## Request

The person asks Siri an ordinary question, with Graphite closed and without naming the app: "who approves a production deploy", "how long does the lasagne go in the oven", "what did I pay for the washing machine", "what did we decide on Tuesday". When the vault holds the answer, Siri answers from the notes and links to the note in Graphite. When it does not, Siri answers as it normally would. It is optional. Apple's Private Cloud Compute is acceptable.

It has to work for any vault, whatever is in it and however it is organised (requested 2026-12-22):

- Nothing may depend on a folder name, a file naming scheme, a tag, a template, a property name or a language.
- No feature is built for one use of a vault. Course notes have to work completely, as one kind of vault among many.
- What Siri cannot read or answer well is said in the settings, not left for the person to find out.

## What Apple allows (iOS, iPadOS and macOS 27)

Checked 2026-12-22 against Apple's pages and the SDK of Xcode 27.3.

- **How Siri finds a note.** The app describes its notes with the Notes schema (`@AppEntity(schema: .notes.note)`, `.notes.folder`) and submits them to Spotlight as `IndexedEntity`. Siri searches that index and writes the answer. How good the answers are, and when Siri prefers the notes to the web, is Apple's decision and is not documented.
- **The note's text needs an indexing key** (`@Property(indexingKey: \.textContent)`, or an `attributeSet`). Without one, the index gets little more than the name.
- **Builds differ.** On 27.3, a build run from Xcode or given to internal TestFlight testers also has the [Siri AI Developer Preview](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview), with custom actions and content. For external TestFlight testers and on the App Store, Siri AI handles only Apple's [schema domains](https://developer.apple.com/documentation/appintents/app-schema-domains). A result from an Xcode or internal build therefore proves nothing about the app people have.
- **Custom actions and content** reach the App Store "in the spring" ([Apple, 2026-11-03](https://developer.apple.com/news/?id=gdk2umrf)), without an exact date. While the app is in the background, requests for them have to name the app.
- **App Shortcuts** work today for everyone when the person says one of their phrases, which name the app. A phrase cannot contain free text, so the question or the name is asked for in a second step.
- **Devices** ([Apple, 2026-12-14](https://support.apple.com/en-us/148218)): iPhone 15 Pro models, iPhone 16 or later, iPhone Duo and iPhone Air; iPad mini (A17 Pro, A20 Pro) and iPads with M1 or later; Macs with Apple silicon.
- **Languages:** English, French, Japanese, Korean, Portuguese and Spanish, with the device and Siri set to the same one. German and Italian are not included.
- **Regions:** not available in the EU on iOS and iPadOS, available there on macOS. Not available with an Apple Account from mainland China. The page does not mention Switzerland.
- **Private Cloud Compute from an app** needs an entitlement that [Apple grants on request](https://developer.apple.com/private-cloud-compute/), enrolment in the App Store Small Business Program and fewer than 2 million first-time downloads. Its use has daily limits and needs a connection.

Other sources: [WWDC26 session 240](https://developer.apple.com/videos/play/wwdc2026/240/), [Making app entities available in Spotlight](https://developer.apple.com/documentation/appintents/making-app-entities-available-in-spotlight), [SpotlightSearchTool](https://developer.apple.com/documentation/corespotlight/spotlightsearchtool).

## Rules for every section

- The result that decides comes from an external TestFlight install, under an Apple Account that is not an internal tester. An Xcode or internal build is only a first look.
- Only made-up vaults are used for tests.
- Everything that gives notes to Siri, to the system's index or to a server is off until the person turns it on, for each vault separately. Ask Graphite is on (Decisions, 2026-12-24).
- What is excluded is never sent, by any route: an embed, a transcript, the note on screen, or Graphite's own answers.
- What was sent to the system index is a disposable copy outside the vault (as IX-01 for Graphite's own index). Losing it costs only search, never content.
- Graphite itself sends nothing off the device, unless the person chose Private Cloud Compute for Graphite's own answers. Siri may send parts of notes to Apple's Private Cloud Compute, and the settings say so before the switch is turned on.
- Cloud files are never downloaded without a limit (OBJECTIVE.md).

## 1. Device test

Issue: [#508](https://github.com/Graphite-Note/Graphite/issues/508)

When: now. Everything after this section depends on the result.

- [ ] Made-up vaults, each with at least 20 questions the notes answer and 10 they do not:
  - team documentation in nested folders, with an old and a current version of the same page;
  - recipes, with facts that differ from common knowledge (a lasagne that takes 73 minutes), so an answer from the web shows;
  - receipts with amounts in properties, in tables and in running text;
  - an imported journal: the same file date on every note and the same first heading in many;
  - course notes;
  - a flat vault without folders, headings or useful file names, with one very long note and one very long table;
  - notes in a language written without spaces (Japanese), in a right-to-left one (Arabic or Hebrew), and in one Siri AI does not support (German), asked in the note's language where Siri can and in another one;
  - two vaults with notes of the same names.
- [ ] One of these vaults again among 10,000 unrelated notes.
- [ ] The smallest version that can be tested, kept in the App target: one open vault, name and raw text of each note with the `textContent` key, an `IndexedEntityQuery` that reads the one file asked for, an open action, and a button that sends the notes. No plugin, no background work.
- [ ] First look, on a Mac and an iPad with a development build. Each question is asked three times in two wordings, with Graphite not running. Results are recorded as: right with the right note linked, right without a link, answered from elsewhere, wrong, or no answer. "Found by its text" and "answered from its text" are recorded separately.
- [ ] Also recorded: where a long note is cut, how long an edit and a deletion take to reach the answers, and what Siri says to questions over many notes ("what did I spend in November").
- [ ] Privacy: on a locked iPad and a locked Mac, questions about a private note. When Siri reads note text there, nothing ships until that is prevented.
- First result, 2026-12-22, on a Mac with macOS 27.2.1 and a development copy of the app holding 450 of the made-up notes in one vault. This is not the deciding run.
  - Shortcuts' Find Note returned the made-up notes with their names and folders, so they are in the system's search index.
  - Asked "How long does my lasagne go in the oven?", Siri AI answered 45 to 60 minutes with links to web pages, not the 73 minutes of the note. The system's log shows why: Siri chose the web alone ("skipLocalSearch → global only") and searched nothing on the Mac. The answer says nothing about the notes. A question the web can answer needs words such as "in my notes".
  - Three more questions, within ten minutes of sending the notes: "In my notes, how long does my lasagne go in the oven?", "Search my notes: who has my drill?" and "Search my notes in Graphite Siri Test for the lasagne recipe". Siri searched the Mac each time and said it found no such note, although Find Note has them. With each search Siri asks how far the indexes' donations have got and gets an error; a donation is the step the second store below refused. The TestFlight install below met the same refusal and the same answers.
  - Asked "what is in my graphite vault", Siri searched the Mac's Spotlight index and listed PDFs, with their titles, from the folder of an older demo vault. It listed none of that folder's Markdown notes and nothing from the 450 notes. So Siri reads ordinary files that Spotlight indexes, without Graphite taking part.
  - Spotlight indexes the text of Markdown files on the Mac (checked on two notes). Siri does answer from it, for some questions: see the result of 2026-12-24 below.
  - With every batch, the system also tries to pass the notes to a second store of its own (Biome). It refused the copy: "process not properly entitled", and the app sees no error. The copy had been signed without an app identifier, which looked like the reason until the TestFlight install below was refused too. Whether Siri needs that store is not proven.
  - The same store refused two other apps signed for direct download, although they have an identifier, and accepted one from the Mac App Store. If Siri needs it, Graphite from Homebrew cannot offer Siri what Graphite from the App Store can.
- [x] The same questions on this Mac with a TestFlight install, and the system's log read for its answer. On macOS 27.2 there is no Developer Preview, so an internal TestFlight install should show what an external one does. Done 2026-12-23: build 20261223.0747 on macOS 27.2.1, with the same 450 made-up notes. **Siri did not find one note.**
  - Asked "In my notes, how long does my lasagne go in the oven?", "Search my notes: who has my drill?" and "Search my notes in Graphite for the lasagne recipe", one to two minutes after sending, Siri searched the Mac and said each time that it found no such note. Eleven minutes after sending, all three got the same answer, so a short wait is not the reason.
  - Find Note, run between the two rounds, returned the made-up notes. They are in the system's search index, and Siri does not report them.
  - The second store refused every batch, as it refused the copy: "process not properly entitled", and "Not trusting process Graphite … (validation category 2, internal 0)". So a proper signature and an app identifier are not enough.
  - The category goes with the way an app was installed: 2 for this TestFlight install, 3 for a development copy, 6 for apps signed for direct download. All three were refused. Apple's own apps and one app from the Mac App Store were not. An App Store release of Graphite may therefore be accepted where every test build is refused; that is a conclusion from other apps, not a test.
  - That Siri needs the second store is likely and not proven: the refusal and the missing answers go together in every run, and no accepted run exists to compare.
  - With "in Graphite" in the question, Siri also looked for the app's own search and stopped: "No search-in-app schema (system.searchInApp or system.search) registered for bundleId: com.graphite.study". The second time it told the person: "Graphite doesn't support in-app searching." That action (section 2) needs neither store. It opens Graphite's search with the words; Siri does not answer from the text.
  - Afterwards "Remove Notes from Siri (Test)" took everything back: Find Note returned nothing.
- [x] What Siri answers from a vault's files on the Mac, without Graphite's index. Done 2026-12-24 on macOS 27.2.1, with the 450 made-up notes copied to a folder of iCloud Drive. The runs before had them in a temporary folder, which Spotlight does not index, so they could not show this.
  - "In my files, how long does my lasagne go in the oven?", with no window on the notes: "According to your file, your lasagne bakes for 73 minutes at 165 degrees", with a card for `Lasagne.md`. **A right answer from a Markdown note, with its file**, that needs nothing from Graphite.
  - "Search my files: who has my blue drill?" found nothing, although Spotlight finds the note by that word (`mdfind`). The answer is in a journal note named by its date. One question each way, so only a sign: Siri may find files by name rather than by text.
  - "In my notes, who has my blue drill?" found nothing. The words "my files" and "my notes" decide where Siri looks.
  - Siri reads the text a Graphite window shows. With the search result "Lent the blue drill to Hakim." on screen, "who has my drill?" was answered "You lent your blue drill to Hakim." With the drill result still on screen, the lasagne question was answered from the web.
- [ ] The same questions on macOS 27.3 or later with the Developer Preview, from Xcode or an internal TestFlight install, and the log read for whether the second store takes the notes. This is the next run that can tell whether Siri answers from notes the store accepted.
- [ ] The same questions on an iPad with the internal TestFlight build. Whether iPadOS refuses the notes as the Mac does is not known.
- [ ] The pass marks are written here after the first look and before the deciding run: the share of right answers with a link that every vault has to reach, the share of wrong ones allowed, and none given as coming from the notes when the notes do not hold the answer.
- [ ] The deciding run, from an external TestFlight install on an iPad, an iPhone that supports Siri AI, and a Mac. On a Mac with macOS 27.2.1 it cannot pass, by the result of 2026-12-23: there it needs a later macOS, or a release in the App Store.
- [ ] The decision is recorded here:
  - Siri passes: section 2, then section 3.
  - Siri passes for some vaults only: both, and the settings say what Siri does not answer well.
  - Siri ignores the text of notes: section 2 is reduced to finding and opening notes, and section 3 comes first. Section 3 needs the app's name, so it is less than what was requested.

## 2. First release: notes, properties and tables

Issue: [#45](https://github.com/Graphite-Note/Graphite/issues/45)

When: now. It covers the vaults that are open in Graphite; section 4 adds the others.

Foundations:

- [ ] Where the code lives. Only the App target may import AppIntents and no module may import Core Spotlight today (`scripts/check-imports.py`), while section 7 needs the note entity inside GraphiteUI's views. Prove with one build for iOS and one for macOS whether entities in a package are found by the system, then change the table in section 3.2 of `Docs/solid/rewrite-foundations.md` and the script in the same commit. The Mac app also runs on macOS 26, so what needs 27 sits behind `@available(macOS 27, *)`.
- [ ] Markdown to plain text, a pure function in GraphiteCore with a size limit. Properties become readable lines ("Total: 42.50", "Owner: Dana") whatever their names, table rows carry their column names, and lists, tasks, callouts and tags are kept. Links are reduced to their visible text. Comments (`%%…%%`) are left out. An embedded note is left out except for its name, since it is a note of its own. The result is not stored in Graphite's index.
- [ ] A record of what was sent, for each vault: identifier and revision, outside Caches, written only after Spotlight accepted the batch. `VaultIndex.reconcile(root:)` returns counts, not the notes that changed, so changes are found by comparing this record with `VaultIndex.noteRevisions()`, as PostgreSQL Mirror does, and only after a finished scan. A lost record means deleting all of the vault's items and sending them again.
- [ ] `noteRevisions()` also covers `.markdown` files.

The notes:

- [ ] `NoteEntity` (`.notes.note`, `IndexedEntity`) and `FolderEntity` (`.notes.folder`). The identifier is the vault's identifier and the path in the vault. It changes with a rename and differs between devices, which is an accepted limit with a test. The new item is sent before the old one is deleted.
- [ ] Names: the file name is always kept. A `title` property, the first heading and the aliases are added to it, never put in its place. Vault and folder are shown with every result.
- [ ] Dates: a date property, or a date in the file name that can be read only one way, is written into the text as a full date. One that can be read two ways (`03-04-2026`) stays as written.
- [ ] Long notes are split by size when the device test shows that they are cut: at headings where there are some, else at paragraphs, table rows or lines. Each piece carries the note's name, folder and properties, and pieces of a table repeat the column names.
- [ ] `NoteEntityQuery` (`IndexedEntityQuery`) reads the one file asked for through `VaultLocator`, without a window and without needing the index. Graphite's index is used only for text matches and suggestions. A vault that cannot be reached gives no result, not an error. A reindex the system asks for respects switches and exclusions.
- [ ] One named Spotlight index, not the default one, which supports neither resumable batches nor a protection class. Batches are limited by bytes as well as by count and sent at `.utility` priority. The protection class follows from the locked-device test.

What the person controls:

- [ ] Core plugin "Siri and Spotlight", off by default, with a switch for each vault. Before it is turned on, one screen says that note text is copied into the device's system index, that Siri may send parts of it to Apple's Private Cloud Compute, and that anyone using the unlocked device can ask.
- [ ] Exclusions: a folder, a single note or file (from its menu), or any tag or property the person picks. An exclusion takes effect at once.
- [ ] Items are deleted when the plugin or a vault is switched off, when a vault is removed from Graphite, and when a note is deleted or excluded. A deletion that fails is tried again. Opening an answer whose note is gone says so and removes the item.
- [ ] The settings page shows when each vault was last sent, how many files Siri cannot read and why, and why the feature is unavailable on this device, in this language or in this region.

Opening and searching:

- [ ] `OpenNoteIntent` (`.system.open`) gives the vault, the path and an optional heading directly to a window, and switches to that vault. It does not go through a `graphite://` link, which is resolved like a wikilink: it is cut at `#`, so `C# notes.md` would not be found.
- [x] `.system.searchInApp` on the Mac: "search Graphite for lasagne" opens Graphite's search with its results. It does not depend on the index, and Siri gets nothing of a note from it. Done 2026-12-24: `SearchNotesIntent` (`App/SearchNotesIntent.swift`), through `VaultURI.searchLink(for:)`; `VaultURITests`, and `InfoPropertyListDeclarationsTests` for the words App Store Connect refuses.
  - Checked with Siri on macOS 27.2.1, on a development copy of the app under another name with the made-up notes. "Search … for lasagne", "Search my notes in … for the lasagne recipe" with the app closed, and "Find the blue drill in …" each opened the search with "lasagne", "lasagne recipe" and "blue drill", and the right note was the result. Siri says "Done."
  - A question with the app's name ("Search …: how long does my lasagne go in the oven?") does not open the search: Siri answers from the screen or the web.
  - The app has to declare the `graphite` scheme: a copy without it cannot open its own link ("could not be launched because a miscellaneous error occurred").
- [x] The action on an iPad and an iPhone. Done 2026-12-24: run as "Search Notes" in Shortcuts, in iOS 27.2 simulators with the made-up notes. With Graphite open and with Graphite closed, on both, it opened the search with the words ("lasagne" on the iPad, "blue drill" on the iPhone) and the right note was the result. On a first start the welcome tour covers the search until it is closed.
- [ ] The same request to Siri itself on an iPad and an iPhone that support Siri AI. Not tried.

Checks:

- [ ] Tests for each item above. In particular: a note without headings and an empty one; properties of any name; the same path in two vaults; only changed notes are sent; Rebuild Index does not delete anything; a rename; every deletion case; an excluded note embedded in an allowed one; a comment is never sent; nothing is sent while the plugin is off.
- [ ] Measured on vaults of 10,000 and 30,000 notes: the first full send, its battery use and memory on an iPad, and that launch is not slower.
- [ ] On an iPad, an iPhone and a Mac from an external TestFlight install, with the vaults and pass marks of section 1.
- [ ] `OBJECTIVE.md` (Copies for other applications), `Architecture.md`, `Coverage.md` and `Docs/solid/invariants.md` updated. `python3 scripts/size-report.py` and `scripts/check-imports.py` pass.

## 3. Graphite's own answers ("Ask Graphite")

Issue: [#46](https://github.com/Graphite-Note/Graphite/issues/46)

When: now. The person names the app. It serves everyone Siri AI leaves out: German and Italian speakers, iPhones and iPads in the EU, and older devices. It can also quote its sources and add up numbers.

- [ ] First version, on every device: `AskVaultIntent` with the phrase "Ask Graphite", which then asks "What do you want to know?". Where no answer can be written it shows the matching passages with their notes. Also reachable in Graphite itself: the command "Ask Graphite", the Mac's Edit menu, and a row over the search results when what was typed reads as a question. Built 2026-12-24 (`AskVaultIntent`, `AskGraphiteShortcut`, `AskGraphiteSheet`), with `AskGraphiteTests`. Checked 2026-12-24 with a made-up vault of 250 notes: on the Mac, the sheet from the Edit menu and from the search, a German question about an English note, a question the notes do not answer, and opening the note; on an iPad simulator, the same from the search, and the action in Shortcuts with Graphite open and closed, whose card opened its note. Open: the iPhone, and Siri itself, which is not available in the simulators.
- [x] Finding passages works in languages written without spaces. The search index uses SQLite's `unicode61`, which does not separate the words of Japanese, Chinese or Thai. Done 2026-12-24: the question's words are parted by the system's rules (`VaultQuestion`) and looked for inside the text; `VaultPassageSearchTests`, `VaultQuestionTests`.
- [x] ~~Try Apple's `SpotlightSearchTool` over the index of section 2 first. A passages table of Graphite's own is built only if the tool falls short.~~ Decided otherwise 2026-12-24: the tool needs the notes in the system's index, which section 2 has not built and the person would have to allow. Graphite's own index does it without a new table: the full-text index ranks notes, the best are cut into passages when the question is asked, and BM25 ranks those (`NotePassages`, `PassageRanking`, `VaultPassageSearch`). On the made-up vaults the right passage was among the first six for 186 of 200 plain questions and 179 of 200 in harder wordings, in at most 70 ms with 10,018 notes.
- [x] Written answers from the on-device model, where it is available and speaks the language: only from the passages found, with their notes, or a clear statement that the vault does not hold the answer. The size of the context is read from `SystemLanguageModel.contextSize`, not assumed. Done 2026-12-24: `VaultAnswerer`, `OnDeviceAnswerModel`; `VaultAnswererTests` (13) and `AnswerPromptsTests` (4), with a made-up model.
  - An answer is given only when it names its passages, each of its numbers is written in them or in the question, and a second request to the model confirms it. Otherwise the note is quoted ("I'm not sure, but your note … says"). A question without an answer is tried once more with synonyms and in the vault's other languages.
  - Measured 2026-12-24 with the real model on macOS 27.2.1, over ten made-up vaults and in the harder of two wordings. Of 100 questions the notes do not answer, none got an answer: 93 were told so and 7 were answered with a quoted note. Of 200 they do answer, 157 were answered rightly, 30 with the note quoted that holds the answer, 9 were not found (7 of them asked in English about notes in other languages) and 4 were answered wrongly or in a muddle. Half of the answers took less than 1.4 seconds, the slowest 7.
  - The four: a price without the discount asked about, "60 percent of 2,300 words" from two separate lines, and two names carried over badly from Japanese and Hebrew.
  - What it does badly: a question over many notes ("What did I spend in November?") can get the part of the answer that one note holds. The sheet says that it cannot add up or count across notes, until the next item is built. Words of a note can be muddled inside a right-looking sentence, so the note's own line stands under every answer.
- [ ] Totals and counts are computed in code from properties and table columns, not by the language model. The answer names the property or column, the dates and the number of notes used, and how many were skipped. Different currencies are never added together, numbers are read in the note's format (`1.234,50 €`), and Graphite asks when more than one property could be meant.
- [ ] Optional, last: larger answers through Private Cloud Compute. Request the entitlement and check the Small Business Program first. The person turns it on, and reaching the daily limit or being offline falls back to the device.
- [ ] Check whether the on-device model may run when Siri starts Graphite in the background, where Apple may limit it. In an iPad simulator it ran on 2026-12-24, with Graphite closed before Shortcuts started the action; a simulator uses the Mac's model, so a device is still to be tried.
- [ ] Tests, and the same vaults, questions and pass marks as Siri, so the two can be compared.

## 4. Every vault, and updates while Graphite is closed

Issue: [#509](https://github.com/Graphite-Note/Graphite/issues/509)

When: now, after section 2. Today a vault is watched and scanned only while a window shows it, and its index is deleted after 30 days without use.

- [ ] A coordinator that needs no window, owned by the process: for each vault turned on, one after the other, it borrows the index, scans, compares, sends and lets go.
- [ ] The index of a vault turned on for Siri is kept beyond 30 days.
- [ ] A background refresh on iOS and iPadOS: the background mode and task identifiers in `Info.plist`, and a pass that can be stopped and resumed, with a limit on notes downloaded from iCloud in one run. Deletions are found even when a run is cut short. The Mac needs its own mechanism.
- [ ] What is promised, in the settings as well: changes made elsewhere arrive when Graphite is next opened, or when the system allows a background run.
- [ ] Tests: a run cut short, a vault on a disconnected drive, notes still in iCloud, two vaults with the same names. On a device: an edit made on the Mac reaches the iPad's answers without opening the vault.

## 5. PDFs, pictures, canvases and handwriting

Issue: [#510](https://github.com/Graphite-Note/Graphite/issues/510)

When: now, as whole files, if a device test shows that Siri accepts them under the note schema. Answers that name a page are in section 8. This is the largest cost of the plan: Graphite's index holds only the text boxes and notes added to a PDF, not its printed text, and nothing of a picture's.

- [ ] Device test first, with a vault made mostly of PDFs (a lease, a manual of 400 pages, a scan, a slide deck), one of photographed receipts, one mostly handwritten and one of canvases.
- [ ] Every PDF and picture is an item of its own, whether or not a note links or embeds it. A note that embeds one gets its name only.
- [ ] A reader for a PDF's printed text and Vision text recognition for scans and pictures, in GraphiteApple. The text is kept by revision in a cache with a size limit. Limits on pages and pictures, and rules for battery and heat, are set from measurements.
- [ ] A PDF that needs a password is never sent, also after it was unlocked.
- [ ] Canvases: the text of the cards, one item for each canvas. Bases and query blocks: the name, not the code.
- [ ] Handwriting: measure how much of it Vision reads correctly in ink written in Graphite, in several hands and languages. It is sent only when the result is good enough to trust in an answer, with the limit written here before the measurement.
- [ ] Files that are still in iCloud, locked, cut short or without readable text are counted and listed in the settings, with a choice to download them.
- [ ] Tests: a changed, renamed and deleted file; a file linked but not embedded; each limit; an excluded file.

## 6. Adding to notes by voice

Issue: [#511](https://github.com/Graphite-Note/Graphite/issues/511)

When: now, after section 2. "Add eggs to my shopping list", "make a shopping list from my lasagne recipe".

- [ ] Creating a note without a window: name, folder and conflicts are decided today by the window's model. Take that out of it, with `DailyNoteCapture` as the example.
- [ ] `createNote` and `appendText` of the Notes schema. A new note goes where the person's new notes go.
- [ ] When several notes match, in one vault or in two, Siri asks which one. The answer names the vault and the note that was changed.
- [ ] Nothing is written to an excluded note, and an unlocked device is required.
- [ ] Tests: two vaults with a "Shopping list"; a note open and edited in a window at the same time; a note still in iCloud; a restart never writes twice.

`updateNote` is left out: it renames, moves and pins a note and does not edit its text, and a mistake about which note is meant would be costly.

## 7. The note on screen

Issue: [#476](https://github.com/Graphite-Note/Graphite/issues/476)

When: now, after section 2. "Summarise this" or "how long does this take" while a note of any kind is open. "Add this to my shopping list" also needs section 6.

- [ ] The open note is the current activity's entity (`NSUserActivity.appEntityIdentifier`) on the iPad, the iPhone and the Mac. In a split, the focused side is the one meant.
- [ ] `NoteEntity` can hand over its text (`Transferable`, plain text at least), which Siri needs to summarise or pass it on.
- [ ] Nothing is offered while the plugin or the vault is switched off, or for an excluded note.
- [ ] Tests: the entity follows a change of tab, a rename and a delete. On a device from an external TestFlight install.

## 8. In spring: pages of PDFs, and freer wording

Issue: [#478](https://github.com/Graphite-Note/Graphite/issues/478)

When: spring. No schema domain that Siri AI reads describes a PDF's page (Files is for Shortcuts only), and freer wording for Graphite's own actions needs custom actions. Requests have to name the app while it is in the background.

- [ ] A `PDFPageEntity` (file, page, text) from the text of section 5, with the same switches and exclusions: "in Graphite, which page of the washing machine manual covers the drain filter?" opens the PDF at that page.
- [ ] Graphite's own actions (Ask Graphite, Add to Today's Note, recording) also become custom actions (`@AppIntent(.tool)`), all in the same release: adding one makes the app's App Shortcuts [unavailable to Siri](https://developer.apple.com/documentation/appintents/bringing-custom-actions-and-content-to-siri). `GraphiteShortcuts` stays for Spotlight and the Action button.
- [ ] Before that release, one external TestFlight build shows that its testers keep the App Shortcuts in Siri.
- [ ] Tests: a changed, renamed or deleted PDF updates its pages. On a device: the right page for a manual, a contract, a scan and a slide deck.

## Decisions

- 2026-12-22: the plan is for any vault. "Quiz me" ([#479](https://github.com/Graphite-Note/Graphite/issues/479)) was dropped because it serves studying only, and "Read a note aloud by voice" ([#480](https://github.com/Graphite-Note/Graphite/issues/480)) because Read Aloud itself is not planned for now.
- 2026-12-22: "Start a lecture by voice" became starting a recording for anything, and moved with the transcripts to [Recordings-todo.md](Recordings-todo.md). Neither is needed for answers from notes.
- 2026-12-22: the order is the device test, notes, Graphite's own answers, every vault, then other files.
- 2026-12-24: the core plugin Ask Graphite is on by default. It gives notes to nobody: it runs only when a question is asked, on this device, copies nothing to the system's index and keeps nothing of the question. Siri asks for the device to be unlocked first. It can be turned off in Settings › Core Plugins.
- 2026-12-24: numbers written in Chinese or Japanese words are quoted from the note and never translated: the model turned 八万四千円 (84,000 yen) into "eight thousand four hundred yen".

## Open questions

- Does Siri AI answer from the text of another app's notes, and how well? (Section 1.)
- Is Siri AI available in Switzerland?
- Which Apple Account and iPhone are used for the deciding run? The iPhone 13 Pro does not support Siri AI.
