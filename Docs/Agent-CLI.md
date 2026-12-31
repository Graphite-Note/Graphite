# The `graphite` command

`graphite` checks and changes an Obsidian or Graphite vault from Terminal, scripts and AI agents, with the parsers the app uses. It needs macOS 26 and neither the app nor Obsidian. The plan and its state are in [Agent-CLI-todo.md](Agent-CLI-todo.md).

## Installing it

```bash
brew install graphite-note/tap/graphite-cli
```

It needs a Mac with Apple silicon. `brew upgrade graphite-cli` updates it, after `brew update`. Without Homebrew, the zip is on [the releases page](https://github.com/Graphite-Note/Graphite/releases); it is signed and notarized.

## Completing with the Tab key

In zsh, bash and fish, Tab completes the commands, their options, the fixed words (PDF operations, shell names) and paths: folders where a folder is meant, notes after `--to`, PDFs where a PDF is meant. Homebrew installs the scripts with the command, from version 0.1.2 on. The shell has to read Homebrew's completions, which [Homebrew explains](https://docs.brew.sh/Shell-Completion). Without Homebrew, `graphite completions zsh`, `bash` or `fish` prints the script, and `graphite help completions` shows how to load it. Bash is the one macOS comes with (3.2) or later, without the bash-completion package.

## Building it

```bash
swift build -c release --product graphite
```

The binary is `graphite` in the folder that `swift build -c release --show-bin-path` prints.

## `graphite check`

```bash
graphite check "Course/Lecture 3.md"
```

```
Course/Lecture 3.md:12:4: error: No file in the vault answers the link “Lecture 2 notes”. [unresolved-link]
Course/Lecture 3.md:20:1: error: Course/Lecture 1.md has no heading “Sampling”. [missing-heading]
1 file checked: 2 errors, 0 warnings, 0 for information.
```

A folder is checked with everything in it, and `graphite check .` inside a vault checks all of it. The vault is the nearest folder above the files that holds `.obsidian`, or the one `--vault` names.

| Rule | Severity | Found when |
| --- | --- | --- |
| `unresolved-link`, `unresolved-embed` | error | no file of the vault answers the link or embed |
| `missing-heading`, `missing-block`, `missing-footnote` | error | the note is there, and what the link names after `#` is not |
| `invalid-frontmatter` | error | the properties are not valid YAML, or not names with values |
| `invalid-base` | error | a `.base` file cannot be read |
| `incomplete-base` | error | a part of a base cannot be read, such as a filter: Graphite leaves it out, Obsidian may not open the base |
| `invalid-canvas` | error | a `.canvas` file is not valid JSON |
| `unreadable-file` | error | the system refuses to open a checked file, or it is damaged or not text |
| `property-type-mismatch` | warning | a value does not fit the property's type in `.obsidian/types.json` |
| `unreadable-target` | warning | the file a link leads into cannot be opened, so its heading or block is not known |
| `drawing-without-editing-data` | information | a drawing shows but its strokes cannot be edited, which is a legitimate state |
| `unverified-file`, `unverified-target` | information | the file is only in iCloud, or too large |

What Obsidian does decides where Obsidian and Graphite differ, down to the properties: a link counts there only when it is the whole quoted value (`up: "[[Note]]"`). Graphite also opens links to a heading written as GitHub writes it (`#my-heading`); Obsidian does not, so they are reported.

Nothing is ever downloaded from iCloud. Files that are only there are reported as unverified and never fail a check.

Exit codes: 0 without errors, 1 with errors, 2 when nothing was checked because the arguments were wrong or the vault could not be read.

### JSON

`--json` prints one object on one line. `schemaVersion` is 1 and rises when a field changes its meaning or goes; new fields do not raise it.

```json
{"checkedFileCount":1,"errorCount":1,"findings":[{"column":4,"length":19,"line":12,"location":310,"message":"No file in the vault answers the link “Lecture 2 notes”.","path":"Course/Lecture 3.md","rule":"unresolved-link","severity":"error","subject":"Lecture 2 notes"}],"informationCount":0,"schemaVersion":1,"vault":"/Users/name/Vault/","warningCount":0}
```

`line` and `column` count from 1, `location` from 0, all in UTF-16 units. They are missing for a finding about a whole file or inside a canvas.

### Only the problems an edit introduced

```bash
graphite check --save-baseline /tmp/before "Course/Lecture 3.md"
```

```bash
graphite check --baseline /tmp/before "Course/Lecture 3.md"
```

The first command notes the problems the file has, as rule codes and link targets, never as text of the note. The second, after the edit, prints and counts only the others. The first snapshot of a file is kept, so a problem is reported until it is fixed; a new folder starts afresh. A file without a snapshot is named in the summary and does not fail the check.

Problems an edit causes in other notes, as when a heading they link to is renamed, are found by checking the whole vault.

## `graphite move`

```bash
graphite move --dry-run "Lecture 3.md" "Course/Sampling.md"
```

```
Would move Lecture 3.md to Course/Sampling.md.
Would update Home.md: 2 links.
```

Without `--dry-run` it moves the file or folder and rewrites the links in the style they were written in. It refuses when a note could not be read or rewritten, since its links would then be left behind, and lists such notes. Notes in a linked folder (a symbolic link) are listed too when they hold the name of what moves, as their links are not rewritten. `--allow-incomplete` moves anyway and exits with 1.

The first move in a vault builds an index in `~/Library/Caches/graphite-command-line`, later ones bring it up to date. That folder can be deleted at any time.

## `graphite attach`

```bash
graphite attach ~/Downloads/plot.png --to "Course/Sampling.md" --line 14
```

Copies the file to the folder the vault's settings give the note's attachments and embeds it as the settings say. A name that is taken gets a number. Without `--line` the embed goes to the end of the note, and with `--no-embed` it is only printed. A Graphite drawing keeps its editing data.

## `graphite pdf`

```bash
graphite pdf delete Slides.pdf --pages 2,4-6
```

```bash
graphite pdf insert Slides.pdf --from Handout.pdf --at 1
```

The operations are `delete`, `duplicate`, `rotate`, `move` and `insert`. Ink, text boxes, the outline and links between pages stay with their pages. Links in notes to a page (`[[Slides.pdf#page=3]]`) are not changed.

## Writing safely

Every command that writes takes `--dry-run`, and `--expect-hash <SHA-256>` to refuse when the file is not the one that was read (`shasum -a 256 <file>`). A file is replaced in one step and only while it is still the version the command worked from, so an edit made meanwhile in Graphite, Obsidian or on another device is kept and the command refuses. Graphite notices a change under edits it has not saved and asks which version to keep. Two `graphite` commands never change the same vault at the same time.

## Claude Code

The folder [`AgentSkills/graphite-vault`](../AgentSkills/graphite-vault) holds a skill and a hook. With Homebrew it is also at `$(brew --prefix)/share/graphite-cli/graphite-vault`. The skill goes to `~/.claude/skills/graphite-vault`, or to `.claude/skills/graphite-vault` in a vault. The hook reports to the agent, right after each edit of a note, base or canvas, what the edit broke. It is turned on in `settings.json`:

```json
{
  "hooks": {
    "PreToolUse": [
      { "matcher": "Edit|Write", "hooks": [{ "type": "command", "timeout": 60, "command": "~/.claude/skills/graphite-vault/scripts/check-edit-hook.sh before" }] }
    ],
    "PostToolUse": [
      { "matcher": "Edit|Write", "hooks": [{ "type": "command", "timeout": 60, "command": "~/.claude/skills/graphite-vault/scripts/check-edit-hook.sh after" }] }
    ]
  }
}
```

Edits made by shell commands do not reach the hook.

The skill tells the agent to run its `scripts/update-skill.sh` before the first use in a session. When it last looked 30 days ago or more, it gets the latest `graphite` with Homebrew and replaces the copied skill and hook if the package holds a newer version. A replaced file is kept beside the new one with `.old` at its end. `update-skill.sh --now` looks at once. Homebrew alone updates the command, not a copy of the skill.

## Codex and other agents

Agents that read an `AGENTS.md` can be told in a few lines, in the vault's own:

```markdown
After editing notes, run `graphite check` on them and fix the errors the edit introduced.
Rename and move with `graphite move`, add files with `graphite attach`, change PDF pages with `graphite pdf`.
`graphite help <command>` lists the options.
```

## Permission to read the vault

macOS protects the Documents and Desktop folders, iCloud Drive and other apps' folders. The permission belongs to the app that runs the command: a terminal, or the agent's app. When it is refused, or when a prompt stays unanswered for 20 seconds, the command says so and exits with 2, and the hook passes the message to the agent. The permission is given under System Settings > Privacy & Security > Files and Folders, or Full Disk Access.
