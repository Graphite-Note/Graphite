# Save All Images to Photos: a note's embedded images into the photo library: TODO

Created: 2026-12-17.

Status: section 1 is written on the branch `claude/determined-wright-6lbs03` (from main 20a11736) and not yet compiled or run: the session that wrote it had no Xcode or Swift compiler. Its items stay open until a build and the tests pass; section 2 is the device check; section 3 is for later. Issues: not opened yet, as that session had no GitHub access to Graphite-Note/Graphite; one per section is to be opened and linked under each heading.

## Request

Asked 2026-12-17: "Can you add in the sub menu a feature that's save all to save all images that are embedded to camera roll".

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

## 1. Save All Images to Photos in the File submenu

Issue: not opened yet.

- [ ] The command in More › File on the iPhone and the iPad, absent on the Mac. Built 2026-12-17, not compiled: on the iPhone in the phone's own menu (`PhoneNoteMenuCommands.saveImagesToPhotos`, its File submenu `fileCommandsMenu`), elsewhere in `NoteFileMenu.saveImagesToPhotos`, given by `MarkdownPane`; both only where `WorkspaceModel.savesImagesToPhotoLibrary` (a `PhotoLibrary` in `ProcessServices`, `livePhotoLibrary()` on iOS, nil on the Mac).
- [ ] Which images go (decision 2). Built: `PhotoLibraryPictures.selection(fromResolvedEmbeds:)` (Core), from `NotePictureEmbeds.pictures(inNoteText:)` read off the main actor and `resolveLink`.
- [ ] Access and adding (decisions 3 and 4). Built: `PhotoLibrary` (protocol, GraphiteApple), `LivePhotoLibrary` (iOS only, `PHPhotoLibrary.requestAuthorization(for: .addOnly)`, one `PHAssetCreationRequest` per picture with `originalFilename`), `PhotoLibraryPictureSaving.add` (one picture's bytes at a time, read through `VaultStore.read` with the size limit). `GraphiteApple` may import Photos (`Docs/solid/rewrite-foundations.md` section 3.2, `scripts/check-imports.py`).
- [ ] What the person is told (decision 5). Built: `PhotoLibrarySaveWording`, `WorkspaceModel.saveEmbeddedImagesToPhotoLibrary(from:)` setting `notice` and `errorMessage`; `NSPhotoLibraryAddUsageDescription` reworded to name a note's images.
- [ ] Tests pass on the Mac package suite. Written, not run: `PhotoLibraryPicturesTests` (4, Core), `PhotoLibraryPictureSavingTests` (4, Apple: bytes and names in order, an unreadable file and a refused picture reported while the others go, what was left out never read), `WorkspacePhotoLibraryTests` (4, UI: each image once with its bytes and the note unchanged, nothing asked for a note without an image Photos takes, refused access adding nothing, a refused image reported while the others go), over `FakePhotoLibrary` (test support, also in the hosted target's file list).
- [ ] `swift build`, `swift test`, the iOS app build and the hosted-test build pass.

## 2. Checked on a device

Issue: not opened yet.

- [ ] On an iPhone with a vault: a note with a JPEG, a PNG drawing, an SVG, an image embedded twice and a missing one; Save All Images to Photos asks once, the two pictures appear in Photos (Recents) once each with their names, and the banner says what was left out.
- [ ] Refusing access shows the alert; allowing it later in Settings makes the next save work.
- [ ] A HEIC, a GIF and a WebP picture go to Photos; a picture iCloud has not downloaded is reported or downloaded.
- [ ] The same on an iPad, and the command is absent on the Mac.

## 3. Later

Issue: not opened yet.

- [ ] Save Image to Photos in a single picture's own menu (`EmbeddedImageView`, `ReadingImageActions.blockMenuItems`), sharing `PhotoLibraryPictureSaving`.
- [ ] The command in the command palette (`GraphiteCommand`), declared once with the menu's (`FR-23`).
- [ ] The Mac: the photo-library entitlement (a change to `SEC-01`) and the command there.
- [ ] Pictures of embedded notes, if asked for.
- [ ] A second Save All Images to Photos while one runs adds the images again; the command could be refused, or wait, until the first ends.
- [ ] The Mac's hosted and package tests give every workspace a fake photo library, so their File submenu shows the command, which the shipping Mac never does; no test checks that submenu's entries.
