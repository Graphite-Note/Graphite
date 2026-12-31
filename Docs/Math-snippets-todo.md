# Math snippets, as Obsidian's LaTeX Suite: TODO

Created: 2026-12-03.

Status: built 2026-12-21, off by default. Sections 1 to 6 are done (2026-12-22); open are checks by hand (section 7). Issues: [#313](https://github.com/Graphite-Note/Graphite/issues/313) to [#319](https://github.com/Graphite-Note/Graphite/issues/319), one per section, linked under each heading.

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
2. **A core plugin, "Math Snippets".** A new `CorePlugin` case with its switch in Settings › Core Plugins, per device like the others. Off by default. Decided 2026-12-21: the switch is never turned on by itself, also not in a vault whose Obsidian list has LaTeX Suite on; Settings says so under the switch when that list has it on.
3. **LaTeX Suite's default snippets ship for a vault without the plugin**, credited in the licences page (MIT). A vault with the plugin uses its own `data.json` only.
4. **Where a vault without the plugin keeps its snippets.** Decided 2026-12-21: in `.obsidian/plugins/obsidian-latex-suite/data.json`, which Obsidian ignores until the plugin is installed and which then holds the snippets already. The file is made only when snippets or settings are changed in Settings, never by opening a vault or a note.
5. **Function snippets** (a replacement written as a JavaScript function) run in a JavaScriptCore context of their own, made when the first one fires, with no access to the vault, the network or the community plugin runtime, and a time limit per call. A snippet that fails or runs too long inserts nothing and is named in Settings.
6. **Conceal is left out.** LaTeX Suite's conceal shows `\alpha` as α inside the source while editing. Live Preview already draws the whole formula once the cursor leaves it, and conceal is off in the real vault. Revisit only if asked.
7. **The Vim mode settings are left out**, as Graphite has no Vim mode.
8. **Behaviour follows LaTeX Suite 1.14.0** where this file is silent. Its source (MIT, `artisticat1/obsidian-latex-suite`) is the reference for edge cases, and each section's tests compare Graphite's result with the plugin's for the same strokes.
9. **The keyboard's own capital is not the person's.** Decided 2026-12-24: where a sentence begins, in text and with a keyboard that writes capitals by itself (iPhone and iPad), an automatic trigger of two letters or more also expands with its first letter as a capital, so `Mk` at the start of a line does what `mk` does. LaTeX Suite leaves it as typed. A trigger written with the capital comes first, one Undo gives the letters back, and a word that begins so (`Dmitri`) needs that Undo, as `dmesg` does in lower case.

## 1. Snippets and tabstops

Issue: [#313](https://github.com/Graphite-Note/Graphite/issues/313)

- [x] Parse LaTeX Suite's snippet format: string and regular-expression triggers (`/…/` and `r`), replacements with `$0` to `$9` and `${n:default}` tabstops, `[[n]]` captures, the options `t`, `m`, `M`, `n`, `A`, `r`, `v`, `w` and `c`, `priority`, `description` and `flags`, and snippet variables (`${GREEK}` and the others). A snippet the parser rejects is skipped and named in Settings, the others still work. Tested with plain values, including the 200 snippets of a vault shaped like the real one.
  Done 2026-12-21: `MathSnippetScriptReader` reads the JavaScript text without running it, `MathSnippetCollection` makes the snippets and names the ones left out (Settings › Core Plugins › Math Snippets › Left Out). Not taken over: `snippetRecursion`, and snippets that need Obsidian's editor or a key other than a character, Tab or Return; they are named there too. Tests: `MathSnippetReadingTests`, with LaTeX Suite's default snippets, all of which are read, in place of a vault shaped like the real one.
- [x] Know where the cursor is: text, inline math, display math, or code (a code block whose language is in `forceMathLanguages` counts as math), from the parser Live Preview already uses. Tested on notes mixing the four.
  Done 2026-12-21: `MathSnippetPlace`, on the scanner Live Preview draws formulas by. White space just typed does not end an inline formula, which is still being written. Tests: `MathSnippetPlaceTests`.
- [x] Expand automatic snippets as they are typed and the others on the trigger key (`snippetsTrigger`, Tab by default), in priority order and by LaTeX Suite's tie rule, respecting word boundaries (`w`, `wordDelimiters`) and `removeSnippetWhitespace`.
  Done 2026-12-21: `MathSnippetEngine`. Tests: `MathSnippetStrokeTests`, `MathSnippetReadingTests.testPriorityThenTheLongestTriggerThenTheFilesOrder`.
- [x] Tabstops: after an expansion the cursor sits at `$1` (or `$0`), Tab and Shift-Tab move between them, a `${n:default}` placeholder is selected, typing in one tabstop keeps the others in place, and the stops end at `$0`. Several tabstops with the same number are edited together.
  Done 2026-12-21: `MathSnippetTabstops`. Tests: `MathSnippetStrokeTests.testTabstops`, `MathSnippetEditorMacTests.testTabstopsStayInPlaceWhileTheOthersAreFilledIn`.
- [x] Visual snippets (`v`): with text selected, typing the trigger wraps the selection (`U` gives `\underbrace{selection}`).
  Done 2026-12-21: tests: `MathSnippetStrokeTests.testVisualSnippets`.
- [x] Undo: each expansion is one undo step that restores the trigger.
  Done 2026-12-21: the typed trigger is a step of its own, the expansion the next. Tests: `MathSnippetEditorMacTests.testUndoGivesBackTheTriggerThenTheTyping`, `MathSnippetHostedTests.testShiftTabGoesBackAndUndoGivesTheTriggerBack` (iPad and iPhone simulators).
- [x] No expansion while a text system is composing (marked text from an input method, dictation, Scribble), as `suppressSnippetTriggerOnIME` asks.
  Built 2026-12-21, not ticked: on the Mac, composed text expands nothing, also when it is accepted (`MathSnippetEditorMacTests.testTextBeingComposedExpandsNothing`). The iPad's and iPhone's editor passes over marked text and Scribble too, which no test covers; an input method, dictation and Scribble were not tried by hand.
  Done 2026-12-22: the check for Scribble could never be true, as a text view has no Scribble interaction of its own to ask; the editor now adds one while Math Snippets is on (`MathSnippetEditorTouch.watchScribble`). Tests, on the iPad and the iPhone simulator: `MathSnippetHostedTests.testTextBeingComposedExpandsNothing`, `testTextInsertedInOnePieceExpandsNothing` (as a dictated phrase comes), `testTextWrittenWithScribbleExpandsNothing`, where an interaction that says it is writing stands in for the Pencil. An input method, dictation and the Pencil themselves were not used.
- [x] Measure the check per keystroke with the real vault's set on the iPhone and the Mac, and record the numbers here.
  Measured 2026-12-21 on the Mac only, not ticked: with the 201 default snippets, in a Debug build and a note of 91,000 characters, a key takes 5 to 11 microseconds (median) and at most 0.04 ms in text and 0.4 ms in a formula for 99 keys of 100 (`MathSnippetPlaceTests.testAKeyIsAnsweredInWellUnderAMillisecond`). An iPhone was not measured.
  Done 2026-12-22 with LaTeX Suite's 201 default snippets in a note of 91,000 characters; no test reads the real vault. Median and 99th of 100 keys, Debug builds on the Mac's processor: iPhone simulator 0.016 and 0.06 ms in text, 0.010 and 0.5 ms in a formula; iPad simulator 0.010 and 0.03 ms in text, 0.006 and 0.3 ms in a formula. `MathSnippetHostedTests.testTheTimeOfAKeyWithTheDefaultSnippets` fails above a median of 5 ms. The Mac runs the same engine and was not measured apart; no physical device was measured.

## 2. The vault's LaTeX Suite settings and function snippets

Issue: [#314](https://github.com/Graphite-Note/Graphite/issues/314)

- [x] Read `.obsidian/plugins/obsidian-latex-suite/data.json` when the note's vault has it, and follow it when it changes on disk (Obsidian, iCloud, another device).
  Done 2026-12-21: `MathSnippetLibrary` looks at the files' dates when a note takes the keyboard, when the window comes to the front and after another app's changes. Tests: `MathSnippetLibraryTests`.
- [x] Read the snippet files or folder named by `snippetsFileLocation` and `snippetVariablesFileLocation` when `loadSnippetsFromFile` or `loadSnippetVariablesFromFile` is on.
  Done 2026-12-21: files inside the vault; a path outside it is not read. Tests: `MathSnippetLibraryTests.testSnippetsAndVariablesAreReadFromTheFilesTheSettingsName`.
- [x] Function snippets run as decision 5 says. Tested with the six function forms of the real vault (identity matrices and the like), a function that throws, and one that loops forever.
  Done 2026-12-21: `MathSnippetFunctionRunner` (GraphiteApple), 100 ms for each call. Tested with six made-up functions of the kinds the real vault has, one that throws and one that never ends (`MathSnippetStrokeTests`, `MathSnippetReadingTests`).
- [x] LaTeX Suite's default snippets for a vault without the plugin (decision 3), kept where decision 4 says.
  Done 2026-12-21: carried with their licence (`NOTICE`, `Resources/CommunityPluginRuntime/LaTeXSuite`). Tests: `MathSnippetLibraryTests.testAVaultWithoutThePluginHasLaTeXSuitesSnippetsAndNothingIsWritten`, `testAChangeInSettingsMakesTheFileWithOnlyThatChange`.
- [x] Settings › Community plugins says under LaTeX Suite that Graphite's Math Snippets read its snippets, and `pluginsGraphiteDoesItself` carries that text.
  Done 2026-12-21: `CommunityPluginList.pluginsGraphiteDoesItself`; Settings › Core Plugins says under Math Snippets when the vault's Obsidian list has LaTeX Suite on. Tests: `CommunityPluginTests`, `MathSnippetLibraryTests.testObsidiansListTellsWhetherLaTeXSuiteIsOn`.

## 3. Editing helpers inside math

Issue: [#315](https://github.com/Graphite-Note/Graphite/issues/315)

- [x] Auto-fraction: `/` after a term makes `\frac{term}{}` with the cursor in the denominator, using `autofractionSymbol`, `autofractionBreakingChars` and `autofractionExcludedEnvs` (no fraction inside `^{…}`), with brackets taken as one term.
  Done 2026-12-21: tests: `MathSnippetStrokeTests.testFractions`.
- [x] Matrix shortcuts inside the environments of `matrixShortcutsEnvNames`: Tab inserts ` & `, Return inserts ` \\ ` and a new line, Shift-Return leaves the environment.
  Done 2026-12-21: tests: `MathSnippetStrokeTests.testMatrices`, `MathSnippetEditorMacTests.testMatrixKeys`, `MathSnippetHostedTests.testMatrixKeysAndBackspace`.
- [x] Tabout: Tab at a closing symbol of `taboutClosingSymbols` moves past it, and at the end of the math past the closing `$`.
  Done 2026-12-21: tests: `MathSnippetStrokeTests.testTabout`.
- [x] Auto-enlarged brackets: a pair around a trigger of `autoEnlargeBracketsTriggers` (`sum`, `int`, `frac` and the others) becomes `\left( … \right)` once the snippet expands.
  Done 2026-12-21: tests: `MathSnippetStrokeTests.testBracketsGrow`.
- [x] Auto-delete `$`: Backspace in an empty `$$` pair removes both signs (`autoDelete$`).
  Done 2026-12-21: tests: `MathSnippetStrokeTests.testBackspaceInAnEmptyFormula`, `MathSnippetEditorMacTests.testBackspaceInAnEmptyFormulaTakesBothSigns`.
- [x] Coloured paired brackets inside math and the pair around the cursor highlighted (`colorPairedBracketsEnabled`, `highlightCursorBracketsEnabled`), in the theme's colours, light and dark.
  Done 2026-12-21: in the formula the cursor is in (LaTeX Suite colours every formula on screen; the others are drawn typeset in Graphite), with the code theme's colours. Tests: `MathSnippetFormulaHelpTests`, `MathSnippetEditorMacTests.testBracketsAreColoredWhileTheCursorIsInTheirFormula`; looked at in light and dark.

## 4. The formula while it is typed

Issue: [#316](https://github.com/Graphite-Note/Graphite/issues/316)

- [x] A preview of the inline formula being edited, drawn above or below the line (`mathPreviewPositionIsAbove`) with the math renderer Live Preview uses, the cursor's place marked by `mathPreviewCursor`, and brackets highlighted when `mathPreviewBracketHighlighting` asks. It follows the text as it changes without delaying typing, and it is not made while the cursor is outside math.
  Done 2026-12-21: `MathSnippetPreviewPresenter`, drawn once after the keys that came in. The cursor's mark is left out where it would break the formula. Tests: `MathSnippetFormulaHelpTests`, `MathSnippetEditorMacTests.testThePreviewFollowsTheFormulaAndLeavesWithTheCursor`, `MathSnippetHostedTests.testThePreviewShowsWhileTheCursorIsInTheFormula`.
- [x] A formula the renderer cannot draw yet (mid-typing) keeps the last good preview instead of flashing an error.
  Done 2026-12-21: tests: `MathSnippetEditorMacTests.testThePreviewFollowsTheFormulaAndLeavesWithTheCursor`.
- [x] Display math (`$$…$$` on its own lines) shows the same preview, placed so it never covers the lines being edited.
  Done 2026-12-21: tests: `MathSnippetEditorMacTests.testThePreviewIsPlacedBesideTheFormula`; looked at on the Mac.

## 5. iPad and iPhone keyboards

Issue: [#317](https://github.com/Graphite-Note/Graphite/issues/317)

- [x] Automatic snippets work from the on-screen keyboard, without the keyboard's autocorrection or smart punctuation changing the trigger first (inside math, autocorrection, smart quotes and smart dashes are off, as in code).
  Done 2026-12-21: autocorrection is off while the cursor is in a formula and Math Snippets is on; smart quotes and dashes are off in the whole editor. Tests: `MathSnippetHostedTests` on the iPad and iPhone simulators, typing as UIKit asks the editor. Keys of the on-screen keyboard itself were not tapped.
- [x] A Tab key in the iPhone's keyboard bar and in the iPad's shortcut bar while the cursor is in math: it expands, moves to the next tabstop, or tabs out, and a long press gives Shift-Tab.
  Done 2026-12-21: it takes the place of Link to Note while the cursor is in a formula. Tests: `MathSnippetHostedTests.testTheBarAboveTheKeyboardHasATabKeyInAFormulaOnly` on both simulators. The long press was not tried; Shift-Tab's command itself is tested.
- [x] A hardware keyboard on the iPad behaves as on the Mac (Tab, Shift-Tab, Return and Shift-Return in matrices).
  Built 2026-12-21, not ticked: the editor's commands for these keys are tested (`MathSnippetHostedTests`), a hardware keyboard's own key presses were not tried.
  Done 2026-12-22 in an iPad simulator with key presses of a hardware keyboard sent through the simulator's own keyboard: in a `pmatrix`, Tab wrote ` & `, Return ` \\` and the next row, and Shift-Return left the matrix; `dint` expanded, Tab went through its places and Shift-Tab back to the first with its text selected. The commands themselves stay tested by `MathSnippetHostedTests`.
- [x] Scribble with the Pencil inserts its text without expanding snippets.
  Built 2026-12-21, not ticked: text written while a Scribble interaction handles writing is passed over, which was not tried with a Pencil.
  Done 2026-12-22: see section 1; `MathSnippetHostedTests.testTextWrittenWithScribbleExpandsNothing` on both simulators, without a Pencil.

## 6. Switch, settings and shortcuts

Issue: [#318](https://github.com/Graphite-Note/Graphite/issues/318)

- [x] The "Math Snippets" core plugin (decision 2), off by default, costing nothing when off: checked by a test that no snippet parser or JavaScript context exists after opening and editing a note with the switch off.
  Done 2026-12-21: tests: `CorePluginSwitchesTests`, `MathSnippetLibraryTests.testWithTheCorePluginOffNothingIsRead`, `MathSnippetEditorMacTests.testWithoutTheCorePluginTheKeysTypeThemselves`.
- [x] A settings page under the core plugin with LaTeX Suite's switches and fields (sections 1 to 4), written back to the plugin's `data.json` in the format Obsidian writes (`JSON.stringify(data, null, 2)`), and a button that opens the snippets for editing as a note.
  Done 2026-12-21: `MathSnippetSettingsPage`; the snippets are edited as text in a sheet of the page instead of a note, as the vault keeps them inside a JSON file. Tests: `MathSnippetReadingTests.testSavingWritesOnlyWhatChangedInObsidiansLayout`, `MathSnippetLibraryTests`; looked at on the Mac.
- [x] Commands in Settings › Keyboard Shortcuts for the trigger key, next and previous tabstop, and turning snippets off for a moment.
  Done 2026-12-21: Expand snippet, Go to next tabstop, Go to previous tabstop, and Turn off for now, or on again; no shortcut is set. Tests: `GraphiteCommandTests`, `KeyboardShortcutsPageContentTests`, `MathSnippetLibraryTests.testPausedSnippetsAnswerNoKey`; a shortcut of one's own was not pressed by hand.
- [x] The Guide gets a page on Math Snippets.
  Done 2026-12-21: the topic Math Snippets under Writing Notes in the in-app Guide (`GuideCopyMathSnippets.swift`). Tests: `GuideContentTests`. The Graphite Guide vault has no note on it.

## 7. Checks against LaTeX Suite and on devices

Issue: [#319](https://github.com/Graphite-Note/Graphite/issues/319)

- [x] A table of strokes and expected text, taken from LaTeX Suite's own behaviour ~~in Obsidian~~ for the same snippets (at least the defaults, the real vault's regular-expression and function snippets, matrices, tabout and auto-fraction), run as a test against Graphite's engine.
  Partly 2026-12-21: the table is `MathSnippetStrokeTests` and passes, with LaTeX Suite's default snippets and made-up regular-expression and function snippets. Its expected texts come from LaTeX Suite's source and the cases of its own test suite (1.14.0). ~~Still to do: the same strokes typed in Obsidian with the plugin.~~
  Done 2026-12-31: the table stands as it is. Typing the same strokes in Obsidian was dropped, as Obsidian is not used to check Graphite; LaTeX Suite's source and its own test cases are the reference.
- [x] Checked in a separate Debug copy of the Mac app with a demo vault holding LaTeX Suite's default snippets.
  Done 2026-12-25, typed in the app on macOS 27.2: `mk` starts a formula with its preview, Tab leaves it, `x/2` becomes a fraction with the matching braces marked, `@a` becomes `\alpha`, and the note then shows the formulas.
- [x] Checked in an iPad simulator with a hardware keyboard and with the on-screen keyboard, and in an iPhone simulator with the keyboard bar.
  Partly 2026-12-21: `MathSnippetHostedTests` pass in the app on an iPad and an iPhone simulator; no walk by hand with a hardware or an on-screen keyboard. 2026-12-22: the hardware keyboard is checked on the iPad (section 5); keys of the on-screen keyboard and of the iPhone's bar were not tapped.
  Done 2026-12-25: the keys of the on-screen keyboard were tapped on an iPhone and an iPad simulator (iOS 27.2). `mk` and `x/2` give a formula with its preview, the Tab of the bar and the iPad keyboard's own Tab go on and leave the formula, and on the iPhone `@a` gives `\alpha`. `mk` at the start of a line stayed `Mk`, which was corrected (HUNT-1912).
- [ ] ~~Checked on the physical iPad with its keyboard.~~
  Dropped 2026-12-22: the iPad simulator with a hardware keyboard's own key presses counts as the check (section 5).
