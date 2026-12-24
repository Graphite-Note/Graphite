# Recordings: TODO

Created: 2026-12-22, from two sections of [Siri-vault-answers-todo.md](Siri-vault-answers-todo.md). Neither depends on the rest of that plan.

Status: both sections are built (2026-12-22), with checks by voice and on a device open.

## Request

A recording of anything (a meeting, an interview, a voice memo, a lecture) starts and stops by voice, and its words become searchable text. It has to work for any vault: nothing depends on a folder name, a file naming scheme, a tag, a template or a language.

## 1. Start and stop a recording by voice

Issue: [#477](https://github.com/Graphite-Note/Graphite/issues/477)

When: now, with fixed phrases that name Graphite, as App Shortcuts. Freer wording ("record an interview with Dana") needs a custom action and waits for spring, in section 8 of [Siri-vault-answers-todo.md](Siri-vault-answers-todo.md#8-in-spring-pages-of-pdfs-and-freer-wording).

- [ ] `StartRecordingNoteIntent`, "Start recording in Graphite": makes a note in the vault opened last, opens it and starts recording, with Graphite in front and the recording always visible. The note gets the name and the folder any new note gets. Built 2026-12-22: `RecordingShortcuts`, `WorkspaceModel.startRecordingNote`. Tests: `RecordingShortcutsTests`, `WorkspaceRecordingShortcutsTests`. Missing: the intent run by the system and by voice.
- [x] The name, an existing note in place of a new one, and a file to open beside it can be set in Shortcuts. Nothing is guessed from folder or file names. Done 2026-12-22: three optional texts, a note and a file by name or by path as in a link; the file opens in the split, and on an iPhone, which shows one file at a time, the note stays. A name already taken gets a number. Tests: `WorkspaceRecordingShortcutsTests`; the Shortcuts editor was not looked at.
- [x] The recording goes through `WorkspaceModel.startRecording`, which decides the file's place and the recovery data, so a recording started by voice survives a crash like any other. Done 2026-12-22: Start calls it after opening the note. Tests: `WorkspaceRecordingShortcutsTests`, and those of `startRecording` itself.
- [ ] `StopRecordingIntent`, "Stop recording in Graphite". Clear answers when a recording is already running, none is, or microphone access is off. Built 2026-12-22: each case has its sentence (`RecordingShortcutFailure`), also for no vault, the core plugin off and an earlier recording not saved yet; Stop answers with the file's name once the note is saved with its embed, and gives up a start still waiting for the microphone. Two starts at once make one note. Start says nothing when it succeeds, as Siri would say it into the recording. Tests: `RecordingShortcutsTests`, `WorkspaceRecordingShortcutsTests`. Missing: Stop with a real recording.
- [x] Decide on `AudioRecordingIntent`: on iOS and iPadOS it requires a [Live Activity for the whole recording](https://developer.apple.com/documentation/appintents/audiorecordingintent), or the system stops the recording. Graphite has no Live Activity today. Decided 2026-12-22: not adopted. The protocol is for recording without the app in front; Start brings Graphite to the front before it runs and records there as from its button, which goes on in the background as it does today. With a Live Activity, Start could record from a locked device without opening Graphite; that would be a feature of its own.
- [ ] Tests: a vault without folders, a name already taken, no vault open yet, a file that is not found still records, and each step's failure leaves the earlier ones usable (these pass, 2026-12-22), and Stop during a start, two starts at once, two windows at a launch and a recording reported twice (these pass, 2026-12-24). Still missing: by voice on an iPad, an iPhone and a Mac, from a locked device as well.

## 2. Transcripts

Issue: [#475](https://github.com/Graphite-Note/Graphite/issues/475)

When: now. "What was said about the budget" is found in Graphite's own search, and by Siri once notes are sent to it. Background: section 5 of [Notion-features-for-Graphite.md](Notion-features-for-Graphite.md).

- [ ] After Stop, or from an existing recording's menu, on-device speech recognition writes a Markdown note beside the recording. Nothing leaves the device. Built 2026-12-22: Transcribe Recording in the menus of the file, the embed and the tab, and Transcribe After Stop in Settings (off); the note is “<recording> Transcript.md”. `WorkspaceRecordingTranscriptsTests` and `RecordingTranscriptsTests` cover it with made-up words in place of the recognizer. Missing: a real recording written down by Graphite on a device.
- [x] Each paragraph starts with a timestamp link that seeks the recording, and is plain text in Obsidian. Done 2026-12-22: `[[Talk.m4a#t=83|1:23]]`, or a Markdown link where the vault prefers those; Obsidian shows it as an ordinary link and `#t=` is its own form for a time in a file. The player in the note moves when the note shows the recording, else the recording opens in a tab. Tests: `TimedSpeechTests`, `RecordingTranscriptNoteTests`, `MediaTimeFragmentTests`, `WorkspaceRecordingTimeLinksTests`, the last with a silent file that is moved and never played. Not opened in Obsidian itself.
- [x] Speakers are not told apart: Apple's `SpeechTranscriber` gives times and confidence only. The transcript never names a speaker. Done 2026-12-22: paragraphs are cut at pauses and ends of sentences only (`TranscriptParagraphRules`), and the note says it was made by speech recognition; `TimedSpeechTests`, `RecordingTranscriptNoteTests`.
- [x] The person chooses the language, with the device's as the default, among those the device can transcribe. The Speech framework does not detect it. A clear message when the language or the transcriber is not available. Done 2026-12-22: in the sheet and in Settings; no other language is used in place of the chosen one, and a missing model is offered for download, never fetched unasked. Tests: `SpokenLanguageChoiceTests`, `RecordingTranscriptSetupTests`, `RecordingTranscriptsTests`, against a stand-in for the device; a real download was not tried.
- [ ] Core plugin, off by default, with progress and cancel. A long recording does not slow writing or recording, and an interrupted transcription can be run again. Built 2026-12-22: one transcript at a time, at utility priority, the sound decoded as it is needed; Cancel leaves no file; the vault is not left while one runs. Tests: `RecordingTranscriptsTests`, `WorkspaceRecordingTranscriptsTests`, `CorePluginSwitchesTests`. Missing: writing and recording measured while a long transcript runs.
- [ ] The transcript of an excluded recording is excluded from Siri as well. Nothing to act on yet: notes are not sent to Siri. It belongs with the index of [Siri-vault-answers-todo.md](Siri-vault-answers-todo.md); a transcript embeds its recording, so the one can be found from the other.
- [ ] Tests: timestamps and links, cancel, an existing transcript never overwritten (these pass, 2026-12-22). On a device, still missing: a two-hour recording, its time and battery use, and one with several people in a noisy room.
