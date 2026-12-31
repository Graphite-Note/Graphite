<p align="center">
  <img src=".github/assets/graphite-icon.png" width="128" height="128" alt="Graphite app icon">
</p>

<h1 align="center">Graphite</h1>

<p align="center">
  <strong>A fast, native note-taking app for your Markdown notes and PDFs.</strong><br>
  On iPad, iPhone and Mac, with Apple Pencil drawing and PDF annotation on the iPad.<br>
  Ordinary files you own, so an Obsidian vault opens as it is.
</p>


<p align="center">
  <img alt="Platforms: iPadOS, iOS, macOS" src="https://img.shields.io/badge/platforms-iPadOS%20%7C%20iOS%20%7C%20macOS-lightgrey">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
  <img alt="Status: TestFlight beta" src="https://img.shields.io/badge/status-TestFlight%20beta-blue">
  <a href="LICENSE"><img alt="License: Apache 2.0" src="https://img.shields.io/badge/license-Apache%202.0-green"></a>
</p>

<p align="center">
  <a href="https://testflight.apple.com/join/bgttrdnQ">
    <strong>Join the TestFlight Beta</strong>
  </a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="AddOns/WelcomeTour/WelcomeTourDrawingInNote-dark.jpg">
    <img src="AddOns/WelcomeTour/WelcomeTourDrawingInNote-light.jpg" width="820" alt="Graphite on iPad: a Markdown note with an Apple Pencil drawing and a table of formulas">
  </picture>
</p>

Graphite is a note-taking app for Markdown notes and PDFs. It opens an ordinary folder and edits it in place: notes stay Markdown, notebooks and slides stay PDF, drawings stay PNG, PDF or SVG, and recordings stay M4A. If Graphite disappeared tomorrow, Finder, Preview and any Markdown editor could still read every file. Because the files are ordinary, an Obsidian vault works as it is: Graphite reads its links, embeds and properties, and even runs its community plugins and themes.

It is a native app written in Swift on every device, small, fast and light on memory and battery. On the iPad it adds Apple Pencil: drawings inside notes and handwriting on PDFs, the notebook tools of Goodnotes without locking anything away. On the iPhone and the Mac, which have no Pencil, it is the same fast Markdown app, and the Mac marks up PDFs as Preview does.

## Install

- **iPad, iPhone and Mac:** [join the TestFlight beta](https://testflight.apple.com/join/bgttrdnQ).
- **Mac, with [Homebrew](https://brew.sh):** the command below installs it, on a Mac with Apple silicon and macOS 26 or later.

```bash
brew install --cask graphite-note/tap/graphite
```

Both give the same Mac app, and a Mac has one of them at a time. [Graphite's Homebrew tap](https://github.com/Graphite-Note/homebrew-tap) explains updating, removing and changing between them.

**The `graphite` command** checks and changes a vault from Terminal, scripts and AI agents: broken links, moves that keep links, attachments, PDF pages. It is a download of its own and works without the app, on a Mac with Apple silicon and macOS 26 or later. [How to use it](Docs/Agent-CLI.md).

```bash
brew install graphite-note/tap/graphite-cli
```

## Features

### Markdown notes

- **Markdown that works with Obsidian.** Live Preview, reading view and source mode; wikilinks, embeds, callouts, math, tasks, tags, properties and frontmatter, without rewriting notes on open.
- **Tables you edit in place**, inside callouts and lists too, with Obsidian's "+" strips and cell menu, and long formulas that wrap so a table fits the page.
- **Pictures and PDFs in notes**: photos side by side, zoom into any picture or open it in a tab, and a PDF embed that shows its whole first page.
- **Mermaid diagrams drawn natively**, web pages in notes (`<iframe>`), and Export to PDF that prints formulas, drawings, diagrams and bases as the reading view shows them.
- **Knowledge tools.** Full-text search with `folder:`, backlinks, outline, tags, a fast graph view, Bases (table, cards, list and map), maps that can center on you, and a calendar of daily notes with Apple Calendar and Reminders, each switchable like Obsidian's core plugins.
- **Obsidian community plugins and themes**, run from the vault's own `.obsidian` folder. See [what works today](Docs/Community-plugins.md).

### Write by hand on the iPad

- **Apple Pencil drawings inside notes**, saved as ordinary PNG, PDF or SVG attachments with a normal `![[embed]]`, editable stroke by stroke later.
- **PDF notebooks and slides**: paper templates, page thumbnails, reordering, bookmarks, text boxes, and annotations stored in the PDF itself.
- **Your colours, arranged by dragging**, as in Apple's markup palette.
- **Lecture recording** that keeps going while you move between documents.

### PDF markup on the Mac

Highlight, underline and strike through text, draw with the mouse or trackpad, add text boxes, sign with a signature you drew once, and draw rectangles, ovals, lines and arrows, all from one row of tools. Everything is a standard PDF annotation that Preview and Acrobat show, and ink made on the Mac stays editable with the Pencil on the iPad.

### Move in from Goodnotes and Notability

- **Your notebooks come with you.** Import `.goodnotes` notebooks and Notability `.note` files, one at a time, a whole folder, or a ZIP of either. Each page keeps its paper, page size, ink, pictures, typed text boxes, outline and bookmarks, and Notability recordings come along as audio files. The result is an ordinary PDF that any reader opens and Graphite keeps editing.
- **Open in Graphite from anywhere.** Graphite is in the share sheet and Open With for Goodnotes and Notability files, ZIP archives, PDFs, pictures and Markdown. Notebooks are converted, ZIPs are unpacked with their folders, and everything lands in your vault.
- **Dense handwriting stays smooth.** A formula sheet with thousands of strokes a page scrolls at the display's rate and zooms without freezing, and PDFs Graphite writes are about a third the size they used to be.

### Move in from Notion

- **A Notion page arrives as Notion shows it.** Import Notion's HTML export, or a workspace through Notion's API: the cover and the icon, columns, colored text and highlights, callouts with their icons, toggle headings that fold, equations, and databases as bases with their columns, their rows' whole titles and their views on other pages. [More pictures](https://github.com/Graphite-Note/Importer#a-notion-page-imported) in the Importer's README.

<table>
  <tr>
    <td width="50%"><img src=".github/assets/notion-import-notion.jpg" alt="A Notion page with a cover, an icon, a quote, a callout and three columns of links to pages"></td>
    <td width="50%"><img src=".github/assets/notion-import-graphite.jpg" alt="The same page imported into Graphite, in dark appearance"></td>
  </tr>
</table>

### Built to be trusted

- **A small core.** The welcome tour's pictures come with the iPad and iPhone app and can be removed in Settings; larger extras such as the Guide vault are downloaded on first use.
- **Tested on every feature.** `Tests/ReleaseVault` holds a note or file for every feature, and a release pass opens each one in every view on the Mac and the iPad before an upload.

## Apple Pencil drawings inside notes

On the iPad, put the cursor where a derivation, a circuit or a sketch belongs and insert a drawing. Graphite opens a canvas as wide as the note that grows downward as you write, with PencilKit's tools. **Insert** saves it next to your other attachments and places a normal embed, such as `![[Fourier harmonics.png]]`, where the cursor was.

You choose the file format. PNG keeps every brush exactly as drawn, and PDF or SVG keeps the ink as sharp vector lines. Each format can be opened in Graphite and edited stroke by stroke again, while Obsidian, Preview or a browser simply sees an image.

<table>
  <tr>
    <td width="50%"><img src="AddOns/WelcomeTour/WelcomeTourDrawingCanvas-light.jpg" alt="The drawing canvas with PencilKit's tool palette and a sketch of a square wave and its first harmonic"></td>
    <td width="50%"><img src="AddOns/WelcomeTour/WelcomeTourDrawingInNote-dark.jpg" alt="The finished drawing embedded in a Markdown note, in dark appearance"></td>
  </tr>
  <tr>
    <td align="center"><sub>Drawing on the canvas</sub></td>
    <td align="center"><sub>The drawing inside the note, with an Edit button to change it later</sub></td>
  </tr>
</table>

## Annotating PDFs

Lecture slides, papers and notebooks are PDFs, and Graphite writes on them directly. On the iPad, choose a pen, highlighter or eraser from a palette that floats over the page, or keep the tools in a bar above it. Ink is saved as standard PDF annotations, so Preview, Acrobat and Obsidian show what you wrote. Pages can be added, reordered, rotated and bookmarked, and blank notebooks get real paper (dotted, grid, ruled, Cornell and more) as page content.

A PDF page also embeds in a note at the height you choose, so the slide you need sits next to your notes on it.

<table>
  <tr>
    <td width="50%"><img src="AddOns/WelcomeTour/WelcomeTourPDFFloatingPalette-light.jpg" alt="Handwritten notes on a lecture slide, with the floating Pencil palette"></td>
    <td width="50%"><img src="AddOns/WelcomeTour/WelcomeTourPDFFixedBar-light.jpg" alt="The same slides with the tools in a fixed bar above the page"></td>
  </tr>
  <tr>
    <td align="center"><sub>Writing on slides with the floating palette</sub></td>
    <td align="center"><sub>Or with the tools in a fixed bar</sub></td>
  </tr>
  <tr>
    <td colspan="2"><img src="AddOns/WelcomeTour/WelcomeTourEmbeddedPDF-light.jpg" alt="A lecture slide embedded in a Markdown note on iPad"></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>A slide embedded in a note</sub></td>
  </tr>
</table>

## A Mac app that stays light

On the Mac, Graphite is a Mac app through and through: SwiftUI and AppKit, real menus, windows and keyboard shortcuts. No browser engine draws your notes. A web view starts only if you turn on community plugins. A vault opens without waiting for a full scan, search reads an index kept on disk, and the whole vault is never loaded into memory.

<p align="center">
  <img src="AddOns/WelcomeTour/WelcomeTourNote-mac-light.jpg" width="820" alt="A note on Fourier series with formulas and a callout in the Mac app">
</p>

| Measured on the Mac | Result |
| --- | --- |
| App size | 55.4 MB installed, 25.6 MB to download |
| Launch to first window, vault and note open | 0.35 s |
| Memory at rest, vault and note open | 80 MB (49 MB with no vault) |
| Processor time at rest | Under 0.01 s over 30 s |
| Typing in a list item, median frame | 5.0 ms |
| Search in a vault of 100,000 notes | 3 to 14 ms per keystroke, regular expressions from 37 ms |
| A vault of 36,392 files | Main thread idle 4.4 s after launch the first time, 2.1 s later on |

<sub>Medians of a release build of 24 December 2026 on the developer's Mac, with other work at rest and a 28-file vault unless the row names another. Each figure, how it was taken and what was not measured are in [Implementation coverage](Docs/Coverage.md).</sub>

## Faster with every build

Some of what got faster since 21 December 2026:

| | Before | Now |
| --- | --- | --- |
| Starting until the note in front is there, iPhone and iPad | 0.80 and 0.90 s | 0.63 and 0.65 s |
| Scrolling tables, links and code, work per frame, iPhone and iPad | 14 to 20 ms | 2 to 4 ms |
| Share… on a note until its choices show, with new ink in a PDF of 60 written pages beside it, iPhone and iPad | 2.9 and 3.1 s | at once (3 ms) |
| From Reading back to writing in a note of 1,500 sections, longest stop, iPhone and iPad | 0.38 to 0.63 and 0.49 to 0.50 s | 0.04 to 0.06 and 0.07 to 0.08 s |
| Scrolling up past 36 photos in a note, frames in which the text or a photo jumps, iPad | 135 to 148 of 734 | none |
| A pause while writing in a drawing with 4,000 strokes, the stop for the copy kept in case of a crash, iPhone and iPad | 1.1 and 1.0 s | 0.01 s |
| Saving a note while 5,000 notes from iCloud are read, longest wait, iPhone and iPad | 14 to 18 s | 0.3 to 0.5 s |
| A note full of formulas on the Mac, a frame while scrolling and while resizing | 36 and 66 ms | 6 and 24 ms |
| A note in a new window on the Mac until its text is there, in a small vault and in one of 27,000 notes | 0.37 and 0.67 s | 0.28 and 0.22 s |
| Opening a PDF on the Mac | 257 ms | 112 ms |
| Deleting 30 separate pages of a written notebook of 60, the copy kept for Undo, on the Mac | 143 and 156 s | 16 s |

Notes with big tables, splits, canvases, formulas, bases, the graph, the filters of the file list and the map, the quick switcher, scans, exporting a note to PDF, renaming a property or a much-linked note, deleting a folder and the first reading of a vault got faster too. [Speed improvements](Docs/Speed-improvements.md) lists all of it with the figures, and what got slower.

<sub>Medians, before and after in turns on one Mac. The iPhone and iPad figures are from simulators, not devices.</sub>

## Status

Graphite is in beta on TestFlight as **Graphite Note**, for iPad, iPhone and Mac. It is under active development: what has been built and how it was checked is recorded in [Implementation coverage](Docs/Coverage.md), and incomplete work is listed there too.

## Privacy

Graphite collects no data. [PRIVACY.md](PRIVACY.md) lists what each permission is for and when the app connects to the internet.

## Building

Requirements: Xcode 27 and the iOS 27 and macOS 27 SDKs. The app runs on iOS, iPadOS and macOS 26 or later ([what 26 shows instead of what only 27 has](Docs/OS-26-support-todo.md)).

1. Open `Graphite.xcodeproj` and run the **Graphite** scheme on an iPad, an iPhone, a simulator or My Mac. Set your own development team under Signing & Capabilities.
2. Run the package tests from the command line:

```bash
swift test --parallel
```

The checks continuous integration runs are described at the top of [`.github/workflows/ci.yml`](.github/workflows/ci.yml).

## Contributing

Contributions are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first: [OBJECTIVE.md](OBJECTIVE.md) defines what Graphite is and the file formats it must keep, and [RULES.md](RULES.md) with [Docs/solid/](Docs/solid/README.md) define how code is written. To report a vulnerability, see [SECURITY.md](SECURITY.md).

## Engineering standard

The goal is the fastest and most resource-efficient app Graphite can be: robust, free of defects, fast, fluid and reliable. [Docs/solid/](Docs/solid/README.md) is the binding standard for that goal: an audit of every line at commit `b13dec3` (2026-10-18) with its findings, the 76 verified defects, the 413 invariants a change must keep, and the rules all new code is held to (`FR-01` onward, with a review checklist), plus the phased plan that brings the existing code there. [RULES.md](RULES.md) and [OBJECTIVE.md](OBJECTIVE.md) stay authoritative over it.

The audit found the Core value types, file formats and storage contracts sound, and the coordinating layer weak: one workspace object holds 86 stored properties, there is no composition root, and several rules are implemented more than once and already disagree. [Docs/solid/rule-status.md](Docs/solid/rule-status.md) states which rules the code meets today, [Docs/solid/status.md](Docs/solid/status.md) the state of every finding, and [Docs/solid/progress.md](Docs/solid/progress.md) what each cleanup wave changed. `python3 scripts/size-report.py` checks function, type and file sizes against the review register.

## Evidence and implementation status

The 2026-10-18 audit read source and tests at `b13dec3` without running builds, tests, the simulator or a device; its limits are listed in [Docs/solid/README.md](Docs/solid/README.md#limits). It makes no numerical compliance claim.

- [Architecture](Docs/Architecture.md): module direction, ownership, storage, and technical risks.
- [Implementation coverage](Docs/Coverage.md): implemented behavior, dated validation, and incomplete or unverified work.
- [SOLID and clean-code standard](Docs/solid/README.md): findings, defects, invariants, rules for new code, and the cleanup plan.
- [Community plugins](Docs/Community-plugins.md): how Graphite runs Obsidian community plugins, what works, what does not yet, and how it was checked.
- [Releasing to TestFlight](Docs/TestFlight.md): the App Store Connect record, uploading a build, and what the upload declares.
- [Releasing through Homebrew](Docs/Homebrew.md): signing with Developer ID, notarizing, the GitHub releases and the tap. The app and the `graphite` command are both released this way.

After each cleanup wave, update [Docs/solid/progress.md](Docs/solid/progress.md), [status.md](Docs/solid/status.md) and [rule-status.md](Docs/solid/rule-status.md) from the current code. Feature completeness and test counts alone do not establish SOLID compliance.

## License

Graphite is licensed under the [Apache License 2.0](LICENSE). Code under `Vendor/` keeps its own license, stated in each folder. See [NOTICE](NOTICE).
