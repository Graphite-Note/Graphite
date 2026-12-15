# Responsiveness recorder: TODO

Created: 2026-12-15.

Status: built and pushed 2026-12-15, off until turned on per device; open: the suspended-process rule, the ongoing-hang line, the report on real devices; section 3 waits for a TestFlight build and, on the iPad, for the owner's go-ahead. Issues: [#428](https://github.com/Graphite-Note/Graphite/issues/428) (section 1), [#429](https://github.com/Graphite-Note/Graphite/issues/429) (section 2), [#430](https://github.com/Graphite-Note/Graphite/issues/430) (section 3).

## Request

The owner, 2026-12-15: "pdf freeze briefly quite often, you can add something that would record that on my laptop and ipad, something that would record any freezing, slowness, etc. I know it have some overhead, but it's fine because it's on my laptop and iPad. On my iPad, I'll tell you when you can add it, but build it first and we can discuss that. [...] we need to have something that would store that information and like monitor it."

## Decisions

- A nested run loop in a mode of its own (a sheet's opening animation, seen at launch in the Mac copy) counts as busy: the app handles no input meanwhile.

- Graphite already writes `MainThreadStall` records, but only after the main thread has not answered for 2 seconds (`MainThreadWatchdog`), and the iPad's PDF health monitor records a PDF that takes no touches. A brief freeze of a few hundred milliseconds left no trace. The recorder watches every pass of the main run loop instead.
- It is off by default and costs nothing while off: nothing is created, observed or scheduled. It is turned on per device with the link `graphite://responsiveness?record=on` (`open` on the Mac, `xcrun devicectl device process launch --payload-url` for the iPad) and stays on across launches (preference `GraphiteRecordsResponsiveness`) until `?record=off`. It does not run in the hosted tests or under a debugger, like the watchdog.
- Records are JSON Lines in `Library/Diagnostics/Responsiveness`, one file per day (UTC), outside the vault and never synced, kept 14 days and at most 64 MB, so they never push out the other diagnostic records.
- Function names: TestFlight binaries are stripped, so Graphite's own frames are named from the build's dSYM. `scripts/archive-for-testflight.sh` keeps each upload's dSYMs in Xcode's archives folder, where Spotlight finds them by UUID; system frames are named from the Mac itself or from the iPad's symbols in `~/Library/Developer/Xcode/iOS DeviceSupport`.

## 1. The recorder in the app (Mac and iPad)

Issue: [#428](https://github.com/Graphite-Note/Graphite/issues/428)

- [x] Every pass of the main run loop busy for 50 ms or more is counted per minute in five ranges (50–100, 100–250, 250–500, 500–1,000 ms and over a second), with the run loop's mode (scrolling, a menu, the default) and what Graphite was showing. Done 2026-12-15: `ResponsivenessMinute`; `ResponsivenessMeasuresTests` (ranges, a minute's counts and line), `ResponsivenessRecorderTests` (the held pass counted in its minute); seen in a separate Debug copy of the Mac app (two passes counted at launch).
- [x] A pass of 250 ms or more is written as a `hang` line: when, how long, where the main thread was every 20 ms from 50 ms on (stacks grouped with their counts), how much of it the main thread ran and how much it waited, every thread's stack once when the main thread waits, the memory footprint, the thermal state and Low Power Mode, and `DiagnosticContext` (the document, the window, the last events). Done 2026-12-15: `ResponsivenessRecorder`, `ResponsivenessLines`, `ThreadStacks` (shared with the watchdog); `ResponsivenessRecorderTests` (a main thread waiting 400 ms on a semaphore: `waiting` samples, stacks in the kernel, every thread); in the Mac copy the launch was written as a 755 ms hang with 35 samples (24 running, 11 waiting), 20 stacks and 19 threads.
- [ ] A hang still going after 3 seconds writes what it has (`isOngoing`). Built, not tested.
- [ ] A time the process did not run (suspended in the background, App Nap) is not taken for a freeze.
- [x] Help › Mark a Freeze (⌃⌥⌘M), shown only while recording, and the link `graphite://responsiveness?mark` write a `mark` line with the passes of the last 30 seconds, for slowness the run loop does not show (a gesture that stops, pages drawn late). Done 2026-12-15: `ResponsivenessCommands`, `ResponsivenessLink`; `ResponsivenessLinkTests` (mark by link), `ResponsivenessRecorderTests` (the mark lists the held pass); in the Mac copy Help listed Mark a Freeze and choosing it wrote the mark. Not checked in the iPad's menu bar.
- [x] The link turns recording on and off at once, without a relaunch. Done 2026-12-15: `ResponsivenessLinkTests` (on starts and keeps the preference, off stops, a later start stays off).
- [x] Tests: the run loop passes are measured and grouped (pure logic), a held main thread leaves a hang line with its stacks, marks and the link, the file's rotation and limits, and `DiagnosticRecords` leaves the folder alone when it removes old records. Done 2026-12-15: `ResponsivenessMeasuresTests` (7), `ResponsivenessRecorderTests` (2), `ResponsivenessLinkTests` (2).

## 2. Reading the records

Issue: [#429](https://github.com/Graphite-Note/Graphite/issues/429)

- [ ] `scripts/responsiveness-report.py` copies the records from the Mac's container and from the iPad (`devicectl device copy from`), names the frames, and writes a Markdown report: freezes per day and per document, the longest freezes with their heaviest stacks, the functions most of the frozen time was spent in, and the marks with what came before them. Written 2026-12-15 and run with `--input` on the Mac copy's records: it named Graphite's own frames (a Debug build on disk) and the Mac's system frames (loaded into the script's process and named with `atos -p`, as `atos -o` cannot read the shared cache). `--mac` and `--ipad`, and a TestFlight build's dSYM, not run yet.
- [ ] `scripts/archive-for-testflight.sh` keeps each build's dSYMs (the ten newest per platform, in `~/Library/Developer/Xcode/Archives/Graphite dSYMs`). Written 2026-12-15; not run until the next upload. The dSYM of the Mac build installed on 2026-12-15 (20261215.1454) was not kept, so its own frames stay unnamed.

## 3. On the devices

Issue: [#430](https://github.com/Graphite-Note/Graphite/issues/430)

- [ ] Turned on on the owner's Mac once a TestFlight build has the recorder.
- [ ] Turned on on the owner's iPad, when the owner says so.
- [ ] A first report read, and the cause of the PDF's brief freezes found or narrowed down.
