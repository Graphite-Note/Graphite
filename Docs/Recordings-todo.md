# Recordings: TODO

Created: 2026-12-22, from two sections of [Siri-vault-answers-todo.md](Siri-vault-answers-todo.md). Neither depends on the rest of that plan.

Status: not started.

## Request

A recording of anything (a meeting, an interview, a voice memo, a lecture) starts and stops by voice, and its words become searchable text. It has to work for any vault: nothing depends on a folder name, a file naming scheme, a tag, a template or a language.

## 1. Start and stop a recording by voice

Issue: [#477](https://github.com/Graphite-Note/Graphite/issues/477)

When: now, with fixed phrases that name Graphite, as App Shortcuts. Freer wording ("record an interview with Dana") needs a custom action and waits for spring, in section 8 of [Siri-vault-answers-todo.md](Siri-vault-answers-todo.md#8-in-spring-pages-of-pdfs-and-freer-wording).

- [ ] `StartRecordingNoteIntent`, "Start recording in Graphite": makes a note in the vault opened last, opens it and starts recording, with Graphite in front and the recording always visible. The note gets the name and the folder any new note gets.
- [ ] The name, an existing note in place of a new one, and a file to open beside it can be set in Shortcuts. Nothing is guessed from folder or file names.
- [ ] The recording goes through `WorkspaceModel.startRecording`, which decides the file's place and the recovery data, so a recording started by voice survives a crash like any other.
- [ ] `StopRecordingIntent`, "Stop recording in Graphite". Clear answers when a recording is already running, none is, or microphone access is off.
- [ ] Decide on `AudioRecordingIntent`: on iOS and iPadOS it requires a [Live Activity for the whole recording](https://developer.apple.com/documentation/appintents/audiorecordingintent), or the system stops the recording. Graphite has no Live Activity today.
- [ ] Tests: a vault without folders, a name already taken, no vault open yet, a file that is not found still records, and each step's failure leaves the earlier ones usable. By voice on an iPad, an iPhone and a Mac, from a locked device as well.

## 2. Transcripts

Issue: [#475](https://github.com/Graphite-Note/Graphite/issues/475)

When: now. "What was said about the budget" is found in Graphite's own search, and by Siri once notes are sent to it. Background: section 5 of [Notion-features-for-Graphite.md](Notion-features-for-Graphite.md).

- [ ] After Stop, or from an existing recording's menu, on-device speech recognition writes a Markdown note beside the recording. Nothing leaves the device.
- [ ] Each paragraph starts with a timestamp link that seeks the recording, and is plain text in Obsidian.
- [ ] Speakers are not told apart: Apple's `SpeechTranscriber` gives times and confidence only. The transcript never names a speaker.
- [ ] The person chooses the language, with the device's as the default, among those the device can transcribe. The Speech framework does not detect it. A clear message when the language or the transcriber is not available.
- [ ] Core plugin, off by default, with progress and cancel. A long recording does not slow writing or recording, and an interrupted transcription can be run again.
- [ ] The transcript of an excluded recording is excluded from Siri as well.
- [ ] Tests: timestamps and links, cancel, an existing transcript never overwritten. On a device: a two-hour recording, its time and battery use, and one with several people in a noisy room.
