# UX feedback from thirteen personas: 2026-12-11

The second persona review, a week after the first (2026-12-04). Thirteen reviewers each played one kind of user and
judged the same 93 screenshots with captions: 58 from an iPhone 17 Pro and 35 from an iPad Air 11-inch (M4), both iOS
27.2 simulators. The build was main b422cf82, installed fresh. The vault was the Graphite Guide, downloaded from the
welcome tour's "Try the Guide Vault". The screens were walked by a script, in light and dark and at the default and the
largest accessibility text size. The reviewers saw still screens only: no Pencil feel, no speed, no VoiceOver, no Mac.
Every finding below that several reviewers share was checked against the screenshot it cites. The two bugs were also
reproduced by hand on the simulator and traced to the code.

## Scores

| Persona | Score |
|---|---|
| Electrical engineering student, 20 (iPad + Pencil, slide PDFs) | 7 |
| PhD student, computational biology (Obsidian on the Mac, papers as PDFs) | 6 |
| Office worker, 45 (meeting notes, OneNote and Outlook) | 6 |
| Product manager, 30, moving from Notion | 6 |
| Chemistry teacher, 38 (lesson plans, worksheets, projector) | 6 |
| First-year business student, 19 (Apple Notes, a bit of Goodnotes) | 5 |
| Everyday-life lists, 27 (shopping, trips, gift ideas, photos) | 5 |
| Saving a mother's recipes, 41 (cards, photos, siblings) | 5 |
| Hospital nurse, 31 (two-second capture, one hand, dark mode) | 5 |
| Complete beginner, 34 (Apple Notes only) | 4 |
| Grandma, 78 (largest text, birthdays, doctor visits) | 4 |
| Medical student, 22, moving from Goodnotes 6 | 4 |
| Dad, 52 (household admin, manuals, warranties) | 4 |

Average 5.2. Round one averaged 5.4 with a different panel. That panel had fewer everyday users and no one moving from
Notion or Goodnotes, so the scores do not compare directly. The split is the same as in round one: people who study
with a Pencil or know Obsidian land at 6 to 7, and people who want quick everyday notes land at 4 to 5. Nobody saw a
crash. What costs points this time is two plain bugs that every everyday persona met in their first minute: the title
cut on Return and the finger that does not draw. After those come the largest text size, the differences between the
iPhone and the iPad, and vocabulary.

## What everyone liked

- The recipe gallery with photos (Recipes.base): named by nine of thirteen, again the best-looking screen.
- The Guide's example notes: Pancakes, the Lisbon trip, the daily note with checkboxes that tick and strike through.
- The phone's writing bar above the keyboard, its block pad (checklist, table, math) and the Aa panel ("feels like
  Apple Notes").
- Find Note: "pancake" found at once, "Create 'pancake'", Pinned and Recent, Today's Note at the top.
- No account, nothing uploaded, ordinary files, stated on the first screen (Notion, PhD, STEM, teacher, dad).
- On the iPad: the Pencil palette with ruler and colours, ink saved as standard PDF annotations, the canvas joining
  slides, notes and drawings, the Inspector beside the note in landscape.
- Notebook paper (Cornell, engineering, dotted, isometric, music) with paper colours.
- Settings › Features with a sentence under each switch. Dark mode text, and note text at the largest size.
- The phone's note menu with words under its icons, Delete apart in red (grandma, round one's finding 4).

## What changed since round one

Fixed and seen in this round's screenshots:

- The phone's bottom bar: note text now fades out under Links, Find Note and New Note (#338). Four reviewers still say
  the bar "covers the last lines" (phone-07, phone-15). The fade works, but they would like to scroll the last line
  clear of it.
- Delete stands alone at the end of the phone's note menu, in red (phone-10, #340). No reviewer raised the menu.
- The iPad lists notes without `.md` (pad-17, #341) and starts Properties folded (pad-13, #343).
- The phone's canvas opens with its cards readable (phone-20, #342). Two reviewers compare it to a Pinterest board or a
  mind map.
- File names wrap at the accessibility sizes instead of ending after a few letters (phone-54, #339). The rows around
  them did not follow: see finding 2.
- Live Preview's eye icon became a page with a pen. The three view buttons are still unlabelled, and the phone's tour
  now explains them (phone-02).

Still open from round one: first-launch wording (round one's 7), unlabelled view buttons (2), the vault name cut to
"Grap…uide" (6), no Recent on Home (11), the cursor in "Untitled" (8), the Pencil palette over the page (13), toolbar
density on the iPad (3), templates and a simple mode.

## Shared findings, most reviewers first

1. **A new note's title is cut to its first word on Return** (13 of 13, new; phone-31, phone-57). "Shopping list" was
   saved as `Shopping.md` and "Doctor visit" as `Doctor.md`. It was reproduced by hand with "Gift ideas", saved as
   `Gift.md`. Before Return, the keyboard highlights the whole title as one word and offers its first word as the
   correction. Return in the title field (`InlineTitleEditor`) renames the note to the field's text, which by then is
   that correction. Every everyday persona called it the first thing that would make them leave ("the app cannot even
   keep my title"). It is a bug and needs no decision.

2. **The largest text size breaks lists, Settings, cards and the iPad's tabs** (13 of 13, partly round one's 10;
   phone-53, phone-54, phone-55, pad-40, pad-41). Names now wrap, but in the file list the rows run together with no
   space between them, the folder icons sit between the wrapped lines, and Search Notes covers the last row. Settings
   shows two rows per screen, with "Notes Open In" and "Live Preview" broken over four lines. Gallery cards cut
   "Mush-room…", and the Properties chip shows as "Propertie". On the iPad, tab titles read "Start…" and "Reci…" while
   the tab row's undo and redo arrows grow large and the toolbar icons stay small. Grandma, the dad and the nurse call it
   unusable. Four reviewers also said pad-41 loses its view buttons. That is not a bug: a base has no Reading, Live
   Preview or Source.

3. **The iPhone and the iPad make and show a new note differently** (13 of 13, new; pad-29, pad-30, phone-30,
   phone-31). The phone creates "Untitled" at once with its title selected. The iPad asks for a name in a sheet first.
   The iPad's page then shows no title, because the Guide vault has Obsidian's `showInlineTitle` off and the phone
   always shows one. Above the iPad's keyboard there are only the system's undo, redo and paste, with no writing bar,
   block pad or Aa. "Two different apps" (beginner, dad, nurse, office). This needs a decision: see the questions at
   the end.

4. **The Links panel's third tab is cut under Done** (12 of 13, new; phone-12). Outline, Backlinks and "Link…" crowd
   the top of the sheet. It is a layout fix.

5. **A drawing is a white box on a dark page** (12 of 13, new; phone-58, pad-42, pad-25). In dark mode a Pencil drawing
   inside a note keeps its white paper, "glaring" on true black. Apple Notes turns black ink white in dark mode instead.
   Which of the two the app does is a decision.

6. **The vault name is cut to "Grap…uide"** (12 of 13, still open from round one's 6; pad-17, pad-19, pad-20, pad-32,
   and "Grap…Guide" in phone-54). The name is cut in the iPad sidebar's header even when there is room beside it.

7. **On the iPhone a finger draws nothing** (11 of 13, new; phone-36, phone-37). A new drawing from the writing bar's
   attach menu shows the Pencil tools, but a finger stroke scrolls the page. "Draw with Finger" defaults to off on every
   device (`GraphiteDrawingDrawsWithFinger` in `DrawingEditor`, `PDFAnnotationPreferenceKey.drawsWithFinger` in the PDF
   views), and an iPhone has no Apple Pencil. Nothing on screen says why. Reviewers who found the switch in phone-37
   still called the first try "broken". It is a bug for the iPhone. The iPad's Pencil-only default is right for Pencil
   users and is not in question.

8. **Raw Markdown where everyday users look** (9 of 13 for Source view, 8 of 13 for the checklist line; phone-09,
   pad-15, phone-33). The line with the cursor shows `- [ ] Bread` while the other lines show boxes ("looks glitchy").
   Source view is one tap away and shows the properties block and `**` marks with no way back explained. Both are
   Obsidian's behaviour, so changing them is a decision.

9. **Unlabelled view buttons and dense toolbars** (8 of 13, still open from round one's 2 and 3; phone-07, pad-12,
   pad-16, pad-21). Book, page-with-pen and `</>` carry no words. The iPad's note bar has about ten icons and the PDF bar
   about nine. Settings sits behind the sidebar's ••• on the iPad (pad-33). Its list says "Core Plugins" on the iPad
   (pad-34) and "Features: Turn On or Off" on the phone (phone-39).

10. **A note made from a template opens scrolled down** (9 of 13, new; phone-43). The Recipe template opens with
    Properties under the top bar, the page title scrolled off, a heading "Untitled" from `{{title}}`, and the cursor
    on an empty line below "1." at the end of Steps.

11. **The Pencil bubble and palette sit over the page** (7 of 13, still open from round one's 13; phone-19, pad-35). On
    the iPhone the round Pencil button covers slide text at the bottom left. On the iPad in portrait the palette covers
    the lower part of the slide.

12. **First launch and its words** (7 of 13 for vocabulary, still open from round one's 7; phone-01 to 04, pad-01 to
    11). "Vault", "Open Folder as Vault" and "Things will break" (the beta notice) mean nothing to the beginner, grandma,
    dad or student. The iPad's tour has eleven pages against the phone's four. Its first page waits on "Downloading the
    pictures…" with an empty grey box (4 of 13; pad-01). Its last page differs from the phone's: buttons for the Guide
    on the iPad, and three vault buttons on the phone.

13. **No recent notes on Home** (5 of 13, still open from round one's 11; phone-06). Recents live only inside Find
    Note (phone-41). The dad and the nurse want to reach the last document in ten seconds.

14. **Search results show raw Markdown** (3 of 13, new; pad-32). Snippets show `cover: "[[Pancakes.png]]"` and
    `![[Pancakes.png|360]]` around the highlighted match. It is a display fix.

Seen once and checked: the sidebar keeps showing an old search ("pancake") while a new note is open (pad-30). The
phone's second new note is "Untitled 1" with no word on why (phone-56). The Guide's "What it looks like" pictures are
small screenshots that cannot be read on the iPad (pad-12, two reviewers).

## Requests by persona (missing or not shown)

- **Complete beginner:** a plain Notes list with the newest first, one "Create my first note" button, a word on whether
  notes are saved and synced, a help button.
- **Grandma:** a size control inside the app, birthday and doctor-visit starters with dates, Recently Deleted or an
  undo notice, a visible "Saved", larger "Search".
- **PhD student:** Zotero or BibTeX citations, Dataview-style queries, the graph on the phone, PDF outline and search
  on the iPhone's PDF bar, highlights quoted into a note with page links, handwriting to text.
- **EE student:** handwriting search, circuit stamps and snap to grid, a quick blank page beside a slide PDF, export
  with ink flattened, an equation symbol picker, lasso convert-to-shape.
- **Business student:** tasks with due dates in one list, visible sync between iPhone and iPad, PDF or Word export for
  group work, a folder per course made for them, audio recording on the iPhone.
- **Office worker:** a meeting template (date, attendees, decisions, action items), one list of open action items
  across notes, a note from a calendar appointment.
- **Everyday lists:** shopping and trip templates, shared lists, reminders on list items, camera or scan in the +
  menu, a photo grid, Recent on Home.
- **Recipes:** scan a recipe card, a cooking mode (large text, screen awake), sharing with siblings that can be seen,
  scaling servings, handwriting recognition.
- **Notion migrant:** templates inside a base, linked views of a base, a table or board view of the recipes, relations
  and formulas, an icon and cover picker on the phone, drag handles for blocks, a preview of what Import from Notion
  keeps.
- **Goodnotes migrant:** covers and a bookshelf of notebooks, stickers and washi tape, flashcards, handwriting search,
  a visible lasso menu, a Goodnotes importer, Pencil Pro squeeze settings.
- **Dad:** scan with the camera from Home, reminders for service and warranty dates, a lock or Face ID for passwords,
  a shared household folder, recently opened documents on Home, an iCloud tick.
- **Nurse:** a widget or Lock Screen quick note, a time stamp on notes, a note that starts as a checklist, a voice
  note on the iPhone, a lock for sensitive notes.
- **Teacher:** chemistry formulas (subscripts, a periodic table), a present mode for the projector, a weekly planner
  and lesson-plan template, print and export of a marked-up worksheet, hide-and-reveal answer boxes.

Templates come up in eight reviews (meeting, shopping, trip, birthday, doctor visit, lesson plan, weekly plan). The
templates library is being designed separately, so those requests are recorded here and not planned.

## What the screenshots did not show (not app bugs)

- Scan Document was not in the attach menu (phone-35) because the simulator has no document camera
  (`DocumentScanner.isSupported` is false there). Three reviewers asked for it. On a device the menu has it, as the
  phone's tour shows.
- A base never shows the view buttons, so pad-41 "losing" them at the largest size is expected.
- PDF text markup, lasso options, the graph, Read Aloud, plugins and Settings' Theme page exist but were not captured.
- Not judged at all: Pencil feel and latency, speed on large vaults, VoiceOver, the Mac.

## Suggested order

Small and shared, no product decision needed. These are sections 7 to 13 of `Docs/Persona-review-fixes-todo.md`:

1. The new note's title keeps every word typed (finding 1), #391.
2. A finger draws on the iPhone by default (finding 7), #392.
3. The Links panel's tabs fit beside Done (finding 4), #393.
4. Lists, Settings, cards and iPad tabs at the largest text size (finding 2), #394.
5. The vault name shows whole where there is room (finding 6), #395.
6. Search snippets without Markdown syntax (finding 14), #396.
7. A note made from a template opens at its top (finding 10), #397.

Need a decision first:

- First-launch wording and the word "vault", the iPad tour's length and its first page waiting for pictures
  (finding 12).
- One way to make a new note on both devices: a sheet or "Untitled", where the cursor goes, the iPad's in-page title
  (finding 3).
- The writing bar on the iPad (finding 3).
- Labelled view buttons, Source behind a menu, the raw checklist line (findings 8 and 9).
- Drawings in dark mode: white paper or ink that follows the theme (finding 5).
- Recent on Home (finding 13).
- The Pencil button and palette over the page (finding 11).
- The persona requests outside the lean core: reminders and due dates, quick capture, a note lock, shared lists,
  handwriting search, flashcards, stickers, present and cooking modes.

The full reviews and the screenshots were kept outside the repository and deleted after this report.
