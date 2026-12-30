import XCTest
import Synchronization
@testable import GraphiteCore
@testable import GraphiteUI
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

/// The same note open in two windows of one process is one text: either window shows the
/// other's edits without a reload, and neither save overwrites the other.
@MainActor
final class SharedNoteAcrossWindowsTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var processServices: ProcessServices!
    private var vault: URL!
    private let notePath = try! VaultPath("Lecture.md")

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        processServices = device.makeServices()
        vault = try TemporaryVault.make(prefix: "SharedNoteVault", for: self).root.resolvingSymlinksInPath()
        try Data("Notes from the lecture.".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
    }

    private func windowShowingTheNote() async throws -> (window: WorkspaceModel, note: MarkdownSession) {
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await window.openFolderAsVault(vault)
        await window.open(notePath)
        return (window, try XCTUnwrap(window.markdownSession))
    }

    private var textOnDisk: String { (try? String(contentsOf: vault.appendingPathComponent("Lecture.md"), encoding: .utf8)) ?? "" }

    func testAnEditInOneWindowShowsInTheOtherAndItsSaveIsTheOthersToo() async throws {
        let (_, firstNote) = try await windowShowingTheNote()
        let (_, secondNote) = try await windowShowingTheNote()
        XCTAssertNotIdentical(firstNote, secondNote, "Each window keeps its own place in the note.")

        firstNote.text = "Notes from the lecture. Typed in the first window."

        XCTAssertEqual(secondNote.text, firstNote.text, "Shown without a reload.")
        try await firstNote.save()
        XCTAssertFalse(secondNote.hasUnsavedChanges, "The first window's save is the second's saved state.")
        XCTAssertEqual(textOnDisk, firstNote.text)
    }

    func testEditsInBothWindowsAreBothKeptAndNeitherSaveIsRefused() async throws {
        let (firstWindow, firstNote) = try await windowShowingTheNote()
        let (secondWindow, secondNote) = try await windowShowingTheNote()

        firstNote.text += " First."
        secondNote.text += " Second."
        async let firstSave: Void = firstWindow.saveOpenDocuments()
        async let secondSave: Void = secondWindow.saveOpenDocuments()
        try await firstSave
        try await secondSave

        XCTAssertEqual(textOnDisk, "Notes from the lecture. First. Second.")
        XCTAssertFalse(firstNote.hasExternalConflict)
        XCTAssertFalse(secondNote.hasExternalConflict)
        XCTAssertNil(firstNote.errorMessage)
        XCTAssertNil(secondNote.errorMessage)
    }

    /// A Properties panel already open in the other window showed the renamed property without its colours, and its old type.
    func testAPropertysChoicesAndTypeChangedInOneWindowShowInTheOther() async throws {
        try Data("---\nstatus: Open\n---\n".utf8).write(to: vault.appendingPathComponent("Task.md"))
        let (firstWindow, _) = try await windowShowingTheNote()
        let (secondWindow, secondNote) = try await windowShowingTheNote()
        let status = PropertyChoiceSet.starting(style: .status, withValues: ["Open"])
        await firstWindow.propertyChoiceAccess?.save("status", status)
        try await waitUntil("the choices in the other window") { secondWindow.propertyChoiceAccess?.choices("status") == status }
        try await waitUntil("the vault to be read") { firstWindow.indexScan.hasFinished && !firstWindow.indexScan.isRunning }

        await firstWindow.renameProperty("status", to: "stage")
        try await waitUntil("the renamed property's choices in the other window") { secondWindow.propertyChoiceAccess?.choices("stage") == status }

        await firstWindow.setPropertyType(.number, forKey: "stage")
        try await waitUntil("the type in the other window's note") { secondNote.declaredPropertyTypes["stage"] == .number }
        XCTAssertNil(firstWindow.errorMessage)
    }

    /// The other window went on saying in red that the note could not be saved.
    func testTheMessageOfASaveThatFailedGoesFromEveryWindowOnceOneHasSaved() async throws {
        let (_, firstNote) = try await windowShowingTheNote()
        let (_, secondNote) = try await windowShowingTheNote()
        firstNote.text += " More."
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: vault.path)
        for note in [firstNote, secondNote] {
            do { try await note.save(); XCTFail("No file can be written in this folder.") } catch { XCTAssertNotNil(note.errorMessage) }
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: vault.path)

        try await firstNote.save()

        XCTAssertNil(firstNote.errorMessage)
        XCTAssertNil(secondNote.errorMessage)
        XCTAssertEqual(textOnDisk, "Notes from the lecture. More.")
    }

    func testAWindowOpeningTheNoteShowsTheEditsNotSavedYet() async throws {
        let (_, firstNote) = try await windowShowingTheNote()
        firstNote.text = "Not saved yet."

        let (_, secondNote) = try await windowShowingTheNote()

        XCTAssertEqual(secondNote.text, "Not saved yet.")
        XCTAssertTrue(secondNote.hasUnsavedChanges)
        try await secondNote.save()
        XCTAssertFalse(firstNote.hasUnsavedChanges)
        XCTAssertEqual(textOnDisk, "Not saved yet.")
    }

    /// In reading view or behind another tab no editor moves the cursor: a quote or a recording put in there went into the
    /// middle of other words.
    func testTheCursorOfANoteWithoutAnEditorStaysInItsWordsWhileAnotherWindowTypes() async throws {
        let (_, firstNote) = try await windowShowingTheNote()
        let (_, secondNote) = try await windowShowingTheNote()
        let cursor = (secondNote.text as NSString).range(of: "the lecture")
        secondNote.selection = cursor
        secondNote.savedScrollLocation = cursor.location

        firstNote.text = "Typed above.\n\n" + firstNote.text + " Typed below."

        XCTAssertEqual((secondNote.text as NSString).substring(with: secondNote.selection), "the lecture")
        XCTAssertEqual(secondNote.savedScrollLocation, secondNote.selection.location)

        try Data(("Another app's line.\n\n" + firstNote.text).utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        try await secondNote.reload()

        XCTAssertEqual((secondNote.text as NSString).substring(with: secondNote.selection), "the lecture")
    }

    /// A fold is kept by its heading's words and which of the same words it is. An editor moves it with its line; without one
    /// it went to a heading of the same name put in above, and a heading renamed on the other side opened.
    func testAFoldOfANoteWithoutAnEditorStaysWithItsHeadingWhileAnotherWindowTypes() async throws {
        let (_, firstNote) = try await windowShowingTheNote()
        let (_, secondNote) = try await windowShowingTheNote()
        firstNote.text = "Intro\n\n## Notes\n\nThe folded words.\n\n## Other\n\nMore.\n"
        let foldedHeading = (secondNote.text as NSString).range(of: "## Notes").location
        XCTAssertTrue(secondNote.toggleFold(atLine: foldedHeading))
        func foldedLines() -> [String] {
            NoteFolding.regions(in: secondNote.text).filter { region in secondNote.foldedKeys.contains(region.key) }
                .map { region in (secondNote.text as NSString).substring(with: NSUnionRange(region.headerRange, region.hiddenRange)) }
        }

        firstNote.text = firstNote.text.replacingOccurrences(of: "## Notes", with: "## Notes\n\nNewer ones.\n\n## Notes")
        XCTAssertEqual(foldedLines(), ["## Notes\n\nThe folded words."])

        firstNote.text = firstNote.text.replacingOccurrences(of: "## Notes\n\nThe", with: "## Older notes\n\nThe")
        XCTAssertEqual(foldedLines(), ["## Older notes\n\nThe folded words."])

        firstNote.text = firstNote.text.replacingOccurrences(of: "folded words.", with: "folded words, and more.")
        XCTAssertEqual(foldedLines(), ["## Older notes\n\nThe folded words, and more."])
    }

    func testAnotherAppsChangeReadInOneWindowLetsTheOtherSave() async throws {
        let (_, firstNote) = try await windowShowingTheNote()
        let (_, secondNote) = try await windowShowingTheNote()
        try Data("Changed in another app.".utf8).write(to: vault.appendingPathComponent("Lecture.md"))

        await firstNote.checkExternalChange()
        XCTAssertEqual(secondNote.text, "Changed in another app.")
        secondNote.text += " Then typed here."
        try await secondNote.save()

        XCTAssertEqual(textOnDisk, "Changed in another app. Then typed here.")
        XCTAssertFalse(secondNote.hasExternalConflict)
    }

    /// The other window went on asking, or saying that the file had changed, about a question already answered. Where the
    /// file is gone, it says that at once.
    func testAQuestionAboutAnotherVersionAnsweredInOneWindowIsAnsweredInTheOther() async throws {
        let location = vault.appendingPathComponent("Lecture.md")
        for isFileGone in [false, true] {
            let (_, firstNote) = try await windowShowingTheNote()
            let (_, secondNote) = try await windowShowingTheNote()
            firstNote.text += " Typed."
            if isFileGone { try FileManager.default.removeItem(at: location) } else { try Data("Changed in another app.".utf8).write(to: location) }
            for note in [firstNote, secondNote] {
                try? await note.save() // Refused: the file is another one.
                XCTAssertTrue(note.hasExternalConflict)
            }

            if isFileGone { _ = try await firstNote.saveSeparateCopy() } else { try await firstNote.reload() }

            for note in [firstNote, secondNote] {
                XCTAssertFalse(note.hasExternalConflict)
                XCTAssertFalse(note.hasUnsavedChanges)
            }
            XCTAssertNil(firstNote.errorMessage)
            XCTAssertEqual(secondNote.errorMessage != nil, isFileGone, secondNote.errorMessage ?? "")
        }
    }

    // MARK: Deleted in another window

    /// The other window went on showing a note that was in no file any more, and asked about a version of another app once
    /// something was typed in it.
    func testANoteDeletedInOneWindowClosesItsTabsInTheOther() async throws {
        let settingsFolder = vault.appendingPathComponent(".obsidian")
        try FileManager.default.createDirectory(at: settingsFolder, withIntermediateDirectories: true)
        try Data(#"{"trashOption":"local"}"#.utf8).write(to: settingsFolder.appendingPathComponent("app.json"))
        try Data("Kept.".utf8).write(to: vault.appendingPathComponent("Summary.md"))
        let deletingWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await deletingWindow.openFolderAsVault(vault)
        XCTAssertEqual(deletingWindow.vaultSettings.deletionMethod, .vaultTrash)
        let (otherWindow, note) = try await windowShowingTheNote()
        await otherWindow.open(try VaultPath("Summary.md"), placement: .newTab)
        note.text += " Typed."

        await deletingWindow.delete(notePath)

        XCTAssertNil(deletingWindow.errorMessage)
        XCTAssertEqual(otherWindow.layout.allTabs.map(\.path), [try VaultPath("Summary.md")])
        let deletedText = try String(contentsOf: vault.appendingPathComponent(".trash/Lecture.md"), encoding: .utf8)
        XCTAssertEqual(deletedText, "Notes from the lecture. Typed.")
    }

    /// A window heard of what another one made from the disk only, whose reports can be missed.
    func testWhatOneWindowMakesShowsInTheOthersFileList() async throws {
        let (firstWindow, _) = try await windowShowingTheNote()
        let otherWindow = WorkspaceModel(processServices: processServices, clock: ManualClock()) // Reports of the disk wait for ever.
        try await otherWindow.openFolderAsVault(vault)
        try await waitUntil { otherWindow.listings.rootEntries.contains { entry in entry.path == self.notePath } }

        await firstWindow.createFolder(named: "Week 1", in: .root)
        let folderPath = try VaultPath("Week 1")
        try await waitUntil("the folder in the other list") { otherWindow.listings.rootEntries.contains { entry in entry.path == folderPath } }
        let versionBefore = otherWindow.listings.folderVersions[folderPath, default: 0]
        let newPath = await firstWindow.createNote(named: "New", in: folderPath)
        XCTAssertNotNil(newPath)
        try await waitUntil("the folder lists its files again") { otherWindow.listings.folderVersions[folderPath, default: 0] > versionBefore }
    }

    // MARK: Written from another window

    /// Two windows on the vault, one with `rawPath` open and its editor shown, holding text not saved yet, and one without it.
    private func windowsWithUnsavedNote(at rawPath: String, containing savedText: String,
                                        thenTyping unsavedText: String) async throws
        -> (otherWindow: WorkspaceModel, note: MarkdownSession, owner: WorkspaceModel) {
        try Data(savedText.utf8).write(to: vault.appendingPathComponent(rawPath))
        let otherWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await otherWindow.openFolderAsVault(vault)
        let owner = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await owner.openFolderAsVault(vault)
        try await waitUntil("the vault to be read") { otherWindow.indexScan.hasFinished }
        let path = try VaultPath(rawPath)
        await owner.open(path)
        let note = try XCTUnwrap(owner.openMarkdownSession(at: path))
        XCTAssertNil(otherWindow.openMarkdownSession(at: path))
        note.isEditorAttached = true
        note.text = savedText + unsavedText
        return (otherWindow, note, owner)
    }

    private func assertBothKept(_ expectedText: String, in note: MarkdownSession, file: StaticString = #filePath, line: UInt = #line) async throws {
        try await note.save()
        XCTAssertFalse(note.hasExternalConflict, file: file, line: line)
        XCTAssertEqual(note.text, expectedText, file: file, line: line)
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent(note.path.rawValue), encoding: .utf8), expectedText, file: file, line: line)
    }

    /// HUNT-930, as are the next two.
    func testALineCapturedFromAnotherWindowKeepsWhatIsBeingTyped() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "2026-11-01.md", containing: "# Day\n", thenTyping: "Typed just now")
        otherWindow.setCorePluginEnabled(.dailyNotes, true)
        let date = try XCTUnwrap(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12)))

        let isCaptured = await otherWindow.captureIntoTodaysNote("Call the library", on: date)

        XCTAssertTrue(isCaptured)
        let capturedLine = try XCTUnwrap(DailyNoteCapture.line(for: "Call the library", at: date, timeFormat: otherWindow.templateSettings.timeFormat))
        try await assertBothKept("# Day\nTyped just now\n" + capturedLine + "\n", in: note)
        withExtendedLifetime(owner) {}
    }

    func testAMentionLinkedFromAnotherWindowKeepsWhatIsBeingTyped() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Source.md", containing: "I wrote Lecture here.\n",
                                                                                 thenTyping: "Typed just now.\n")
        let match = SearchMatch(excerpt: "I wrote Lecture here.", highlightedRanges: [8..<15], location: 8, length: 7)

        let isLinked = await otherWindow.linkMention(match, in: note.path, to: notePath)

        XCTAssertTrue(isLinked)
        try await assertBothKept("I wrote [[Lecture]] here.\nTyped just now.\n", in: note)
        withExtendedLifetime(owner) {}
    }

    func testAPropertyRenamedFromAnotherWindowKeepsWhatIsBeingTyped() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Book.md", containing: "---\nrating: 4\n---\n", thenTyping: "Typed just now.\n")

        await otherWindow.renameProperty("rating", to: "score")

        XCTAssertNil(otherWindow.errorMessage)
        try await assertBothKept("---\nscore: 4\n---\nTyped just now.\n", in: note)
        withExtendedLifetime(owner) {}
    }

    /// HUNT-930, as are the next six.
    func testAVersionRestoredFromAnotherWindowKeepsWhatWasBeingTypedInARecoveryCopy() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Essay.md", containing: "Now.\n", thenTyping: "Typed just now.\n")
        let fileRecovery = try XCTUnwrap(otherWindow.fileRecovery)
        try fileRecovery.takeSnapshot(of: "Earlier.\n", for: note.path, at: .now.addingTimeInterval(-3600), minimumInterval: 0)
        let snapshot = try XCTUnwrap(try fileRecovery.snapshots(for: note.path).first)

        await otherWindow.restore(snapshot, of: note.path)

        XCTAssertNil(otherWindow.errorMessage)
        XCTAssertEqual(otherWindow.openMarkdownSession(at: note.path)?.text, "Earlier.\n")
        try await assertBothKept("Earlier.\n", in: note)
        XCTAssertTrue(try fileRecovery.snapshots(for: note.path).contains { copy in try fileRecovery.text(of: copy) == "Now.\nTyped just now.\n" })
        withExtendedLifetime(owner) {}
    }

    /// The sheet compares what was typed, and a version chosen after more was typed does not take its place unseen.
    func testTheVersionsSheetOfAnotherWindowTakesInWhatIsBeingTyped() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Essay.md", containing: "Now.\n", thenTyping: "Typed just now.\n")
        let versionStore = try FakeConflictVersionStore()
        otherWindow.conflictVersions.store = versionStore
        let location = vault.appendingPathComponent("Essay.md")
        let version = try versionStore.addVersion(of: location, contents: Data("From the iPad.\n".utf8), deviceName: "iPad", modified: .now)

        let listing = try await otherWindow.conflictVersionListing(of: note.path)
        XCTAssertEqual(try String(contentsOf: location, encoding: .utf8), "Now.\nTyped just now.\n")
        note.text += "And more.\n"
        do {
            try await otherWindow.replaceCurrentVersion(of: note.path, with: version, listedIn: listing)
            XCTFail("The file is not as it was compared.")
        } catch { XCTAssertEqual(error as? GraphiteError, .conflict) }

        try await assertBothKept("Now.\nTyped just now.\nAnd more.\n", in: note)
        withExtendedLifetime(owner) {}
    }

    func testATaskCompletedInRemindersIsTickedFromAnotherWindowBesideWhatIsBeingTyped() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Week.md", containing: "- [ ] Pay rent\n", thenTyping: "")
        // Only the window that sends the task follows Reminders from then on.
        await otherWindow.sendTaskToReminders(from: note)
        try await note.save()
        let linkedText = note.text
        XCTAssertTrue(linkedText.contains("^reminder-"), linkedText)
        note.text += "Typed just now.\n"

        device.calendarStore.completeInReminders(try XCTUnwrap(device.calendarStore.storedReminders.first).id)

        try await waitUntil("the task is ticked in its note") { note.text.hasPrefix("- [x] Pay rent ✅ ") }
        XCTAssertTrue(note.text.hasSuffix("\nTyped just now.\n"), note.text)
        try await assertBothKept(note.text, in: note)
        withExtendedLifetime(owner) {}
    }

    func testATaskOfAnEmbeddedNoteTickedInAnotherWindowKeepsWhatIsBeingTyped() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Week.md", containing: "- [ ] Pay rent\n", thenTyping: "Typed just now.\n")
        await otherWindow.open(notePath)
        let embeddingNote = try XCTUnwrap(otherWindow.openMarkdownSession(at: notePath))
        let location = try XCTUnwrap(ReadingTasks.location(ofTaskStartingAt: 0, status: " ", in: "- [ ] Pay rent\n"))

        let isTicked = await otherWindow.toggleReadingTask(at: location, in: note.path, shownBy: embeddingNote)

        XCTAssertTrue(isTicked)
        try await assertBothKept("- [x] Pay rent\nTyped just now.\n", in: note)
        withExtendedLifetime(owner) {}
    }

    /// The embed shows the note as it was last saved: a tick did nothing when a line had been typed above the task since.
    func testATaskOfAnEmbeddedNoteIsTickedThoughTypingMovedIt() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Week.md", containing: "- [ ] Pay rent\n- [ ] Pay rent\n", thenTyping: "End.\n")
        await otherWindow.open(notePath)
        let embeddingNote = try XCTUnwrap(otherWindow.openMarkdownSession(at: notePath))
        let location = try XCTUnwrap(ReadingTasks.location(ofTaskStartingAt: 15, status: " ", in: note.savedText))
        note.text = "- [ ] Pay rent\n- [ ] Typed now\n- [ ] Pay rent\nEnd.\n"

        let isTicked = await otherWindow.toggleReadingTask(at: location, in: note.path, shownBy: embeddingNote)

        XCTAssertTrue(isTicked)
        try await assertBothKept("- [ ] Pay rent\n- [ ] Typed now\n- [x] Pay rent\nEnd.\n", in: note)
        withExtendedLifetime(owner) {}
    }

    /// With nothing unsaved the note is written in its file, and the window that shows it heard of that from the disk alone:
    /// words typed there before that were a question about two versions.
    func testANoteWrittenFromAnotherWindowWithNothingUnsavedShowsTheChangeAtOnce() async throws {
        let mention = SearchMatch(excerpt: "I wrote Lecture here.", highlightedRanges: [8..<15], location: 8, length: 7)
        let writes: [(savedText: String, newText: String, write: @MainActor (WorkspaceModel, MarkdownSession) async throws -> Void)] = [
            ("I wrote Lecture here.\n", "I wrote [[Lecture]] here.\n", { [notePath] window, note in
                _ = await window.linkMention(mention, in: note.path, to: notePath)
            }),
            ("- [ ] Pay rent\n", "- [x] Pay rent\n", { [notePath] window, note in
                await window.open(notePath)
                let location = try XCTUnwrap(ReadingTasks.location(ofTaskStartingAt: 0, status: " ", in: "- [ ] Pay rent\n"))
                _ = await window.toggleReadingTask(at: location, in: note.path, shownBy: try XCTUnwrap(window.openMarkdownSession(at: notePath)))
            }),
            ("A paragraph\n", "A paragraph ^abc123\n", { window, note in
                let block = try XCTUnwrap(NoteBlocks.blocks(in: note.text).first)
                try await window.addBlockIdentifier(NoteBlocks.addingIdentifier("abc123", to: block, in: note.text), to: note.path, expectingText: note.text)
            }),
            ("---\nrating: 4\n---\n", "---\nrating: 4\ncoordinates:\n  - \"46.5\"\n  - \"6.6\"\n---\n", { window, note in
                _ = await window.setPlace(try XCTUnwrap(BaseCoordinate(latitude: 46.5, longitude: 6.6)), ofNoteAt: note.path)
            })
        ]
        for (number, (savedText, newText, write)) in writes.enumerated() {
            let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Note \(number).md", containing: savedText, thenTyping: "")

            try await write(otherWindow, note)

            XCTAssertEqual(note.text, newText)
            note.text += "Typed then.\n"
            try await assertBothKept(newText + "Typed then.\n", in: note)
            withExtendedLifetime(owner) {}
        }
    }

    func testALinkThatAppendsFromAnotherWindowKeepsWhatIsBeingTyped() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Log.md", containing: "First\n", thenTyping: "Typed just now")

        await otherWindow.handle(try XCTUnwrap(URL(string: "graphite://new?file=Log&content=Second&append=true&silent=true")))

        XCTAssertNil(otherWindow.errorMessage)
        try await assertBothKept(VaultURI.appending("Second", to: "First\nTyped just now"), in: note)
        withExtendedLifetime(owner) {}
    }

    func testABlockIdentifierWrittenFromAnotherWindowKeepsWhatIsBeingTyped() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Source.md", containing: "A paragraph\n\n", thenTyping: "Typed just now\n")
        let block = try XCTUnwrap(NoteBlocks.blocks(in: note.text).first)
        let edit = NoteBlocks.addingIdentifier("abc123", to: block, in: note.text)
        let expectedText = (note.text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)

        try await otherWindow.addBlockIdentifier(edit, to: note.path, expectingText: note.text)

        try await assertBothKept(expectedText, in: note)
        XCTAssertTrue(note.text.contains("^abc123") && note.text.contains("Typed just now"), note.text)
        withExtendedLifetime(owner) {}
    }

    func testAPlaceSetOnTheMapOfAnotherWindowKeepsWhatIsBeingTyped() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Lausanne.md", containing: "---\nrating: 4\n---\n", thenTyping: "Typed just now.\n")

        let isPlaced = await otherWindow.setPlace(try XCTUnwrap(BaseCoordinate(latitude: 46.5, longitude: 6.6)), ofNoteAt: note.path)

        XCTAssertTrue(isPlaced)
        XCTAssertTrue(note.text.contains("46.5") && note.text.hasSuffix("---\nTyped just now.\n"), note.text)
        try await assertBothKept(note.text, in: note)
        withExtendedLifetime(owner) {}
    }

    /// HUNT-945: `vault.process` reads the file, which must hold what was typed; what is typed after that refuses the plugin's write.
    func testAPluginThatChangesANoteOfAnotherWindowReadsWhatIsBeingTyped() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Log.md", containing: "First\n", thenTyping: "Typed just now\n")
        let plugins = otherWindow.pluginsActingHere()

        let mayWriteOverTyping = await plugins.prepareOpenNote(at: note.path, for: "vault.write")
        XCTAssertFalse(mayWriteOverTyping)
        let mayRead = await plugins.prepareOpenNote(at: note.path, for: "vault.read")
        XCTAssertTrue(mayRead)
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Log.md"), encoding: .utf8), "First\nTyped just now\n")

        try Data("First\nTyped just now\nFrom the plugin\n".utf8).write(to: vault.appendingPathComponent("Log.md"))
        await plugins.showWrittenFileInItsTab(at: note.path, after: "vault.write")
        XCTAssertEqual(note.text, "First\nTyped just now\nFrom the plugin\n", "Typing goes on in the text the plugin wrote.")
        withExtendedLifetime(owner) {}
    }

    /// A property's field of the other window writes its text only as its tab is saved.
    func testAFileRenamedInAnotherWindowUpdatesTheLinkStillInAPropertysField() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Source.md", containing: "---\nup: none\n---\n", thenTyping: "")
        otherWindow.vaultSettings.updatesLinksAutomatically = true
        var isTyped = true
        note.blockViews.setOpenFieldCommit({
            guard isTyped else { return }
            isTyped = false
            note.text = "---\nup: \"[[Lecture]]\"\n---\n"
        }, ofProperty: "up")

        await otherWindow.rename(notePath, to: "Talk")

        XCTAssertNil(otherWindow.errorMessage)
        await note.checkExternalChange()
        try await assertBothKept("---\nup: \"[[Talk]]\"\n---\n", in: note)
        note.blockViews.setOpenFieldCommit(nil, ofProperty: "up")
        withExtendedLifetime(owner) {}
    }

    /// HUNT-931: the link typed in one window follows a file renamed in the other, and its note has no conflict.
    func testAFileRenamedInAnotherWindowUpdatesTheLinkBeingTyped() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Source.md", containing: "[[Lecture]]\n", thenTyping: "Again [[Lecture]]\n")
        otherWindow.vaultSettings.updatesLinksAutomatically = true

        await otherWindow.rename(notePath, to: "Talk")

        XCTAssertNil(otherWindow.errorMessage)
        await note.checkExternalChange()
        try await assertBothKept("[[Talk]]\nAgain [[Talk]]\n", in: note)
        withExtendedLifetime(owner) {}
    }

    /// Share read the file of a note open in another window only, without what was typed there since its last save.
    func testANoteSharedFromAnotherWindowHasWhatIsBeingTyped() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Source.md", containing: "Saved.\n", thenTyping: "Just typed.\n")

        let sharing = NoteSharing(source: try XCTUnwrap(otherWindow.noteShareSource(for: note.path)))
        await sharing.readNote()
        sharing.choose(.markdownFile)
        try await waitUntil("the note is ready") { sharing.parcel != nil }

        XCTAssertEqual(sharing.parcel?.text, "Saved.\nJust typed.\n")
        try await assertBothKept("Saved.\nJust typed.\n", in: note)
        sharing.shareSheetClosed(sent: false)
        withExtendedLifetime(owner) {}
    }

    /// The note waits in the other window for an answer about two versions, so what is typed there is in no file.
    func testANoteInConflictInAnotherWindowIsNotSharedWithoutAWord() async throws {
        let (otherWindow, note, owner) = try await windowsWithUnsavedNote(at: "Source.md", containing: "Saved.\n", thenTyping: "Just typed.\n")
        try Data("Another app's.\n".utf8).write(to: vault.appendingPathComponent("Source.md"))
        await note.checkExternalChange()
        XCTAssertTrue(note.hasExternalConflict)

        let sharing = NoteSharing(source: try XCTUnwrap(otherWindow.noteShareSource(for: note.path)))
        await sharing.readNote()

        guard case .failed(let message) = sharing.phase else { return XCTFail("The text typed would be missing from what is shared.") }
        XCTAssertEqual(message, NoteShareWording.unsavedNote)
        withExtendedLifetime(owner) {}
    }

    /// A folder of the vault can be open in another window as a vault of its own.
    func testAFolderCopiedHasWhatIsBeingTypedWhereItIsAVaultOfItsOwn() async throws {
        let course = vault.appendingPathComponent("Course", isDirectory: true)
        try FileManager.default.createDirectory(at: course, withIntermediateDirectories: true)
        try Data("Saved.".utf8).write(to: course.appendingPathComponent("Week.md"))
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await window.openFolderAsVault(vault)
        let windowOnTheFolder = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await windowOnTheFolder.openFolderAsVault(course)
        await windowOnTheFolder.open(try VaultPath("Week.md"))
        let note = try XCTUnwrap(windowOnTheFolder.markdownSession)
        note.text = "Saved. Just typed."

        await window.duplicate([try VaultPath("Course")])

        XCTAssertNil(window.errorMessage)
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Course 1/Week.md"), encoding: .utf8), "Saved. Just typed.")
        withExtendedLifetime(windowOnTheFolder) {}
    }

    /// Share… and Make a Copy took the canvas as its file was, without the card just typed in the other window.
    func testACanvasSharedOrCopiedFromAnotherWindowHasTheCardJustTyped() async throws {
        try Data(#"{"nodes":[],"edges":[]}"#.utf8).write(to: vault.appendingPathComponent("Board.canvas"))
        let otherWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await otherWindow.openFolderAsVault(vault)
        let owner = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await owner.openFolderAsVault(vault)
        try await waitUntil("the vault to be read") { otherWindow.indexScan.hasFinished }
        let board = try VaultPath("Board.canvas")
        await owner.open(board)
        let canvas = try XCTUnwrap(owner.canvasSession)
        canvas.isWriting = true
        let firstCard = try XCTUnwrap(canvas.addTextCard())
        canvas.updateTextEdit("Copied")

        await otherWindow.duplicate([board])

        XCTAssertNil(otherWindow.errorMessage)
        let copy = try CanvasFile(data: Data(contentsOf: vault.appendingPathComponent("Board 1.canvas")))
        XCTAssertEqual(copy.node(withIdentifier: firstCard)?.content, .text("Copied"))

        canvas.updateTextEdit("Shared")
        XCTAssertTrue(canvas.hasUnsavedChanges)
        await otherWindow.shareFiles(at: [board])

        XCTAssertNil(otherWindow.errorMessage)
        XCTAssertEqual(otherWindow.fileShareRequest?.locations.map(\.lastPathComponent), ["Board.canvas"])
        let shared = try CanvasFile(data: Data(contentsOf: vault.appendingPathComponent("Board.canvas")))
        XCTAssertEqual(shared.node(withIdentifier: firstCard)?.content, .text("Shared"))
    }

    /// A canvas saves a moment after its last change too: the move rewrote its card under it, and the window asked which of
    /// two versions to keep. The link still being typed in its text card kept the old name.
    func testAFileRenamedInAnotherWindowUpdatesACanvasWithUnsavedEdits() async throws {
        try Data(##"{"nodes":[{"id":"1000000000000001","type":"file","file":"Lecture.md","x":0,"y":0,"width":400,"height":400}],"edges":[]}"##.utf8)
            .write(to: vault.appendingPathComponent("Board.canvas"))
        let otherWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await otherWindow.openFolderAsVault(vault)
        let owner = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await owner.openFolderAsVault(vault)
        try await waitUntil("the vault to be read") { otherWindow.indexScan.hasFinished }
        await owner.open(try VaultPath("Board.canvas"))
        let canvas = try XCTUnwrap(owner.canvasSession)
        canvas.isWriting = true
        let card = try XCTUnwrap(canvas.addTextCard())
        canvas.updateTextEdit("See [[Lecture]]")
        XCTAssertTrue(canvas.hasUnsavedChanges)
        otherWindow.vaultSettings.updatesLinksAutomatically = true

        await otherWindow.rename(notePath, to: "Talk")

        XCTAssertNil(otherWindow.errorMessage)
        await canvas.checkExternalChange()
        XCTAssertFalse(canvas.hasExternalConflict)
        let savedCanvas = try CanvasFile(data: Data(contentsOf: vault.appendingPathComponent("Board.canvas")))
        XCTAssertEqual(savedCanvas.node(withIdentifier: "1000000000000001")?.content, .file(path: "Talk.md", subpath: nil))
        XCTAssertEqual(savedCanvas.node(withIdentifier: card)?.content, .text("See [[Talk]]"))
        XCTAssertEqual(canvas.file.data, savedCanvas.data, "The window shows the canvas as it is now.")
    }

    // MARK: A canvas in two windows

    private func windowShowingTheBoard() async throws -> (window: WorkspaceModel, canvas: CanvasSession) {
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await window.openFolderAsVault(vault)
        await window.open(try VaultPath("Board.canvas"))
        let canvas = try XCTUnwrap(window.canvasSession)
        canvas.isWriting = true
        return (window, canvas)
    }

    private func writeBoard() throws {
        try Data(#"{"nodes":[{"id":"1000000000000001","type":"text","text":"Original","x":0,"y":0,"width":250,"height":200}],"edges":[]}"#.utf8)
            .write(to: vault.appendingPathComponent("Board.canvas"))
    }

    private func boardOnDisk(named name: String = "Board.canvas") throws -> CanvasFile {
        try CanvasFile(data: Data(contentsOf: vault.appendingPathComponent(name)))
    }

    /// The second save was refused as another app's change, though only Graphite had written the canvas (HUNT-1841).
    func testACanvasEditedInTwoWindowsKeepsBothEditsAndAsksNothing() async throws {
        try writeBoard()
        let (firstWindow, firstCanvas) = try await windowShowingTheBoard(), (secondWindow, secondCanvas) = try await windowShowingTheBoard()
        let firstGroup = try XCTUnwrap(firstCanvas.addGroup())
        let secondGroup = try XCTUnwrap(secondCanvas.addGroup())
        async let firstSave: Void = firstWindow.saveOpenDocuments()
        async let secondSave: Void = secondWindow.saveOpenDocuments()
        do { try await firstSave } catch { XCTFail("The first window's save: \(error)") }
        do { try await secondSave } catch { XCTFail("The second window's save: \(error)") }
        await firstCanvas.checkExternalChange()
        await secondCanvas.checkExternalChange()

        let board = try boardOnDisk()
        XCTAssertNotNil(board.node(withIdentifier: firstGroup))
        XCTAssertNotNil(board.node(withIdentifier: secondGroup))
        for canvas in [firstCanvas, secondCanvas] {
            XCTAssertFalse(canvas.hasExternalConflict)
            XCTAssertFalse(canvas.hasUnsavedChanges)
            XCTAssertNil(canvas.errorMessage)
            XCTAssertEqual(canvas.file.data, board.data)
        }
    }

    func testTypingInACardGoesOnWhileAnotherWindowChangesTheBoard() async throws {
        try writeBoard()
        let (_, firstCanvas) = try await windowShowingTheBoard(), (_, secondCanvas) = try await windowShowingTheBoard()
        firstCanvas.beginEditingText(of: "1000000000000001")
        firstCanvas.updateTextEdit("Typed")
        let group = try XCTUnwrap(secondCanvas.addGroup())
        XCTAssertEqual(firstCanvas.textEdit?.text, "Typed")
        firstCanvas.updateTextEdit("Typed on")
        try await firstCanvas.save()
        do { try await secondCanvas.save() } catch { XCTFail("The second window's save: \(error)") }

        let board = try boardOnDisk()
        XCTAssertEqual(board.node(withIdentifier: "1000000000000001")?.content, .text("Typed on"))
        XCTAssertNotNil(board.node(withIdentifier: group))
        XCTAssertEqual(firstCanvas.textEdit?.text, "Typed on", "The card is still being typed in.")
    }

    /// A card held under the finger while the other window writes is put down where it was let go of.
    func testACardBeingDraggedIsMovedThoughAnotherWindowChangesTheBoard() async throws {
        try writeBoard()
        let (_, firstCanvas) = try await windowShowingTheBoard(), (_, secondCanvas) = try await windowShowingTheBoard()
        let card = try XCTUnwrap(firstCanvas.file.node(withIdentifier: "1000000000000001")).frame
        let start = firstCanvas.viewport.viewFrame(forBoardFrame: card)
        let place = CGPoint(x: start.midX, y: start.midY)
        firstCanvas.beginDrag(atViewPoint: place)
        firstCanvas.continueDrag(translation: CGSize(width: 0, height: 150), atViewPoint: CGPoint(x: place.x, y: place.y + 150))
        let text = "Written in the other window"
        XCTAssertTrue(secondCanvas.perform([.setText(text, nodeIdentifier: "1000000000000001")], named: "Edit Text"))
        firstCanvas.continueDrag(translation: CGSize(width: 0, height: 300), atViewPoint: CGPoint(x: place.x, y: place.y + 300))
        firstCanvas.endDrag()

        for canvas in [firstCanvas, secondCanvas] {
            let node = try XCTUnwrap(canvas.file.node(withIdentifier: "1000000000000001"))
            XCTAssertNotEqual(node.frame.minY, card.minY)
            XCTAssertEqual(node.content, .text(text))
        }
    }

    /// Undo in one window takes back that window's edit in both; the other has no step left that would write over it.
    func testUndoOfACanvasEditShowsInTheOtherWindow() async throws {
        try writeBoard()
        let (_, firstCanvas) = try await windowShowingTheBoard(), (_, secondCanvas) = try await windowShowingTheBoard()
        let savedBoard = firstCanvas.file.data
        XCTAssertNotNil(secondCanvas.addGroup())
        XCTAssertNotNil(firstCanvas.addGroup())
        let boardWithTheSecondWindowsGroup = firstCanvas.file.nodes.count - 1
        XCTAssertFalse(secondCanvas.undoManager.canUndo)
        firstCanvas.undoAvailability.undo()
        XCTAssertEqual(firstCanvas.file.nodes.count, boardWithTheSecondWindowsGroup)
        XCTAssertEqual(secondCanvas.file.data, firstCanvas.file.data)
        XCTAssertNotEqual(firstCanvas.file.data, savedBoard, "The other window's group stays.")
    }

    func testACanvasRenamedWhileOpenInTwoWindowsGoesOnInBothAtItsNewPlace() async throws {
        try writeBoard()
        let (firstWindow, firstCanvas) = try await windowShowingTheBoard(), (secondWindow, secondCanvas) = try await windowShowingTheBoard()
        try await waitUntil("the vault to be read") { firstWindow.indexScan.hasFinished && secondWindow.indexScan.hasFinished }
        let groupBeforeMove = try XCTUnwrap(secondCanvas.addGroup())

        await firstWindow.rename(try VaultPath("Board.canvas"), to: "Plan")

        XCTAssertNil(firstWindow.errorMessage)
        let movedPath = try VaultPath("Plan.canvas")
        try await waitUntil("the second window goes on at the new place") { secondWindow.canvasSession?.path == movedPath }
        let secondCanvasNow = try XCTUnwrap(secondWindow.canvasSession)
        secondCanvasNow.isWriting = true
        let groupAfterMove = try XCTUnwrap(secondCanvasNow.addGroup())
        XCTAssertNotNil(firstCanvas.file.node(withIdentifier: groupAfterMove), "Still one board.")
        try await secondCanvasNow.save()
        try await firstCanvas.save()

        let board = try boardOnDisk(named: "Plan.canvas")
        XCTAssertNotNil(board.node(withIdentifier: groupBeforeMove))
        XCTAssertNotNil(board.node(withIdentifier: groupAfterMove))
        XCTAssertFalse(firstCanvas.hasExternalConflict)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Board.canvas").path))
    }

    // MARK: A canvas another app renamed, opened under its new name before the first window follows

    private func moveOnDisk(_ name: String, to newName: String) throws {
        try FileManager.default.moveItem(at: vault.appendingPathComponent(name), to: vault.appendingPathComponent(newName))
    }

    private func windowShowing(canvas name: String) async throws -> (window: WorkspaceModel, canvas: CanvasSession) {
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await window.openFolderAsVault(vault)
        await window.open(try VaultPath(name))
        let canvas = try XCTUnwrap(window.canvasSession)
        canvas.isWriting = true
        return (window, canvas)
    }

    private func assertIsOneBoard(_ firstCanvas: CanvasSession, _ secondCanvas: CanvasSession, file: StaticString = #filePath, line: UInt = #line) throws {
        for (edited, other) in [(firstCanvas, secondCanvas), (secondCanvas, firstCanvas)] {
            let group = try XCTUnwrap(edited.addGroup(), file: file, line: line)
            XCTAssertNotNil(other.file.node(withIdentifier: group), "An edit in one window shows in the other.", file: file, line: line)
        }
    }

    /// The first window took the second one's board for one of a file that is gone, and one file had two boards again.
    func testACanvasOpenedUnderItsNewNameIsOneBoardOnceTheOtherWindowFollows() async throws {
        try await followACanvasOpenedUnderItsNewName(isSavedBeforeFollowing: false)
    }

    func testACanvasSavedUnderItsNewNameIsOneBoardOnceTheOtherWindowFollows() async throws {
        try await followACanvasOpenedUnderItsNewName(isSavedBeforeFollowing: true)
    }

    private func followACanvasOpenedUnderItsNewName(isSavedBeforeFollowing: Bool) async throws {
        try writeBoard()
        let (firstWindow, firstCanvas) = try await windowShowingTheBoard()
        try moveOnDisk("Board.canvas", to: "Plan.canvas")
        let (secondWindow, secondCanvas) = try await windowShowing(canvas: "Plan.canvas")
        let group = try XCTUnwrap(secondCanvas.addGroup())
        if isSavedBeforeFollowing { try await secondCanvas.save() }

        firstCanvas.followFile(to: try VaultPath("Plan.canvas"))

        try await waitUntil("the first window shows the second one's group") { firstCanvas.file.node(withIdentifier: group) != nil }
        try assertIsOneBoard(firstCanvas, secondCanvas)
        do { try await firstCanvas.save(); try await secondCanvas.save() } catch { XCTFail("A save was refused: \(error)") }
        XCTAssertEqual(try boardOnDisk(named: "Plan.canvas").data, firstCanvas.file.data)
        XCTAssertFalse(firstCanvas.hasExternalConflict || secondCanvas.hasExternalConflict)
        withExtendedLifetime((firstWindow, secondWindow)) {} // Open until here, as the person has them.
    }

    /// Edits of both boards cannot be one board's: one window's reach the file, the other's are asked about, and at every
    /// moment each is in the file or in a draft of its own.
    func testEditsOfBothBoardsOfARenamedCanvasAreKept() async throws {
        try writeBoard()
        let (firstWindow, firstCanvas) = try await windowShowingTheBoard()
        try moveOnDisk("Board.canvas", to: "Plan.canvas")
        let (secondWindow, secondCanvas) = try await windowShowing(canvas: "Plan.canvas")
        let firstGroup = try XCTUnwrap(firstCanvas.addGroup()), secondGroup = try XCTUnwrap(secondCanvas.addGroup())

        firstCanvas.followFile(to: try VaultPath("Plan.canvas"))

        try await waitUntil("one window's edits are asked about") { firstCanvas.hasExternalConflict || secondCanvas.hasExternalConflict }
        for window in [firstWindow, secondWindow] {
            let isSafe = await window.keepUnsavedTextInDrafts()
            XCTAssertTrue(isSafe)
        }
        let drafts = await processServices.unsavedDrafts.drafts(inVault: try XCTUnwrap(firstWindow.currentVaultIdentifier))
        let boardsKept = try drafts.map { draft in try CanvasFile(data: draft.contents) } + [boardOnDisk(named: "Plan.canvas")]
        for group in [firstGroup, secondGroup] {
            XCTAssertTrue(boardsKept.contains { board in board.node(withIdentifier: group) != nil }, "The edit is in no file and no draft.")
        }

        try await (firstCanvas.hasExternalConflict ? firstCanvas : secondCanvas).reload()
        try await waitUntil("both windows show the file's version") { firstCanvas.file.data == secondCanvas.file.data }
        XCTAssertFalse(firstCanvas.hasExternalConflict || secondCanvas.hasExternalConflict)
        try assertIsOneBoard(firstCanvas, secondCanvas)
    }

    /// Another canvas takes the place of a deleted one that is still open with edits: these stay out of its board and of its
    /// draft. Once they are given up the window shows the canvas that is there now, as one board with the other window.
    func testEditsOfACanvasWhoseFileIsGoneStayApartUntilTheyAreAnswered() async throws {
        try writeBoard()
        try Data(#"{"nodes":[{"id":"2000000000000001","type":"text","text":"Old plan","x":0,"y":0,"width":250,"height":200}],"edges":[]}"#.utf8)
            .write(to: vault.appendingPathComponent("Plan.canvas"))
        let (firstWindow, firstCanvas) = try await windowShowingTheBoard()
        let (secondWindow, secondCanvas) = try await windowShowing(canvas: "Plan.canvas")
        let group = try XCTUnwrap(secondCanvas.addGroup())
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Plan.canvas"))
        try moveOnDisk("Board.canvas", to: "Plan.canvas")

        let planPath = try VaultPath("Plan.canvas")
        firstCanvas.followFile(to: planPath)

        try await waitUntil("the edits of the deleted canvas are asked about") { secondCanvas.hasExternalConflict }
        XCTAssertNil(firstCanvas.file.node(withIdentifier: group))
        XCTAssertNotNil(firstCanvas.addGroup())
        try await firstCanvas.save()
        XCTAssertFalse(firstCanvas.hasExternalConflict)
        XCTAssertNotNil(secondCanvas.file.node(withIdentifier: group))
        let isSafe = await secondWindow.keepUnsavedTextInDrafts()
        XCTAssertTrue(isSafe)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: try XCTUnwrap(secondWindow.currentVaultIdentifier))
        XCTAssertEqual(drafts.map(\.contents), [secondCanvas.file.data])
        XCTAssertFalse(drafts.contains { draft in draft.path == planPath }, "Its draft is not the other canvas's.")

        try await secondCanvas.reload()
        XCTAssertEqual(secondCanvas.file.data, firstCanvas.file.data)
        try assertIsOneBoard(firstCanvas, secondCanvas)
        withExtendedLifetime(firstWindow) {} // Open until here, as the person has it.
    }

    // MARK: A canvas in two windows during a move, and one read during a save

    /// A window that opened the canvas once the move had begun was not held, and its save landed in the middle of the move.
    func testAWindowThatOpensACanvasDuringAMoveSavesItOnceTheMoveIsOver() async throws {
        try writeBoard()
        let (firstWindow, firstCanvas) = try await windowShowingTheBoard()
        let hold = firstCanvas.holdSaves(clock: LiveApplicationClock())
        let (secondWindow, secondCanvas) = try await windowShowingTheBoard()
        let group = try XCTUnwrap(secondCanvas.addGroup())
        let save = Task { try await secondCanvas.save() }

        try await expectThroughout(seconds: 1.5, "nothing is written during the move") { try self.boardOnDisk().node(withIdentifier: group) == nil }

        firstCanvas.releaseSaves(heldBy: hold)
        try await save.value
        XCTAssertNotNil(try boardOnDisk().node(withIdentifier: group))
        withExtendedLifetime((firstWindow, secondWindow)) {} // Open until here, as the person has them.
    }

    /// The save that follows the move in one window must not wait for the hold of the other, which ends after it.
    func testARenameTakesInAnEditMadeMeanwhileOnACanvasOfTwoWindowsAtOnce() async throws {
        try Data(##"{"nodes":[{"id":"1000000000000001","type":"file","file":"Lecture.md","x":0,"y":0,"width":400,"height":400}],"edges":[]}"##.utf8)
            .write(to: vault.appendingPathComponent("Board.canvas"))
        // Many linking notes make the move long enough to edit the canvas during it.
        for number in 1...40 { try Data("[[Lecture]]".utf8).write(to: vault.appendingPathComponent("Linker \(number).md")) }
        let (firstWindow, firstCanvas) = try await windowShowingTheBoard(), (secondWindow, secondCanvas) = try await windowShowingTheBoard()
        try await waitUntil("the vault to be read") { firstWindow.indexScan.hasFinished && secondWindow.indexScan.hasFinished }
        firstWindow.vaultSettings.updatesLinksAutomatically = true

        // The edit must fall between the file leaving its old place and the end of the move: tried again where it came too late.
        var name = "Lecture", groupAddedDuringMove: String?
        for _ in 0..<6 where groupAddedDuringMove == nil {
            let newName = name == "Lecture" ? "Talk" : "Lecture"
            let oldPath = try VaultPath(name + ".md"), oldLocation = vault.appendingPathComponent(name + ".md")
            let start = ContinuousClock.now
            let rename = Task { @MainActor in await firstWindow.rename(oldPath, to: newName) }
            while FileManager.default.fileExists(atPath: oldLocation.path), start.duration(to: .now) < .seconds(10) { await Task.yield() }
            if firstCanvas.moveHold != nil { groupAddedDuringMove = secondCanvas.addGroup() }
            await rename.value
            XCTAssertLessThan(start.duration(to: .now), .seconds(20), "A save waited for the other window's hold.")
            XCTAssertNil(firstWindow.errorMessage)
            name = newName
        }
        let group = try XCTUnwrap(groupAddedDuringMove, "Every move ended before the canvas could be edited.")
        try await firstCanvas.save()
        try await secondCanvas.save()
        let board = try boardOnDisk()
        XCTAssertEqual(board.node(withIdentifier: "1000000000000001")?.content, .file(path: name + ".md", subpath: nil))
        XCTAssertNotNil(board.node(withIdentifier: group))
        for canvas in [firstCanvas, secondCanvas] {
            XCTAssertFalse(canvas.hasExternalConflict)
            XCTAssertNil(canvas.errorMessage)
            XCTAssertEqual(canvas.file.data, board.data)
        }
    }

    /// The new window had read the file just before the first one saved, and put the first back to that version, without its
    /// undo history.
    func testAWindowThatReadTheCanvasBeforeASaveLeavesTheSavedBoardAsItIs() async throws {
        try writeBoard()
        let boardBeforeSave = try boardOnDisk().data
        let (firstWindow, firstCanvas) = try await windowShowingTheBoard()
        let group = try XCTUnwrap(firstCanvas.addGroup())
        try await firstCanvas.save()
        let savedBoard = firstCanvas.file.data
        let secondWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await secondWindow.openFolderAsVault(vault)
        // Its first read gives the version before the save, as one that ended just before the save did.
        let earlierReads = Mutex([boardBeforeSave])
        let store = VaultStore(root: vault) { location in
            if let earlierVersion = earlierReads.withLock({ versions in versions.popLast() }) { return earlierVersion }
            return try Data(contentsOf: location)
        }

        let secondCanvas = try await secondWindow.openCanvasSession(at: try VaultPath("Board.canvas"), store: store)

        XCTAssertTrue(earlierReads.withLock(\.isEmpty), "The canvas was read from the store of the test.")
        XCTAssertEqual(firstCanvas.file.data, savedBoard)
        XCTAssertTrue(firstCanvas.undoManager.canUndo, "The first window's steps still fit its board.")
        XCTAssertEqual(secondCanvas.file.data, savedBoard)
        XCTAssertFalse(firstCanvas.hasUnsavedChanges || secondCanvas.hasUnsavedChanges)
        XCTAssertFalse(firstCanvas.hasExternalConflict || secondCanvas.hasExternalConflict)
        firstCanvas.undoAvailability.undo()
        XCTAssertNil(secondCanvas.file.node(withIdentifier: group))
        withExtendedLifetime(firstWindow) {} // Open until here, as the person has it.
    }

    /// The other way round: another app wrote the canvas and the first window has not heard of it.
    func testAWindowThatOpensACanvasAnotherAppChangedShowsTheNewVersionInBoth() async throws {
        try writeBoard()
        let (firstWindow, firstCanvas) = try await windowShowingTheBoard()
        let newVersion = Data(#"{"nodes":[],"edges":[]}"#.utf8)
        try newVersion.write(to: vault.appendingPathComponent("Board.canvas"))
        let (secondWindow, secondCanvas) = try await windowShowingTheBoard()
        XCTAssertEqual(secondCanvas.file.data, newVersion)
        XCTAssertEqual(firstCanvas.file.data, newVersion)
        withExtendedLifetime((firstWindow, secondWindow)) {} // Open until here, as the person has them.
    }
}
