# Short how-to videos for the Graphite Guide: implementation TODO

Created: 2026-12-19.

Status 2026-12-23: the recording, the clips' pages, the checks and the scenes are built, and the clips for the iPhone and the iPad are recorded (24, 12 for each). They are published at <https://graphite-note.github.io/GuideVideos/>, from the repository [Graphite-Note/GuideVideos](https://github.com/Graphite-Note/GuideVideos). No lesson shows a clip yet, and there is no clip for the Mac. Five sections, one issue each: [#454](https://github.com/Graphite-Note/Graphite/issues/454), [#455](https://github.com/Graphite-Note/Graphite/issues/455), [#456](https://github.com/Graphite-Note/Graphite/issues/456), [#457](https://github.com/Graphite-Note/Graphite/issues/457), [#458](https://github.com/Graphite-Note/Graphite/issues/458).

## Request

Request of 2026-12-19: short videos for the Graphite Guide, each showing one small thing, from a first "getting to know the app" video to how to format, how the syntax works, where to tap and click. Every video has an iPad, an iPhone and a Mac version, so a reader watches the one for their device. The videos are streamed, never saved into the guide vault or its download. Hosting: "GitHub Pages", and on a custom domain: "You can put them just on GitHub." Scope: "along side the guide vault chat plan it so the on boarding is easy", so the videos follow the beginner lessons of `Guide/Graphite Guide/1 Learn Graphite` ([Docs/Guide-vault-todo.md](Guide-vault-todo.md) section 9).

## What Graphite shows today (main 5aead7b4)

- `![title](https://youtu.be/…)` on a line of its own: a card with the video's thumbnail (`WebVideoCard`). A tap opens the YouTube app or the browser, nothing plays in the note, and the card asks YouTube for its title and thumbnail as soon as it is shown.
- `<iframe src="https://…"></iframe>` on lines of its own: the page in a frame (`WebFrameSyntax`, `WebFramePage`), a web view with its own website data store, media inline, playing only after a tap, "You're offline" without a connection. Obsidian shows the same tag.
- `![[clip.mp4]]`, a video file of the vault: the system player (`EmbeddedMediaPlayer`).
- Not shown as a video: an HTML `<video>` tag, and `![](https://…/clip.mp4)`, which `NotePictureEmbeds.isVideo` treats as a web picture because it is not a vault file.

## Decisions

- Decided 2026-12-19: the videos live in a new public repository, `Graphite-Note/GuideVideos`, published with GitHub Pages at GitHub's own address, `https://graphite-note.github.io/GuideVideos/`, with no custom domain. Pages is free for a public repository, has no ads and no cookies, serves `video/mp4` with range requests from GitHub's CDN, and allows a 1 GB site and a soft 100 GB a month. Keeping the clips out of the Graphite repository keeps its history small, since every recording again would otherwise stay in it for good. If the clips ever move, the guide's addresses are rewritten by a script and the pack is pinned again.
- Not chosen: YouTube (ads can be shown on any video, viewers are tracked, other videos are suggested at the end, Graphite's card leaves the app), Git LFS (10 GiB of storage and of downloads a month, not served by Pages), release assets (sent as downloads, streaming untested), Cloudflare Stream and Bunny Stream (paid accounts for clips this small), HLS (adaptive streaming is more than clips under a minute need).
- Decided 2026-12-19: silent videos, with no voice and no sound track. The lesson's text beside the video gives the same steps, so a reader without a connection, or with VoiceOver, misses nothing, and nothing needs translating or re-recording per language. Nothing plays sound on the development Mac while recording or checking.
- Decided 2026-12-19: the light appearance only, one clip per topic and device.
- Decided 2026-12-19, with the guide's lessons ([Docs/Guide-vault-todo.md](Guide-vault-todo.md) section 10): each lesson's device steps are callouts of type `iphone`, `ipad` and `mac`, in that order, and Graphite opens the one for the device in hand and folds the others. Each clip goes inside its own device's callout, so the guide itself chooses the device, and no page has to guess it.
- Decided 2026-12-23: a callout shows its clip in an `<iframe>` with the clip's own small page on GitHub Pages, which Graphite and Obsidian already show. Graphite's own player for `<video src="https://…">` is not needed: a folded callout's frame loads nothing, and the page has the system's controls.
- Decided 2026-12-23: the recordings, their posters and their pages are under CC BY 4.0. MIT was the other choice: it is written for software.
- Clips: MP4, H.264, `faststart`, no audio track, 30 frames a second, at most about 60 seconds and 2 MB each. Phone clips about 720 pixels wide, iPad and Mac clips about 1280. A poster picture (JPEG) per clip.

## 1. The videos' home on GitHub Pages

Issue: [#454](https://github.com/Graphite-Note/Graphite/issues/454)

- [x] `Graphite-Note/GuideVideos`: a public repository with a README (what the clips are, how they are made, the licence of the recordings) and GitHub Pages turned on. Done 2026-12-23: the repository, with the README, the licence (CC BY 4.0) and Pages from its `main` branch, over HTTPS alone.
- [x] Layout: `<topic>/<device>.mp4`, `<topic>/<device>.jpg` (its poster) and `<topic>/<device>.html` (the clip's page, section 3), device `ipad`, `iphone` or `mac`, and `videos.json` (every clip with its topic, device, length, size, and the Graphite commit it was recorded on). Done 2026-12-23: `scripts/guide-videos.py` writes this layout, tested by `scripts/test-guide-videos.py`, and the 24 clips are published in it: all 75 files read back from Pages are the recorded ones, byte for byte.
- [ ] Checked: a clip plays from its Pages address in Graphite's web frame on the iPad and iPhone simulators and on the Mac, starts before it has fully downloaded (range requests), and the total stays far below Pages' limits. Built 2026-12-23: every clip has its index before its pictures (`faststart`, checked by `guide-videos.py check --site`), and the 24 clips are 30 MB together. Pages answers a request for a part of a clip with that part (206, `video/mp4`). Missing: playing a clip from Pages in Graphite's web frame.
- [ ] The repository's history stays small: the published branch holds only the current clips (replaced, not added to, when clips are recorded again). 2026-12-23: one commit, 30 MB. Missing: how the next recordings replace it.

## 2. Recording on the iPad, the iPhone and the Mac

Issue: [#455](https://github.com/Graphite-Note/Graphite/issues/455)

- [x] `scripts/record-guide-videos.sh`: from `scripts/record-guide-gestures.sh`, keeps the simulator's recording (`simctl io recordVideo`) as an MP4 instead of a GIF, for the iPad and the iPhone, each scene a hosted test that plays its steps in Graphite's window on the guide vault, in a dedicated simulator in light appearance with keyboard clicks off. Done 2026-12-23: a scene is a file in `Guide/Videos` that names the lesson, the source files it shows and the steps for each device, and `GuideVideosHostedTests` plays it on a copy of the guide vault, in light appearance, with keyboard clicks off, on the simulator the script is given; without the script's variable the test does nothing. Checked with all 12 scenes on an iPad (landscape) and an iPhone simulator (iOS 27.2).
- [x] A dot where each synthesized touch lands, drawn by the hosted test (the simulator's recording shows no fingers). Pencil strokes show as they are. Done 2026-12-23: `GuideVideoTouches` draws a pale ring where the finger is about to land and a full dot while it is down, over sheets, menus, the keyboard and the iPhone's Format panel. Seen in the contact sheets of all clips.
- [ ] The Mac: recording a scene in a test copy of the Mac app (`com.graphite.study.repro`) with ScreenCaptureKit, which needs the Screen Recording permission once, or frames written from inside a hosted test (with the white reading view of HUNT-363 in mind). Clicks posted by the test do not move the real pointer, so the video draws one. Not built, looked at 2026-12-23: ScreenCaptureKit needs the Screen Recording permission, and menus and clicks need the app in front of the person's windows, so no Mac clip was recorded. Missing: a time when the Mac is free, or a second account, and the permission.
- [x] Each clip cut to the scene, made silent, compressed to the targets above, a poster taken from it, every frame looked at in a contact sheet before it is published. Done 2026-12-23: `scripts/guide-videos.py make-clip` cuts the start, holds the last picture for two seconds, writes H.264 at 30 pictures a second without a sound track, lowers the quality until the clip fits 2 MB, refuses more than 60 seconds or an iPad held upright, and writes the poster and a contact sheet with a picture for each second. `scripts/test-guide-videos.py` covers it, and every clip's contact sheet was looked at; clips that did not show their lesson were recorded again.
- [x] Recording runs under the audio watch (`scripts/run-hosted-suite-silently.sh`) and never plays sound. Done 2026-12-23: the script runs the test through `scripts/run-hosted-suite-silently.sh`, whose watch is unchanged. It stopped two runs while the Mac's own Phone app rang; the recordings made no sound.

## 3. Showing the right video in a lesson

Issue: [#456](https://github.com/Graphite-Note/Graphite/issues/456)

- [x] Decide how a callout shows its clip once the first clips exist: the clip's page in an `<iframe>` (the default above), or Graphite's own player for `<video src="https://…">`. Done 2026-12-23: the clip's page in an `<iframe>`, see Decisions.
- [x] The clip's page (`<topic>/<device>.html`): the clip with the system's controls and its poster, fitted to the frame, no script or request to any other site. Done 2026-12-23: written by `scripts/guide-videos.py`, with a content policy that allows the page's own clip and poster alone; `scripts/test-guide-videos.py` checks its text. Seen in Safari on the iPhone and the iPad simulator from a local server: the poster fitted to the page with the play button, and nothing asked for but the page and its poster (Safari itself asks for an icon).
- [ ] In each lesson, each clip first in its device's callout (`iphone`, `ipad`, `mac`), with one line giving its length and saying the steps follow. The welcome video in the same three callouts in `Start here` and `Learn Graphite`. The lesson's text stays complete without it. Built 2026-12-23: `scripts/guide-videos.py embeds` writes a patch that puts each clip first in its device's callout, or adds a callout where a note has none, with the line giving its length. The patch applies to the guide as it is. The clips' addresses exist since 2026-12-23. Missing: applying it once the guide's new pages are in, with the clips that show the old pages recorded again, and the Mac's clips.
- [x] A frame in a folded callout loads nothing until the callout is opened, so a lesson starts no web view and downloads no clip for the two other devices (checked on the iPad and iPhone simulators and on the Mac). Done 2026-12-23: a folded callout builds no body, so its frame makes no web view and asks for nothing, and opening it loads the page. `WebFrameInFoldedCalloutHostedTests` (2 tests, reading view and Live Preview, on an iPad and an iPhone simulator, iOS 27.2) and `WebFrameInFoldedCalloutTests` (2, on the Mac) pass, with pages of a server in the test
- [ ] Offline: the frame's "You're offline" and the lesson's text, checked in a simulator with the network off. Looked at 2026-12-23: the frame says "You're offline" for the errors of a missing connection (`WebFrameWebViews`). Missing: the check with the network off, which a simulator shares with the Mac.
- [ ] Obsidian shows the same lessons with the clips, the device callouts drawn as its plain callouts (checked in Obsidian on the Mac).
- [ ] The guide pack pinned again with the lessons' embeds (`scripts/make-guide-vault.py --pack-revision`), together with the guide's own pins, and `GuideVaultTests` passing.

## 4. The first videos, one per lesson

Issue: [#457](https://github.com/Graphite-Note/Graphite/issues/457)

First the welcome video and Lessons 1 to 3 on all three devices (12 clips), to settle the look and the player, then the rest.

- [ ] Getting to know Graphite (about 60 seconds), for `Start here` and `Learn Graphite`: the file list, opening a note, the three views, the Guide. iPad, iPhone, Mac. Built 2026-12-23: the iPad's and the iPhone's clips, their contact sheets looked at. Missing: the Mac's.
- [ ] Lesson 1, Finding your way around: the parts of the screen, opening a note, going back. iPad, iPhone, Mac. Built 2026-12-23: the iPad's and the iPhone's clips, their contact sheets looked at. Missing: the Mac's.
- [ ] Lesson 2, Your first note: New Note, its name, writing, finding it again. iPad, iPhone, Mac. Built 2026-12-23: the iPad's and the iPhone's clips, their contact sheets looked at. Missing: the Mac's.
- [ ] Lesson 3, Making text look good: the bar above the keyboard (Aa on the iPhone), the Format menu on the Mac, the three ways to see a note. iPad, iPhone, Mac. Built 2026-12-23: the iPad's and the iPhone's clips, their contact sheets looked at. Missing: the Mac's.
- [ ] Lesson 4, Folders and files: a file's menu, a new folder, moving, Undo. iPad, iPhone (swipe), Mac. Built 2026-12-23: the iPad's and the iPhone's clips, their contact sheets looked at. Missing: the Mac's.
- [ ] Lesson 5, Linking notes: `[[`, Link to Note, backlinks. iPad, iPhone, Mac. Built 2026-12-23: the iPad's and the iPhone's clips, their contact sheets looked at. Missing: the Mac's.
- [ ] Lesson 6, Writing by hand: Draw, the tools, the lasso, back in the note. iPad, iPhone (finger). No Mac clip, since the Mac does not draw. Built 2026-12-23: the iPad's and the iPhone's clips, their contact sheets looked at. Missing: the lasso.
- [ ] Lesson 7, Notebooks and PDFs: a new notebook, importing a PDF, Write, highlighting. iPad, iPhone, and the Mac's markup row. Built 2026-12-23: the iPad's and the iPhone's clips, their contact sheets looked at. Missing: importing a PDF (the Files picker is another process, which a hosted test cannot tap), highlighting, the Mac's.
- [ ] Lesson 8, Photos and pictures: Attach, a picture's size. iPad, iPhone, Mac (from the photo library and Files, since simulators have no camera or scanner). Built 2026-12-23: the iPad's and the iPhone's clips, their contact sheets looked at. Missing: choosing a photo or a file (the pickers are another process): the clips show the Attach menu and a picture's size; the Mac's.
- [ ] Lesson 9, Finding anything: Search Notes, the Quick Switcher, the command palette. iPad, iPhone, Mac. Built 2026-12-23: the iPad's and the iPhone's clips, their contact sheets looked at. Missing: the command palette, the Mac's.
- [ ] Lesson 10, Tags and properties: a tag, the Tags panel, Add Property. iPad, iPhone, Mac. Built 2026-12-23: the iPad's and the iPhone's clips, their contact sheets looked at. Missing: the Mac's.
- [ ] Lesson 11, Your own vault: Manage Vaults, a new vault, switching back to the Guide. iPad, iPhone, Mac. Built 2026-12-23: the iPad's and the iPhone's clips, their contact sheets looked at. Missing: switching back to the Guide, the Mac's.

## 5. Keeping the videos current

Issue: [#458](https://github.com/Graphite-Note/Graphite/issues/458)

- [x] One command records every clip again from the current main, compares each with the published one frame by frame, and lists those that changed. Only changed clips are published again, under the same names, so every copy of the guide shows the newest. Done 2026-12-23: `scripts/record-guide-videos.sh` without topics records every scene of a device; `make-clip` compares the new recording with the clip there, four pictures a second, keeps the old clip when they differ only in pictures caught in a movement, and says new, changed or kept. Two pairs of real recordings of an unchanged scene are found the same and two of a changed scene are not; `scripts/test-guide-videos.py` covers both.
- [x] `videos.json` names the commit each clip was recorded on. A check lists the clips recorded before the last change to the files their scene touches, as candidates for recording again. Done 2026-12-23: `scripts/guide-videos.py stale --site` lists them from the source files each scene names and Git's history, tested by `scripts/test-guide-videos.py`.
- [x] A check that every video address in the guide vault names a clip and a clip's page that exist in `GuideVideos` (part of `scripts/check-add-on-packs.py` or a script of its own). Done 2026-12-23: `scripts/guide-videos.py check --site`, a script of its own, tested by `scripts/test-guide-videos.py`. Without `--site` it checks the scenes alone: that their notes and source files exist.
- [ ] Recording again is part of re-pinning the guide pack whenever a lesson's screens changed.
