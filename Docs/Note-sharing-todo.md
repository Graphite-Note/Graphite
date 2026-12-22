# Sharing a note: TODO

Created: 2026-12-14.

Status: decided and built on 2026-12-21 (sections 1 and 2). A note's Share offers Markdown File, Note with Attachments and PDF. Before that it handed the system's share sheet the note's Markdown file alone. PDFs share themselves from their bar (`Docs/iPhone-UX-todo.md` section 24).

## Request

Raised 2026-12-14 while asking for a PDF's Share in its bar: how should a note be shared? The Markdown file alone, or the Markdown with what it embeds? And when a note embeds other notes, which embed others again, are those shared too: every one, down to a chosen depth, or after asking the person each time?

## 1. What a note's Share sends

Issue: [#420](https://github.com/Graphite-Note/Graphite/issues/420)

Decided 2026-12-21 (section 2). The four questions below are answered there and became the build items of this section.

- [x] Decide what Share sends for a note: the Markdown file alone; the Markdown with the files it embeds (pictures, drawings, PDFs, audio and video); a rendered copy (the PDF that More › Export to PDF… makes); or a choice between these in the share sheet.
  Decided 2026-12-21: a choice (decision 1).
- [x] Decide what happens to the notes a note embeds (`![[Other note]]`) and to the notes those embed: left out, included as files, written into the shared copy in place of the embed, or followed to a depth the person chooses (one level, all levels, a setting, or asked each time), and what stops a note embedding itself through others.
  Decided 2026-12-21: included as files, through all levels, each once (decision 2).
- [x] Decide the shape of a share of several files: a folder or a zip that keeps the vault's relative paths, so the links and embeds still resolve when it is opened in Obsidian or Graphite, against loose files.
  Decided 2026-12-21: one ZIP that keeps the paths (decision 3).
- [x] Decide what apps that take text receive (Messages, Mail, Notes): the Markdown as text, the note as formatted text, or the files.
  Decided 2026-12-21: the Markdown as text (decision 4).

Built from the decisions:

- [x] Share on a note offers its forms (decisions 1, 5): on the iPhone's More menu, in the file list's and the library's menus, in More › File on the iPad and in the ••• menu on the Mac.
  Done 2026-12-21: `NoteShareForm` declares the forms once, `NoteShareSheet` and `NoteSharing` offer them, make the chosen file with its progress and Stop, and open the system's share sheet; every menu asks through `WorkspaceModel.shareNote(at:)`. Tests: `NoteSharingTests` (7), passing on macOS. Checked on an iPhone 17 Pro simulator (iOS 27.2) of its own with a made-up vault: More › Share on a note with a picture and an embedded note lists three forms, on a note without embeds two; the PDF is the one Export to PDF… makes; closing the share sheet without sending returns to the forms, and once something was sent the forms close too. Not checked by eye: the iPad, and the Mac's sheet and share menu.
- [x] Note with Attachments (decisions 2, 3).
  Done 2026-12-21: `NoteShareContents` (Core) follows the embeds, `NoteShareArchive` (GraphiteApple) packs them. Tests, passing on macOS: `NoteShareContentsTests` (6: nesting, loops, duplicates, a canvas's cards, cover and icon, missing files) and `NoteShareArchiveTests` (6: paths, the vault unchanged, no system metadata, unreadable files, a link out of the vault, cancelling). Checked in that simulator: the ZIP of a note whose embedded note embeds it back held the four files at their vault paths and not the note it only links; the vault was byte for byte the same; a missing film was named, with Share Without Missing Files, and the ZIP was removed on Cancel and when the share sheet closed. Not checked: a file that is only in iCloud (the simulator has no iCloud account), a video of gigabytes.
- [x] Text for the apps that take text (decision 4).
  Done 2026-12-21: `SharedNoteItemSource` gives AirDrop, Mail, Messages, Save to Files and Print the file, and Copy and other apps' share extensions the Markdown as text with the file. Tests: `NoteSharingTests` on macOS and hosted `SharedNoteItemSourceHostedTests` (3) in that simulator, passing. Checked in the simulator with Reminders, which wrote the file's address (`file:///…`) when given the file alone and now writes the note's text. Not checked: Notes (not in the simulator), and what each Mac app takes.

## 2. Decisions

All of 2026-12-21, chosen as defaults so the feature could be built; each can be changed.

1. Share on a note offers a choice. A note that embeds something offers Markdown File, Note with Attachments and PDF; a note that embeds nothing offers Markdown File and PDF. The PDF is the one More › Export to PDF… makes, with the options last used there.
2. Note with Attachments holds the note, every file it embeds (pictures, drawings, PDFs, audio, video, bases, canvases) and the notes it embeds, followed through all levels, each file once, so a note that embeds itself through others ends. The cover and the picture icon in a note's properties go too, since they are drawn above it, and so do the files on an embedded canvas. Notes that are linked but not embedded stay out, as do embeds in code and in `%%` comments, and web addresses. A file that is only in iCloud is downloaded if possible; one that is missing or cannot be downloaded is named before anything is sent, with Share Without Missing Files.
3. It is one ZIP named after the note, holding one folder of the same name in which every file has its path in the vault, so the unzipped folder opens as a vault in Obsidian or Graphite and its links and embeds resolve. It is made off the main thread by the system (`NSFileCoordinator`'s `.forUploading`; no ZIP writer of Graphite's own) in a temporary folder removed afterwards.
4. An app that takes text gets the note's Markdown as text; one that takes files gets the file.
5. The choices are a sheet of their own, opened by Share…, not entries of the system's share sheet: the file of a form is made only once that form is chosen.
6. On the Mac the temporary folder of a file that was sent stays until a later share finds it over an hour old, since an app that took the file (a new message in Mail) may still be opening it.
7. Several files chosen in the library are shared as the files they are, as before, without this choice. A file that is not a note goes to the system's share sheet at once, as before.
8. The Mac's and the iPad's menu bar had no Share and got none; Share… is in the ••• menu there.
