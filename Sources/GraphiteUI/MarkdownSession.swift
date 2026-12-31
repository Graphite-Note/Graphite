/**
 * File: MarkdownSession.swift
 * ---------------------------
 * Layer: UI
 * Description: An open note: its text, saving, conflicts, drafts of what cannot be saved, and queued insertions.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.49
 * Date: 31/12/2026
 */

import Foundation
import Observation
import GraphiteCore

@MainActor @Observable
final class MarkdownSession {
    /// The largest note that opens in the editor; a larger one opens read-only (`OversizedNoteDocument`).
    static let maximumEditableBytes = 8 * 1_048_576
    /// The largest note that Edit Anyway loads into the editor, for trimming.
    static let maximumBytesEditableAnyway = 32 * 1_048_576
    /// The most of its file this session reads again: more than `maximumEditableBytes` after Edit Anyway.
    @ObservationIgnored var maximumBytesRead = MarkdownSession.maximumEditableBytes
    /// Another app took the file past `maximumBytesRead`, so the text shown is an old version.
    @ObservationIgnored private(set) var fileOutgrewEditor = false
    /// The note's place in the vault. It changes only as the file moves (`followFile(to:)`), so
    /// closures read it when they run rather than keeping it.
    private(set) var path: VaultPath
    let store: VaultStore
    private let didSave: @MainActor (VaultPath) -> Void
    var text: String {
        get { exactText.string }
        set { exactText = ExactText(newValue) }
    }
    /// `text` for what follows its changes, such as a view's `task(id:)`: comparing it is quick in every language.
    private(set) var exactText: ExactText {
        didSet {
            guard exactText != oldValue else { return }
            let newOpeningHeading = InlineTitleVisibility.openingHeading(of: text)
            if newOpeningHeading != openingHeading { openingHeading = newOpeningHeading }
            editVersion += 1
            readingViewSteps.noteTextChanged()
            if isTakingSharedText, viewModeSwitch.mode == .reading { readingText.showOnceTypingPauses(exactText) } else { readingText.show(exactText) }
            guard !isTakingSharedText else { return }
            recordInHistory(changeFrom: oldValue.string)
            shareText()
        }
    }
    /// `exactText` as the reading view shows it: typing in another place of the note reaches it once it pauses.
    @ObservationIgnored let readingText: ReadingText
    /// The heading the text opens with (`InlineTitleVisibility.openingHeading(of:)`), set only when it changes: the note's
    /// pane reads it to leave out a title that repeats it, and reading the text there rebuilt the pane at every keystroke.
    private(set) var openingHeading: String?
    /// The open notes of every window, where this note's other sessions are found; nil for a
    /// session alone, as in tests.
    @ObservationIgnored let openNotes: OpenNoteFiles?
    /// This note's key among the open notes.
    @ObservationIgnored var fileKey: String
    /// Set while the text comes from another session of the note, so it is not sent back.
    @ObservationIgnored private var isTakingSharedText = false
    /// What the note's other places changed, for this one's editor to have the same history of Undo.
    @ObservationIgnored let stepsMadeElsewhere = NoteStepsMadeElsewhere()
    /// The note's one history of Undo on the iPad and the iPhone, the same object in all its places. Empty on the Mac, whose
    /// text views keep one each, with the same steps (`stepsMadeElsewhere`).
    @ObservationIgnored var history = NoteHistory()
    /// What the editor of this place is about to change in `text`; nil for a change made without it.
    @ObservationIgnored var editOfEditor: NoteHistory.Edit?
    /// What was changed in the note while it was read, for the window's Undo.
    @ObservationIgnored let readingViewSteps = ReadingViewSteps()
    /// Also counts queued insertions, so an asynchronous reload cannot erase work the
    /// editor has not applied yet, or an edit followed by an undo back to the same text.
    private(set) var editVersion = 0
    var selection = NSRange(location: 0, length: 0)
    /// Reading view, Live Preview, or source mode, as for an Obsidian tab. The new mode is stored, and the switch made,
    /// before observers hear of it: SwiftUI can draw the note's pane at once from inside that notice, which Observation
    /// sends before a stored property changes, and a pane drawn there read the mode it was leaving and was not drawn again,
    /// the reading view left on screen in source mode (Docs/Editor-scrolling-todo.md).
    var viewMode: NoteViewMode {
        get {
            access(keyPath: \.viewMode)
            return viewModeSwitch.mode
        }
        set {
            // The editor's place is read now, while the editor is still in its window: SwiftUI takes it off screen only
            // after the reading view asked where to start (on the phone about half a second later, once the switch's
            // animation ended, and out of its window, where no line is at its top), so the reading view opened at a
            // stale place or at the note's top (the iPhone review of 2026-12-02).
            let wasReading = viewModeSwitch.mode == .reading
            let isReturn = wasReading != (newValue == .reading) && viewArrival.isReturn(to: newValue)
            if newValue == .reading, !wasReading, !isReturn { recordEditorPlace?() }
            // The picture goes with the first change away from reading too, before the reading view has shown anything.
            if newValue != .reading { editorPicture.drop() } else if !wasReading, !isReturn { editorPicture.take() }
            let change = isReturn ? viewModeSwitch.returnToShownView(newValue) : leaveView(for: newValue)
            if case .leftReading(let topLocation) = change { savedScrollLocation = topLocation }
            if isReturn { viewArrival.end() }
            if change != .unchanged {
                if newValue == .source { mediaPlayers.pauseAll() }
                // A note made while it opened in the reading view asked to start editing once shown. The person chose a
                // view since, so the request is stale: switching to Live Preview or Source never raises the keyboard
                // by itself, only a tap in the text does.
                startsEditingWhenShown = false
                didChangeViewMode?(newValue)
            }
            withMutation(keyPath: \.viewMode) {}
        }
    }
    @ObservationIgnored private var viewModeSwitch = NoteViewModeSwitch()
    /// The view left in a switch, on screen until the other has its text and pictures.
    @ObservationIgnored private(set) lazy var viewArrival = NoteViewArrival(undrawnContent: blockViews.undrawnContent, clock: LiveApplicationClock())

    /// Makes the switch to `newMode`. The view left stays on screen until the other has arrived, unless it shows nothing,
    /// as in a note not on screen. An editor left on the iPhone and the iPad leaves its picture instead (`editorPicture`).
    private func leaveView(for newMode: NoteViewMode) -> NoteViewModeChange {
        let formerMode = viewModeSwitch.mode
        var hasShownText = false
        let change = viewModeSwitch.switchMode(to: newMode, readingTopLocation: { readingPosition.topLocation() }, shownText: {
            let snapshot = formerMode == .reading ? readingPosition.switchSnapshot() : editorSwitchSnapshot?()
            hasShownText = snapshot != nil
            return snapshot
        })
        #if os(macOS)
        let staysOnScreen = (formerMode == .reading) != (newMode == .reading)
        #else
        let staysOnScreen = formerMode == .reading
        #endif
        if hasShownText, staysOnScreen { viewArrival.keep(formerMode) }
        return change
    }

    /// The players of the note's videos and recordings, which Live Preview and the reading view share, so one that plays
    /// goes on, from where it was, as the note switches between them. Source mode shows no player and pauses them.
    @ObservationIgnored let mediaPlayers = ReadingMediaPlayers()
    /// What the editor showed, over the reading view until that has its text.
    @ObservationIgnored let editorPicture = EditorPictureDuringSwitch()
    /// Tells the workspace a switch to remember, after the note opened in its view.
    @ObservationIgnored var didChangeViewMode: ((NoteViewMode) -> Void)?

    /// Where the reading view starts, once, after the note switched from writing or opened where it was left.
    /// Whether the reading view about to be shown places the editor's text where it was (`NoteViewModeSwitch`).
    var readingStartsAtShownText: Bool { viewModeSwitch.readingStartsAtShownText }

    func takeReadingStart() -> NoteViewStart? {
        viewModeSwitch.takeReadingStart(editorTopLocation: savedScrollLocation)
    }

    /// Where the editor starts, once, after the note switched from reading.
    func takeEditingStart() -> NoteViewStart? {
        viewModeSwitch.takeEditingStart()
    }
    /// Link and tag suggestions at the cursor.
    let completion = CompletionModel()
    /// The table just inserted on the phone in Live Preview, whose view edits its first cell.
    @ObservationIgnored let newTableCellEditing = NewTableCellEditing()
    /// Where the Properties panel is asked for a new property's name, or to put the keyboard on a value.
    @ObservationIgnored let propertyEntry = PropertyEntryRequest()
    /// The picture picker of one of the note's properties, kept while the panel's rows are made again.
    @ObservationIgnored let propertyPictures = PropertyPictureRequest()
    var errorMessage: String?
    @ObservationIgnored private var failedFileCheck = FailedFileCheck()
    @ObservationIgnored private var failedSave = FailedFileCheck()
    var hasExternalConflict = false
    /// The character at the top of the editor when it last closed, so a tab shows the
    /// note where it was left; nil at the top.
    @ObservationIgnored var savedScrollLocation: Int?
    /// Set by the editor while it shows the note: records the character at its top in
    /// `savedScrollLocation` now, as it does when it closes.
    @ObservationIgnored var recordEditorPlace: (@MainActor () -> Void)?
    /// Set by the editor while it shows the note: the paragraphs it shows, for the reading view to show them where they
    /// were, nil while a jump of the editor has not landed.
    @ObservationIgnored var editorSwitchSnapshot: (@MainActor () -> NoteViewSwitchSnapshot?)?

    /// Where the note is shown, to open it there again after Graphite quits: the character
    /// at the top of the view, in the reading view or the editor, and the cursor.
    func placeToRemember() -> NotePlace {
        recordEditorPlace?()
        let topLocation: Int?
        if viewMode != .reading {
            topLocation = savedScrollLocation
        } else if readingPosition.hasLaidOutBlocks {
            // Laid out at the very top is a place too: the start.
            topLocation = readingPosition.topLocation() ?? 0
        } else {
            topLocation = savedScrollLocation
        }
        return NotePlace(topLocation: topLocation ?? 0, selectionLocation: selection.location, selectionLength: selection.length)
    }

    /// Opens the note where it was left: the editor and the reading view start at the line
    /// that was at the top, and the cursor is where it was. A place beyond the note's end,
    /// as after another app shortened it, is kept within the note.
    func returnTo(_ place: NotePlace) {
        let textLength = (text as NSString).length
        let topLocation = min(max(place.topLocation, 0), textLength)
        savedScrollLocation = topLocation > 0 ? topLocation : nil
        // The reading view starts at that line too, when the note opens in reading view.
        viewModeSwitch.startsReadingWhereEditorWas(topLocation > 0)
        let selectionLocation = min(max(place.selectionLocation, 0), textLength)
        selection = NSRange(location: selectionLocation, length: min(max(place.selectionLength, 0), textLength - selectionLocation))
    }
    /// Whether the person has put the cursor somewhere in this note since it opened; until
    /// then, quotes from a PDF go to the end of the note rather than its top.
    @ObservationIgnored var hasPlacedCursor = false
    /// Whether the editor should start editing as soon as it shows, as for a note just
    /// created. Observed, so an editor already on screen notices it. A switch of the note's view ends the request.
    var startsEditingWhenShown = false
    /// Whether the editor puts the cursor in the phone's inline title with the name selected once it shows, as for a
    /// note New Note just made as "Untitled" (`WorkspaceModel.createUntitledNote`).
    var namesTitleWhenShown = false
    /// Whether the note's editor is taking typing. On a phone the bar that moves between
    /// files gives way to the keyboard's own toolbar meanwhile, also with a hardware
    /// keyboard, where the toolbar shows alone and no keyboard notification says so.
    var isTyping = false
    /// Whether the cursor stands beside a line of photos, whose place in the text says less than where it is drawn.
    var isCursorBesidePictures = false
    /// The find bar to open once the editor shows, with replace or without, for Obsidian's
    /// "Search current file" from the command palette.
    var findRequest: FindRequest?

    enum FindRequest {
        case find, findAndReplace
        #if os(macOS)
        /// Edit › Find Next, Find Previous and Use Selection for Find, which the find bar's search answers.
        case next, previous, useSelection
        #endif
    }

    /// A selection a community plugin set without changing the text (Advanced URI puts the
    /// cursor at the end of the note it appended to); the editor on screen takes it.
    var selectionRequest: NSRange?

    /// The last heading or match request an editor or reading view of this note showed,
    /// so switching tabs or views does not jump to it again.
    @ObservationIgnored var handledHeadingScrollToken: UUID?
    /// The last reading-view build of this note, so switching from editing back to reading shows it at once.
    @ObservationIgnored let readingBlocksCache = ReadingBlocksCache()
    @ObservationIgnored let readingPosition = ReadingPosition()
    /// The colour the reading view's Highlight writes: the one chosen last there, nil for the theme's own.
    @ObservationIgnored var readingHighlightColor: HighlightColor?
    /// Whether the note's editor can undo or redo. It follows the text view's own history
    /// while an editor shows the note, and nothing otherwise.
    @ObservationIgnored let undoAvailability = UndoAvailability()
    /// Insertions waiting for the editor view, which applies them one at a time so native
    /// undo stays intact. Each range is in the text as it will be once every earlier
    /// insertion in the queue is applied, so requests made before the editor catches up,
    /// such as several images dropped together, all land where they were aimed.
    private var pendingInsertions: [EditorInsertion] = []
    /// The next insertion for the editor to apply.
    var pendingInsertion: EditorInsertion? { pendingInsertions.first }
    private(set) var savedText: String {
        get { exactSavedText.string }
        set { exactSavedText = ExactText(newValue) }
    }
    private var exactSavedText: ExactText
    /// Foundation's UTF-8 decoding drops a leading byte-order mark, so it is remembered and
    /// written back: saving must not change bytes the person did not edit.
    private(set) var hasByteOrderMark: Bool
    /// The version of the file the text was made over.
    private(set) var revision: FileRevision
    var activeSave: Task<Void, Error>?
    /// The last attachment a paste or drop is saving into this note. Each saves after the one
    /// before it, so the files of one drop are embedded in the order dropped rather than in
    /// the order their saves happen to end (three files dropped at once came out reordered).
    @ObservationIgnored var lastAttachmentSave: Task<Void, Never>?
    /// What was put in last without an editor (`MarkdownSession.placeOfPaste`).
    @ObservationIgnored var lateInsertion: LateInsertion?
    /// Where text that cannot reach the file waits, outside the vault; nil for a session
    /// that is not a tab's, as in tests.
    @ObservationIgnored var draftKeeper: DocumentDraftKeeper?
    /// The edit the draft on disk holds, nil when this session has no draft there.
    @ObservationIgnored var draftEditVersion: Int?
    var isSaving: Bool { activeSave != nil }
    /// Whether the file was to be looked at while this session's save ran.
    @ObservationIgnored var wasFileReportedDuringSave = false
    /// The folder of the vault the note is in.
    var vaultRoot: URL { store.root }
    var hasUnsavedChanges: Bool { exactText != exactSavedText || !pendingInsertions.isEmpty }

    init(path: VaultPath, snapshot: FileSnapshot, store: VaultStore, openNotes: OpenNoteFiles? = nil,
         didSave: @escaping @MainActor (VaultPath) -> Void) throws {
        guard let decoded = NoteTextEncoding.decode(snapshot.data) else { throw NoteTextEncoding.unreadableText(of: "This note", snapshot.data) }
        self.path = path; self.store = store; self.didSave = didSave
        exactText = ExactText(decoded.text); exactSavedText = ExactText(decoded.text)
        readingText = ReadingText(ExactText(decoded.text), clock: LiveApplicationClock())
        openingHeading = InlineTitleVisibility.openingHeading(of: decoded.text)
        hasByteOrderMark = decoded.hasByteOrderMark; revision = snapshot.revision
        self.openNotes = openNotes
        fileKey = OpenNoteFiles.key(for: try path.url(in: store.root))
        // Open in another window already: this one shows its text, edits not saved yet included.
        // A session that holds no edit and read an older version of the file (a closed tab's session,
        // released a few seconds later, while another app wrote the note) takes this fresh read
        // instead: its text would bring the old version back, and a save would write it over the file.
        let openSession = openNotes?.register(self, file: fileKey)
        if let openSession { history = openSession.history }
        if let openSession, openSession.hasUnsavedChanges || openSession.revision == revision {
            takeSharedText(openSession.text)
            takeSavedState(of: openSession)
        } else {
            if let openSession { recordInHistory(changeFrom: openSession.text) }
            shareText(); shareSavedState()
        }
    }

    // MARK: One note in several windows

    var siblings: [MarkdownSession] { openNotes?.siblings(of: self, file: fileKey) ?? [] }

    private func shareText() {
        let siblings = siblings
        let step = stepsMadeElsewhere.takeStep(leadingTo: text, isShared: !siblings.isEmpty)
        for sibling in siblings {
            // The file of one place can have become that of another: their text is one from here on, and so is its history.
            sibling.history = history
            sibling.takeStep(step)
        }
        refreshUndoAvailability()
    }

    /// Takes a step of another session of the note. An editor on screen takes it in at once, as the next Undo can be its own,
    /// but after an insertion that still waits for it: that one's place is in the text the editor shows now.
    func takeStep(_ step: NoteStepsMadeElsewhere.Step) {
        takeSharedText(step.text)
        stepsMadeElsewhere.append(step)
        if stepsMadeElsewhere.undoManager != nil, pendingInsertions.isEmpty { showTextFromElsewhere?() }
    }

    /// Shows the text another session of the note has; its editor applies the difference.
    private func takeSharedText(_ sharedText: String) {
        isTakingSharedText = true
        takeTextMadeElsewhere(sharedText)
        isTakingSharedText = false
    }

    /// After a save or a reload: the other sessions of the note know what is on disk now, so
    /// their next save expects this revision and nothing is left for them to save.
    private func shareSavedState() {
        for sibling in siblings { sibling.takeSavedState(of: self) }
    }

    private func takeSavedState(of session: MarkdownSession) {
        savedText = session.savedText
        hasByteOrderMark = session.hasByteOrderMark
        revision = session.revision
        // Settled in one pane or window, the question goes from the others, with its message.
        if hasExternalConflict, !session.hasExternalConflict { hasExternalConflict = false; errorMessage = nil }
        letGoOfFailedSave()
        // The other one has just read or written the file. This one's own look at it ends without an answer when that came first,
        // and "there is no such file" stayed over a note that was there again.
        if !hasExternalConflict, failedFileCheck.end(whileShowing: errorMessage) { errorMessage = nil }
    }

    /// The message of a save that failed goes once the file has the text, or the text is what the file had.
    private func letGoOfFailedSave() {
        if !hasExternalConflict, failedSave.end(whileShowing: errorMessage) { errorMessage = nil }
    }

    /// Saves the current text. A save already in flight is awaited first, so autosave,
    /// navigation, and the keyboard shortcut never race or report a spurious error.
    func save() async throws {
        try await waitForSavesInFlight()
        // A move let go of this session while it waited; what it had is in a copy by then.
        guard !wasLeftBehindByMove else { return }
        bringWaitingTextIntoNote()
        guard hasUnsavedChanges else {
            // Undone back to what the file holds: there is nothing left to bring back.
            discardDraft()
            letGoOfLostFile()
            for session in [self] + siblings { session.letGoOfFailedSave() }
            return
        }
        guard !hasExternalConflict else {
            await keepUnsavedTextInDraft()
            throw GraphiteError.conflict
        }
        let textToSave = text
        willReplaceSavedText?(savedText, .bySave)
        let dataToSave = NoteTextEncoding.encode(textToSave, hasByteOrderMark: hasByteOrderMark)
        let saveTask = Task { [store, path, revision, hasLostFileToMove] in
            // Another note has this path now, so the text starts a file of its own beside it.
            let target = hasLostFileToMove ? try await store.separateCopyPath(of: path, fileExtension: "md") : path
            let newRevision = try await store.save(dataToSave, at: target, expecting: hasLostFileToMove ? .absent : .revision(revision))
            self.revision = newRevision
            self.savedText = textToSave
            // Before anyone waiting for this save resumes: another window's save of the note,
            // waiting for this one, must expect the new revision.
            self.shareSavedState()
            if hasLostFileToMove { try self.goOnInCopy(at: target) }
            // A move waiting for this save plans the note's links again only if it knows of it.
            self.didSave(self.path)
        }
        activeSave = saveTask
        defer { end(saveTask) }
        do {
            try await saveTask.value
            // A note can grow past what opens again; better said now than when it will not open.
            errorMessage = dataToSave.count > Self.maximumEditableBytes ? Self.grownTooLargeMessage : nil
            // Text typed during the save is not in the file yet: its draft stays until it is.
            if !hasUnsavedChanges { discardDraft() }
        } catch {
            if error as? GraphiteError == .conflict, !hasLostFileToMove { hasExternalConflict = true }
            errorMessage = hasLostFileToMove ? Self.lostFileMessage : error.localizedDescription
            failedSave.reported(errorMessage)
            await keepUnsavedTextInDraft()
            throw error
        }
    }

    /// Another window's save of the note is awaited too: it sets the revision this one expects.
    /// So is a move of the file, with what the text needs from it (`waitForMove`).
    func waitForSavesInFlight() async throws {
        var awaitedSaves: Set<Task<Void, Error>> = []
        while true {
            if let moveHold = ([self] + siblings).lazy.compactMap(\.moveHold).first {
                bringWaitingTextIntoNote()
                guard hasUnsavedChanges else { return } // Nothing to write, so nothing to wait for.
                try await waitForMove(holding: moveHold)
                continue
            }
            let savesRunning = ([activeSave] + siblings.map(\.activeSave)).compactMap { save in save }
            guard let previousSave = savesRunning.first(where: { save in !awaitedSaves.contains(save) }) else { return }
            awaitedSaves.insert(previousSave)
            _ = try? await previousSave.value
            // Whichever waiter resumes first clears the finished save. Awaiting a finished
            // task does not suspend, so a waiter that left it in place would spin on the
            // main actor and the saver that owns it would never run again.
            if activeSave == previousSave { activeSave = nil }
        }
    }

    func checkExternalChange(keepsTypedText: Bool = false) async {
        guard !hasLostFileToMove else { return }
        // What the file must hold is known once the save has ended, which looks at it again then: a change that came just
        // after the save's own was not shown, and what was typed next brought the question about two versions.
        // A move that holds the saves looks at the file itself, and so does Graphite's own write (`takeInWriteMadeByGraphite`).
        if let savingSession = ([self] + siblings).first(where: \.isSaving) {
            if !keepsTypedText, savingSession.moveHold == nil { savingSession.wasFileReportedDuringSave = true }
            return
        }
        let revisionBeforeRead = revision
        do {
            let snapshot = try await store.read(path, maximumBytes: maximumBytesRead)
            guard !isSaving, revision == revisionBeforeRead else { return }
            guard snapshot.revision != revision else {
                // The file went back to the version these edits were made over, so the
                // conflict is over and the edits can be saved.
                if hasExternalConflict {
                    hasExternalConflict = false
                    errorMessage = nil
                    try? await save() // A failure shows in the banner, and the draft keeps the text.
                } else if failedFileCheck.end(whileShowing: errorMessage) { errorMessage = nil }
                return
            }
            // The last keys in a table's cell are not in the text yet: the cell would take the file's words over them.
            bringWaitingTextIntoNote()
            if hasUnsavedChanges {
                let wasSaveRefused = hasExternalConflict
                if keepsTypedText, takeInChange(of: snapshot) {
                    if wasSaveRefused { try? await save() } // A failure shows in the banner, and the draft keeps the text.
                    return
                }
                showConflict()
                await keepUnsavedTextInDraft()
            } else { try adopt(snapshot) }
        } catch GraphiteError.oversized {
            guard !isSaving, revision == revisionBeforeRead else { return }
            await checkFileTooLargeToRead()
        } catch {
            guard !isSaving, revision == revisionBeforeRead else { return }
            failedFileCheck.report(error, in: &errorMessage)
        }
    }

    /// The file is larger than this session reads, so it is hashed instead, a megabyte at a time.
    /// The session's own save may have made it that large, which is no change. Another app's
    /// version is a conflict under text not saved, and otherwise opens read-only in the tab.
    private func checkFileTooLargeToRead() async {
        let revisionBeforeRead = revision
        guard let fileRevision = try? await store.revision(of: path) else { return } // Cannot be looked at now: the next check tries again.
        guard !isSaving, revision == revisionBeforeRead, fileRevision != revision else { return }
        if hasUnsavedChanges {
            showConflict()
            await keepUnsavedTextInDraft()
        } else {
            fileOutgrewEditor = true
        }
    }

    func reload() async throws {
        guard !hasLostFileToMove else { throw GraphiteError.conflict }
        let versionBeforeRead = editVersion
        let revisionBeforeRead = revision
        guard try await store.fileExists(path) else { throw Self.removedExternallyError }
        let snapshot = try await store.read(path, maximumBytes: maximumBytesRead)
        guard editVersion == versionBeforeRead, revision == revisionBeforeRead, !isSaving else {
            showConflict()
            await keepUnsavedTextInDraft()
            throw GraphiteError.conflict
        }
        try adopt(snapshot)
    }

    // MARK: A move of the note's file (`MarkdownSessionMoves.swift`)

    /// Set when a move could not take this session along, so it never writes again.
    @ObservationIgnored var wasLeftBehindByMove = false
    /// Where the move that left this session behind put the note's file, for a picture pasted here meanwhile.
    @ObservationIgnored var filePathAfterMove: VaultPath?
    /// The text a move of the note's file took from one of its places to write it (`WorkspaceModel.unsavedEdits`).
    @ObservationIgnored var textCopiedByMove: String?
    /// The move of the note's file that its saves wait for.
    @ObservationIgnored var moveHold: SavesHeldDuringMove?
    @ObservationIgnored var longestWaitForMove = SavesHeldDuringMove.longestWaitOfSave
    /// Set when another note's move took this session's path. What it holds is another text,
    /// which is never written there: its next save starts a file beside it (`save`).
    @ObservationIgnored var hasLostFileToMove = false
    /// Tells the session's window: the session goes on in the copy at this path, or, with
    /// nothing to keep (nil), is over, and its tab shows the moved note.
    @ObservationIgnored var didLoseFileToMove: (@MainActor (MarkdownSession, VaultPath?) -> Void)?

    func takeMovedFile(at newLocation: URL, fileKey newFileKey: String) {
        guard let newPath = WorkspaceModel.vaultPath(for: newLocation, root: store.root) else { return }
        openNotes?.moveSession(self, fromFile: fileKey, toFile: newFileKey)
        fileKey = newFileKey
        if draftEditVersion != nil { draftKeeper?.moveDraft(to: newPath) }
        draftKeeper = draftKeeper?.following(to: newPath)
        path = newPath
    }

    /// A draft's edits are made over `revision`, so saves expect that version and no newer one.
    func expectRevision(_ revision: FileRevision) {
        self.revision = revision
    }

    /// The note's file, deleted under this session, was made again with `restoredText`: what the file holds now, over which
    /// the next save writes. The text shown is not changed here; the caller puts the restored one in.
    func takeRecreatedFile(holding restoredText: String, revision: FileRevision) {
        savedText = restoredText; self.revision = revision
        hasExternalConflict = false; errorMessage = nil
        shareSavedState()
    }

    private static let removedExternallyError = GraphiteError.unavailable(
        "Another app deleted or moved this note, so there is no other version to use. Save a Copy keeps your edits.")

    private func adopt(_ snapshot: FileSnapshot) throws {
        guard let decoded = NoteTextEncoding.decode(snapshot.data) else { throw NoteTextEncoding.unreadableText(of: "This note", snapshot.data) }
        // The version another app replaced is kept, in case its change was unwanted.
        if !decoded.text.isExactly(savedText) { willReplaceSavedText?(savedText, .byOtherVersion) }
        pendingInsertions = []
        takeTextMadeElsewhere(decoded.text); savedText = decoded.text; hasByteOrderMark = decoded.hasByteOrderMark; revision = snapshot.revision
        hasExternalConflict = false; errorMessage = nil
        discardDraft()
        shareSavedState()
    }

    /// Makes the file's change in the text with the typing not saved yet, which is saved over that version.
    /// - Returns: False when both changed the same place, or the file cannot be read as text; nothing changed then.
    private func takeInChange(of snapshot: FileSnapshot) -> Bool {
        bringWaitingTextIntoNote()
        // A draft that came back was typed over an older version than the text read since, which is no measure of what was
        // typed: merged from it, the draft would write over that newer text.
        guard FileRevision.of(NoteTextEncoding.encode(savedText, hasByteOrderMark: hasByteOrderMark)) == revision else { return false }
        guard let decoded = NoteTextEncoding.decode(snapshot.data),
              let textWithBothChanges = TextDifference.merging(edit: text, with: decoded.text, bothMadeFrom: savedText) else { return false }
        if !decoded.text.isExactly(savedText) { willReplaceSavedText?(savedText, .byOtherVersion) }
        takeTextMadeElsewhere(textWithBothChanges); savedText = decoded.text; hasByteOrderMark = decoded.hasByteOrderMark; revision = snapshot.revision
        hasExternalConflict = false; errorMessage = nil
        shareSavedState()
        return true
    }

    /// Writes the edits to a new note beside this one and ends the conflict: this note
    /// shows the other app's version again, or, when the other app deleted or moved it,
    /// lets the edits go from here, since they are now in the copy. Either way nothing
    /// unsaved is left unless more work arrived while the copy was written or the original
    /// was reloaded. That newer work stays open in conflict. Once the copy is written this
    /// does not throw, so the copy is never reported as failed.
    func saveSeparateCopy() async throws -> VaultPath {
        if hasLostFileToMove {
            try await save()
            return path
        }
        flushPendingInsertions()
        let bytesToCopy = NoteTextEncoding.encode(text, hasByteOrderMark: hasByteOrderMark)
        let versionToCopy = editVersion
        let separatePath = try await store.separateCopyPath(of: path, fileExtension: "md")
        _ = try await store.save(bytesToCopy, at: separatePath, expecting: .absent)
        didSave(separatePath) // Graphite's own writes are not reported back, so the index hears of the copy here.
        guard editVersion == versionToCopy else {
            showConflict()
            await keepUnsavedTextInDraft()
            return separatePath
        }
        do {
            try await reload()
        } catch {
            guard editVersion == versionToCopy else { return separatePath }
            let isRemoved = (try? await store.fileExists(path)) == false
            guard editVersion == versionToCopy else { return separatePath }
            text = savedText
            hasExternalConflict = false
            shareSavedState()
            discardDraft()
            // The other version exists but cannot be shown, such as a file too large or
            // no longer UTF-8; the note says so when the person comes back to it.
            errorMessage = isRemoved ? nil : error.localizedDescription
            // This one's tab goes on in the copy. The others would show the text of a file that is gone, and not say so.
            if isRemoved { for sibling in siblings { await sibling.checkExternalChange() } }
        }
        return separatePath
    }

    /// Property types assigned in `.obsidian/types.json`, which the Properties view parses
    /// this note's frontmatter with.
    private(set) var declaredPropertyTypes: [String: PropertyType] = [:]

    /// Reads the vault's assigned property types again.
    func loadDeclaredPropertyTypes() async {
        let loadedTypes = await store.propertyTypes()
        if loadedTypes != declaredPropertyTypes { declaredPropertyTypes = loadedTypes }
    }

    /// Folded headings and list items (`NoteFolding` keys). As in Obsidian, folds are kept
    /// on the device, not written into the note.
    var foldedKeys: Set<String> = [] {
        didSet { if foldedKeys != oldValue { didChangeFolds?(foldedKeys) } }
    }
    @ObservationIgnored var didChangeFolds: ((Set<String>) -> Void)?

    /// Called with the note's saved text just before a save or a reload replaces it, so File
    /// recovery can keep a copy.
    @ObservationIgnored var willReplaceSavedText: ((String, SavedTextReplacement) -> Void)?

    /// A shown editor applies its waiting insertions through native undo before a save
    /// captures the text. Without an editor, the same work is applied to the model.
    @ObservationIgnored var applyPendingInsertionsBeforeSaving: (() -> Void)?
    #if os(macOS)
    /// Puts the word an input method is composing in the shown editor into `text`, which has it only once it is finished.
    @ObservationIgnored var finishComposing: (() -> Void)?
    #endif
    /// The shown editor takes the session's text at once, not with its next update: a plugin's next change, or the
    /// next keystroke, is made in that text.
    @ObservationIgnored var showTextFromElsewhere: (() -> Void)?
    /// Reads all that an editor on screen follows, at the start of each of its updates: SwiftUI updates it for a later change
    /// only of what its last update read. One made while an accent or a Japanese word was composed, or while another view
    /// still showed the editor, read no text, and a change from another window or device was then not shown.
    func readForEditorUpdate() {
        _ = (exactText, pendingInsertion?.id, foldedKeys, startsEditingWhenShown, findRequest, selectionRequest)
    }
    #if os(macOS)
    /// Runs a command on each piece of a selection made with the Command key in the shown editor, of which `selection` holds
    /// the first; false for a selection of one piece, whose edit the caller makes.
    @ObservationIgnored var runOnEachSelection: ((EditorCommand) -> Bool)?
    #endif

    /// What the note's rendered blocks' views hold for it: the table cells' drafts a save writes
    /// first, and the table cell whose commands the palette and the Edit menu offer.
    let blockViews = RenderedBlockViewsOfNote()

    /// What a save must take in first: the views' drafts, then the insertions waiting.
    func bringWaitingTextIntoNote() {
        for commit in blockViews.draftCommits.values { commit() }
        flushPendingInsertions()
    }

    /// Takes in what is being typed outside the note's own text too: the fields of its properties, which only a tab's save writes.
    func takeInEverythingTyped() {
        blockViews.commitOpenFields()
        bringWaitingTextIntoNote()
    }

    func flushPendingInsertions() {
        guard !pendingInsertions.isEmpty else { return }
        applyPendingInsertionsBeforeSaving?()
        let waitingInsertions = pendingInsertions
        pendingInsertions = []
        waitingInsertions.forEach(applyWithoutEditor)
    }

    /// Whether an editor shows this note, which applies insertions so they can be undone.
    /// An editor that goes away before applying them leaves them in the text directly, so
    /// nothing requested is lost.
    @ObservationIgnored var isEditorAttached = false {
        didSet {
            if isEditorAttached {
                editorWaits.end()
                lateInsertion = nil // The editor follows places from now on.
            }
            guard !isEditorAttached, !pendingInsertions.isEmpty else { return }
            flushPendingInsertions()
        }
    }
    @ObservationIgnored let editorWaits = EditorAttachmentWaits()

    /// Applies an editing command's result, computed on the current text, through the
    /// editor, so it can be undone.
    /// - Parameter actionName: What Edit › Undo calls it while the note is read; nil for the note's name.
    func apply(_ edit: MarkdownTextEdit, named actionName: String? = nil) {
        var replacementRange = edit.range
        var sourceLength = (text as NSString).length
        for insertion in pendingInsertions {
            let replacedRange = Self.clamped(insertion.range, toLength: sourceLength)
            let insertedLength = (insertion.text as NSString).length
            if replacementRange.length == 0 {
                replacementRange.location = Self.moved(replacementRange.location, pastReplacing: replacedRange, insertedLength: insertedLength)
            } else {
                let characterEdit = CharacterEdit(editedRange: NSRange(location: replacedRange.location, length: insertedLength),
                                                  changeInLength: insertedLength - replacedRange.length)
                guard let movedRange = TextRangeMapping.replacedRange(replacementRange, through: characterEdit) else {
                    errorMessage = "The note changed while this command was waiting. Try the command again."
                    return
                }
                replacementRange = movedRange
            }
            sourceLength += insertedLength - replacedRange.length
        }
        // The command's selection is already in the text after its replacement. Mapping
        // it as a range of the old text can widen it across a queued insertion or move it
        // past closing markers. Keep its offset within the unchanged replacement instead.
        let selectionAfter = edit.selectionAfter.shifted(by: replacementRange.location - edit.range.location)
        request(EditorInsertion(text: edit.replacement, range: replacementRange, selectionAfter: selectionAfter, actionName: actionName))
    }

    func request(_ insertion: EditorInsertion) {
        guard isEditorAttached else { return applyWithoutEditor(insertion) }
        #if os(macOS)
        pendingInsertions.append(finishingComposition(before: insertion))
        #else
        pendingInsertions.append(insertion)
        #endif
        editVersion += 1
    }

    #if os(macOS)
    /// An insertion that comes while a word is composed, as from a link, was made for the text without that word: it goes
    /// where it was meant, past the word, and the cursor stays behind the word. A paste's place is followed by the editor.
    private func finishingComposition(before insertion: EditorInsertion) -> EditorInsertion {
        guard insertion.selectionAfter != nil else { return insertion }
        let textBefore = text as NSString
        finishComposing?()
        guard !text.isExactly(textBefore as String),
              let composed = TextDifference.changedRanges(from: textBefore, to: text as NSString) else { return insertion }
        func movedPastWord(_ location: Int) -> Int {
            Self.moved(location, pastReplacing: composed.replacedRange, insertedLength: composed.replacementRange.length)
        }
        let start = movedPastWord(insertion.range.location), end = movedPastWord(NSMaxRange(insertion.range))
        let range = NSRange(location: start, length: end - start)
        let cursor = selection.location <= start ? selection.location
            : Self.moved(selection.location, pastReplacing: range, insertedLength: (insertion.text as NSString).length)
        return EditorInsertion(text: insertion.text, range: range, selectionAfter: NSRange(location: cursor, length: 0))
    }
    #endif

    /// The text a new insertion goes into, which already includes the insertions still
    /// waiting for the editor, and `range` of the current text moved past them; without a
    /// range, the cursor as it will be once they are applied.
    func insertionTarget(for range: NSRange?) -> (text: NSString, range: NSRange) {
        var source = text as NSString
        guard !pendingInsertions.isEmpty else { return (source, range ?? selection) }
        var movedRange = range ?? selection
        var cursorAfterInsertions = selection
        for insertion in pendingInsertions {
            let replacedRange = Self.clamped(insertion.range, toLength: source.length)
            let insertedLength = (insertion.text as NSString).length
            source = source.replacingCharacters(in: replacedRange, with: insertion.text) as NSString
            let movedStart = Self.moved(movedRange.location, pastReplacing: replacedRange, insertedLength: insertedLength)
            let movedEnd = Self.moved(NSMaxRange(movedRange), pastReplacing: replacedRange, insertedLength: insertedLength)
            movedRange = NSRange(location: movedStart, length: max(movedEnd - movedStart, 0))
            cursorAfterInsertions = insertion.selectionAfter ?? NSRange(location: replacedRange.location + insertedLength, length: 0)
        }
        return (source, range == nil ? cursorAfterInsertions : movedRange)
    }

    /// Where `location` ends up after `replacedRange` becomes `insertedLength` characters:
    /// unchanged before it, shifted after it, and at the end of the new text inside it. A
    /// location right where an insertion goes lands after it, so requests keep their order.
    private static func moved(_ location: Int, pastReplacing replacedRange: NSRange, insertedLength: Int) -> Int {
        if location < replacedRange.location { return location }
        if location >= NSMaxRange(replacedRange) { return location + insertedLength - replacedRange.length }
        return replacedRange.location + insertedLength
    }

    private static func clamped(_ range: NSRange, toLength length: Int) -> NSRange {
        let location = min(max(range.location, 0), length)
        return NSRange(location: location, length: min(max(range.length, 0), length - location))
    }

    /// Changes the text directly when no editor shows the note, as in reading view: an
    /// insertion waiting for an editor would not be saved until one appeared.
    private func applyWithoutEditor(_ insertion: EditorInsertion) {
        let source = text as NSString
        let replacedRange = Self.clamped(insertion.range, toLength: source.length)
        if viewMode == .reading {
            readingViewSteps.make(insertion, at: replacedRange, in: self)
        } else {
            text = source.replacingCharacters(in: replacedRange, with: insertion.text)
        }
        selection = insertion.selectionAfter ?? NSRange(location: replacedRange.location + (insertion.text as NSString).length, length: 0)
    }

    func markInsertionApplied(_ insertion: EditorInsertion) {
        if pendingInsertions.first?.id == insertion.id { pendingInsertions.removeFirst() }
    }
}
