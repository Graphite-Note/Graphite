/**
 * File: FileUndo.swift
 * --------------------
 * Layer: UI
 * Description: What the file list can take back: a deletion (the item comes back from the trash) and a move or rename
 *              (the item goes back), the sentence that says it, and the offer, which leaves after a few seconds or when
 *              the list scrolls, as Mail's does.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 03/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// One action of the file list that can be taken back.
enum FileUndoAction: Equatable {
    /// An item went to the trash; `removedFiles` are the files the index has to read again once it is back.
    case deletion(path: VaultPath, removedFiles: [VaultPath], trashedLocation: URL)
    /// An item was moved to another folder or renamed.
    case move(from: VaultPath, to: VaultPath)

    /// What the bar says, plainly, as Mail's bar says what was done. A note is named without `.md`, as the list names it.
    var message: String {
        switch self {
        case .deletion(let path, _, _):
            return "Deleted “\(Self.shownName(of: path))”"
        case .move(let source, let destination):
            if source.parent == destination.parent { return "Renamed “\(Self.shownName(of: source))” to “\(Self.shownName(of: destination))”" }
            let folderName = destination.parent.rawValue.isEmpty ? "the vault" : destination.parent.name
            return "Moved “\(Self.shownName(of: destination))” to \(folderName)"
        }
    }

    private static func shownName(of path: VaultPath) -> String {
        DocumentKind(path: path) == .markdown ? path.stem : path.name
    }
}

/// The offer to undo the last action. A new offer replaces the old one; it leaves by itself once `deadline` has passed.
struct FileUndoOffer: Equatable, Identifiable {
    let id = UUID()
    let action: FileUndoAction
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
    @ObservationIgnored private let clock: any ApplicationClock

    /// How long an offer stays, as Mail's Undo bar stays.
    static let shownDuration = Duration.seconds(8)

    init(clock: any ApplicationClock = LiveApplicationClock()) {
        self.clock = clock
    }

    func present(_ action: FileUndoAction) {
        guard !isUndoing else { return }
        offer = FileUndoOffer(action: action, deadline: clock.now + Self.shownDuration)
    }

    func clear() { offer = nil }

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

    /// VoiceOver's focus came to the bar or left it. Leaving gives the offer its whole time again.
    func setHeldByAccessibilityFocus(_ isHeld: Bool) {
        guard isHeld != isHeldByAccessibilityFocus else { return }
        isHeldByAccessibilityFocus = isHeld
        if !isHeld, offer != nil { offer?.deadline = clock.now + Self.shownDuration }
    }
}

/// Whether deleting asks first. A phone acts at once only when the request comes from the file list, where the Undo bar
/// is on screen, and the item can be taken back (the vault's own trash, and the system's trash where Graphite can reach it);
/// it asks before deleting for good, and before deleting into a trash it cannot undo from (iCloud Drive's, a file provider's),
/// where the item is gone with only a notice (`WorkspaceModel.offerUndoOfDeletion`). Every other entry point (the command
/// palette, a note's menu) and the iPad and the Mac keep "Confirm file deletion" as Obsidian has it, since the bar would not
/// be seen there.
enum FileDeletionPolicy {
    /// - Parameter trashIsUndoable: Whether an item the system's trash takes can be moved back from where it goes
    ///   (`VaultTrashReach`); it matters only for the system's trash.
    static func asksFirst(method: DeletionMethod, confirmsDeletion: Bool, device: SettingsDevice, undoIsVisible: Bool,
                          trashIsUndoable: Bool = true) -> Bool {
        guard confirmsDeletion else { return false }
        if device == .phone, undoIsVisible, method == .systemTrash, !trashIsUndoable { return true }
        return device != .phone || !undoIsVisible || method == .permanent
    }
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
