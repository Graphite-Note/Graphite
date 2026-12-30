/**
 * File: CanvasSession.swift
 * -------------------------
 * Layer: UI
 * Description: An open canvas: its file, edits, undo, autosave, conflicts and what the board shows.
 *
 * Authors: Bahey Shalash, felixchvl
 * Version: 0.18
 * Date: 30/12/2026
 */

import Foundation
import Observation
import CoreGraphics
import GraphiteCore

/// A text card being edited in place, and its Markdown as typed so far.
struct CanvasTextEdit: Equatable {
    let nodeIdentifier: String
    var text: String
}

/// A connection being drawn from a card's side, before the finger lifts.
struct CanvasPendingConnection: Equatable {
    let fromNodeIdentifier: String
    let fromSide: CanvasSide
    /// Where the finger is, on the board.
    var endPoint: CGPoint
    /// The card under the finger, which the connection will end at.
    var targetNodeIdentifier: String?
}

/// The lines a moved or resized card lined up with, on the board, drawn while it is dragged.
struct CanvasSnapGuides: Equatable {
    /// The horizontal position of a vertical line.
    var vertical: CGFloat?
    var horizontal: CGFloat?
}

enum CanvasPreferenceKey {
    static let snapsToGrid = "GraphiteCanvasSnapsToGrid"
    static let snapsToObjects = "GraphiteCanvasSnapsToObjects"
}

/// Something of a canvas whose name is asked for: a label typed on the board, or a web address in a small alert.
enum CanvasNameRequest: Identifiable, Equatable {
    case groupLabel(nodeIdentifier: String)
    case edgeLabel(edgeIdentifier: String)
    /// A web address for a new link card.
    case webAddress

    var id: String {
        switch self {
        case .groupLabel(let nodeIdentifier): "group|" + nodeIdentifier
        case .edgeLabel(let edgeIdentifier): "edge|" + edgeIdentifier
        case .webAddress: "address"
        }
    }
}

/// An open `.canvas` file: its cards and connections, the part of the board on screen,
/// the selection, and its own undo history. The file's bytes are the document. Every
/// edit replaces only the bytes it changes (`CanvasFile.applying`), and a canvas that is
/// only looked at is never written.
@MainActor @Observable
final class CanvasSession {
    static let maximumUndoSteps = 200
    /// How long after an edit the canvas is saved, as for notes.
    static let autosaveDelay = Duration.milliseconds(900)
    /// Below this magnification cards are drawn as plain shapes, as Obsidian does: their
    /// text could not be read anyway, and thousands of cards can be in view at once.
    static let minimumDetailScale: CGFloat = 0.3
    /// At most this many cards show their content at once; the ones nearest the middle
    /// of the view win, and the rest are drawn as plain shapes.
    static let maximumDetailedCardCount = 60
    static let viewPadding: CGFloat = 48
    /// A phone opens a board too large to read whole at this magnification: a card's 16-point text at about 10 points.
    static let phoneOpeningScale: CGFloat = 0.6

    private(set) var path: VaultPath
    let store: VaultStore
    /// Times the wait before autosave; tests move it by hand.
    let clock: any ApplicationClock
    private let didSave: @MainActor (VaultPath) -> Void

    // MARK: Document

    /// The canvas as it is now, with every edit made.
    private(set) var file: CanvasFile
    /// Increases with every change to `file`.
    private(set) var changeVersion = 0
    @ObservationIgnored private var savedVersion = 0
    @ObservationIgnored private(set) var savedData: Data
    /// The version of the file the edits were made over.
    @ObservationIgnored private(set) var revision: FileRevision
    @ObservationIgnored private var activeSave: Task<Void, Error>?
    @ObservationIgnored private var autosave: Task<Void, Never>?
    /// Autosaves that failed in a row, each waiting longer before it tries again.
    @ObservationIgnored private var consecutiveAutosaveFailures = 0
    /// Where edits that cannot reach the file wait, outside the vault.
    @ObservationIgnored var draftKeeper: DocumentDraftKeeper?
    /// The change the draft on disk holds, nil when this session has no draft there.
    @ObservationIgnored var draftChangeVersion: Int?
    var errorMessage: String?
    @ObservationIgnored private var failedFileCheck = FailedFileCheck()
    @ObservationIgnored private var failedSave = FailedFileCheck()
    var hasExternalConflict = false
    /// Set while Graphite moves something and may write its new path into this file, which `takeInMove(of:to:)` reads once that is done.
    @ObservationIgnored var moveHold: SavesHeldDuringMove?
    /// Read or Write, as for notes and PDFs. Read never changes the file.
    var isWriting = false {
        didSet {
            guard isWriting != oldValue else { return }
            // Text typed so far is kept; the selection belongs to writing.
            if !isWriting { endEditing(); clearSelection() }
            focusedNodeIdentifier = nil
        }
    }
    /// The canvas's own undo history. Each step keeps only the bytes it changed.
    @ObservationIgnored let undoManager: CanvasUndoManager = {
        let undoManager = CanvasUndoManager()
        undoManager.levelsOfUndo = CanvasSession.maximumUndoSteps
        // Each edit is one step, whatever else happens in the same turn of the run loop.
        undoManager.groupsByEvent = false
        return undoManager
    }()
    @ObservationIgnored let undoAvailability = UndoAvailability()
    /// What moves and renames changed in the file since the oldest undo step.
    @ObservationIgnored private var linkHistory = CanvasLinkHistory()

    // MARK: One canvas in several windows

    /// The canvases open in every window. One open in two is one board: each shows its own part of it, with its own
    /// selection, and every edit and save is that of both.
    @ObservationIgnored let openCanvases: OpenCanvasFiles?
    /// The canvas's file in `openCanvases`.
    @ObservationIgnored private(set) var fileKey: String
    /// The key of the canvas's file while its board stands apart (`standApart(besideBoardOf:)`).
    @ObservationIgnored var fileKeyLeft: String?
    /// Set while typed text goes into its card, which has the other windows bring in what is typed there.
    @ObservationIgnored private var isCommittingText = false

    var isSaving: Bool { activeSave != nil }
    /// Whether the file was to be looked at while a save ran.
    @ObservationIgnored private var wasFileReportedDuringSave = false
    var hasUnsavedChanges: Bool { changeVersion != savedVersion || hasUncommittedText }

    // MARK: View

    /// The part of the board on screen.
    var viewport = CanvasViewport() {
        didSet { if viewport != oldValue { updateDetailedNodes() } }
    }
    /// The board view's size, which zooming and "Zoom to fit" need.
    var viewSize = CGSize.zero {
        didSet {
            guard viewSize != oldValue, viewSize.width > 0, viewSize.height > 0 else { return }
            if !hasShownWholeBoard { hasShownWholeBoard = true; showOpeningView() } else { updateDetailedNodes() }
        }
    }
    /// A canvas opens showing all of it; afterwards it stays where the person left it.
    @ObservationIgnored private var hasShownWholeBoard = false
    /// Opening shows every card at once: nothing moves yet, and an empty board that fills in reads as slower.
    @ObservationIgnored private(set) var isShowingOpeningView = false
    /// The cards that show their content now, bottom first. Kept apart from `viewport`
    /// so the card views are rebuilt only when this list changes, not at every pan.
    /// Chosen by `updateDetailedNodes` (CanvasSessionDetailedCards.swift).
    var detailedNodes: [CanvasNode] = []
    /// Set by a board that takes cards a few a frame (iPhone and iPad), and called when some wait to show their content:
    /// it then calls `showWaitingCards` each frame until none waits, and says whether it does. Without a board that does,
    /// every card shows its content at once.
    @ObservationIgnored var cardsWait: (() -> Bool)?
    @ObservationIgnored var areCardsWaiting = false
    @ObservationIgnored private var viewportAnimation: Task<Void, Never>?
    /// The phone's pans hold the board by a rubber band and carry it on when the finger lets go (`CanvasSessionPanGlide`).
    @ObservationIgnored var glidesPans = false
    @ObservationIgnored var panGlide: PanGlide?
    /// Where each group's label is drawn, on the board, for touches on it. Set by the
    /// view that draws the labels.
    @ObservationIgnored var groupLabelFrames: [String: CGRect] = [:]
    /// Where each connection's label is drawn, on the board, set as the groups' are.
    @ObservationIgnored var edgeLabelFrames: [String: CGRect] = [:]
    @ObservationIgnored private var cachedReadingPositions: (changeVersion: Int, positions: [String: Int])?

    // MARK: Selection and gestures

    var selectedNodeIdentifiers: Set<String> = []
    var selectedEdgeIdentifiers: Set<String> = []
    /// In Read, the card whose content scrolls and takes touches, as a selected card does
    /// in Obsidian.
    var focusedNodeIdentifier: String?
    /// Where cards being moved or resized are shown before the finger lifts.
    var previewFrames: [String: CGRect] = [:] {
        didSet { if previewFrames != oldValue { updateDetailedNodes() } }
    }
    /// The lines a moved card snapped to.
    var snapGuides = CanvasSnapGuides()
    /// The selection rectangle being drawn, on the board.
    var selectionRectangle: CGRect?
    var pendingConnection: CanvasPendingConnection?
    var textEdit: CanvasTextEdit?
    var nameRequest: CanvasNameRequest? {
        didSet { if nameRequest != oldValue { typedName = nil } }
    }
    /// The name typed so far for `nameRequest`, nil while it is as it was.
    @ObservationIgnored var typedName: String?
    /// A picture a tap asked to zoom: an image card tapped again once it is selected (HUNT-381). The canvas's pane
    /// zooms it and sets this back to nil.
    var pictureZoomRequest: VaultPath?
    @ObservationIgnored var activeDrag: CanvasDrag?
    /// "Snap to grid" and "Snap to objects", as in Obsidian's canvas menu. Kept on the
    /// device for every canvas, in the preferences the session is given; both are on until
    /// the person turns them off.
    var snapsToGrid: Bool {
        didSet { deviceDefaults.set(snapsToGrid, forKey: CanvasPreferenceKey.snapsToGrid) }
    }
    var snapsToObjects: Bool {
        didSet { deviceDefaults.set(snapsToObjects, forKey: CanvasPreferenceKey.snapsToObjects) }
    }
    /// The device's preferences: the app's standard ones, or a test's own suite.
    @ObservationIgnored private let deviceDefaults: UserDefaults

    init(path: VaultPath, snapshot: FileSnapshot, store: VaultStore, clock: any ApplicationClock, deviceDefaults: UserDefaults,
         openCanvases: OpenCanvasFiles? = nil, didSave: @escaping @MainActor (VaultPath) -> Void) throws {
        self.path = path; self.store = store; self.clock = clock; self.deviceDefaults = deviceDefaults; self.didSave = didSave
        snapsToGrid = deviceDefaults.object(forKey: CanvasPreferenceKey.snapsToGrid) as? Bool ?? true
        snapsToObjects = deviceDefaults.object(forKey: CanvasPreferenceKey.snapsToObjects) as? Bool ?? true
        file = try CanvasFile(data: snapshot.data)
        savedData = snapshot.data
        revision = snapshot.revision
        self.openCanvases = openCanvases
        fileKey = OpenCanvasFiles.key(for: try path.url(in: store.root))
        undoManager.beforeHistoryStep = { [weak self] in
            self?.commitTextEdit()
            self?.bringInTypingOfOtherWindows()
        }
        undoAvailability.follow(undoManager)
        if let openSession = openCanvases?.register(self, file: fileKey) { join(openSession) }
    }

    /// The same canvas in the other windows.
    var siblings: [CanvasSession] { openCanvases?.siblings(of: self, file: fileKey) ?? [] }

    /// What is typed in a card in another window goes into the card before the canvas changes here: made in the version of
    /// before, it would take this change back. The same card typed in here has the same text (`updateTextEdit`).
    func bringInTypingOfOtherWindows() {
        for sibling in siblings where !sibling.isCommittingText {
            if let typedInIdentifier = sibling.textEdit?.nodeIdentifier, typedInIdentifier != textEdit?.nodeIdentifier { sibling.commitTextEdit() }
            // A name typed for a group or connection without an `id` ends with the change (`releaseItemsKnownByPlace`).
            if let namedIdentifier = sibling.nameRequest?.namedIdentifier, file.isPlaceIdentifier(namedIdentifier) { sibling.endNaming() }
        }
    }

    /// Shows the board as an edit in another window left it. The undo steps here are byte changes to the version of before.
    private func takeEdit(of session: CanvasSession) {
        let hadUncommittedText = hasUncommittedText
        releaseItemsKnownByPlace()
        let heldIdentifiers: [String] = switch activeDrag {
        case .moving(let originalFrames, _)?: Array(originalFrames.keys)
        case .resizing(let nodeIdentifier, _, _)?: [nodeIdentifier]
        case .connecting?: [pendingConnection?.fromNodeIdentifier].compactMap(\.self)
        case .panning?, .selecting?, nil: []
        }
        if heldIdentifiers.contains(where: { identifier in session.file.isPlaceIdentifier(identifier) || session.file.node(withIdentifier: identifier) == nil }) {
            putBackHeldCards()
        }
        revision = session.revision
        show(session.file)
        if !hadUncommittedText { showSavedTextInField() }
        forgetHistory()
        scheduleAutosave() // The window of the edit may close before it could save it.
    }

    /// Shows `session`'s board, edits not saved yet and the question about them included, as another window of it.
    func showBoard(of session: CanvasSession) {
        takeEdit(of: session)
        savedData = session.savedData
        hasExternalConflict = session.hasExternalConflict; errorMessage = session.errorMessage
        if !session.hasUnsavedChanges {
            savedVersion = changeVersion
            autosave?.cancel()
        }
        // The one draft of both, which one edited since is older than.
        draftChangeVersion = session.draftChangeVersion.map { draftVersion in draftVersion == session.changeVersion ? changeVersion : changeVersion - 1 }
    }

    /// The text field of the card being edited shows the card's text again.
    private func showSavedTextInField() {
        guard let editedIdentifier = textEdit?.nodeIdentifier, case .text(let text)? = file.node(withIdentifier: editedIdentifier)?.content else { return }
        textEdit?.text = text
    }

    /// The other windows know what is on disk now, so their next save expects this version and nothing is left for them to
    /// save. Edits made during the save are theirs too, and still to be saved.
    private func shareSavedState() {
        let isSaved = changeVersion == savedVersion
        for sibling in siblings {
            sibling.savedData = savedData; sibling.revision = revision
            if isSaved {
                sibling.savedVersion = sibling.changeVersion
                sibling.consecutiveAutosaveFailures = 0
            }
            // Settled in one window, the question goes from the others, with its message.
            if sibling.hasExternalConflict, !hasExternalConflict { sibling.hasExternalConflict = false; sibling.errorMessage = nil }
            guard !sibling.hasExternalConflict else { continue }
            if sibling.failedSave.end(whileShowing: sibling.errorMessage) { sibling.errorMessage = nil }
            if sibling.failedFileCheck.end(whileShowing: sibling.errorMessage) { sibling.errorMessage = nil }
        }
    }

    private func forgetHistory() {
        undoManager.removeAllActions()
        linkHistory.forgetUpdates()
        undoAvailability.refresh()
    }

    // MARK: Looking things up

    /// A card's frame as shown: where it is being dragged to, else where the file puts it.
    func frame(of node: CanvasNode) -> CGRect {
        previewFrames[node.id] ?? node.frame
    }

    /// The file's cards with the frames they are shown at.
    var shownNodes: [CanvasNode] {
        guard !previewFrames.isEmpty else { return file.nodes }
        return file.nodes.map { node in
            guard let previewFrame = previewFrames[node.id] else { return node }
            var shownNode = node
            shownNode.frame = previewFrame
            return shownNode
        }
    }

    /// The curve of a connection, or nil when a card it names is not on the board.
    func route(of edge: CanvasEdge) -> CanvasEdgeRoute? {
        guard let fromNode = file.node(named: edge.fromNode), let toNode = file.node(named: edge.toNode) else { return nil }
        return CanvasGeometry.route(from: frame(of: fromNode), to: frame(of: toNode), fromSide: edge.fromSide, toSide: edge.toSide)
    }

    var selectedNodes: [CanvasNode] { file.nodes.filter { node in selectedNodeIdentifiers.contains(node.id) } }
    var selectedEdges: [CanvasEdge] { file.edges.filter { edge in selectedEdgeIdentifiers.contains(edge.id) } }
    var hasSelection: Bool { !selectedNodeIdentifiers.isEmpty || !selectedEdgeIdentifiers.isEmpty }

    /// The frame around the selected cards and connections, on the board; nil for none.
    var selectionBounds: CGRect? {
        var bounds = selectedNodes.reduce(CGRect.null) { bounds, node in bounds.union(frame(of: node)) }
        for edge in selectedEdges { if let route = route(of: edge) { bounds = bounds.union(route.bounds) } }
        return bounds.isNull ? nil : bounds
    }

    /// Each card's place in reading order (`CanvasGeometry.readingOrder`), by identifier,
    /// for assistive technologies. Worked out once per version of the file.
    var readingPositions: [String: Int] {
        if let cached = cachedReadingPositions, cached.changeVersion == changeVersion { return cached.positions }
        let positions = Dictionary(uniqueKeysWithValues: CanvasGeometry.readingOrder(of: file.nodes).enumerated().map { position, node in (node.id, position) })
        cachedReadingPositions = (changeVersion, positions)
        return positions
    }

    // MARK: Editing

    /// Makes `changes` as one step of the undo history, and saves soon after.
    /// - Returns: False when the change could not be made; the canvas is then as it was.
    @discardableResult
    func perform(_ changes: [CanvasChange], named actionName: String) -> Bool {
        bringInTypingOfOtherWindows()
        do {
            let result = try file.applying(changes)
            guard !result.undoPatch.isEmpty else { return true }
            adopt(result.file)
            registerUndo(result.undoPatch, named: actionName)
            return true
        } catch {
            errorMessage.report(error)
            return false
        }
    }

    private func registerUndo(_ patch: CanvasPatch, named actionName: String) {
        // While undoing or redoing, the undo manager groups what is registered itself.
        let opensGroup = !undoManager.isUndoing && !undoManager.isRedoing
        if opensGroup { undoManager.beginUndoGrouping() }
        let linkVersion = linkHistory.version
        undoManager.registerUndo(withTarget: self) { session in session.applyFromHistory(patch, madeIn: linkVersion, named: actionName) }
        undoManager.setActionName(actionName)
        if opensGroup { undoManager.endUndoGrouping() }
        undoAvailability.refresh()
    }

    private func applyFromHistory(_ patch: CanvasPatch, madeIn linkVersion: Int, named actionName: String) {
        do {
            // Text being typed is set aside: the step may remove the card it is typed in.
            textEdit = nil
            // A card held by the pointer goes back to its place for the same reason.
            putBackHeldCards()
            let result = try linkHistory.applying(patch, madeIn: linkVersion, isRedo: undoManager.isRedoing, to: file)
            releaseItemsKnownByPlace()
            adopt(result.file)
            registerUndo(result.undoPatch, named: actionName)
        } catch {
            errorMessage.report(error)
        }
    }

    /// Leaves the cards and connections without an `id` of their own unselected and unnamed, before the file's order may
    /// change: the identifier that says their place would then select, and Delete would delete, another card.
    private func releaseItemsKnownByPlace() {
        selectedNodeIdentifiers = selectedNodeIdentifiers.filter { identifier in !file.isPlaceIdentifier(identifier) }
        selectedEdgeIdentifiers = selectedEdgeIdentifiers.filter { identifier in !file.isPlaceIdentifier(identifier) }
        if let focusedNodeIdentifier, file.isPlaceIdentifier(focusedNodeIdentifier) { self.focusedNodeIdentifier = nil }
        if let textEdit, file.isPlaceIdentifier(textEdit.nodeIdentifier) { self.textEdit = nil }
        if let namedIdentifier = nameRequest?.namedIdentifier, file.isPlaceIdentifier(namedIdentifier) { nameRequest = nil }
    }

    /// Moves the selected cards over or under all others, which is their order in the file.
    func reorderSelection(toFront: Bool) {
        let moved = selectedNodeIdentifiers
        guard isWriting, !moved.isEmpty else { return }
        // A card without an `id` is known by its place in the file, which changes here: its typing or naming ends first, and
        // the cards moved, now the last or the first of the file, are selected again.
        if let typedInIdentifier = textEdit?.nodeIdentifier ?? nameRequest?.namedIdentifier, file.isPlaceIdentifier(typedInIdentifier) { endEditing() }
        guard perform([toFront ? .moveToFront(nodeIdentifiers: moved) : .moveToBack(nodeIdentifiers: moved)],
                      named: toFront ? "Bring to Front" : "Send to Back") else { return }
        selectedNodeIdentifiers = Set((toFront ? file.nodes.suffix(moved.count) : file.nodes.prefix(moved.count)).map(\.id))
    }

    private func adopt(_ newFile: CanvasFile) {
        show(newFile)
        scheduleAutosave()
        for sibling in siblings { sibling.takeEdit(of: self) }
    }

    private func show(_ newFile: CanvasFile) {
        file = newFile
        changeVersion += 1
        // Cards and connections that are gone cannot stay selected.
        selectedNodeIdentifiers = selectedNodeIdentifiers.filter { identifier in newFile.node(withIdentifier: identifier) != nil }
        selectedEdgeIdentifiers = selectedEdgeIdentifiers.filter { identifier in newFile.edge(withIdentifier: identifier) != nil }
        if let focusedNodeIdentifier, newFile.node(withIdentifier: focusedNodeIdentifier) == nil { self.focusedNodeIdentifier = nil }
        if let textEdit, newFile.node(withIdentifier: textEdit.nodeIdentifier) == nil { self.textEdit = nil }
        if let nameRequest, !nameRequest.isAnswerable(in: newFile) { self.nameRequest = nil }
        updateDetailedNodes()
    }

    // MARK: Text cards

    private var hasUncommittedText: Bool {
        guard let textEdit, case .text(let savedText)? = file.node(withIdentifier: textEdit.nodeIdentifier)?.content else { return false }
        return textEdit.text != savedText
    }

    /// Starts editing a text card's Markdown in place.
    func beginEditingText(of nodeIdentifier: String) {
        // Begun again, as by a double click beside the words, the card showed its text from before the typing.
        guard isWriting, textEdit?.nodeIdentifier != nodeIdentifier else { return }
        commitTextEdit()
        bringInTypingOfOtherWindows()
        guard case .text(let text)? = file.node(withIdentifier: nodeIdentifier)?.content else { return }
        selectedNodeIdentifiers = [nodeIdentifier]; selectedEdgeIdentifiers = []
        textEdit = CanvasTextEdit(nodeIdentifier: nodeIdentifier, text: text)
        updateDetailedNodes()
        // Far out a card is a plain shape without a field to type in, so the board goes to the card.
        if viewport.scale < Self.minimumDetailScale, viewSize.width > 0 { zoom(toNodeWithIdentifier: nodeIdentifier, animated: !GraphiteMotion.isReduced) }
    }

    /// Text typed into the card being edited. It is saved once typing pauses.
    func updateTextEdit(_ text: String) {
        guard textEdit != nil, textEdit?.text != text else { return }
        textEdit?.text = text
        scheduleAutosave()
        for sibling in siblings where sibling.textEdit?.nodeIdentifier == textEdit?.nodeIdentifier { sibling.textEdit?.text = text }
    }

    /// Writes the text typed so far into the card, as one undo step; editing goes on.
    func commitTextEdit() {
        guard let textEdit, hasUncommittedText, !isCommittingText else { return }
        isCommittingText = true
        defer { isCommittingText = false }
        perform([.setText(textEdit.text, nodeIdentifier: textEdit.nodeIdentifier)], named: "Edit Text")
    }

    /// Ends editing in place, keeping what was typed.
    func endEditing() {
        endNaming()
        commitTextEdit()
        textEdit = nil
    }

    // MARK: Saving

    /// Says the file changed elsewhere; the edits stay, and saves are refused until that is settled.
    func showConflict() {
        hasExternalConflict = true
        errorMessage = GraphiteError.conflict.localizedDescription
    }

    func scheduleAutosave() {
        autosave?.cancel()
        let delay = consecutiveAutosaveFailures == 0 ? Self.autosaveDelay : AutosaveRetryPolicy.delay(afterConsecutiveFailures: consecutiveAutosaveFailures)
        autosave = Task { [weak self, clock] in
            do { try await clock.sleep(for: delay) } catch { return }
            guard let self else { return }
            do { try await save() } catch {
                // A failed save shows in the pane's banner and the edits stay open. A conflict
                // waits for the person's choice; any other failure is tried again, so the
                // edits reach the file without waiting for another edit.
                guard !hasExternalConflict, hasUnsavedChanges else { return }
                consecutiveAutosaveFailures += 1
                scheduleAutosave()
            }
        }
    }

    /// Saves the canvas if it changed, through the vault's revision-checked writer: a file
    /// another app changed meanwhile is never overwritten. A save already running is
    /// awaited first, so autosave, navigation and "Save Now" never race.
    func save() async throws {
        commitTextEdit()
        try await waitForSavesAndMoves()
        guard changeVersion != savedVersion else { return }
        let versionToSave = changeVersion, dataToSave = file.data
        // Undoing back to what is on disk leaves nothing to write, and nothing for a draft to bring back.
        guard dataToSave != savedData else {
            savedVersion = versionToSave
            consecutiveAutosaveFailures = 0
            discardDraft()
            if !hasExternalConflict, failedSave.end(whileShowing: errorMessage) { errorMessage = nil }
            shareSavedState()
            return
        }
        guard !hasExternalConflict else {
            await keepUnsavedEditsInDraft()
            throw GraphiteError.conflict
        }
        let expectedRevision = revision
        let saveTask = Task { [store, path] in
            let newRevision = try await store.save(dataToSave, at: path, expecting: .revision(expectedRevision))
            self.revision = newRevision
            self.savedData = dataToSave
            self.savedVersion = versionToSave
            self.shareSavedState() // Before another window's save, waiting for this one, goes on: it expects this version.
            self.didSave(path) // Before a move waiting for this save resumes, as for a note.
        }
        activeSave = saveTask
        defer { end(saveTask) }
        do {
            try await saveTask.value
            errorMessage = nil
            consecutiveAutosaveFailures = 0
            // Edits made during the save are not in the file yet: the draft stays until they are.
            if !hasUnsavedChanges { discardDraft() }
        } catch {
            if error as? GraphiteError == .conflict { hasExternalConflict = true }
            failedSave.report(error, in: &errorMessage)
            await keepUnsavedEditsInDraft()
            throw error
        }
    }

    /// Another window's save of the canvas is awaited too: it sets the version this one expects.
    func waitForSavesInFlight() async {
        var awaitedSaves: Set<Task<Void, Error>> = []
        while let previousSave = sessionsOfBoard.compactMap(\.activeSave).first(where: { save in !awaitedSaves.contains(save) }) {
            awaitedSaves.insert(previousSave)
            _ = try? await previousSave.value // A failed save has said so.
            // Whichever waiter resumes first clears the finished save (see `MarkdownSession.save`).
            if activeSave == previousSave { activeSave = nil }
        }
    }

    /// Shows a draft's edits, made over `revision`, as unsaved changes to the canvas just opened.
    func takeDraft(_ draftFile: CanvasFile, madeOver revision: FileRevision) {
        self.revision = revision
        show(draftFile)
        for sibling in siblings { sibling.takeEdit(of: self) }
    }

    private func end(_ save: Task<Void, Error>) {
        if activeSave == save { activeSave = nil }
        guard wasFileReportedDuringSave else { return }
        wasFileReportedDuringSave = false
        Task { await checkExternalChange() }
    }

    /// Reads the file again after another app may have changed it. Unsaved edits are
    /// kept, and the conflict is shown instead.
    func checkExternalChange() async {
        guard moveHoldOfAnyWindow == nil else { return }
        // Looked at once the save has ended, as for a note, whichever window saves.
        if let savingSession = sessionsOfBoard.first(where: \.isSaving) { return savingSession.wasFileReportedDuringSave = true }
        let revisionBeforeRead = revision
        do {
            let snapshot = try await store.read(path, maximumBytes: CanvasFile.maximumSourceBytes)
            // A save made meanwhile may be newer than what was read, which would come back over it.
            guard !sessionsOfBoard.contains(where: \.isSaving), revision == revisionBeforeRead else { return }
            guard snapshot.revision != revision else {
                // The file went back to the version these edits were made over.
                if hasExternalConflict {
                    hasExternalConflict = false
                    errorMessage = nil
                    try? await save() // A failure shows in the banner, and the draft keeps the edits.
                } else if failedFileCheck.end(whileShowing: errorMessage) { errorMessage = nil }
                return
            }
            bringInTypingOfOtherWindows()
            // Edits taken back leave nothing to ask about, saved again or not.
            if hasUnsavedChanges, hasUncommittedText || file.data != savedData {
                showConflict()
                await keepUnsavedEditsInDraft()
            } else {
                try adopt(snapshot)
            }
        } catch { failedFileCheck.report(error, in: &errorMessage) }
    }

    /// What the person made of the board so far. Read before a wait and again after it, it says whether they went on
    /// meanwhile, in this window or another one.
    private func currentEditState() -> (changeVersion: Int, uncommittedText: String?) {
        bringInTypingOfOtherWindows()
        return (changeVersion, hasUncommittedText ? textEdit?.text : nil)
    }

    /// Replaces the open canvas with the file's version, discarding the unsaved edits made until now. Edits made while
    /// the file is read are kept, and the conflict with them.
    func reload() async throws {
        let editStateBeforeRead = currentEditState()
        guard try await store.fileExists(path) else {
            throw GraphiteError.unavailable("Another app deleted or moved this canvas, so there is no other version to use. Save a Copy keeps your edits.")
        }
        let snapshot = try await store.read(path, maximumBytes: CanvasFile.maximumSourceBytes)
        guard currentEditState() == editStateBeforeRead else {
            showConflict()
            await keepUnsavedEditsInDraft()
            throw GraphiteError.conflict
        }
        try adopt(snapshot)
    }

    private func adopt(_ snapshot: FileSnapshot) throws {
        let newFile = try CanvasFile(data: snapshot.data)
        for session in sessionsOfBoard { session.show(newFile, readIn: snapshot) }
        discardDraft()
        goBackToFile(asReadIn: snapshot)
    }

    private func show(_ newFile: CanvasFile, readIn snapshot: FileSnapshot) {
        autosave?.cancel()
        releaseItemsKnownByPlace()
        file = newFile
        // A card being typed in stays open while it is on the board: closed, the next keys went to the board, where Delete
        // deletes the card.
        if let editedIdentifier = textEdit?.nodeIdentifier {
            if case .text(let newText)? = newFile.node(withIdentifier: editedIdentifier)?.content {
                textEdit = CanvasTextEdit(nodeIdentifier: editedIdentifier, text: newText)
            } else {
                textEdit = nil
            }
        }
        // So is a name being typed; one whose group or connection the file no longer has is over.
        if let nameRequest, !nameRequest.isAnswerable(in: newFile) { self.nameRequest = nil }
        savedData = snapshot.data; revision = snapshot.revision
        changeVersion += 1; savedVersion = changeVersion
        // The history's steps are byte changes to the version that was open.
        forgetHistory()
        selectedNodeIdentifiers = selectedNodeIdentifiers.filter { identifier in newFile.node(withIdentifier: identifier) != nil }
        selectedEdgeIdentifiers = selectedEdgeIdentifiers.filter { identifier in newFile.edge(withIdentifier: identifier) != nil }
        previewFrames = [:]; activeDrag = nil; pendingConnection = nil; selectionRectangle = nil
        hasExternalConflict = false; errorMessage = nil
        updateDetailedNodes()
    }

    /// Writes the edits to a new canvas beside this one and ends the conflict: this canvas
    /// shows the other app's version again. Edits made while the copy was written are not in it: they stay here, in
    /// conflict.
    func saveSeparateCopy() async throws -> VaultPath {
        commitTextEdit()
        let copiedEditState = currentEditState()
        let dataToCopy = file.data
        let separatePath = try await store.separateCopyPath(of: path, fileExtension: "canvas")
        _ = try await store.save(dataToCopy, at: separatePath, expecting: .absent)
        didSave(separatePath) // Graphite's own writes are not reported back, so the index hears of the copy here.
        guard currentEditState() == copiedEditState else {
            showConflict()
            await keepUnsavedEditsInDraft()
            return separatePath
        }
        do {
            try await reload()
        } catch {
            // `reload` kept what was changed while it read the file, with the conflict.
            guard currentEditState() == copiedEditState else { return separatePath }
            // The edits are in the copy; this canvas keeps showing them until it is closed.
            savedVersion = changeVersion
            hasExternalConflict = false
            discardDraft()
            shareSavedState()
            errorMessage.report(error)
        }
        return separatePath
    }

    // MARK: A move or rename

    /// `CanvasSessionOneBoard.swift` says which sessions go where.
    func takeMovedFile(at newPath: VaultPath, fileKey newFileKey: String) {
        openCanvases?.moveSession(self, fromFile: fileKey, toFile: newFileKey)
        fileKey = newFileKey
        guard newPath != path else { return }
        fileKeyLeft = nil
        draftKeeper?.moveDraft(to: newPath)
        draftKeeper = draftKeeper?.following(to: newPath)
        path = newPath
    }

    /// Shows the file as Graphite wrote it for a move, with what was changed here and not saved yet, in every window that
    /// has the canvas open.
    func takeIn(_ update: CanvasLinkUpdate, writtenIn snapshot: FileSnapshot) {
        bringInTypingOfOtherWindows()
        for session in sessionsOfBoard where session === self || session.revision != snapshot.revision {
            session.makeUpdate(update, writtenIn: snapshot)
            // What was typed in a card is in `file` by now, and the card goes on with the links as they are there.
            session.showSavedTextInField()
        }
    }

    private func makeUpdate(_ update: CanvasLinkUpdate, writtenIn snapshot: FileSnapshot) {
        let hadUnsavedChanges = changeVersion != savedVersion
        if !undoManager.canUndo, !undoManager.canRedo { linkHistory.forgetUpdates() }
        file = linkHistory.makeUpdate(update, in: file)
        savedData = snapshot.data
        revision = snapshot.revision
        changeVersion += 1
        if !hadUnsavedChanges { savedVersion = changeVersion }
        updateDetailedNodes()
    }

    // MARK: Viewport

    /// Sets the part of the board on screen, at once or over a short animation. The
    /// animation moves the viewport itself, so cards, connections and the grid stay together.
    func setViewport(_ newViewport: CanvasViewport, animated: Bool) {
        viewportAnimation?.cancel()
        panGlide = nil
        guard animated, viewSize.width > 0 else {
            viewport = newViewport
            return
        }
        let startViewport = viewport
        let startCenter = startViewport.boardPoint(forViewPoint: CGPoint(x: viewSize.width / 2, y: viewSize.height / 2))
        let endCenter = newViewport.boardPoint(forViewPoint: CGPoint(x: viewSize.width / 2, y: viewSize.height / 2))
        viewportAnimation = Task { [weak self] in
            let clock = ContinuousClock()
            let start = clock.now
            let duration = Duration.milliseconds(260)
            while !Task.isCancelled {
                let progress = min(max((clock.now - start) / duration, 0), 1)
                // Ease out: fast at first, settling at the end.
                let eased = 1 - pow(1 - progress, 3)
                guard let self else { return }
                // Magnification changes evenly to the eye when its logarithm does.
                let scale = exp(log(startViewport.scale) + (log(newViewport.scale) - log(startViewport.scale)) * eased)
                let center = CGPoint(x: startCenter.x + (endCenter.x - startCenter.x) * eased, y: startCenter.y + (endCenter.y - startCenter.y) * eased)
                self.viewport = CanvasViewport(scale: scale, origin: CGPoint(x: center.x - self.viewSize.width / scale / 2, y: center.y - self.viewSize.height / scale / 2))
                if progress >= 1 { break }
                do { try await Task.sleep(for: .milliseconds(8)) } catch { return }
            }
            if !Task.isCancelled { self?.viewport = newViewport }
        }
    }

    /// Stops an animated move, as when a finger takes hold of the board.
    func stopViewportAnimation() {
        viewportAnimation?.cancel()
        viewportAnimation = nil
    }

    /// How a canvas opens: all of it; on a phone, a board too large to read whole opens at `phoneOpeningScale` from its
    /// top-left corner. Fitted to a phone, the Guide's course map was six blank boxes (persona review, 2026-12-04).
    private func showOpeningView() {
        isShowingOpeningView = true
        defer { isShowingOpeningView = false }
        guard SettingsDevice.current == .phone else { return zoomToFit(animated: false) }
        setViewport(CanvasViewport.opening(CanvasGeometry.bounds(of: file.nodes), in: viewSize, padding: Self.viewPadding,
                                           whenBelow: Self.minimumDetailScale, readableScale: Self.phoneOpeningScale), animated: false)
    }

    func zoomToFit(animated: Bool = true) {
        setViewport(CanvasViewport.fitting(CanvasGeometry.bounds(of: file.nodes), in: viewSize, padding: Self.viewPadding), animated: animated)
    }

    func zoomToSelection(animated: Bool = true) {
        guard let selectionBounds else { return }
        setViewport(CanvasViewport.fitting(selectionBounds, in: viewSize, padding: Self.viewPadding), animated: animated)
    }

    func zoom(toNodeWithIdentifier nodeIdentifier: String, animated: Bool = true) {
        guard let node = file.node(withIdentifier: nodeIdentifier) else { return }
        setViewport(CanvasViewport.fitting(node.frame, in: viewSize, padding: Self.viewPadding), animated: animated)
    }

    /// Magnifies around the middle of the view, for the zoom buttons.
    func zoom(by factor: CGFloat, animated: Bool = true) {
        var zoomedViewport = viewport
        zoomedViewport.zoom(by: factor, around: CGPoint(x: viewSize.width / 2, y: viewSize.height / 2))
        setViewport(zoomedViewport, animated: animated)
    }

    func resetZoom(animated: Bool = true) {
        zoom(by: 1 / viewport.scale, animated: animated)
    }

    /// Brings a card wholly into the part of the view nothing covers, as when the keyboard
    /// comes up over the card being edited.
    func reveal(nodeWithIdentifier nodeIdentifier: String, in unobscuredViewFrame: CGRect) {
        guard let node = file.node(withIdentifier: nodeIdentifier) else { return }
        var revealingViewport = viewport
        revealingViewport.reveal(frame(of: node), in: unobscuredViewFrame, margin: 16)
        setViewport(revealingViewport, animated: !GraphiteMotion.isReduced)
    }

    /// The board frame that is on screen, a little enlarged so cards about to scroll in
    /// are ready.
    var visibleBoardFrame: CGRect {
        viewport.visibleBoardFrame(viewSize: viewSize)
    }
}

/// The undo manager of one canvas. Every way into its history, whether the toolbar, a
/// shortcut or a gesture, first lets the canvas write the text being typed as its own step,
/// so Undo takes the typing back first and Redo brings it back.
final class CanvasUndoManager: UndoManager {
    var beforeHistoryStep: (() -> Void)?

    override func undo() {
        beforeHistoryStep?()
        super.undo()
    }

    override func redo() {
        beforeHistoryStep?()
        super.redo()
    }
}
