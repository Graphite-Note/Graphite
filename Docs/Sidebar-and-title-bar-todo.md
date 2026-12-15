# Sidebar and title bar

Requested 2026-12-04, three points about the iPad's sidebar and window bar:

> the file/folder 2 views should be a in settings toggle not there in the menu
> new file to create should not be that difficylt behind the 3 dots...
> current file name position currently is different for reading than source and live preview so i dont like that

## Decisions

- Decided 2026-12-04: List or Library is chosen in Settings › Appearance › Show Files As only. The two-button switch leaves the sidebar's top row and the library's top row, on every device. This replaces the "obvious List/Library switch" of 2026-10-19.
- Decided 2026-12-04: on the iPad, New takes the switch's place in the row under the sidebar's bar, beside the panels and the graph, so it is one tap away. The bar itself has room for one button on its right, where ••• stays.
- Decided 2026-12-04: on the iPad, the file's name sits at the start of the window bar, beside Back and Forward, in Reading, Live Preview and Source alike (the bar's editor role, as Pages, Freeform and Notes place a document's name). Centred, it moved to the start whenever a view's buttons left no room for it in the middle, which Live Preview and Source always did.

- Decided 2026-12-15: on the iPad, Settings moves to the gear beside the vault's name at the bottom of the sidebar, as Obsidian has it, and Graph View, New and ••• share one capsule at the start of the sidebar's bar, Hide Sidebar alone at its end. This replaces the decision of 2026-12-04 that put New and Graph View beside the panels: with the vault's name gone from the iPad's bar (HUNT-421) and Settings out of it, the bar has room for all three. Filter by Name stays where it is (decision of 2026-10-24).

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

## 4. The iPad sidebar's top, spaced as one set

Requested 2026-12-15 with a picture of the iPad's sidebar in portrait: "on the IPAD this is bad UI/UX", "my main concern is the spacing then settings then ...". Settings stood alone at the left of the sidebar's bar, a bar's width from ••• and Hide Sidebar, each in a circle of its own; under the search field the panels' tabs, Graph View and New in grey circles, and the filter, with gaps of 8, 19, 14 and 13 points and left edges between 13 and 18 points.

Issue: [#427](https://github.com/Graphite-Note/Graphite/issues/427)

- [x] Settings is the gear beside the vault's name at the bottom of the iPad's sidebar, in portrait and landscape, and no longer in the sidebar's bar; the phone keeps it in its bar and the Mac in the app menu. The gear adds no height to the vault's bar. The help that said where Settings and the vault switcher are (Settings › General, the welcome tour, the guide's pages and the Guide vault) says the bottom of the sidebar.
  Done 2026-12-15: `VaultSwitcherBar.openSettings` lays the gear over the bar's end, centred on the name and the file count, a 44-point target; the sidebar's bar shows Settings only where `VaultSwitcherPlace.holdsSettings` is false (a phone's list). The texts of `SettingsView`, `WelcomeTourCopy`, `WelcomeTourPlatformCopy`, `GuideCopyBasics`, `GuideCopyCustomizing` and three Guide vault pages corrected; two of them still named the List/Library buttons removed on 2026-12-04, now Settings › Appearance. Tested: `PhoneWelcomeAndHomeTests.testSettingsIsBesideTheVaultsNameWhereTheVaultsBarIsAtTheBottomOfTheSidebar`, `testSettingsBesideTheVaultsNameAddsNoHeightToTheVaultsBar` (failed at 44 against 37 points with the gear in the bar's row), hosted `SidebarAndTitleBarHostedTests` (Settings on the vault's row in landscape and portrait), `SettingsOpeningHostedTests`; in the iPad simulator (iPad Pro 11-inch (M5), iOS 27.2) the gear opened Settings.
- [x] Graph View, New and ••• share one capsule at the start of the sidebar's bar, in line with the search field under it, Hide Sidebar alone at its end, and the panels' tabs span the sidebar's width.
  Done 2026-12-15: the bar's `ToolbarItemGroup` holds New and ••• on the iPad too, Graph View before them, at `.topBarLeading` (`VaultSidebar.sidebarButtonsPlacement`; at the bar's end they left its start empty, "like there's a bubble that you just want to put something there"), and `SidebarPanelsRowButtons` is gone. Tested: hosted `SidebarAndTitleBarHostedTests` (New on screen at the top of the sidebar in landscape and portrait), `GraphTabHostedTests`, `FileListPadUndoHostedTests`, `FileTreeRowNamingHostedTests`; seen in the iPad simulator in portrait (sidebar over the note) and landscape: one capsule of three at the bar's start above the search field's left edge, Hide Sidebar at the end, the tabs across the width.
- [x] The search field, the tabs and the filter share one left edge (16 points) and one gap (12 points), and the filter is a capsule as the tabs are.
  Done 2026-12-15: the tabs' row has no top padding and 6 below, the filter row 16 points at its sides and 10 below, and `FileTreeFilterField` is a capsule on iOS (the Mac's field is unchanged). Measured in the iPad simulator's portrait screenshot: search field to tabs 12 points, tabs to filter 12, every left edge at 17. Tried and dropped: letting the rows pass under the top and bottom bars with the soft scroll edge, as the iPhone's list does, which showed scrolled rows through the filter field and the vault's name. Tested: hosted `FileTreeFilterHostedTests` (its 30,000-file timing test took 17 to 23 ms against 16 ms twice with the Mac's load average at 24 to 29, and passed at about 13).

