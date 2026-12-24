---
name: graphite-vault
description: Check and change an Obsidian or Graphite vault with the `graphite` command. Use after editing notes, bases or canvases in a folder that holds `.obsidian`, to find broken links, headings, blocks, properties and files, and use it instead of `mv` or `cp` to rename or move notes, attach pictures, drawings or files, and change the pages of a PDF.
---

# Working in a vault with `graphite`

A vault is a folder that holds `.obsidian`. Its files are ordinary: read and edit notes with the usual tools. Use `graphite` where a plain edit cannot know what the vault knows.

| To do | Use |
| --- | --- |
| Check files after editing them | `graphite check <file>...` |
| Check everything | `graphite check <vault>` |
| Rename or move a note, file or folder | `graphite move <old path> <new path>`, never `mv`, which breaks links |
| Add a picture, drawing or file to a note | `graphite attach <file> --to <note>` |
| Delete, duplicate, rotate, move or insert PDF pages | `graphite pdf <operation> <file.pdf>`, which keeps ink |

`graphite help <command>` lists the options.

## Checking

Each finding is one line, `path:line:column: severity: message [rule]`. The exit code is 0 without errors, 1 with errors, 2 when nothing was checked.

- Fix the errors an edit introduced. Errors that were there before belong to the vault's owner: name them, and leave them unless asked.
- A link to a note that does not exist yet can be intended. Say so instead of deleting the link.
- `unverified` means the file is only in iCloud. It is not a problem, and nothing should be downloaded for it.
- To see only what an edit introduced: `graphite check --save-baseline <folder> <file>` before it, `graphite check --baseline <folder> <file>` after it.

## Changing

- Run the command with `--dry-run` first when it touches more than one note, and read what it would change.
- `move` refuses when notes that may link to the file could not be read. Report them. Use `--allow-incomplete` only when the vault's owner agrees.
- Pass `--expect-hash <SHA-256>` (`shasum -a 256 <file>`) when the file was read earlier and must not have changed since.
- Links are matched as Obsidian matches them: headings are written as in the note (`[[Note#My heading]]`, not `#my-heading`).

## When macOS refuses access

A message that macOS refused access, or gave no answer, means the app running the command has no permission for the vault's folder. Pass the message on to the person: only they can allow it, under System Settings > Privacy & Security.
