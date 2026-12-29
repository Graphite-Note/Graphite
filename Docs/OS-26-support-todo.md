# Running on iOS, iPadOS and macOS 26: TODO

Created: 2026-11-18.

Status: since 2026-12-28 the newest Graphite runs on iOS and iPadOS 26 again (section 3), after a month in which iPhones and iPads with 26 stayed on the build of 2026-11-24. Section 1 brought macOS, iOS and iPadOS 26 in on 2026-11-18; section 2 took iOS and iPadOS out on 2026-11-27, because iOS 26's PDFKit drops data at every save. Section 3 answers that finding: on 26 a PDF is written from the objects of its own file, and PDFKit's output gives only what was changed. macOS 26 was not run, since the development Mac runs macOS 27.

## Request

Requested 2026-11-18: "i think we should also support macos26 as a lot of people are still on it", then iPadOS 26 as well, kept off `main` on a branch of its own ("do not push on main as that is a side quest").

Decided 2026-11-27, after section 2's finding: "Require iOS 27", with macOS staying at 26.0.

Requested 2026-12-27: iOS and iPadOS 26 get the newest version, or at least most of what is new, with every fix; what is just not possible there may be missing. The look and feel of the old version was named as the most shocking part, so the screens come first.

## What the result must be

- **26 and 27.** Graphite installs and runs on macOS, iOS and iPadOS 26.0 and later. It is still built with Xcode 27 and the 27 SDKs.
- **27 keeps what it has.** Each API the systems have only from 27 (or 26.1) sits behind `#available`; on 27 the code that runs is the code that ran before.
- **The compiler guards it.** With the deployment targets at 26.0, any new use of a 27-only API fails to build until it has a fallback.

## Decisions

- Deployment targets: macOS 26.0 (`Package.swift`, `Packages/NotebookImport`, the Xcode project's four build configurations), not 26.1: 26.0 is the first release most people still on 26 have, and the one 26.1 API (`visibilityPriority` on the Mac) has a harmless fallback. iOS and iPadOS 26.0 as well: from 2026-11-18 to 2026-11-27, and again since 2026-12-28 (section 3). `Packages/MermaidDiagrams`, a repository of its own, has iOS 26.0 too.
- What macOS 26 shows instead, where 27's API has no older equal:
  - **Items kept in view (macOS 26.0).** `visibilityPriority(.high)` is macOS 26.1; before, those items fold like any other (`keptInViewWhenNarrow()`, `ToolbarFallbacks.swift`).
  - **Neural voice playback (macOS 26).** `connectNode(_:to:format:)` and `playAudio()` throw from 27; on 26 the engine uses `connect(_:to:format:)` and `play()`, whose failures raise an Objective-C exception instead of an error.
  - **Camera preview (macOS 26).** `sampleBufferReceiver(adding:)` is macOS 27; on macOS 26 the renderer is added to the synchronizer and frames are enqueued in it directly, flushing it first when it needs a flush to decode again.
- What iOS and iPadOS 26 show instead:
  - **The More menu** is a button of the bar's own (`MoreToolbarMenu`, `ToolbarFallbacks.swift`), where 27 has the system's overflow menu with the same items.
  - **The tint of a property a picture is dragged over** goes three seconds after the drag was last over it (`DropTintFallback.swift`), where 27 tells the drag's end (`onDropSessionUpdated`).
  - **Audio interruptions** are read from the session's interruption notification (`AudioSessionInterruption`).
  - **An external display** gets its scene from Info.plist, without the scene accessory 27 asks for.
  - **"Search in Graphite" for Siri** (`SearchNotesIntent`) is left out: its App Intents schema is 27's.
  - **PDFs** are written from the objects of their own file (section 3).

## 1. Build and run on 26

Issue: [#213](https://github.com/Graphite-Note/Graphite/issues/213)

- [x] Done 2026-11-18: deployment targets lowered to 26.0 and the fallbacks above added. Checked: the Graphite scheme builds for macOS and for iOS (generic device) with the 26.0 targets; the Mac package suite passes compiled for macOS 26 (run on macOS 27, so the fallbacks themselves do not run; Read Aloud, speech, dictation, audio, voice and recording classes left out under the no-sound rule); rules, test registration and sizes.
- [x] ~~Hosted unit test for `AudioSessionInterruption(interruptionNotification:)` (iOS only, so not in the Mac package suite): began, ended with and without should-resume, another notification.~~
  Done 2026-11-27, then removed the same day with the iOS 26 reader itself (section 2): `AudioSessionInterruptionHostedTests` (5): began; ended with should-resume; ended without options and with empty options; a route-change notification, one without a type and one with an unknown type read as no interruption; and the notifications observed for the running system's version. The notifications are made by the test, so no audio session is activated. Passed on a dedicated iPad Pro 11-inch (M5) simulator (iOS 27.2) with the silent hosted-suite script. Running on iOS 27, it checks the iOS 26 reader directly, not the `#available` branch that picks it.
- [ ] ~~Run the Mac app on macOS 26: open a vault, a note, a PDF with markup, the Library; the camera preview of a video recording; a neural voice reading (silently routed).~~
  Dropped 2026-11-27: the development Mac runs macOS 27.2 and no macOS 26 machine or virtual machine is at hand, so the Mac's fallbacks (`visibilityPriority` before 26.1, the camera preview's synchronizer, `connect` and `play` of the neural voice) are built and compiled for 26.0 but have not run on it.
- [x] Run the iPad app on an iPadOS 26 simulator: the bar's More menu in a note, a PDF, a canvas and an empty tab; Library drag of one tile.
  Done 2026-11-27 on an iPad Pro 13-inch (M5) simulator with iOS 26.5 (23F77), the Debug build of main 455ca457 and a made-up vault, driven with real touches by an XCUITest of the installed app: the More (•••) button of a note (views, Format, Insert, Fold, Save Now, Local Graph, File, Icon…, Bookmark), a PDF (Copy Link to This Page, the Pencil items, Writing Guides, Add Image, Bookmark, Rotate, Duplicate, Export, Delete Page), a canvas (zoom, Select All, snapping, Save Now, Copy Graphite URL, Bookmark, Quick Switcher, Command Palette, Focus) and an empty tab (Quick Switcher, Command Palette, Focus) each opened its menu; in the Library, the tile Welcome.md dragged onto the tile Courses moved the file into `Courses/`. Also with real touches: Show Sidebar, Graph View from the file list, a folder chosen while the file tree is filtered, a presentation's swipe and tap, and the Font Size slider (16 to 21 points, kept after Appearance was opened again).
- [ ] ~~A recording interrupted by another app's audio on iPadOS 26.~~
  Dropped 2026-11-27: an interruption needs another app's audio to play, and nothing may play sound on the development Mac; then iPadOS 26 itself was dropped (section 2).
- [x] Hosted iPad suite on an iPadOS 26 simulator.
  Done 2026-11-27 on the same simulator, Read Aloud, speech, audio and recording classes left out: 749 tests, 677 passed, 24 failed. The same failing tests on an iOS 27.2 simulator with the same build: 22 passed, so 22 failures come from iOS 26; `SidebarAtKeyboardHostedTests` fails on both and is HUNT-379 (its 834-point window does not fit the 13-inch simulator), and `PDFInkOnTheDeviceHostedTests.testWritingOnAFullPageAsItComesOnScreenFreezesNoFrame` is an expected failure on 27.2.
  The causes, each checked against the installed app with real touches on iOS 26.5: iOS 26 draws the system's Show Sidebar button only in a scene's own window, not in a hosted test's (`SettingsHostedTestCase.showSidebar(in:)` asks the split view there; 5 tests); the More menu is the bar's own button on 26, where 27 has the overflow menu (`MoreMenuReader` reads either; 5 tests); `LassoSelectionKindsHostedTests` did not keep its canvas, which the selection controller holds `unowned` and nothing else kept on 26 (a crash in the test only). Five steps need a control that takes no synthesized touch or accessibility activation from a hosted test on iOS 26 (Graph View in the file list, a filtered folder's row, a presentation's slide, the Font Size slider, the scan question's Stop button); those tests stop there on 26 through `SynthesizedInputCapability`, after the checks before. With those changes the classes pass on iOS 27.2 (23 of 23, `SettingsPagesHostedTests` 15 of 15) and on iOS 26.5 (the five skips; `FileTreeFilterHostedTests.testFilteringThirtyThousandFilesFitsInAFrame` once took 16.6 ms against its 16 ms budget, passing in the full run). Not checked on iOS 26: VoiceOver's own step of the slider, and stopping a scan. The ten other failures come from iOS 26's PDFKit (section 2).
  After the iOS 27.0 target (section 2) the iOS 26 paths of those changes are removed: `showSidebar(in:)` follows the Show Sidebar button alone, `MoreMenuReader` reads the overflow menu alone, and `SynthesizedInputCapability` and its five skips are gone (the `xct-skip-count` baseline is 39 again). The lasso test keeps its canvas, which holds on 27 too.
- [x] TestFlight: the build's minimum OS shows 26.0 once the branch is merged and uploaded. Since 2026-11-27 the iOS build's minimum is 27.0 and the Mac's 26.0: App Store Connect reports `minOsVersion` 27.0 for iOS 20261127.2250 and 26.0 for Mac 20261127.2303, both of main 17eb06e3.
  Done 2026-11-27: App Store Connect's `minOsVersion` is 26.0 for every build uploaded since the merge, read from `/iris/v1/builds`: iOS 20261119.2258, 20261123.2116, 20261123.2132, 20261124.0759 and 20261124.1608, and Mac 20261123.2149, 20261124.0804 and 20261124.1618 (the newest two of main 0812f8ff).

## 2. PDFs saved on iPadOS 26

Issue: [#261](https://github.com/Graphite-Note/Graphite/issues/261)

Found 2026-11-27 by the hosted suite on an iOS 26.5 simulator: a small PDF with page labels, named destinations, viewer settings, a form, an outline, a link and another application's annotation, read by PDFKit and written again with no edit, comes out of iOS 26's PDFKit as PDF 1.3 without the catalog's `/PageLabels`, `/Names`, `/ViewerPreferences` and `/PageLayout` and without any annotation's `/NM`; macOS 27's PDFKit, writing the same file, keeps all of them. Graphite saves a PDF through PDFKit, and recognises its own pictures, text boxes, section links and ink by `/NM` (`PDFPicture`, `PDFTextBoxAnnotationReading`, `PDFMarkup`), so on iPadOS 26 a saved and reopened PDF loses those entries and Graphite's objects on it are no longer read as Graphite's.

- [x] Decide how iPadOS 26 handles PDF saving: restore what PDFKit drops after it writes (each annotation's `/NM` from the document in memory, the catalog's entries from the file read), raise the iOS and iPadOS deployment target to 27.0 while macOS keeps 26.0, or open PDFs read-only on iPadOS 26.
  Done 2026-11-27: "Require iOS 27". Restoring the dropped entries after every save would be a second writer behind PDFKit's, about 300 to 500 lines that every later PDF feature would have to keep in step with, and read-only PDFs would take away the iPad's main use. macOS 26's PDFKit was not checked, since no macOS 26 is at hand; the Mac package suite's PDF tests pass on macOS 27, whose PDFKit keeps every entry.
- [x] Build what is decided, with the ten hosted tests that fail on iOS 26.5 passing there or answered: `PDFObjectCompactionTests` (the saved catalog; a picture and a turned picture stored as their JPEG), `PDFAnnotationTests` (an outlined ink's `/NM`; ink removed by another application), `PDFPictureTests` (pictures of inserted pages), `PDFPageSharpnessHostedTests`, `PDFPageInkReadingTests` and `PDFInkOnTheDeviceHostedTests` (2). The dropped data is shown for the first five; the causes of the other five are not examined yet.
  Done 2026-11-27: `IPHONEOS_DEPLOYMENT_TARGET` 27.0 in the Xcode project's four configurations and `.iOS("27.0")` in `Package.swift` and `Packages/NotebookImport`; the iOS 26 fallbacks and tests' iOS 26 paths are removed (section 1, Decisions). The ten tests no longer run on iOS 26, which Graphite does not install on; they pass on iOS 27.2. Checked: the Graphite scheme builds for iOS and macOS, the changed hosted classes pass on an iPad Pro 11-inch (M5) simulator with iOS 27.2, rules and sizes.

## 3. The newest version on iOS and iPadOS 26

Issue: [#600](https://github.com/Graphite-Note/Graphite/issues/600)

- [x] The app and its tests build with an iOS and iPadOS deployment target of 26.0, with a replacement for each part only 27 has (Decisions).
  Done 2026-12-28: `IPHONEOS_DEPLOYMENT_TARGET` 26.0 in the Xcode project and `.iOS("26.0")` in the packages; the app and the hosted tests build for the simulator, and the app was used on an iPhone and an iPad simulator with 26.5.
- [x] PDFs keep what they hold when they are saved on 26. Measured on an iOS 26.5 simulator on 2026-12-27: PDFKit draws every page into a new file at each write. The pages look the same, but page labels, names, attached files, form fields, opacity, answers to comments and what hidden layers hold are gone, and in files of pdfLaTeX words with "ffi", Greek letters and roots can no longer be found. `PDFKeptFileWriter` therefore writes the file read, object by object and byte for byte, and takes from PDFKit's output only the annotations that changed, new pages and the outline.
  Done 2026-12-28: `PDFKeptFile`, `PDFKeptFileWriter`, `PDFPageManager.editedPageIndex` and `PDFSyntaxScanner`; `PDFKeptFileTests` and `PDFKeptFileUnusualFilesTests`. 274 PDF tests ran on 26.5 and on 27.2: only two failed, on both, and those two are the keychain's (`CommunityPluginSecretStoreTests`), which the test's process may not use.
- [x] A save on 26 takes no longer for a long PDF than for a short one, nor for a full page than on 27: PDFKit is given the edited pages alone, without the ink that did not change (`PDFKeptFile.writeEditedPages`, `setUnchangedInkAside`). Measured with one new shape on a page of 6,000 strokes, debug build, iOS 26.5 simulator: 18.6 s for the write with that ink, 3.0 s without it; 6.7 s on 27.2.
  Done 2026-12-28: `PDFKeptFileTests.testInkThatDidNotChangeIsTheFilesOwnAndStaysInItsPlace` and `testAChangedAnswerToInkStillNamesIt`; the times above, and nine full pages edited at once: about 30 s on 26.5, 39 s on 27.2.
- [x] Files other programs write in rare but valid ways, and damaged ones, are saved without losing what they hold, or are written by PDFKit whole (`PDFKeptFileUnusualFilesTests`): two kinds of table in one file, objects at another place than the table says, annotations written in the page's own list or shared by two pages, attached PDFs, numbers with large gaps, tables that lead in a circle.
  - On 27 and the Mac too: in a PDF whose fonts or pictures have names that are not UTF-8, such as Chinese ones in GBK, two different names were taken for one, and a save could drop one of the two.
  - Done 2026-12-28: `PDFKeptFileUnusualFilesTests`, on 26.5 and 27.2.
- [x] The main screens on 26.5 and 27.2 are compared side by side, on an iPhone and on an iPad in portrait and landscape, and what looks worse on 26 is fixed.
  - iPhone: the note bar had no room for the Reading, Live Preview and Source switch once Back was shown; "Add" is in the More menu there instead.
  - After typing in a note, the keyboard covered the field of Find Note on the iPhone and half the tab overview's search bar on both; both are lifted over it (`KeyboardOverlapFallback`).
  - iPhone and iPad: the rows of a base's table floated under an empty band; a table starts at its top.
  - iPhone and iPad: the symbols in Settings were black; they have the accent colour.
  - iPad: the sidebar's search field scrolled away with the list; it stays in view.
  - iPhone and iPad: the search suggestions were drawn over the file list; the list is hidden behind them.
  - iPad: More was not the last item of the bar while the recording control was shown.
  - iPad: turned upright with the file list beside the note, the bar had no Show Sidebar button, and no swipe brought the files back. SwiftUI leaves the button to the split view, which took it away; it is kept (`SidebarOverDocumentUpright`, `PDFTurnHostedTests`).
  - iPhone: a PDF opened from Find Note for the first time had no bottom bar (Find Note, New Note). PDFKit's page view took the focus with a notice of a keyboard and says it takes keys, so the bar waited for a keyboard that was not there; a page no longer counts as typing (`KeyboardNotice`, `KeyboardNoticeHostedTests`).
  - A picture placed on a PDF page is drawn by Core Graphics on 26 as well, as Core Animation's drawing of it was soft on an iPad with 27 (HUNT-320); in the simulator with 26.5 both look the same (`PDFAnnotationLayerResolution`).
  - On 27 too: the calendar panel cut "December 2026" on the iPad; the heading now fits.
  - On 27 too: "Show All Tabs" chosen in the command palette put the palette into the tab's picture; no picture is taken under a palette.
  - On 27 too: a note's picture in the tab overview, taken while the keyboard was up, was cut at both sides ("ables" for "Tables"); it keeps the side its lines begin at.
  - On 27 too: Find Note and the command palette were in the default blue; they have the vault's accent colour.
  - On 27 too: a file list asked for in the moment it is made after a start, as by Reveal in Sidebar, could stay hidden. It cleared the request before the window had read it; the window follows a count that is not cleared (`fileRevealCount`, `FileListAfterFirstFileHostedTests`). Seen in 1 of 16 runs on an iPad with 26.5 and in none of 16 on 27.2.
  - Done 2026-12-29: each was seen in the app on 26.5 after its fix, but for the last one, which the test shows.
- [x] The hosted suite passes on iOS 26.5, or each failure is answered; the changed classes pass on 27.2 and in the Mac package suite.
  Done 2026-12-29, without the classes that play sound (Read Aloud, speech, voice, audio, recording):
  - iPad with 26.5, 59 PDF classes: 337 of 338 tests passed. The one left, `PDFInkOnTheDeviceHostedTests.testWritingOnAFullPageAsItComesOnScreenFreezesNoFrame` (54,000 strokes on a page), fails on 27.2 too.
  - iPad with 26.5, the 231 other classes: 1,046 tests passed, eight failed and one ended the process. Corrected since, and passing in each repeat: the file list after a start (a fault of the app, above), the page deleted in the Pages sheet, and the far jump in Reading, where one frame on 26 shows a place three or four sections past the heading. The other five are tests of the iPhone's own screens, which pass on an iPhone with 26.5. The process ended in `KeyboardNoticeHostedTests.testTheFindBarOverANoteCounts`, only when `EmbedMovingInputHostedTests` ran before it in the same process: that class lifts a system drag with made touches. After each of the 23 other classes tried, and alone, it passes.
  - iPhone with 26.5 and 27.2: the changed classes and those about the phone pass.
  - iPad with 27.2: the changed classes pass, but for the iPhone's own tests, which fail on every iPad.
  - Mac package suite: 1,035 tests about PDFs and the changed files, none failed.
  - A hosted test on 26 does some things another way: the split view shows the file list, since a hosted window has no Show Sidebar button; a field is given the keyboard, which SwiftUI does by itself only in the app; and a menu's entry is run from the menu, which takes no synthesized tap. Each of these works by touch in the app on 26.5.
  - Not run: a real iPhone or iPad with 26, iOS 26.0 to 26.4, and macOS 26.
- [x] TestFlight: the build's minimum OS shows 26.0.
  Done 2026-12-29: App Store Connect's `minOsVersion` is 26.0 for iOS 20261229.0924 and Mac 20261229.0928, both of main c5fdc1c4; it was 27.0 for iOS 20261229.0517. The iOS build is in external testing.

Not on 26, by the system: a page inserted from another PDF is PDFKit's drawing of it (its text can lose "ffi" and Greek letters for the search), the finest fountain pen lines are drawn a little broader by PencilKit, importing a notebook with very full pages takes longer (4,000 strokes on a page: 7.6 s in the debug build), and what the list under Decisions names. A PDF whose objects cannot be read one by one, because its table of objects is damaged, is written by PDFKit whole, as before.
