# Sidebar and title bar

Requested 2026-12-04, three points about the iPad's sidebar and window bar:

> the file/folder 2 views should be a in settings toggle not there in the menu
> new file to create should not be that difficylt behind the 3 dots...
> current file name position currently is different for reading than source and live preview so i dont like that

## Decisions

- Decided 2026-12-04: List or Library is chosen in Settings › Appearance › Show Files As only. The two-button switch leaves the sidebar's top row and the library's top row, on every device. This replaces the "obvious List/Library switch" of 2026-10-19.
- Decided 2026-12-04: on the iPad, New takes the switch's place in the row under the sidebar's bar, beside the panels and the graph, so it is one tap away. The bar itself has room for one button on its right, where ••• stays.
- Decided 2026-12-04: on the iPad, the file's name sits at the start of the window bar, beside Back and Forward, in Reading, Live Preview and Source alike (the bar's editor role, as Pages, Freeform and Notes place a document's name). Centred, it moved to the start whenever a view's buttons left no room for it in the middle, which Live Preview and Source always did.

## 1. Show Files As only in Settings

Issue: [#335](https://github.com/Graphite-Note/Graphite/issues/335)

- [x] The sidebar's top row and the library's top row show no List/Library switch; Settings › Appearance › Show Files As is the one place to choose, and its footer no longer points at a switch. The guide's List or Library page says where the choice is.
  Done 2026-12-04: `LibraryPresentationSwitch` removed from `VaultSidebar` and `LibraryView` (with the library's unused `setPresentation` and `presentation`), `LibrarySettingsSection.explanation` names no switch, the guide points at Settings. Tested: `SettingsPagesTests.testTheAppearanceSectionPointsAtNoSwitch`, hosted `SidebarAndTitleBarHostedTests` (no List segment in landscape or portrait), and in the iPad simulator with real touches (XCUITest).

## 2. New one tap away in the iPad's sidebar

Issue: [#336](https://github.com/Graphite-Note/Graphite/issues/336)

- [x] The iPad's sidebar shows New (its menu of kinds, a tap making the first kind) in the row under its bar, beside the panels and the graph, at every sidebar width, also when only one panel is on. The iPhone keeps New Note at the bottom of its list and the Mac keeps New in its toolbar.
  Done 2026-12-04: `SidebarPanelsRowButtons` (Graph View and New) beside the panels while `VaultSidebar.showsButtonsBesidePanels`, the bar's New left out there. Tested: hosted `SidebarAndTitleBarHostedTests` (New on screen in landscape and portrait), `FileListPadUndoHostedTests`, `FileTreeRowNamingHostedTests`, `GraphTabHostedTests`; in the iPad simulator a tap on New opened the New picker (Note, Notebook, Canvas, Base, …) in landscape and portrait.

## 3. The file's name in one place in every view

Issue: [#337](https://github.com/Graphite-Note/Graphite/issues/337)

- [x] On the iPad, the window bar puts the file's name at the start, beside Back and Forward, in Reading, Live Preview and Source, in landscape and portrait, and for PDFs, canvases and other files too. The phone's bar is unchanged.
  Done 2026-12-04: `.toolbarRole(.editor)` on the detail column at regular width (`GraphiteRootView`). Tested: hosted `SidebarAndTitleBarHostedTests.testTheFilesNameStaysAtTheStartOfTheBarInEveryView` (the same left edge in the three views, left of the middle, landscape and portrait), `IPadViewControlAndTabsHostedTests`, `LayoutNarrowWindowsHostedTests`; in the iPad simulator the name sat at x 438 (landscape) and 66 (portrait) in all three views of the real app. PDFs and canvases share the bar and its role; their name was not measured on its own.
