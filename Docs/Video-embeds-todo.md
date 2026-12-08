# Video embeds: playing, downloading and full screen

Request (2026-12-07, with a photo of the Mac and a screenshot of the iPad, a note of generated lecture videos: one 34-minute video and the same video in 16 parts):

- "mac buffers when i click on play". The photo shows the spinning wait cursor over the poster: the window stopped answering.
- "on ipad i love the download option but download and play should be different and also remove download (not delete) should be an option."
- "vault can have a settings where videos are not downloaded by default and remove download all videos (not delete)".
- "also i want a "open in full screen" button for videos".

Today (main 65ecd7d3) a video only iCloud holds shows a cloud button and "In iCloud"; pressing it downloads the video and plays it at once (0a3a1c1f). A video on the device has no way back to iCloud, and neither platform has a button that opens a video full screen: the iPad's player has one only once it plays, and the Mac's SwiftUI `VideoPlayer` builds an `AVPlayerView` whose full-screen button is off by default.

Decisions:

- Download and Remove Download act on the file through iCloud (`NSFileCoordinator` read, `FileManager.evictUbiquitousItem`): the file stays in the vault and in iCloud; Remove Download never deletes. A vault that is not in iCloud shows neither.
- Play on a video only iCloud holds still downloads it first (AVFoundation cannot read a file iCloud has not downloaded), with the download's progress on the poster.
- ~~"Keep Videos in iCloud" is a setting of the vault, in `.obsidian/graphite-media.json` (Obsidian ignores it), so every device of the vault follows it. Which videos were downloaded by hand is remembered per device, as downloads are.~~ Replaced on 2026-12-08: a setting per device, not per vault, was requested (below).
- "Remove All Video Downloads" asks first, naming the number of videos and the space they take, and leaves a video that is playing.

Second request (2026-12-08, with a screenshot of the iPad, build 20261207.2228, showing `“2-video-full.mp4” can't be played in Graphite.` under a note's video, an H.264 1080p MP4 of 92 MB that the Mac plays): "the remove video downloads can be a toggle as it is often grayed out", then:

- "We should have a remove download for each video and a global setting per device, not per vault, to remove all downloads of all videos. So like offload the videos."
- "this should only work when the vault is in iCloud or some other service like Google Drive [...] make it not work when it's saved locally on the device."
- "do not delete them. Just offload them."
- A vault can hold tens of gigabytes of videos that need not be on the iPad or the laptop: a video is downloaded to watch, then offloaded by itself an hour or a day later, or by hand. "a button that keep downloaded, but that the user should specifically click on that button for that specific video, and then the other controls don't offload it", and "a red button that says offload even the ones you said that you wanted to keep downloaded".

Why it said "can't be played": the poster asked AVFoundation whether the file plays, and took "no" for a format the system cannot play. For a file a cloud keeps, "no" also comes when its contents here are not all readable: a version partly synced, or one being offloaded. The vault's `.obsidian/graphite-media.json` had `keepVideosInICloud` on, whose pass when the vault opens offloads every video not downloaded by hand, four at a time over minutes. The answer was kept for the file's date and size, which an offload does not change.

Decisions of 2026-12-08, which replace the vault setting above:

- **Offload**, the user's word, names what Remove Download did. It never deletes. It is offered, with Keep Downloaded and Settings' section, for a file a cloud keeps (`isUbiquitousItem`: iCloud Drive and providers such as Google Drive that report their files so). A vault kept only on the device has none of them. The embed says "iCloud" for iCloud Drive and "the cloud" for another provider.
- **Offload Watched Videos is the device's**, for every vault on it: Never, When Its Note Closes, After 1 Hour, After 1 Day, After 1 Week, counted from the last download or play on this device. A device that never chose takes When Its Note Closes from a vault whose old setting is on (the real vault), else Never. The vault file is only read from now on. A video downloaded without Graphite (iCloud by itself) counts from the pass that first sees it.
- **Keep Downloaded** is a switch of each video, chosen by hand. Download alone no longer keeps a video. Videos downloaded by hand before keep being kept (same device key).
- **Offload All Videos…** leaves the kept ones. The red **Offload All, Including Kept…** offloads them too and forgets that they were kept. Both ask first with the count, and both leave a video playing.
- The delay's pass runs when the vault is filled in, when the window comes to the front and every 15 minutes while it is in front.

## 1. The Mac stops answering when Play is clicked

Issue: [#359](https://github.com/Graphite-Note/Graphite/issues/359)

- [x] Find what holds the main thread when a video embed's Play is clicked on the Mac, in a note of 17 videos like the photo's, and fix it. Done 2026-12-07: not the download (the videos were on the Mac). With a video playing, a change of the note around it (the callout of 16 parts unfolded) made the window ask for constraint pass after pass until AppKit threw ("more Update Constraints in Window passes than there are views in the window", caught with lldb at `_crashOnException` in layout): the spinning cursor, then the quit TestFlight's build 20261202.0239 reported on 2026-12-03. SwiftUI's `VideoPlayer` put AVKit's `AVPlayerView` under SwiftUI's Auto Layout bridge; the Mac now hosts it sized by its frame in a view of its own (`SystemVideoPlayer`, `SystemVideoPlayerHostView` in EmbeddedVideoSystemPlayer.swift).
- [ ] A test that fails before the fix. `EmbeddedVideoLayoutLoopMacTests` unfolds and folds a callout beside a playing video and pins the fix's shape (AVKit's view frame-sized in its host, no constraints but its frame's), but a test window does not loop with the old player either, so it does not fail before the fix.
- [x] Checked in a separate Debug copy of the Mac app with a generated note of the same shape. Done 2026-12-07: a note of 14,000 generated words, 17 generated clips and a folded callout of 16 parts; before the fix unfolding the callout while a video played threw in layout, after it the same steps keep the app answering and show the 16 parts.

## 2. Download apart from Play, and Remove Download

Issue: [#360](https://github.com/Graphite-Note/Graphite/issues/360)

- [x] A video only iCloud holds shows Play in the middle and a Download button of its own in its bar; Download brings the file down without playing it, with its progress. Done 2026-12-07 (`EmbeddedMediaPlayer` in EmbeddedVideoPlayer.swift): the bar has the name, the state, Download, Open in Full Screen and a menu. Checked in the Mac copy with a vault in iCloud Drive and an evicted clip: "In iCloud" and Download, then "Downloading from iCloud…", then the poster and the length, not playing. iCloud took 35 to 165 s to download a 4.5 MB clip, and its coordinated read returned up to 90 s after the file was here.
- [x] A downloaded video in an iCloud vault offers Remove Download, which gives the file back to iCloud without deleting it; the poster says "In iCloud" again. Done 2026-12-07: `evictUbiquitousItem`, on a queue of its own as iCloud answers in one to three minutes; "Removing download…" until it answers, "iCloud is still syncing it" when it refuses (a file just downloaded or not yet uploaded). Checked in the Mac copy: the file left in about 35 s, the bar said "In iCloud" with Download again once iCloud answered, and the file stayed in the folder. A file presenter that watched the file to answer sooner made iCloud refuse every time, so nothing watches it.
- [ ] The same on the iPad, the iPhone and the Mac, with the right-click and long-press menu of the video offering both. Checked: the Mac's "•••" menu offers Download or Remove Download beside Play and Open in Full Screen; an iPad simulator's "•••" menu offers Play and Open in Full Screen for a vault outside iCloud, which has neither. Not checked: Download and Remove Download on an iPad or iPhone (no iCloud in a simulator), the iPhone at all, the long-press and right-click menus.
- [x] Tests, and a check with a real iCloud file downloaded and removed again. Done 2026-12-07: `VideoDownloadsTests` (3: no downloads outside iCloud; a video downloaded by hand kept and one played from iCloud given back only while the vault keeps its videos there; a forgotten vault's list forgotten); the real iCloud file is the Mac copy's check above, done three times.

- [ ] A video a cloud keeps whose contents here cannot be read is not called "can't be played": its poster says "In iCloud" (or "In the cloud") with Play and Download, Play reads it through the cloud and plays it, and only a file still unreadable after that says "can't be played". An offloaded video's poster is read again. Built 2026-12-08 (`EmbeddedVideoPoster.availability`, `EmbeddedVideoPosters.forget`) `VideoDownloadsTests.testAVideoInACloudThatCannotBeReadIsDownloadedToPlayRatherThanCalledUnplayable`. Not checked: the physical iPad with `2-video-full.mp4`.

## 3. Open in Full Screen

Issue: [#361](https://github.com/Graphite-Note/Graphite/issues/361)

- [ ] A full-screen button in the video's bar, before and while it plays: on the iPad and the iPhone the system player full screen, on the Mac a full-screen window of its own, which closes back to the note. Built 2026-12-07 (`VideoFullScreen`). Checked: on an iPad simulator the button opens the system player full screen, playing, and closing it leaves the video playing in the note (presented over the note: presented in its place, the note's own player paused the shared player); in the Mac copy a window of the screen's size plays the video with AVKit's controls. Not checked: the iPhone, and the Mac window entering a full-screen Space (the copy ran in the background).
- [x] The Mac's inline player shows AVKit's full-screen button. Done 2026-12-07: `showsFullScreenToggleButton`; `EmbeddedVideoLayoutLoopMacTests` checks it.
- [ ] Tests, and a check on an iPad simulator and in the Mac copy.

## 4. Keep Videos in iCloud, and Remove All Video Downloads

Issue: [#362](https://github.com/Graphite-Note/Graphite/issues/362)

- [x] ~~Settings › Files and Links › Videos, for an iCloud vault: a "Keep Videos in iCloud" toggle stored in `.obsidian/graphite-media.json`. On, a video played from iCloud has its download removed again once its player is let go (the note closed or the video gone from it), and downloads iCloud made by itself are removed when the vault opens. A video downloaded with Download stays. Built 2026-12-07 (`MediaSettings`, `VideoDownloads`, `VideoDownloadsSettingsSection`). Checked in the Mac copy: the section shows for a vault in iCloud Drive and the toggle writes `{"keepVideosInICloud": true}`. Not checked in an app: a played video given back when its note closes, and the pass when the vault opens.~~ Replaced on 2026-12-08 by the device setting below (requested: "per device, not per vault").
- [x] ~~"Remove All Video Downloads…" on the same page: asks with the count and size, then gives every downloaded video of the vault back to iCloud, except one playing. Built 2026-12-07, four videos at a time. Checked in the Mac copy: "1 · 4.7 MB", the question "Remove the downloads of 1 video (4.7 MB) from this device?", the clip evicted and still in the folder, then "None on this device". Not checked: that a playing video keeps its download.~~ Replaced on 2026-12-08 by Offload All Videos and the red Offload All, Including Kept, below.
- [ ] Settings › Files and Links › Videos on This Device, for a vault in a cloud: Offload Watched Videos (Never, When Its Note Closes, After 1 Hour, After 1 Day, After 1 Week), kept in the device's defaults for every vault, and carried over once from a vault whose `keepVideosInICloud` is on. Built 2026-12-08 (`VideoOffloadDelay`, `VideoDownloadRecords`, `VideoDownloadsSettingsSection`) `VideoDownloadsTests.testTheOffloadDelayIsTheDevicesAndIsCarriedOverOnceFromAVaultThatKeptItsVideosInICloud`.
- [ ] The delay's pass offloads the downloaded videos last downloaded or played at least the delay ago, never a kept or playing one, when the vault is filled in, when the window comes to the front and every 15 minutes in front. Built 2026-12-08 (`VideoOffloadPolicy`, `VideoDownloads.offloadDueVideos`, `startVideoOffloadPasses`) `VideoOffloadPolicyTests` (3), `VideoDownloadsTests.testAVaultKeptOnlyOnThisDeviceHasNothingToOffload`. Not checked with a real cloud: the pass offloading a video after an hour.
- [ ] Keep Downloaded, a switch in each video's menu: on, the video is downloaded and only its own Offload or the red button offloads it. A pin in its bar shows it. Built 2026-12-08 `VideoDownloadsTests.testKeepDownloadedIsChosenByHandAndOffloadingByHandLetsItGo`.
- [ ] Offload All Videos… (kept videos stay) and the red Offload All, Including Kept…, each asking with the count. Built 2026-12-08 (`VideoDownloads.offloadAll(includingKept:)`).
- [ ] Checked in an iPad simulator and the Mac copy, with a vault in iCloud Drive for the offloading.
