# Math snippets, as Obsidian's LaTeX Suite: TODO

Created: 2026-12-03.

Status: planned 2026-12-03, nothing built. Issues: [#313](https://github.com/Graphite-Note/Graphite/issues/313) to [#319](https://github.com/Graphite-Note/Graphite/issues/319), one per section, linked under each heading.

## Request

Asked 2026-12-03, with a link to Obsidian's LaTeX Suite plugin (https://community.obsidian.md/plugins/obsidian-latex-suite): "do we have something like this for graphite", then "Write the todo".

LaTeX Suite (artisticat, MIT licence, version 1.14.0 in the real vault) makes typing LaTeX math fast: short triggers expand into LaTeX as they are typed (`mk` becomes `$…$`, `@a` becomes `\alpha`, `x/` becomes `\frac{x}{}`), Tab jumps through the places left to fill, and the editor helps with matrices, brackets and a live preview of the formula. The result must be the same typing in Graphite, on the Mac, the iPad and the iPhone, driven by the snippets and settings the vault already keeps for the plugin, so a note is written with the same strokes in both apps.

## What exists today (2026-12-03)

- **The plugin cannot run in Graphite.** Every feature of LaTeX Suite is a CodeMirror editor extension (`registerEditorExtension`), and Graphite's editor is native (TextKit 2), not CodeMirror. `CommunityPluginList.pluginsGraphiteDoesItself` (`Sources/GraphiteCore/CommunityPluginList.swift`) keeps it off in Graphite for that reason, and Settings › Community plugins says so under it (`Docs/Separate-plugin-list-todo.md`). The name of that list is wrong for this plugin: Graphite does none of its work today.
- **Math Graphite already has.** Live Preview draws `$…$` and `$$…$$` as typeset math when the cursor is outside them (`ConcealedReplacement.inlineMath`, `DisplayMathLines.swift`, `MarkdownInlineMathSyntax.swift`), with the math renderer of the vendored Textual package. Typing `$` over a selection wraps it (`MarkdownEditing.markdownWrapMarkers`, `Sources/GraphiteCore/MarkdownEditing.swift`). Brackets are typed in pairs and Backspace removes an empty pair (`MarkdownEditing.pairing`, `deletingPair`, called from `EditingBehaviorTyping.swift`). Read Aloud speaks math (`MathSpeech.swift`).
- **The real vault's LaTeX Suite settings** (`.obsidian/plugins/obsidian-latex-suite/data.json`): 200 snippets, 194 of them automatic (option `A`), 186 for math only (option `m`), 40 with regular-expression triggers (option `r` or `/…/`), 6 with JavaScript function replacements, 10 with a priority, and a snippet variables block (`${GREEK}` and others). Switched on: snippets on Tab, Tab and Shift-Tab between tabstops, auto-delete of an empty `$$`, coloured and highlighted brackets, the math preview above the line, auto-fraction, matrix shortcuts, tabout and auto-enlarged brackets. Switched off: conceal and the Vim mode.
- **JavaScriptCore** is already linked for the community plugin runtime (`CommunityPluginHost.swift`).

## What the result must be

- **Same file, same strokes.** Graphite reads the plugin's own `data.json` (and the snippet files or folder it names when `loadSnippetsFromFile` is on) in the format LaTeX Suite writes, so a snippet added in Obsidian works in Graphite and the other way round. No second copy of the snippets, no app database (OBJECTIVE.md).
- **Ordinary Markdown.** A snippet only inserts text. The note holds plain LaTeX between `$` signs, as Obsidian writes it.
- **One undo step per expansion.** ⌘Z right after an expansion gives back the trigger as it was typed, as LaTeX Suite does.
- **Typing stays fast.** Checking 200 snippets, 40 of them regular expressions, takes well under a millisecond per keystroke on the iPhone (measured, not assumed), and nothing is checked outside math unless a text snippet exists.
- **Off costs nothing.** With the feature off, no snippet is read, parsed or checked, and no JavaScript context exists (lean core rule). Switched on, the snippets are parsed when the first note is edited, and the JavaScript context is made only when a function snippet first fires.
- **Every platform.** A hardware keyboard on the Mac and the iPad, and the on-screen keyboard and keyboard bar on the iPad and the iPhone.

## Decisions

Proposed 2026-12-03, to be confirmed. The open choices are marked as such.

1. **Native, not the plugin.** Graphite implements the behaviour in Swift and reads the plugin's settings. Running LaTeX Suite's own code would need CodeMirror in the editor, which Graphite does not have.
2. **A core plugin, "Math Snippets".** A new `CorePlugin` case with its switch in Settings › Core Plugins, per device like the others. Off by default. **Open:** turn it on by itself in a vault whose Obsidian list turns LaTeX Suite on, or always leave the choice to the switch.
3. **LaTeX Suite's default snippets ship for a vault without the plugin**, credited in the licences page (MIT). A vault with the plugin uses its own `data.json` only.
4. **Where a vault without the plugin keeps its snippets. Open:** in `.obsidian/plugins/obsidian-latex-suite/data.json` (Obsidian ignores the folder until the plugin is installed, and then finds the snippets already there), or in a file of Graphite's own under `.graphite/`.
5. **Function snippets** (a replacement written as a JavaScript function) run in a JavaScriptCore context of their own, made when the first one fires, with no access to the vault, the network or the community plugin runtime, and a time limit per call. A snippet that fails or runs too long inserts nothing and is named in Settings.
6. **Conceal is left out.** LaTeX Suite's conceal shows `\alpha` as α inside the source while editing. Live Preview already draws the whole formula once the cursor leaves it, and conceal is off in the real vault. Revisit only if asked.
7. **The Vim mode settings are left out**, as Graphite has no Vim mode.
8. **Behaviour follows LaTeX Suite 1.14.0** where this file is silent. Its source (MIT, `artisticat1/obsidian-latex-suite`) is the reference for edge cases, and each section's tests compare Graphite's result with the plugin's for the same strokes.

## 1. Snippets and tabstops

Issue: [#313](https://github.com/Graphite-Note/Graphite/issues/313)

- [ ] Parse LaTeX Suite's snippet format: string and regular-expression triggers (`/…/` and `r`), replacements with `$0` to `$9` and `${n:default}` tabstops, `[[n]]` captures, the options `t`, `m`, `M`, `n`, `A`, `r`, `v`, `w` and `c`, `priority`, `description` and `flags`, and snippet variables (`${GREEK}` and the others). A snippet the parser rejects is skipped and named in Settings, the others still work. Tested with plain values, including the 200 snippets of a vault shaped like the real one.
- [ ] Know where the cursor is: text, inline math, display math, or code (a code block whose language is in `forceMathLanguages` counts as math), from the parser Live Preview already uses. Tested on notes mixing the four.
- [ ] Expand automatic snippets as they are typed and the others on the trigger key (`snippetsTrigger`, Tab by default), in priority order and by LaTeX Suite's tie rule, respecting word boundaries (`w`, `wordDelimiters`) and `removeSnippetWhitespace`.
- [ ] Tabstops: after an expansion the cursor sits at `$1` (or `$0`), Tab and Shift-Tab move between them, a `${n:default}` placeholder is selected, typing in one tabstop keeps the others in place, and the stops end at `$0`. Several tabstops with the same number are edited together.
- [ ] Visual snippets (`v`): with text selected, typing the trigger wraps the selection (`U` gives `\underbrace{selection}`).
- [ ] Undo: each expansion is one undo step that restores the trigger.
- [ ] No expansion while a text system is composing (marked text from an input method, dictation, Scribble), as `suppressSnippetTriggerOnIME` asks.
- [ ] Measure the check per keystroke with the real vault's set on the iPhone and the Mac, and record the numbers here.

## 2. The vault's LaTeX Suite settings and function snippets

Issue: [#314](https://github.com/Graphite-Note/Graphite/issues/314)

- [ ] Read `.obsidian/plugins/obsidian-latex-suite/data.json` when the note's vault has it, and follow it when it changes on disk (Obsidian, iCloud, another device).
- [ ] Read the snippet files or folder named by `snippetsFileLocation` and `snippetVariablesFileLocation` when `loadSnippetsFromFile` or `loadSnippetVariablesFromFile` is on.
- [ ] Function snippets run as decision 5 says. Tested with the six function forms of the real vault (identity matrices and the like), a function that throws, and one that loops forever.
- [ ] LaTeX Suite's default snippets for a vault without the plugin (decision 3), kept where decision 4 says.
- [ ] Settings › Community plugins says under LaTeX Suite that Graphite's Math Snippets read its snippets, and `pluginsGraphiteDoesItself` carries that text.

## 3. Editing helpers inside math

Issue: [#315](https://github.com/Graphite-Note/Graphite/issues/315)

- [ ] Auto-fraction: `/` after a term makes `\frac{term}{}` with the cursor in the denominator, using `autofractionSymbol`, `autofractionBreakingChars` and `autofractionExcludedEnvs` (no fraction inside `^{…}`), with brackets taken as one term.
- [ ] Matrix shortcuts inside the environments of `matrixShortcutsEnvNames`: Tab inserts ` & `, Return inserts ` \\ ` and a new line, Shift-Return leaves the environment.
- [ ] Tabout: Tab at a closing symbol of `taboutClosingSymbols` moves past it, and at the end of the math past the closing `$`.
- [ ] Auto-enlarged brackets: a pair around a trigger of `autoEnlargeBracketsTriggers` (`sum`, `int`, `frac` and the others) becomes `\left( … \right)` once the snippet expands.
- [ ] Auto-delete `$`: Backspace in an empty `$$` pair removes both signs (`autoDelete$`).
- [ ] Coloured paired brackets inside math and the pair around the cursor highlighted (`colorPairedBracketsEnabled`, `highlightCursorBracketsEnabled`), in the theme's colours, light and dark.

## 4. The formula while it is typed

Issue: [#316](https://github.com/Graphite-Note/Graphite/issues/316)

- [ ] A preview of the inline formula being edited, drawn above or below the line (`mathPreviewPositionIsAbove`) with the math renderer Live Preview uses, the cursor's place marked by `mathPreviewCursor`, and brackets highlighted when `mathPreviewBracketHighlighting` asks. It follows the text as it changes without delaying typing, and it is not made while the cursor is outside math.
- [ ] A formula the renderer cannot draw yet (mid-typing) keeps the last good preview instead of flashing an error.
- [ ] Display math (`$$…$$` on its own lines) shows the same preview, placed so it never covers the lines being edited.

## 5. iPad and iPhone keyboards

Issue: [#317](https://github.com/Graphite-Note/Graphite/issues/317)

- [ ] Automatic snippets work from the on-screen keyboard, without the keyboard's autocorrection or smart punctuation changing the trigger first (inside math, autocorrection, smart quotes and smart dashes are off, as in code).
- [ ] A Tab key in the iPhone's keyboard bar and in the iPad's shortcut bar while the cursor is in math: it expands, moves to the next tabstop, or tabs out, and a long press gives Shift-Tab.
- [ ] A hardware keyboard on the iPad behaves as on the Mac (Tab, Shift-Tab, Return and Shift-Return in matrices).
- [ ] Scribble with the Pencil inserts its text without expanding snippets.

## 6. Switch, settings and shortcuts

Issue: [#318](https://github.com/Graphite-Note/Graphite/issues/318)

- [ ] The "Math Snippets" core plugin (decision 2), off by default, costing nothing when off: checked by a test that no snippet parser or JavaScript context exists after opening and editing a note with the switch off.
- [ ] A settings page under the core plugin with LaTeX Suite's switches and fields (sections 1 to 4), written back to the plugin's `data.json` in the format Obsidian writes (`JSON.stringify(data, null, 2)`), and a button that opens the snippets for editing as a note.
- [ ] Commands in Settings › Keyboard Shortcuts for the trigger key, next and previous tabstop, and turning snippets off for a moment.
- [ ] The Guide gets a page on Math Snippets.

## 7. Checks against LaTeX Suite and on devices

Issue: [#319](https://github.com/Graphite-Note/Graphite/issues/319)

- [ ] A table of strokes and expected text, taken from LaTeX Suite's own behaviour in Obsidian for the same snippets (at least the defaults, the real vault's regular-expression and function snippets, matrices, tabout and auto-fraction), run as a test against Graphite's engine.
- [ ] Checked in a separate Debug copy of the Mac app with a demo vault holding LaTeX Suite's default snippets.
- [ ] Checked in an iPad simulator with a hardware keyboard and with the on-screen keyboard, and in an iPhone simulator with the keyboard bar.
- [ ] Checked on the physical iPad with its keyboard.
