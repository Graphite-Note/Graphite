# Sharing a note: TODO

Created: 2026-12-14.

Status: open questions, nothing decided or built. A note's Share (the iPhone's More menu, the file list's menu, several files from the library's selection) hands the system's share sheet the note's Markdown file alone. PDFs share themselves from their bar (`Docs/iPhone-UX-todo.md` section 24).

## Request

Raised 2026-12-14 while asking for a PDF's Share in its bar: how should a note be shared? The Markdown file alone, or the Markdown with what it embeds? And when a note embeds other notes, which embed others again, are those shared too: every one, down to a chosen depth, or after asking the person each time?

## 1. What a note's Share sends

Issue: [#420](https://github.com/Graphite-Note/Graphite/issues/420)

To decide before anything is built; each answer becomes a build item here.

- [ ] Decide what Share sends for a note: the Markdown file alone; the Markdown with the files it embeds (pictures, drawings, PDFs, audio and video); a rendered copy (the PDF that More › Export to PDF… makes); or a choice between these in the share sheet.
- [ ] Decide what happens to the notes a note embeds (`![[Other note]]`) and to the notes those embed: left out, included as files, written into the shared copy in place of the embed, or followed to a depth the person chooses (one level, all levels, a setting, or asked each time), and what stops a note embedding itself through others.
- [ ] Decide the shape of a share of several files: a folder or a zip that keeps the vault's relative paths, so the links and embeds still resolve when it is opened in Obsidian or Graphite, against loose files.
- [ ] Decide what apps that take text receive (Messages, Mail, Notes): the Markdown as text, the note as formatted text, or the files.
