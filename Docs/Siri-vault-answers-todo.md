# Siri answers from the vault: TODO

Created: 2026-10-19.

Status: not started. Graphite has one App Intent (`AddToTodaysNoteIntent`, `App/TodaysNoteIntent.swift`), no App Entities or Core Spotlight code yet, and no use of the Foundation Models framework.

Each section says when it can reach everyone who has Graphite: *now*, or in *spring*, when Apple opens the App Store to custom Siri actions. The issues carry the labels `now` and `spring`.

## Request

The user asks Siri an ordinary question, with Graphite closed and without naming the app: "who approves a production deploy", "how long does the lasagne go in the oven", "what did I pay for the washing machine", "what did we decide on Tuesday", "find me the note about caches". When the vault holds the answer, Siri answers from the notes and links to the note in Graphite. When it does not, Siri answers the way it normally would. It is an optional core feature; a bigger vault should mean better answers. Apple Private Cloud Compute is acceptable.

Requested 2026-12-22: it has to work for any vault, whatever is in it (team documentation, recipes, receipts, a journal, course notes) and however it is organised. So nothing in the sections marked *now* may depend on a folder name, a file naming scheme, a tag, a template, a property name or a language. Lectures are one example among others.

## How Apple supports it (iOS, iPadOS and macOS 27)

- Apple's announcement of Siri AI: "personal context understanding extends to third-party apps when developers integrate with Spotlight". Siri falls back to world knowledge and the web on its own, and runs on Apple Foundation Models on device and on Private Cloud Compute.
- The App Intents Notes schema domain: `@AppEntity(schema: .notes.note)` has `name`, `content: AttributedString?`, `attachments`, `isPinned`, `creationDate`, `modificationDate` and `folder`. The intents are `createNote`, `updateNote` and `appendText`. Available from iOS, iPadOS and macOS 27; used by Siri and Shortcuts.
- Entities submitted to the Spotlight semantic index are how Siri finds the right note when the question is asked. Apple does the retrieval and writes the answer; Graphite describes each note and keeps the index current.
- Outside Graphite's control: Siri AI needs an iPhone 16 or later, some Pro models, or an M-series iPad or Mac. It launches in English first and not in the EU at first on iOS and iPadOS (Switzerland is not in the EU; check on the devices). How good the answers are, and when Siri prefers notes over the web, is Apple's decision.

Sources: [Apple newsroom, Siri AI](https://www.apple.com/newsroom/2026/06/apple-introduces-siri-ai-a-profoundly-more-capable-and-personal-assistant/), [App schema domains](https://developer.apple.com/documentation/appintents/app-schema-domains), [`note` entity schema](https://developer.apple.com/documentation/appintents/appschema/notesentity/note), [Making actions and content discoverable by Apple Intelligence](https://developer.apple.com/documentation/appintents/making-actions-and-content-discoverable-by-apple-intelligence), [WWDC26 session 240](https://developer.apple.com/videos/play/wwdc2026/240/), [WWDC26 session 241](https://developer.apple.com/videos/play/wwdc2026/241/).

## Scope

Issue: [#45](https://github.com/Graphite-Note/Graphite/issues/45)

When: now.

- [ ] Made-up test vaults, about 50 notes each, with questions whose answers are known: team documentation in nested folders, recipes, receipts with their amounts in properties, in tables, in plain text and in scanned pictures, a journal of dated notes, course notes, and a messy one (no folders, file names that are dates or numbers, notes without headings, one very long note, several languages). Each has some questions it cannot answer.
- [ ] Device check first (one to two days): a minimal `NoteEntity` with the `.notes.note` schema and `IndexedEntity`, and the test vaults indexed. Kill Graphite, ask Siri their questions on the iPad and an iPhone with Siri AI on, and record right, wrong or no answer for each vault. Record also whether Siri uses note bodies and not only titles, whether the answer links to the note, how long a note can be before it is cut, and how fast an edit reaches the answers. If Siri ignores third-party note content, or answers well for only some of the vaults, build the fallback below.
- [ ] `NoteEntity` (`.notes.note` plus `IndexedEntity`): identifier is the vault's identifier and the vault-relative path, so notes of the same name in two vaults stay apart; dates from the file, folder from a `FolderEntity` with the `.notes.folder` schema.
- [ ] The name helps when the file name does not: a `title` property or the first heading beside a file name such as `2026-11-03` or `IMG_0412`, and the note's aliases as other names.
- [ ] The content is the whole note as plain text: properties kept as readable lines ("Total: 42.50", "Owner: Dana") whatever their names, tables with their column names, lists, tasks, callouts and tags, wikilinks reduced to their visible text, and the text of embedded notes within a limit.
- [ ] A PDF or a picture with no note around it (a scanned contract, a photo of a receipt) is findable by its text, as an entity for the whole file; one embedded in a note adds its text to that note. Check on a device first that Siri accepts such a file under the note schema. Text recognition runs in the background within measured limits. Answers that name a page are a later section ([#478](https://github.com/Graphite-Note/Graphite/issues/478)).
- [ ] Every vault the person turns on is indexed, not only the one open last.
- [ ] `NoteEntityQuery` resolves identifiers, strings and suggestions through `VaultIndex`, so it works when Siri launches Graphite in the background.
- [ ] Long notes: if the device check shows long content is cut, also index section entities, by heading so an answer lands on `[[Note#Heading]]`, and by paragraph where a note has no headings.
- [ ] Keep Spotlight current from the existing index paths: `VaultIndex.reconcile(root:)` sends only changed notes and removes deleted ones; `refresh(paths:root:)` and `VaultMonitor` push single-note changes with the IX-08 debounce; renames delete the old identifier; batches at `.utility` priority (IX-07). A background refresh task picks up notes edited on the Mac and synced by iCloud while Graphite was closed.
- [ ] `OpenNoteIntent` (`OpenIntent`, with an open schema from the System and in-app search domain if one fits) opens the note through the existing `graphite://` routing, so Siri's answer carries a tappable link into Graphite.
- [ ] Optional, cheap once the entity exists: `createNote`, `appendText` and `updateNote` schema intents ("add eggs to my shopping list", "add this to the onboarding page").
- [ ] `searchInApp` schema intent: "find onboarding in Graphite" opens Graphite's search with its results.
- [ ] A new note made from notes Siri found ("make a shopping list from my lasagne recipe", "make a revision sheet from my notes on pipelining"): check whether Siri writes it through `createNote`, and that it goes where the person's new notes go.
- [ ] Core plugin "Siri and Spotlight" in `GraphitePreferences.CorePlugin`, off by default because note text is copied into the system index. Turning it off deletes every item Graphite indexed. A list of excluded folders (private journals). A line in its settings page saying why it is unavailable when Siri AI is missing. The Mac app also runs on macOS 26, so what needs macOS 27 sits behind `#available(macOS 27, *)`; iOS and iPadOS already require 27.
- [ ] Questions over many notes ("what did I spend in November", "which pages has nobody reviewed") are tested on their own: Siri reads the few notes it finds, so a total can be wrong without saying so. Record what it does, and answer them in the fallback below if it is not dependable.
- [ ] Tests: Markdown to entity content (properties of any name, tables, wikilinks, callouts, embeds, a note without headings, an empty note); names from titles, headings and aliases; the same path in two vaults; only changed notes are sent; rename and delete remove old identifiers; nothing is indexed while the plugin is off; excluded folders are skipped; a hosted test that `NoteEntityQuery` resolves paths through `VaultIndex`.
- [ ] On the iPad, then an iPhone, with each test vault: Graphite killed, Siri answers its questions from the notes with a link; a question the vault does not cover gets normal Siri; an edit made on the Mac shows up after the next index pass.
- [ ] `Architecture.md`, `Coverage.md` and `Docs/solid/invariants.md` updated once built and tested; `python3 scripts/size-report.py` passes.

## Fallback or addition: Graphite's own answers ("Ask Graphite …")

Issue: [#46](https://github.com/Graphite-Note/Graphite/issues/46)

When: now.

Only reachable when the user names the app, so it is the fallback if Siri ignores note bodies, or an addition for answers that quote sources closely.

- [ ] A passages table in `VaultIndex` (chunks by heading, or by paragraph where there are none, with the note's name and properties; BM25), later merged with on-device `NLContextualEmbedding` vectors, so notes match in any language it supports and when the question uses other words than the note.
- [ ] An answerer on a Foundation Models `LanguageModelSession`: on device the context is 4,096 tokens shared by prompt and answer, so only the best passages (about 2,500 tokens) go in, with citations; Private Cloud Compute (32K tokens) when the user opts in.
- [ ] `AskVaultIntent` with an "Ask Graphite …" phrase, returning a spoken answer and a snippet of the source notes, or saying that the vault does not hold the answer.
- [ ] Totals, counts and "all of them" questions are computed from the notes' properties, as Bases does, and not by the language model. When the values are only in running text, or only some notes were read, the answer says so instead of giving a total as if it were complete.
- [ ] Checked with the same test vaults and questions as Siri, so the two can be compared.
- [ ] Check first whether the on-device model may run when Siri launches Graphite in the background (Apple rate-limits background use).

## Recording transcripts

Issue: [#475](https://github.com/Graphite-Note/Graphite/issues/475)

When: now.

A recording of anything (a meeting, an interview, a voice memo, a lecture) becomes searchable text, so "what did Dana say about the budget" is answered from what was said and not only from what was written down. The transcript is an ordinary note, so Siri finds it through the same `NoteEntity` as any other, and it is useful in Graphite's own search without Siri. Background: section 5 of [Notion-features-for-Graphite.md](Notion-features-for-Graphite.md).

- [ ] After Stop, or from an existing recording's menu, on-device speech recognition writes a Markdown transcript note beside the recording. Nothing leaves the device.
- [ ] Each paragraph starts with a timestamp link that seeks the recording, and degrades to plain text in Obsidian.
- [ ] Core plugin, off by default; progress and cancel; a long recording does not slow writing or recording, and an interrupted transcription can be run again.
- [ ] The recording's language is chosen or detected, among those the device can transcribe, with a clear message when it lacks the language.
- [ ] Tests: timestamps and links, cancel, an existing transcript never overwritten. On a device: a two-hour recording, its time and battery use, and one with several speakers in a noisy room.

## The note on screen

Issue: [#476](https://github.com/Graphite-Note/Graphite/issues/476)

When: now.

"Summarise this", "how long does this take" or "add this to my shopping list" while a note of any kind is open. Apple's View Annotations API maps a view to an entity, so Siri knows which note is meant. Needs `NoteEntity` from Scope ([#45](https://github.com/Graphite-Note/Graphite/issues/45)).

- [ ] The open note's view is annotated with its `NoteEntity` on the iPad, the iPhone and the Mac; in a split, the focused side is the one meant.
- [ ] Nothing is annotated while the "Siri and Spotlight" core plugin is off, or for a note in an excluded folder.
- [ ] Checked in a build given to external testers, not only one run from Xcode, since Xcode builds also get the Developer Preview.
- [ ] Tests: the annotation follows a change of tab, a rename and a delete.

## Start a lecture by voice

Issue: [#477](https://github.com/Graphite-Note/Graphite/issues/477)

When: spring. No schema domain covers starting a recording or opening a note beside a PDF, so this has to be a custom action. Custom actions and content are only in Apple's [Siri AI Developer Preview](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview): they work in development builds and for internal TestFlight testers on 27.3. For external TestFlight testers, which is how Graphite is handed out, and on the App Store, Siri AI handles only Apple's [schema domains](https://developer.apple.com/documentation/appintents/app-schema-domains). Apple says App Store submission opens "in the spring" ([Apple, 2026-11-03](https://developer.apple.com/news?id=gdk2umrf)), so spring 2027; it has given no exact date.

"I'm starting my DSD lecture" makes the note from its template in the course's folder, opens the slides beside it and starts recording. One intent does all of it in a fixed order: Apple says app skills cannot enforce deterministic behaviour.

- [ ] `StartLectureIntent`: the course from its folder, the note from its template, the slides beside it, then the recording through `RecordingController`. Graphite comes to the front, and recording is always visible.
- [ ] `StopRecordingIntent`, and what Siri says when a recording is already running or microphone access is off.
- [ ] Add to Today's Note becomes a custom action in the same release: [adding any custom action makes an app's App Shortcuts unavailable to Siri](https://developer.apple.com/documentation/appintents/bringing-custom-actions-and-content-to-siri).
- [ ] Tests: each step's failure leaves the earlier ones usable (no slides found still records). On an iPad, an iPhone and a Mac by voice.

## PDFs in Siri's answers

Issue: [#478](https://github.com/Graphite-Note/Graphite/issues/478)

When: spring. The Notes domain describes notes, and no domain Siri AI reads describes a PDF or its pages (Files is for Shortcuts only), so a page has to be custom content. Custom actions and content are only in Apple's [Siri AI Developer Preview](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview): they work in development builds and for internal TestFlight testers on 27.3. For external TestFlight testers, which is how Graphite is handed out, and on the App Store, Siri AI handles only Apple's [schema domains](https://developer.apple.com/documentation/appintents/app-schema-domains). Apple says App Store submission opens "in the spring" ([Apple, 2026-11-03](https://developer.apple.com/news?id=gdk2umrf)), so spring 2027; it has given no exact date.

"Which slide has the setup-time diagram?" opens the PDF at that page. Text in scanned pages uses the Vision recognition Graphite already has. Handwriting is left out: Graphite has no handwriting recognition.

- [ ] A `PDFPageEntity` (file, page, page text) in the Spotlight index, under the same core plugin and excluded folders as notes.
- [ ] Text comes from the PDF first and Vision only for scanned pages, in the background, within limits measured on a vault of large PDFs.
- [ ] Opening an answer goes to the page through the existing links to a place in a PDF.
- [ ] Tests: a changed, renamed or deleted PDF updates its pages. On a device: a question answered by the right slide.

## Quiz me

Issue: [#479](https://github.com/Graphite-Note/Graphite/issues/479)

When: spring. A quiz takes several steps, which Apple does with [app skills](https://developer.apple.com/documentation/appintents/orchestrating-complex-actions-with-app-skills). Skills guide custom actions, so they are part of the Developer Preview too. Custom actions and content are only in Apple's [Siri AI Developer Preview](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview): they work in development builds and for internal TestFlight testers on 27.3. For external TestFlight testers, which is how Graphite is handed out, and on the App Store, Siri AI handles only Apple's [schema domains](https://developer.apple.com/documentation/appintents/app-schema-domains). Apple says App Store submission opens "in the spring" ([Apple, 2026-11-03](https://developer.apple.com/news?id=gdk2umrf)), so spring 2027; it has given no exact date.

"Quiz me on chapter 3": Siri asks questions from the notes, one at a time, and says which note the answer is in.

- [ ] A custom action that returns the notes or headings of a chapter, a folder or a tag, within a size limit.
- [ ] A `quiz` skill in the app's one `.skillsbundle`: asks one question at a time, uses only the notes, and links each answer to its note.
- [ ] Nothing is written to the vault unless the person asks for the results to be saved.
- [ ] Checked with Apple's Siri Evaluations framework on a made-up vault, then by voice on a device.

## Read a note aloud by voice

Issue: [#480](https://github.com/Graphite-Note/Graphite/issues/480)

When: spring. No schema domain covers reading a document aloud: the Audio domain is for songs, podcasts, audiobooks and the like. It has to be a custom action. Custom actions and content are only in Apple's [Siri AI Developer Preview](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview): they work in development builds and for internal TestFlight testers on 27.3. For external TestFlight testers, which is how Graphite is handed out, and on the App Store, Siri AI handles only Apple's [schema domains](https://developer.apple.com/documentation/appintents/app-schema-domains). Apple says App Store submission opens "in the spring" ([Apple, 2026-11-03](https://developer.apple.com/news?id=gdk2umrf)), so spring 2027; it has given no exact date.

"Read me today's lecture notes" starts Read Aloud, spoken mathematics included, with the screen off.

- [ ] `ReadNoteAloudIntent` (a note, today's daily note, or a heading) through the existing `ReadAloudSession`, with its voice and pronunciations.
- [ ] Pause, resume and stop from the Lock Screen and headphones when started by Siri with Graphite in the background.
- [ ] Tests: a missing note and an empty note say so. On a locked iPhone with headphones.

## Storage rules

- Spotlight and any passages or embeddings are disposable copies outside the vault (IX-01); losing them costs only search, never content.
- Nothing is sent to the system index while the plugin is off, and excluded folders never are.
- Nothing leaves the device unless the user turned on Private Cloud Compute (Siri's own use of Private Cloud Compute is Apple's setting).

## Open questions

- Does Siri AI reach third-party note bodies in practice, and in which countries and languages on the physical devices?
- Index whole notes, sections, or both?
- Should drawings' recognised text be indexed too?
