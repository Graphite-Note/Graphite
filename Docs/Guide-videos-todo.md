# Short how-to videos for the Graphite Guide: implementation TODO

Created: 2026-12-19.

Status: first two clips made (Lessons 1 and 2, iPad), nothing published. Five sections, one issue each: [#454](https://github.com/Graphite-Note/Graphite/issues/454), [#455](https://github.com/Graphite-Note/Graphite/issues/455), [#456](https://github.com/Graphite-Note/Graphite/issues/456), [#457](https://github.com/Graphite-Note/Graphite/issues/457), [#458](https://github.com/Graphite-Note/Graphite/issues/458).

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
- Changed 2026-12-22: each device has a guide of its own ([Docs/Guide-vault-todo.md](Guide-vault-todo.md) section 13), so a clip stands on the lesson's page, above the steps, and not in a device callout. A lesson says `⟦video: your-first-note⟧`, and `scripts/build-device-guides.py` puts the device's clip there once `Guide/videos.json` lists it. A clip that does not exist yet leaves nothing on the page.
- Decided 2026-12-22: the clip is its own small page in an `<iframe>`. Seen playing in the iPad simulator from a local server, 2026-12-23 with the frame's `aspect-ratio`, which Graphite now reads, so the clip keeps its shape in any column: with a height in points an empty band stood above it.
- Decided 2026-12-22, repeating the request ("no actual like someone speaking, just text"): the words are in the picture, one short line under the screen for each step, with a dot where each tap lands and a slow zoom to the button.
- Clips: MP4, H.264, `faststart`, no audio track, 30 frames a second, at most about 60 seconds and 2 MB each. Phone clips about 720 pixels wide, iPad and Mac clips about 1280. A poster picture (JPEG) per clip.

## 1. The videos' home on GitHub Pages

Issue: [#454](https://github.com/Graphite-Note/Graphite/issues/454)

- [ ] `Graphite-Note/GuideVideos`: a public repository with a README (what the clips are, how they are made, the licence of the recordings) and GitHub Pages turned on.
- [ ] Layout: `<topic>/<device>.mp4`, `<topic>/<device>.jpg` (its poster) and `<topic>/<device>.html` (the clip's page, section 3), device `ipad`, `iphone` or `mac`, and `videos.json` (every clip with its topic, device, length, size, and the Graphite commit it was recorded on).
- [ ] Checked: a clip plays from its Pages address in Graphite's web frame on the iPad and iPhone simulators and on the Mac, starts before it has fully downloaded (range requests), and the total stays far below Pages' limits.
- [ ] The repository's history stays small: the published branch holds only the current clips (replaced, not added to, when clips are recorded again).

## 2. Recording on the iPad, the iPhone and the Mac

Issue: [#455](https://github.com/Graphite-Note/Graphite/issues/455)

- [ ] `scripts/record-guide-videos.sh`: from `scripts/record-guide-gestures.sh`, keeps the simulator's recording (`simctl io recordVideo`) as an MP4 instead of a GIF, for the iPad and the iPhone, each scene a hosted test that plays its steps in Graphite's window on the guide vault, in a dedicated simulator in light appearance with keyboard clicks off.
- ~~A dot where each synthesized touch lands, drawn by the hosted test~~: drawn afterwards instead, by the script below, so the app needs no code for it.
- [ ] The words and the zooms, from the scene file: a step's `say` stands in a bar under the picture from that step on, and a tap with words brings the picture closer. The recorder notes when each step starts and where each touch lands, and `scripts/caption-guide-video.py` draws from both, called by `scripts/guide-videos.py make-clip --times`.
  Approved 2026-12-23 on two samples ("Yes, add the words"). Written 2026-12-23: the drawing, 203 lines of words for the 24 scenes, and the script's tests (11, passing). The recorder's part is not built yet, and no clip is recorded with it.
  The samples, made 2026-12-22 by hand: Lesson 1 on the iPad (19.8 seconds, 1.6 MB) and Lesson 2 on the iPad (20.4 seconds, 0.9 MB), every second of both looked at in a contact sheet. The drawing reads a recording's frames with their own times, since `simctl` writes decoding times that go wrong after a pause and ffmpeg then drops whole steps. Open: the Mac and the iPhone Duo.
- [ ] The Mac: recording a scene in a test copy of the Mac app (`com.graphite.study.repro`) with ScreenCaptureKit, which needs the Screen Recording permission once, or frames written from inside a hosted test (with the white reading view of HUNT-363 in mind). Clicks posted by the test do not move the real pointer, so the video draws one.
- [ ] Each clip cut to the scene, made silent, compressed to the targets above, a poster taken from it, every frame looked at in a contact sheet before it is published.
- [ ] Recording runs under the audio watch (`scripts/run-hosted-suite-silently.sh`) and never plays sound.

## 3. Showing the right video in a lesson

Issue: [#456](https://github.com/Graphite-Note/Graphite/issues/456)

- [ ] Decide how a callout shows its clip once the first clips exist: the clip's page in an `<iframe>` (the default above), or Graphite's own player for `<video src="https://…">`.
- [ ] The clip's page (`<topic>/<device>.html`): the clip with the system's controls and its poster, fitted to the frame, no script or request to any other site.
- [ ] In each lesson, each clip first in its device's callout (`iphone`, `ipad`, `mac`), with one line giving its length and saying the steps follow. The welcome video in the same three callouts in `Start here` and `Learn Graphite`. The lesson's text stays complete without it.
- [ ] A frame in a folded callout loads nothing until the callout is opened, so a lesson starts no web view and downloads no clip for the two other devices (checked on the iPad and iPhone simulators and on the Mac).
- [ ] Offline: the frame's "You're offline" and the lesson's text, checked in a simulator with the network off.
- [ ] Obsidian shows the same lessons with the clips, the device callouts drawn as its plain callouts (checked in Obsidian on the Mac).
- [ ] The guide pack pinned again with the lessons' embeds (`scripts/make-guide-vault.py --pack-revision`), together with the guide's own pins, and `GuideVaultTests` passing.

## 4. The first videos, one per lesson

Issue: [#457](https://github.com/Graphite-Note/Graphite/issues/457)

First the welcome video and Lessons 1 to 3 on all three devices (12 clips), to settle the look and the player, then the rest.

- [ ] Getting to know Graphite (about 60 seconds), for `Start here` and `Learn Graphite`: the file list, opening a note, the three views, the Guide. iPad, iPhone, Mac.
- [ ] Lesson 1, Finding your way around: the parts of the screen, opening a note, going back. iPad, iPhone, Mac.
- [ ] Lesson 2, Your first note: New Note, its name, writing, finding it again. iPad, iPhone, Mac.
- [ ] Lesson 3, Making text look good: the bar above the keyboard (Aa on the iPhone), the Format menu on the Mac, the three ways to see a note. iPad, iPhone, Mac.
- [ ] Lesson 4, Folders and files: a file's menu, a new folder, moving, Undo. iPad, iPhone (swipe), Mac.
- [ ] Lesson 5, Linking notes: `[[`, Link to Note, backlinks. iPad, iPhone, Mac.
- [ ] Lesson 6, Writing by hand: Draw, the tools, the lasso, back in the note. iPad, iPhone (finger). No Mac clip, since the Mac does not draw.
- [ ] Lesson 7, Notebooks and PDFs: a new notebook, importing a PDF, Write, highlighting. iPad, iPhone, and the Mac's markup row.
- [ ] Lesson 8, Photos and pictures: Attach, a picture's size. iPad, iPhone, Mac (from the photo library and Files, since simulators have no camera or scanner).
- [ ] Lesson 9, Finding anything: Search Notes, the Quick Switcher, the command palette. iPad, iPhone, Mac.
- [ ] Lesson 10, Tags and properties: a tag, the Tags panel, Add Property. iPad, iPhone, Mac.
- [ ] Lesson 11, Your own vault: Manage Vaults, a new vault, switching back to the Guide. iPad, iPhone, Mac.

## 5. Keeping the videos current

Issue: [#458](https://github.com/Graphite-Note/Graphite/issues/458)

- [ ] One command records every clip again from the current main, compares each with the published one frame by frame, and lists those that changed. Only changed clips are published again, under the same names, so every copy of the guide shows the newest.
- [ ] `videos.json` names the commit each clip was recorded on. A check lists the clips recorded before the last change to the files their scene touches, as candidates for recording again.
- [ ] A check that every video address in the guide vault names a clip and a clip's page that exist in `GuideVideos` (part of `scripts/check-add-on-packs.py` or a script of its own).
- [ ] Recording again is part of re-pinning the guide pack whenever a lesson's screens changed.
