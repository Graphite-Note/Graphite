# Save All Images to Photos: a note's embedded images into the photo library: TODO

Created: 2026-12-17.

Status (2026-12-18): sections 1 and 4 are built, tested and checked in the iPhone and iPad simulators. Section 2 is checked in the simulators except a picture iCloud has not downloaded and the note's More menu on the Mac by hand. Section 3 is for later. Issues: [#433](https://github.com/Graphite-Note/Graphite/issues/433), [#434](https://github.com/Graphite-Note/Graphite/issues/434), [#435](https://github.com/Graphite-Note/Graphite/issues/435) and [#436](https://github.com/Graphite-Note/Graphite/issues/436).

## Request

Asked 2026-12-17: "Can you add in the sub menu a feature that's save all to save all images that are embedded to camera roll".

Asked 2026-12-18: "make sure when the image is saved it is saved with its date etc (the metadata)". Section 4.

## What exists (2026-12-17, main 20a11736)

- A note's More menu has a File submenu (`NoteFileMenu`): Copy Link, Show in Files, Export to PDF…, Print…, Save as Template, Present, File Recovery…, Rename…, Move to…, Delete.
- A picture's own menu (`EmbeddedImageView`, `ReadingImageActions.blockMenuItems`) has Copy Image; the share sheet of a lasso's area has Save Image. Nothing adds a picture to the photo library directly, and nothing acts on all of a note's pictures at once.
- The picture viewer already finds a note's pictures in reading order (`NotePictureEmbeds.pictures(inNoteText:)`, Core) and resolves each embed as the note does (`WorkspaceModel.resolveLink`).
- `App/Info.plist` carries `NSPhotoLibraryAddUsageDescription` (`SEC-01`); the Mac's sandbox has no photo-library entitlement.

## Decisions (defaults, 2026-12-17)

1. **Where.** More › File › Save All Images to Photos, after Export to PDF and Print, on the iPhone and the iPad. The Mac does not offer it: its sandbox has no photo-library entitlement (`SEC-01`), and "camera roll" is the phone's.
2. **Which images.** Every picture embed of the note's own text, `![[…]]` and `![…](…)`, in reading order, as the picture viewer finds them: frontmatter covers, tables, callouts and sentences included; code, `%%` comments and web addresses left out. Each file once, where the note first embeds it. Embedded notes' pictures are not included. Graphite's PNG drawings are pictures and go; SVG files do not, as the photo library takes no SVG; an embed that names no file is counted, not an error.
3. **The bytes.** Each picture goes with its file's own bytes and name (the library keeps the name as the original's), not a rendering: a JPEG stays a JPEG, a HEIC a HEIC. A file larger than 256 MiB (`PhotoLibraryPictures.maximumPictureBytes`) is not read.
4. **Access.** Add-only access (`PHAccessLevel.addOnly`), which lets Graphite add without seeing the library, asked at the first save and only when the note has an image to add; never at launch.
5. **What the person is told.** A banner while saving and after ("Saved 3 images to Photos.", with what was left out); an alert naming the images that could not be read or that Photos did not take; an alert on refused or restricted access saying where to allow it. One picture's failure leaves the others added.
6. **The vault is only read.** No file is written, moved or renamed.
7. **Date and place (2026-12-18).** A picture keeps the date and place its bytes record: Photos reads them itself from the bytes Graphite hands over unchanged (Exif's original or digitized time, TIFF's date, GPS), with the time zone the camera wrote. A picture that records no date, as a Graphite drawing or a screenshot, is filed under its file's date, the earlier of the file's creation and its last change (a copied file is often created after it was last changed), instead of the moment of saving. A date set by Graphite would win over the one the bytes record, so Graphite sets one only when the bytes record none.

## 1. Save All Images to Photos in the File submenu

Issue: [#433](https://github.com/Graphite-Note/Graphite/issues/433)

- [x] The command in More › File on the iPhone and the iPad, absent on the Mac. Done 2026-12-18: on the iPhone in the phone's own menu (`PhoneNoteMenuCommands.saveImagesToPhotos`, its File submenu `fileCommandsMenu`), elsewhere in `NoteFileMenu.saveImagesToPhotos`, given by `MarkdownPane`; both only where `WorkspaceModel.savesImagesToPhotoLibrary` (a `PhotoLibrary` in `ProcessServices`, `livePhotoLibrary()` on iOS, nil on the Mac). Seen in the iPhone 17 Pro simulator (More › File, after Print) and the iPad Pro 11-inch (M5) simulator (More › File, after Print), iOS 27.2. The Mac: `WorkspacePhotoLibraryTests.testTheMacHasNoPhotoLibraryAndAWorkspaceWithoutOneOffersNoSave` (the Mac's live services have no library, and a workspace without one offers no save). The Mac app's menu itself is item 4 of section 2.
- [x] Which images go (decision 2). Done 2026-12-18: `PhotoLibraryPictures.selection(fromResolvedEmbeds:)` (Core), from `NotePictureEmbeds.pictures(inNoteText:)` read off the main actor and `resolveLink`. Tests: `PhotoLibraryPicturesTests`. In the iPhone and iPad simulators a note embedding a JPEG, a PNG drawing, an SVG, the JPEG a second time and a missing picture added the JPEG and the PNG once each (read from the simulator's Photos.sqlite).
- [x] Access and adding (decisions 3 and 4). Done 2026-12-18: `PhotoLibrary` (protocol, GraphiteApple), `LivePhotoLibrary` (iOS only, `PHPhotoLibrary.requestAuthorization(for: .addOnly)`, one `PHAssetCreationRequest` per picture with `originalFilename`, neither call deprecated in the iOS 27.3 SDK), `PhotoLibraryPictureSaving.add` (one picture's bytes at a time, read through `VaultStore.read` with the size limit). `GraphiteApple` may import Photos (`Docs/solid/rewrite-foundations.md` section 3.2, `scripts/check-imports.py`). Tests: `PhotoLibraryPictureSavingTests`, `WorkspacePhotoLibraryTests`. In the simulators the first save asked for add-only access once ("Allow “Graphite” to add photos and videos to your photo library?", with the reworded usage text), a second save asked nothing, and each asset kept its file's name and type (`Sunset trip.jpg` public.jpeg, `Drawing 2026-12-18.png` public.png).
- [x] What the person is told (decision 5). Done 2026-12-18: `PhotoLibrarySaveWording`, `WorkspaceModel.saveEmbeddedImagesToPhotoLibrary(from:)` setting `notice` and `errorMessage`; `NSPhotoLibraryAddUsageDescription` reworded to name a note's images. A note whose only images are SVG files now says "Nothing was saved to Photos." before why, rather than saying "Photos takes" twice. The simulators showed "Saved 2 images to Photos. Photos takes no SVG images, so “Diagram.svg” was left out. 1 embed names no file in the vault." Its fourth line sat on the banner's lower edge, so `NoticeBanner` keeps `textBottomMargin` under the text (10 points on iOS, 6 on the Mac), and a one-line banner kept its height (44 points in the iPhone simulator). Tests: `PhotoLibrarySaveWordingTests` (the sentences, and the Mac's one-line banner height).
- [x] Tests pass on the Mac package suite. Done 2026-12-18: `PhotoLibraryPicturesTests` (4, Core), `PhotoLibraryPictureSavingTests` (4, Apple: bytes and names in order, an unreadable file and a refused picture reported while the others go, what was left out never read), `WorkspacePhotoLibraryTests` (5, UI: each image once with its bytes and the note unchanged, nothing asked for a note without an image Photos takes, refused access adding nothing, a refused image reported while the others go, no save on the Mac), `PhotoLibrarySaveWordingTests` (4), over `FakePhotoLibrary` (test support, also in the hosted target's file list). The full Mac package suite passed: 6,610 tests, 0 failures, 33 skipped (Read Aloud, speech, dictation, audio, recording and video classes left out).
- [x] `swift build`, `swift test`, the iOS app build and the hosted-test build pass. Done 2026-12-18 with Xcode 27.3: `swift build`, `swift test` (above), the Graphite scheme for a generic iOS device and for the Mac, and the hosted suite on an iPad Pro 11-inch (M5) and an iPhone 17 Pro simulator (iOS 27.2). The hosted tests that failed there fail on main 20a11736 too in the same simulators, except one that fails at random either way (`NoteAddMenuHostedTests.testThePhonesAttachButtonIsFirstAndItsAddMenuIsOneLevelDeep`). No warning comes from the files this change adds or edits.

## 2. Checked on a device

Issue: [#434](https://github.com/Graphite-Note/Graphite/issues/434)

- [x] On an iPhone with a vault: a note with a JPEG, a PNG drawing, an SVG, an image embedded twice and a missing one; Save All Images to Photos asks once, the two pictures appear in Photos (Recents) once each with their names, and the banner says what was left out. Done 2026-12-18 in the iPhone 17 Pro simulator (iOS 27.2) with a generated vault, driven by a UI-test probe: one question, two new assets named `Sunset trip.jpg` and `Drawing 2026-12-18.png` (Photos.sqlite), and the banner above. Not checked on a physical iPhone.
- [x] Refusing access shows the alert; allowing it later in Settings makes the next save work. Done 2026-12-18 in the iPhone simulator: with the permission reset, Don't Allow showed "Graphite may not add images to your photo library. Allow it in Settings › Privacy & Security › Photos › Graphite." and added nothing. After the permission was granted (`xcrun simctl privacy … grant photos-add`, the switch Settings changes, not the Settings screen itself), the next save added both pictures without asking.
- [ ] A HEIC, a GIF and a WebP picture go to Photos; a picture iCloud has not downloaded is reported or downloaded. In part 2026-12-18: in the iPhone simulator `Harbour.heic`, `Spinner.gif` and `Market.webp` went as public.heic, com.compuserve.gif and org.webmproject.webp with their names ("Saved 3 images to Photos."). Open: a picture iCloud has not downloaded, which needs a device signed in to iCloud.
- [ ] The same on an iPad, and the command is absent on the Mac. In part 2026-12-18: the iPad Pro 11-inch (M5) simulator showed the command in More › File, asked once, added the same two pictures and showed the same banner. On the Mac, a Debug copy of the app with a note embedding pictures open listed its menu bar's File menu through accessibility: no Save All Images to Photos. Open: the note's own More › File menu on the Mac, by hand (covered by a test, item 1 of section 1).

## 3. Later

Issue: [#435](https://github.com/Graphite-Note/Graphite/issues/435)

- [ ] Save Image to Photos in a single picture's own menu (`EmbeddedImageView`, `ReadingImageActions.blockMenuItems`), sharing `PhotoLibraryPictureSaving`.
- [ ] The command in the command palette (`GraphiteCommand`), declared once with the menu's (`FR-23`).
- [ ] The Mac: the photo-library entitlement (a change to `SEC-01`) and the command there.
- [ ] Pictures of embedded notes, if asked for.
- [ ] A second Save All Images to Photos while one runs adds the images again; the command could be refused, or wait, until the first ends.
- [ ] The Mac's hosted and package tests give every workspace a fake photo library, so their File submenu shows the command, which the shipping Mac never does; no test checks that submenu's entries.

## 4. Each picture keeps its date and place

Issue: [#436](https://github.com/Graphite-Note/Graphite/issues/436)

- [x] A picture that records no date is filed under its file's date, and one that records a date keeps it (decision 7). Done 2026-12-18: `PictureCaptureDate.isRecorded(in:)` (Apple, ImageIO's metadata for Exif's original and digitized times and TIFF's date, never the pixels), `PhotoLibraryPictures.fileDate(of:)` (Core, the earlier of the file's creation and last change), `PhotoLibraryPictureFile` and the `creationDate` of `PhotoLibrary.addPicture`, set on the `PHAssetCreationRequest` only for a picture that records no date. `WorkspaceModel.saveEmbeddedImagesToPhotoLibrary` reads the file's dates through `VaultStore.entries(at:)`. The place needs nothing: Photos reads GPS from the unchanged bytes. Tests: `PictureCaptureDateTests` (2), `PhotoLibraryPicturesTests` (2 new), `PhotoLibraryPictureSavingTests` (1 new), `WorkspacePhotoLibraryTests` (1 new).
- [x] Checked in the iPhone simulator: a JPEG recording a 2019 date and a place, and a PNG drawing whose file is dated 2021, land in Photos under those dates, the JPEG at its place. Done 2026-12-18 in the iPhone 17 Pro simulator (iOS 27.2), the app built from this change, driven by a UI-test probe: `Lake photo.jpg` (4 May 2019 13:14:15 +02:00, 46.52 N 6.57 E, in a file dated 2025) showed in Photos on 4 May 2019 at 13:14 at Écublens, and `Drawing 2021-03-10.png` (no date recorded, file created 10 March 2021 and changed 1 January 2022) on 10 March 2021 at 11:00 (Photos.sqlite and the Photos app). Not checked on a physical device.
