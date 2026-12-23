# What's New: TODO

Created: 2026-11-28.

Status: built and checked 2026-11-28 (both sections). Issues: [#285](https://github.com/Graphite-Note/Graphite/issues/285) (section 1), [#286](https://github.com/Graphite-Note/Graphite/issues/286) (section 2).

## Request

Requested 2026-11-28: after every update, a page with what is new, and not only for that version. A tester may have skipped several builds during the beta, so the page shows what happened since the last update and lets them scroll back through every version with what each one added and fixed. It opens by itself once after an update.

## Decisions

- The history is one text file bundled with the app, `Sources/GraphiteUI/Resources/ReleaseNotes.md`, a few kilobytes, so it needs no network and costs nothing at launch until it is read (default, 2026-11-28). It is ordinary Markdown that also reads well on GitHub.
- Its grammar is strict, so a test can refuse a malformed file: `## <version>`, then `### <YYYY-MM-DD>` or `### <YYYY-MM-DD HH:MM>`, then lines `- Added: …`, `- Changed: …` or `- Fixed: …`, with an optional platform list `- Fixed [Mac]: …` (Mac, iPad, iPhone). A line with no platform list applies to every device, and a device shows only the lines that apply to it (default, 2026-11-28).
- What counts as new since the last update comes from the build number: the build number is the archive's date and time (`20261128.1405`), the app keeps the build number of the last What's New it showed, and a group dated after that build is new. A group with a date and no time counts as the end of that day, so a same-day group is shown as new rather than hidden (default, 2026-11-28).
- It opens once after every update, never on the first launch of a new install (the welcome tour opens then), and never in a hosted test launch. When several windows reopen at once only the first opens it. The build counts as seen once the page is on the screen, so a page left open by quitting does not come back, and one that something else kept from showing opens at the next launch. Settings › General › About and, on the Mac, Help › What's New in Graphite open it at any time (default, 2026-11-28). It always shows after an update (requested 2026-12-23): when links or files launched Graphite it opens once they are handled, over what they opened, and an update that brought no line for the device opens it with nothing marked New. From 2026-12-15 (HUNT-433) until then a launch with links or files left it to the next launch without them, and an update without a line for the device recorded its build silently.
- Each TestFlight upload adds its Fixed, Added and Changed lines to the file in a commit before the archive, the same lines as the build's What to Test note (default, 2026-11-28).

## 1. The release history

Issue: [#285](https://github.com/Graphite-Note/Graphite/issues/285)

- [x] The file's grammar, parsed in GraphiteCore into versions, dated groups and entries with kind and platforms; a malformed line is an error with its line number, not a silently dropped entry. Done 2026-11-28: `ReleaseHistory.read` in `Sources/GraphiteCore/ReleaseHistory.swift`; `ReleaseHistoryTests` (7) covers reading, moments and build numbers, narrowing to a device and every refusal with its line number.
- [x] The history back to the first TestFlight build (1.0 on 2026-10-20, then 1.0.1, 1.0.2 and 1.0.3), written from the commit history in words a tester understands. Done 2026-11-28: `Sources/GraphiteUI/Resources/ReleaseNotes.md`, 4 versions, 31 dated groups, about 240 lines; the days a version was raised carry the time of the change so each group belongs to one version. Dates and platform tags spot-checked against the commits.
- [x] A test that parses the bundled file and refuses an unknown kind or platform, dates out of order, or an empty group. Done 2026-11-28: `WhatsNewTests.testTheBundledReleaseNotesReadInFullAndListSomethingOnEveryDevice` reads the bundled file with the strict reader (it caught the same date under two versions while the history was written). `scripts/archive-for-testflight.sh` refuses to archive while the newest version in the file is not `MARKETING_VERSION`.
- [x] Docs/TestFlight.md: each upload adds its lines to the file before archiving. Done 2026-11-28: section What's New of Docs/TestFlight.md.

## 2. The What's New page

Issue: [#286](https://github.com/Graphite-Note/Graphite/issues/286)

- [x] A page grouped by version, newest first, each version's days with their Added, Changed and Fixed lines, scrolling through every version; the groups since the last update are marked as new. Done 2026-11-28: `WhatsNewPage` in `Sources/GraphiteUI/WhatsNew.swift`, version headers pinned while scrolling, each line's kind a coloured word. `WhatsNewTests.testThePageDrawsTheBundledHistoryWithGroupsMarkedNew`. Checked in an iPad simulator (iPad Pro 11-inch, iOS 27.2) in light and dark: an update from build 20261117.1236 marked 17 November and later as New and left 16 November unmarked.
- [x] It opens by itself once after an update, as the Decisions say, in one window only when several windows reopen. Done 2026-11-28: `AfterUpdateWhatsNew` with `WhatsNewAtLaunch.decide` (GraphiteCore); `WhatsNewScheduleTests` (6). Checked in the iPad simulator with a build numbered 20261128.1200: a new install showed the welcome tour and recorded the build without opening What's New, an update opened it, and the next launch opened nothing. Several windows reopening at once not checked.
- [x] Settings › General › About › What's New, and Help › What's New in Graphite on the Mac. Done 2026-11-28: both checked by hand in a separate copy of the Mac app (its own bundle ID) built from main acfb3379: the Settings button opens the page as a sheet over Settings, the Help item opens it in a window of its own. Settings' button is not tapped on the iPad.
- [x] Checked on the Mac and in an iPad simulator: the first launch after an update shows it, the next launch does not, a new install shows the welcome tour instead. Done 2026-11-28: the iPad simulator as in the item above; on the Mac, in the same copy numbered 20261128.1300, a new install showed the welcome tour and recorded the build, a launch as an update from 20261117.1236 opened the sheet with the newer groups marked New, Done closed it, and the next launch opened nothing. The check showed several uploads of one day under the same date heading; a group with a time now shows it (`ReleaseNoteGroup.dayAndTime`).
- [ ] It always shows after an update, as the Decisions say since 2026-12-23. Built 2026-12-23: `WhatsNewAtLaunch.decide`, `AfterUpdateWhatsNew` and `WhatsNewOpening`; `WhatsNewScheduleTests` (7) and `WhatsNewTests` (3). Checked 2026-12-23 in an iPad simulator (iOS 27.2): an update opened it with the newer groups marked New, the next launch of the same build opened nothing, and a new install showed the welcome tour. Open: an update launched by a link, and one that brings no line for the device, seen in the app.
