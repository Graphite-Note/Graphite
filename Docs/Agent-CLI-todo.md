# The `graphite` command-line tool: implementation TODO

Created: 2026-12-22.

Status: section 1 under way. Issues: one per section, linked under each heading.

## Request

2026-12-22: a headless `graphite` command that lets AI agents (Claude Code, Codex) check and modify a Graphite vault with Graphite's own parsers. Agents are to be able to modify vaults freely, so commands that write are in scope, not only checks. The checking command comes first.

Agents can already read and write the files of a vault. What they lack is Graphite's knowledge: which file a link means, where an attachment belongs, what is in a drawing or a PDF. A command costs an agent less context than an MCP server and works in scripts and hooks.

## Decisions

Decided 2026-12-22:

- The command is a download of its own, not part of the app. The App Store app is sandboxed, so a tool inside it could not open a vault from Terminal, and the core app stays small. Packaging, signing and the Homebrew tap are separate work.
- It is an executable target of the package, `GraphiteCommandLine`, whose product is named `graphite`, on `GraphiteCore`, `GraphiteIndex` and `GraphiteApple`. It never uses `GraphiteUI`, which brings in MLX and PostgresNIO. There is no library that only forwards calls.
- A problem found is a typed value of `GraphiteCore` (`VaultDiagnostic`): a rule with a stable code, a severity that follows from the rule, a place in the file and the facts. One presenter in the command words it. Rules are plain functions; there is no registry of rules and nothing in the app shows them.
- Links resolve through `GraphLinkResolver`, the resolver the graph uses, filled with the names of a directory walk. The command makes no index to check files.
- What Obsidian does decides a rule's verdict where Obsidian and Graphite differ, as the vault has to work in both.
- Nothing is downloaded from iCloud Drive. The process tells the kernel not to bring back files that are only in the cloud (`IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES`), so a mistake in the code fails with an error instead of starting a download.
- Problems an edit introduced are found by comparing with a snapshot taken before the edit, not with the last result of an earlier check. A result kept from an earlier run says nothing about a file never checked before, and blames an edit for what another app changed since. The snapshot holds rule codes and link targets, never the text of a note. The first snapshot of a file in a baseline is kept, so a problem is reported until it is fixed.

## 1. `graphite check`

Issue: [#505](https://github.com/Graphite-Note/Graphite/issues/505)

- [ ] The executable target `GraphiteCommandLine` (product `graphite`), its row in `scripts/check-imports.py` and in `Docs/Architecture.md`.
- [ ] The diagnostics model in `GraphiteCore`: rule code, severity, UTF-16 range with line and column, facts.
- [ ] Errors: a link or embed no file answers, a `#heading` or `^block` its note does not have, frontmatter that is not valid YAML, a `.base` that cannot be read, a `.canvas` that is not valid JSON.
- [ ] Warning: a property whose value does not fit its type in `.obsidian/types.json`.
- [ ] Information: a drawing without editing data, which is a legitimate state.
- [ ] Names come from a directory walk. A target only in iCloud is reported as unverified and never fails a run. A file or folder the system refuses to open is reported as unreadable, apart from it.
- [ ] Exit codes: 0 clean, 1 errors, 2 usage error or unreadable vault. `--json` carries `schemaVersion`.
- [ ] Only the problems an edit introduced: `--save-baseline` before the edit, `--baseline` after it.
- [ ] Each rule's verdict compared with Obsidian's on a generated vault.
- [ ] Times and memory of a check of one note and of a whole vault, on a generated vault.

## 2. Agent integration

Issue: [#506](https://github.com/Graphite-Note/Graphite/issues/506)

- [ ] A skill file that tells an agent what the command does and when to use it.
- [ ] A Claude Code hook that takes a snapshot before an edit and reports what the edit introduced after it.
- [ ] A privacy prompt of macOS under a hook cannot fail silently: access refused and access never answered both reach the agent as a message.
- [ ] A usage guide with examples, `Docs/Agent-CLI.md`.

## 3. Changes that plain text edits cannot make safely

Issue: [#507](https://github.com/Graphite-Note/Graphite/issues/507)

- [ ] `graphite move`: moves or renames a file or folder and rewrites the links to it (`VaultFileOperations`). Refuses when notes could not be checked or updated, unless told otherwise.
- [ ] `graphite attach`: puts a file in the vault's attachment folder and embeds it in a note as the vault's settings say.
- [ ] `graphite pdf`: page operations on a PDF (insert, delete, move, rotate, duplicate) that keep Graphite's ink.
- [ ] `--dry-run` and `--expect-hash` on every command that writes; writes are coordinated and atomic.
- [ ] A lock per vault, and an index in the command's own cache, never in the app's container.
- [ ] Times of the index's first build and of bringing it up to date.
- [ ] The app holds unsaved edits and the command writes the same file: nothing is lost.
- [ ] The usage guide covers the commands that write.

## Later, not now

An MCP server, rendering a note, text recognition, `check --fix`, an undo journal, watching a vault, and finding the notes whose links an edit elsewhere broke.
