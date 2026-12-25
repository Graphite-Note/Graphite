# The `graphite` command-line tool: implementation TODO

Created: 2026-12-22.

Status: all three sections are done. What was not checked is listed at the end. Issues: one per section, linked under each heading.

## Request

2026-12-22: a headless `graphite` command that lets AI agents (Claude Code, Codex) check and modify a Graphite vault with Graphite's own parsers. Agents are to be able to modify vaults freely, so commands that write are in scope, not only checks. The checking command comes first.

Agents can already read and write the files of a vault. What they lack is Graphite's knowledge: which file a link means, where an attachment belongs, what is in a drawing or a PDF. A command costs an agent less context than an MCP server and works in scripts and hooks.

## Decisions

Decided 2026-12-22:

- The command is a download of its own, not part of the app. The App Store app is sandboxed, so a tool inside it could not open a vault from Terminal, and the core app stays small. Packaging, signing and the Homebrew tap are separate work.
- It is an executable target of the package, `GraphiteCommandLine`, whose product is named `graphite`, on `GraphiteCore`, `GraphiteIndex` and `GraphiteApple`. It never uses `GraphiteUI`, which would bring in the whole interface of the app. There is no library that only forwards calls.
- A problem found is a typed value of `GraphiteCore` (`VaultDiagnostic`): a rule with a stable code, a severity that follows from the rule, a place in the file and the facts. One presenter in the command words it. Rules are plain functions; there is no registry of rules and nothing in the app shows them.
- Links resolve through `GraphLinkResolver`, the resolver the graph uses, filled with the names of a directory walk. The command makes no index to check files.
- What Obsidian does decides a rule's verdict where Obsidian and Graphite differ, as the vault has to work in both.
- Nothing is downloaded from iCloud Drive. The process tells the kernel not to bring back files that are only in the cloud (`IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES`), so a mistake in the code fails with an error instead of starting a download.
- Problems an edit introduced are found by comparing with a snapshot taken before the edit, not with the last result of an earlier check. A result kept from an earlier run says nothing about a file never checked before, and blames an edit for what another app changed since. The snapshot holds rule codes and link targets, never the text of a note. The first snapshot of a file in a baseline is kept, so a problem is reported until it is fixed.

## 1. `graphite check`

Issue: [#505](https://github.com/Graphite-Note/Graphite/issues/505)

- [x] The executable target `GraphiteCommandLine` (product `graphite`), its row in `scripts/check-imports.py` and in `Docs/Architecture.md`. Done 2026-12-24: `swift build -c release --product graphite` makes one binary of 31 MB that needs macOS 26. `check-imports.py` passes with the row, which allows no `GraphiteUI`.
- [x] The diagnostics model in `GraphiteCore`: rule code, severity, UTF-16 range with line and column, facts. Done 2026-12-24: `VaultDiagnostic`, `VaultDiagnosticRule` and `TextPlace`. `VaultCheckRulesTests` holds every rule to its code and counts lines for each kind of line end.
- [x] Errors: a link or embed no file answers, a `#heading` or `^block` its note does not have, frontmatter that is not valid YAML, a `.base` that cannot be read, a `.canvas` that is not valid JSON. Done 2026-12-24: Also a footnote a link names, and a part of a base that cannot be read. `CheckCommandTests` (22), `VaultCheckRulesTests` (6).
- [x] Warning: a property whose value does not fit its type in `.obsidian/types.json`. Done 2026-12-24: `testPropertyValuesAgainstTheirTypes`, `testValuesATypeAccepts`.
- [x] Information: a drawing without editing data, which is a legitimate state. Done 2026-12-24: `testADrawingWithoutEditingDataIsInformation`.
- [x] Names come from a directory walk. A target only in iCloud is reported as unverified and never fails a run. A file or folder the system refuses to open is reported as unreadable, apart from it. Done 2026-12-24: `testFilesOnlyInTheCloudNeverFail`, with files the test declares to be only in iCloud, and `testAFileTheSystemRefusesIsAnErrorAndATargetAWarning`. Not run against a file that really is only in iCloud Drive.
- [x] Exit codes: 0 clean, 1 errors, 2 usage error or unreadable vault. `--json` carries `schemaVersion`. Done 2026-12-24: `testWrongArguments`, `testAVaultTheSystemRefusesFailsWithWhatToDo`, and the JSON is what most tests read.
- [x] Only the problems an edit introduced: `--save-baseline` before the edit, `--baseline` after it. Done 2026-12-24: Four tests, one of them that a snapshot holds no text of the note.
- [x] Each rule's verdict compared with Obsidian's on a generated vault. Done 2026-12-24: Obsidian 1.15.1 opened a generated vault, and its own index of links and properties was read. 69 findings about links, headings, blocks and property types are the same. The 10 that differ, and 5 notes whose frontmatter is judged differently, are listed below. Bases and canvases are not in that index and were compared by opening them.
- [x] Times and memory of a check of one note and of a whole vault, on a generated vault. Done 2026-12-24: On an M5 Max busy with other builds, one note of a vault of 10,000 takes 0.03 to 0.05 s and 23 MB, all 10,000 notes 0.43 to 0.55 s and 43 MB.

## 2. Agent integration

Issue: [#506](https://github.com/Graphite-Note/Graphite/issues/506)

- [x] A skill file that tells an agent what the command does and when to use it. Done 2026-12-24: [`AgentSkills/graphite-vault/SKILL.md`](../AgentSkills/graphite-vault/SKILL.md).
- [x] A Claude Code hook that takes a snapshot before an edit and reports what the edit introduced after it. Done 2026-12-24: `check-edit-hook.sh`, `CheckEditHookTests` (5). In a real session of Claude Code 2.1.353 on a generated vault, the agent was told of the missing heading its edit linked to, and a broken link from before the edit was only counted.
- [x] A privacy prompt of macOS under a hook cannot fail silently: access refused and access never answered both reach the agent as a message. Done 2026-12-24: `testAccessThatIsRefusedReachesTheAgent` runs the hook in a sandbox that refuses the vault as macOS does, and `testAnAccessThatNeverAnswersIsGivenUpOn` an access that never answers. A real prompt was not seen.
- [x] A usage guide with examples, `Docs/Agent-CLI.md`. Done 2026-12-24: With the settings that turn the hook on and lines for an `AGENTS.md`.
- [x] The skill keeps itself and the command up to date: it tells the agent to look for a newer version when it has not looked for 30 days. Done 2026-12-25: `update-skill.sh`, `SkillUpdateTests` (6) beside a stand-in for Homebrew. With the real Homebrew and 0.1.0 a look that finds nothing newer takes 2.7 s, and 0.02 s within the 30 days. With the release of 0.1.1 it took an installed 0.1.0 and a copy of the skill marked 0.1.0 to 0.1.1. The skill published with 0.1.0 has no such script, so a copy of it has to be replaced once by hand. A test holds the skill to the command's version.

## 3. Changes that plain text edits cannot make safely

Issue: [#507](https://github.com/Graphite-Note/Graphite/issues/507)

- [x] `graphite move`: moves or renames a file or folder and rewrites the links to it (`VaultFileOperations`). Refuses when notes could not be checked or updated, unless told otherwise. Done 2026-12-24: Seven tests, among them a vault reached through a symbolic link, and notes in a linked folder, which are listed and stop the move.
- [x] `graphite attach`: puts a file in the vault's attachment folder and embeds it in a note as the vault's settings say. Done 2026-12-24: Three tests, for the settings, Markdown links, and a changed note, which leaves no copy behind.
- [x] `graphite pdf`: page operations on a PDF (insert, delete, move, rotate, duplicate) that keep Graphite's ink. Done 2026-12-24: `testPageOperations`, `testRotatingPages`, `testPageOperationsThatAreRefused`.
- [x] `--dry-run` and `--expect-hash` on every command that writes; writes are coordinated and atomic. Done 2026-12-24: `testADryRunOfAMoveChangesNothing`, `testAttachRefusesAChangedNoteAndLeavesNoCopy`, and the refusals above.
- [x] A lock per vault, and an index in the command's own cache, never in the app's container. Done 2026-12-24: `testASecondCommandWaitsForTheVault`. Both are in `~/Library/Caches/graphite-command-line`.
- [x] Times of the index's first build and of bringing it up to date. Done 2026-12-24: On the same Mac and the 10,000 notes, a planned move takes 1.4 s and 51 MB the first time, 0.11 s and 36 MB after that.
- [x] The app holds unsaved edits to a note and the command writes the same file: nothing is lost. Done 2026-12-24: `CommandLineToolBesideTheAppTests` (4) runs the command as a process of its own beside an open note, for `attach`, for a move of the note, and for a move that rewrites its links.
- [x] The app holds unsaved ink on a PDF and `graphite pdf` changes the same file: nothing is lost. Done 2026-12-24: `testUnsavedInkIsKeptWhenTheCommandChangesThePDF`. The ink stays on screen and goes into the file or into the copy the app offers, and the page the command turned stays turned.
- [x] The usage guide covers the commands that write. Done 2026-12-24.

## Where the verdict differs from Obsidian's

Found with the generated vault, and left as they are:

- Obsidian answers `[[older/Unique]]` with `Folder/Unique.md`, since the path ends in the same letters, and `[[../Same]]` from a note at the top of the vault. Both are reported.
- `[[|x]]`, and a link opened inside another one (`[[Target#With [[Link and code bold]]`), are unanswered links to Obsidian. Neither is reported.
- A number written `0x10` and a list of one date are reported as not fitting the types number and date.
- Properties with an empty name (`: x`) are reported. Frontmatter with an unclosed `---`, or whose first line is `--- ` with a space, is no frontmatter to Obsidian, and nothing is said about it.
- Obsidian cannot open a base of only a comment or a canvas of only spaces. Neither is reported.
- Links in canvases are checked, though Obsidian's index does not list them.

## Not checked

- A vault with files that really are only in iCloud Drive, and a real privacy prompt of macOS.
- Codex, or an agent using the skill for its own work.
- ~~A binary that is signed, notarized and downloaded.~~ Checked 2026-12-24 with version 0.1.0 (`Homebrew-todo.md` section 6).

## Later, not now

An MCP server, rendering a note, text recognition, `check --fix`, an undo journal, watching a vault, and finding the notes whose links an edit elsewhere broke.
