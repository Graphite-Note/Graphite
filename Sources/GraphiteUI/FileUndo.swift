/**
 * File: FileUndo.swift
 * --------------------
 * Layer: UI
 * Description: What the file list can take back: a deletion (the item comes back from the trash), a move or rename
 *              (the item goes back) and several of these together, the sentence that says it, and the offer, which leaves
 *              after a few seconds or when the list scrolls, as Mail's does. The vault's map offers the same Undo for a
 *              note's marker dragged to another place (the note's place goes back), and the bookmarks for a group removed
 *              with what it holds. On the iPad the last action is also the
 *              window's Undo, so Edit > Undo, Command-Z and the three-finger swipe take it back while no note, PDF or
 *              drawing has the keyboard. Deleting asks first only where no Undo is on screen to take it back.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 30/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// One action of the file list that can be taken back.
enum FileUndoAction: Equatable {
    /// An item went to the trash; `removedFiles` are the files the index has to read again once it is back.
    case deletion(path: VaultPath, removedFiles: [VaultPath], trashedLocation: URL)
    /// An item was moved to another folder or renamed; `textsBefore` are the notes whose links it changed, as they were.
    case move(from: VaultPath, to: VaultPath, textsBefore: [VaultPath: NoteTextBeforeMove] = [:])
    /// Several items were deleted or moved together, as picked in the list; one Undo takes all of them back, the last
    /// first. Oldest first here.
    case batch([FileUndoAction])
    /// A note's marker was dragged on the vault's map from one place to another (`WorkspaceModel.movePlace`).
    case placeChange(path: VaultPath, from: BaseCoordinate, to: BaseCoordinate)
    /// An empty note was made at once by New Note or a pull of the list.
    case newNote(path: VaultPath)
    /// A bookmark was removed, or a group of bookmarks with the bookmarks in it.
    case bookmarkRemoval(Bookmark, place: BookmarkPlace)
    /// A picture was taken out of a note, its file kept (Remove from Note), or, in a batch with its file's deletion, deleted
    /// from there.
    case pictureRemoval(RemovedPicture)

    /// What the bar says, plainly, as Mail's bar says what was done. A note is named without `.md`, as the list names it.
    var message: String {
        switch self {
        case .deletion(let path, _, _):
            return "Deleted “\(Self.shownName(of: path))”"
        case .move(let source, let destination, _):
            if source.parent == destination.parent { return "Renamed “\(Self.shownName(of: source))” to “\(Self.shownName(of: destination))”" }
            return "Moved “\(Self.shownName(of: destination))” to \(Self.folderName(of: destination.parent))"
        case .batch(let actions):
            return Self.message(ofBatch: actions)
        case .placeChange(let path, _, _):
            return "Moved the pin of “\(Self.shownName(of: path))”"
        case .newNote(let path):
            return "Made “\(Self.shownName(of: path))”"
        case .bookmarkRemoval(let removed, _):
            return "Removed the \(removed.type == "group" ? "group" : "bookmark") “\(removed.displayTitle)”"
        case .pictureRemoval(let removed):
            return "Removed “\(removed.picture.name)” from the note"
        }
    }

    /// What the window's Undo item says after "Undo", as the Edit menu names the step: "Delete “Note”", "Move “Note”".
    var historyName: String {
        switch self {
        case .deletion(let path, _, _):
            return "Delete “\(Self.shownName(of: path))”"
        case .move(let source, let destination, _):
            return source.parent == destination.parent ? "Rename “\(Self.shownName(of: source))”" : "Move “\(Self.shownName(of: destination))”"
        case .batch(let actions):
            if let deletion = Self.pictureDeletion(among: actions) { return deletion.historyName }
            let count = actions.count.formatted()
            if actions.allSatisfy(\.isDeletion) { return "Delete \(count) Items" }
            if actions.allSatisfy(\.isMove) { return "Move \(count) Items" }
            return "Change \(count) Items"
        case .placeChange(let path, _, _):
            return "Move Pin of “\(Self.shownName(of: path))”"
        case .newNote(let path):
            return "New Note “\(Self.shownName(of: path))”"
        case .bookmarkRemoval(let removed, _):
            return "Remove \(removed.type == "group" ? "Group" : "Bookmark") “\(removed.displayTitle)”"
        case .pictureRemoval(let removed):
            return "Remove “\(removed.picture.name)”"
        }
    }

    /// The note a picture was taken out of; nil for an action of the file list.
    var noteOfRemovedPicture: VaultPath? {
        if case .pictureRemoval(let removed) = self { return removed.note }
        if case .batch(let actions) = self, Self.pictureDeletion(among: actions) != nil { return actions.first?.noteOfRemovedPicture }
        return nil
    }

    /// The deletion of a picture's file, in the batch that also took the picture out of its note.
    private static func pictureDeletion(among actions: [FileUndoAction]) -> FileUndoAction? {
        guard actions.count == 2, case .pictureRemoval = actions[0], actions[1].isDeletion else { return nil }
        return actions[1]
    }

    private var isDeletion: Bool {
        if case .deletion = self { return true }
        return false
    }

    private var isMove: Bool {
        if case .move = self { return true }
        return false
    }

    /// This action followed by `later`, as one action: a batch of both, or of the batch and the later one.
    func merged(with later: FileUndoAction) -> FileUndoAction {
        var actions: [FileUndoAction]
        if case .batch(let own) = self { actions = own } else { actions = [self] }
        if case .batch(let following) = later { actions += following } else { actions.append(later) }
        return .batch(actions)
    }

    private static func folderName(of folder: VaultPath) -> String {
        folder.rawValue.isEmpty ? "the vault" : folder.name
    }

    /// "Deleted 3 items", "Moved 3 items to Archive"; a batch has at least two actions.
    private static func message(ofBatch actions: [FileUndoAction]) -> String {
        if let deletion = pictureDeletion(among: actions) { return deletion.message }
        let count = actions.count.formatted()
        if actions.allSatisfy(\.isDeletion) { return "Deleted \(count) items" }
        let destinations = actions.compactMap { action -> VaultPath? in
            if case .move(_, let destination, _) = action { return destination.parent }
            return nil
        }
        guard destinations.count == actions.count else { return "Changed \(count) items" }
        return Set(destinations).count == 1 ? "Moved \(count) items to \(folderName(of: destinations[0]))" : "Moved \(count) items"
    }

    private static func shownName(of path: VaultPath) -> String {
        DocumentKind(path: path) == .markdown ? path.stem : path.name
    }
}

/// The offer to undo the last action. A new offer replaces the old one; it leaves by itself once `deadline` has passed.
struct FileUndoOffer: Equatable, Identifiable {
    let id = UUID()
    let action: FileUndoAction
    /// The note whose picture was changed, over which the offer stands; nil for an action of the file list.
    let note: VaultPath?
    /// When the offer leaves, a reading of the model's clock.
    var deadline: Duration
    var message: String { action.message }
}

/// The file list's Undo offer and when it leaves: after `shownDuration`, as Mail's Undo leaves, or when the list is
/// scrolled; never while VoiceOver's focus is on it, and a full `shownDuration` again once the focus has left it, so a
/// person listening has time to reach Undo (iPhone review, 2026-12-02: a bar four minutes old took 100 points of the list
/// at the largest text size).
@MainActor @Observable final class FileUndoModel {
    private(set) var offer: FileUndoOffer?
    /// Set while an undo runs, so that the move that takes a move back does not offer to undo itself.
    var isUndoing = false
    /// Whether VoiceOver's focus is on the bar, which keeps it.
    private(set) var isHeldByAccessibilityFocus = false
    /// The last action, which the window's Undo takes back after the bar has gone, until another action replaces it, it is
    /// taken back, or the vault changes.
    @ObservationIgnored private(set) var lastAction: FileUndoAction?
    @ObservationIgnored private let clock: any ApplicationClock
    /// The window's undo history, where the last action is registered so that Edit > Undo, Command-Z and the three-finger
    /// swipe reach it when no note, PDF or drawing has the keyboard (those keep their own histories and answer first);
    /// nil where the window has none, on the Mac and before the sidebar is shown.
    @ObservationIgnored private weak var windowHistory: UndoManager?
    @ObservationIgnored private var takeBackLastAction: (@MainActor () async -> Void)?
    /// The actions of a batch that is still running, held back until one offer for all of them is made.
    @ObservationIgnored private var heldActions: [FileUndoAction]?
    /// Moves of a finished batch that still wait for the answer to "Update links?": each joins the batch's offer when it is done.
    @ObservationIgnored private var movesWaitingForAnswer: Set<VaultPath> = []
    /// Whether `lastAction` is the batch that `movesWaitingForAnswer` will still add to.
    @ObservationIgnored private var isLastActionAnOpenBatch = false

    /// How long an offer stays, as Mail's Undo bar stays.
    static let shownDuration = Duration.seconds(8)

    init(clock: any ApplicationClock = LiveApplicationClock()) {
        self.clock = clock
    }

    /// Registers the last action in `windowHistory` from now on; `takeBack` takes it back, as the bar's Undo does.
    func useWindowHistory(_ windowHistory: UndoManager?, takeBack: @escaping @MainActor () async -> Void) {
        guard windowHistory !== self.windowHistory else { takeBackLastAction = takeBack; return }
        self.windowHistory?.removeAllActions(withTarget: self)
        self.windowHistory = windowHistory
        takeBackLastAction = takeBack
        if let lastAction { register(lastAction) }
    }

    /// - Parameter note: The note a picture was renamed from, over which the offer stands; nil for an action of the file list.
    func present(_ action: FileUndoAction, overNote note: VaultPath? = nil) {
        guard !isUndoing else { return }
        if heldActions != nil {
            heldActions?.append(action)
            return
        }
        if case .move(let source, _, _) = action, movesWaitingForAnswer.remove(source) != nil {
            // A move of a batch the person had to be asked about: it joins that batch's offer.
            if isLastActionAnOpenBatch, let batch = lastAction { show(batch.merged(with: action)) } else { show(action) }
            isLastActionAnOpenBatch = !movesWaitingForAnswer.isEmpty
            return
        }
        movesWaitingForAnswer = []
        isLastActionAnOpenBatch = false
        show(action, overNote: note)
    }

    /// Runs `work`, which deletes or moves several items, and makes one offer for what it did: the action itself when it
    /// did one, a batch when it did more. `work` answers the moves it started that wait for the answer to "Update links?",
    /// which join the offer once they are done.
    func offerOneUndo(for work: () async -> Set<VaultPath>) async {
        guard heldActions == nil else {
            _ = await work()
            return
        }
        heldActions = []
        let waitingMoves = await work()
        let done = heldActions ?? []
        heldActions = nil
        movesWaitingForAnswer = waitingMoves
        isLastActionAnOpenBatch = false
        guard !done.isEmpty else { return }
        show(done.count == 1 ? done[0] : .batch(done))
        isLastActionAnOpenBatch = !waitingMoves.isEmpty
    }

    /// Offers actions again whose undo was refused, as one that found another item under the old name; nothing when there are
    /// none, or when a later action has taken their place.
    func keepForAnotherTry(_ actions: [FileUndoAction]) {
        guard lastAction == nil, let firstAction = actions.first else { return }
        show(actions.count == 1 ? firstAction : .batch(actions))
    }

    private func show(_ action: FileUndoAction, overNote note: VaultPath? = nil) {
        offer = FileUndoOffer(action: action, note: note ?? action.noteOfRemovedPicture, deadline: clock.now + Self.shownDuration)
        lastAction = action
        register(action)
    }

    private func register(_ action: FileUndoAction) {
        guard let windowHistory else { return }
        windowHistory.removeAllActions(withTarget: self)
        windowHistory.registerUndo(withTarget: self) { model in
            Task { @MainActor in model.takeBackFromWindowHistory() }
        }
        windowHistory.setActionName(action.historyName)
    }

    /// The window's Undo ran. The step is taken back after it, as the history closes its group before the files change.
    private func takeBackFromWindowHistory() {
        guard let takeBackLastAction else { return }
        Task { await takeBackLastAction() }
    }

    /// Takes the offer away and forgets the action: it was taken back, or the vault changed.
    func clear() {
        offer = nil
        lastAction = nil
        movesWaitingForAnswer = []
        isLastActionAnOpenBatch = false
        windowHistory?.removeAllActions(withTarget: self)
    }

    /// How long the offer still stays; nil without an offer or while VoiceOver's focus holds it.
    var remainingTime: Duration? {
        guard let offer, !isHeldByAccessibilityFocus else { return nil }
        return max(.zero, offer.deadline - clock.now)
    }

    /// Waits until the offer's time is up, on the model's clock, and takes it away; returns at once without an offer or
    /// while VoiceOver's focus holds it. Throws when the waiting task is cancelled (the bar left the screen).
    func leaveWhenDue() async throws {
        guard let remainingTime else { return }
        try await clock.sleep(for: remainingTime)
        leaveIfDue()
    }

    /// Takes the offer away once its time is up. The bar asks when its wait ends and when it shows again, as a list that
    /// came back from a note finds an offer whose time passed while the note was in front.
    func leaveIfDue() {
        if remainingTime == .zero { offer = nil }
    }

    /// The list was scrolled by a finger: the offer leaves, unless VoiceOver's focus is on it.
    func leaveBecauseTheListScrolled() {
        if !isHeldByAccessibilityFocus { offer = nil }
    }

    /// A finger pushed the bar away.
    func leaveBecauseSwipedAway(_ swipedOfferIdentifier: FileUndoOffer.ID) {
        guard offer?.id == swipedOfferIdentifier else { return }
        offer = nil
    }

    /// VoiceOver's focus came to the bar or left it. Leaving gives the offer its whole time again.
    func setHeldByAccessibilityFocus(_ isHeld: Bool) {
        guard isHeld != isHeldByAccessibilityFocus else { return }
        isHeldByAccessibilityFocus = isHeld
        if !isHeld, offer != nil { offer?.deadline = clock.now + Self.shownDuration }
    }
}

/// Whether deleting asks first. Deleting acts at once only when the request comes from the file list, where Undo is at
/// hand (the Undo bar at the bottom of the iPhone's list and of the iPad's sidebar, and on the Mac, since 2026-12-07, Edit ›
/// Undo, as in Finder), and the item can be taken back (the vault's own trash, and the system's trash where Graphite can
/// reach it); it asks before deleting for good, and before deleting into a trash it cannot undo from (iCloud Drive's, a file
/// provider's, outside the Mac app's container), where the item is gone with only a notice
/// (`WorkspaceModel.offerUndoOfDeletion`). The Mac's File menu acts at once too, as Finder's does (`FileMenuFileItems`). Every
/// other entry point (the command palette, a note's menu, a request made while the sidebar is hidden) keeps "Confirm file
/// deletion" as Obsidian has it.
enum FileDeletionPolicy {
    /// - Parameter trashIsUndoable: Whether an item the system's trash takes can be moved back from where it goes
    ///   (`VaultTrashReach`); it matters only for the system's trash.
    static func asksFirst(method: DeletionMethod, confirmsDeletion: Bool, undoIsVisible: Bool, trashIsUndoable: Bool = true) -> Bool {
        guard confirmsDeletion else { return false }
        guard undoIsVisible else { return true }
        if method == .permanent { return true }
        return method == .systemTrash && !trashIsUndoable
    }
}

extension SettingsDevice {
    /// Whether the device's file list has the Undo bar (`FileUndoBar`): the iPhone's list and the iPad's sidebar; the Mac's
    /// file tree has none, and takes back with Edit › Undo.
    var showsFileUndoBar: Bool { self != .mac }

    /// Whether the window's undo history (Edit › Undo, ⌘Z) takes back the last file action: the iPad's and the Mac's.
    var takesBackFileActionsInWindowHistory: Bool { self != .phone }
}

/// Whether the system's trash is a place Graphite can move an item back from, told from where the vault lives. A deletion
/// offers Undo only where the trash's location can be seen and moved from (`VaultStore.deleteKeepingRestorePoint`); the
/// answer is needed before the item goes, to ask first where Undo will not come. That is so for a vault in the app's own
/// folder; not for iCloud Drive's folders (under "Mobile Documents"), a file provider's (under "CloudStorage", "File Provider
/// Storage" or "LiveFiles"), or a folder of another app, whose trash Graphite is not granted.
enum VaultTrashReach {
    /// Folder names that mark a vault as living with iCloud Drive or a file provider.
    static let cloudFolderNames: Set<String> = ["Mobile Documents", "CloudStorage", "File Provider Storage", "LiveFiles"]

    /// - Parameters:
    ///   - vaultFolder: The vault's folder.
    ///   - applicationHome: The app's own folder (`NSHomeDirectory()`), which holds the vaults it keeps itself.
    static func systemTrashCanBeUndone(vaultFolder: URL, applicationHome: URL) -> Bool {
        let vaultComponents = vaultFolder.standardizedFileURL.pathComponents
        guard !vaultComponents.contains(where: cloudFolderNames.contains) else { return false }
        let homeComponents = applicationHome.standardizedFileURL.pathComponents
        return vaultComponents.count >= homeComponents.count && Array(vaultComponents.prefix(homeComponents.count)) == homeComponents
    }
}
