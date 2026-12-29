/**
 * File: PictureNaming.swift
 * -------------------------
 * Layer: UI
 * Description: Renaming a picture in the picture viewer: the name typed in place of its title, where the rename stands, and how the
 *              viewer finds a file again that moved while it was shown.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import SwiftUI
import GraphiteCore

/// The name of the picture in the viewer while it is typed: one per viewer (`ViewedPicture`), so closing it drops what was
/// typed with it.
@MainActor @Observable
final class PictureNaming {
    enum Stage: Equatable {
        /// The name is the title.
        case shown
        /// The name is a field; `problem` says why the name last entered cannot be used, until it is changed.
        case typing(problem: String?)
        /// The file is being renamed, or the question about its links is open.
        case renaming
    }

    private(set) var stage = Stage.shown
    /// What the field holds: the name without its extension.
    private(set) var typedName = ""

    /// Whether the field is in the title's place.
    var isUnderWay: Bool { stage != .shown }

    var problem: String? {
        if case .typing(let problem) = stage { return problem }
        return nil
    }

    func begin(renaming path: VaultPath) {
        guard stage == .shown else { return }
        typedName = path.stem
        stage = .typing(problem: nil)
    }

    /// Takes in what the field holds. What it said about the name before no longer holds; while the file is being renamed the
    /// name stays as it was entered.
    func type(_ name: String) {
        guard case .typing(let problem) = stage, name != typedName else { return }
        typedName = name
        if problem != nil { stage = .typing(problem: nil) }
    }

    /// Leaves the picture its name. A rename that has begun goes on.
    func cancel() {
        guard case .typing = stage else { return }
        stage = .shown
    }

    /// Renames the picture at `path` to the name typed. The field stays, with the name typed, when the name cannot be used and
    /// when the rename did not happen.
    /// - Parameters:
    ///   - problem: Why a name, without its extension, cannot be the picture's; nil when it can.
    ///   - rename: Renames the picture; false when it did not happen, which it has told the person.
    func finish(renaming path: VaultPath, problem: (String) -> String?, rename: (String) async -> Bool) async {
        guard case .typing = stage else { return }
        let typed = RenamedFileName.withoutTypedExtension(typedName, fileExtension: (path.name as NSString).pathExtension)
        switch InlineTitleEdit.outcome(typed: typed, currentName: path.stem) {
        case .keep:
            stage = .shown
        case .rename(let name):
            if let problem = problem(name) {
                stage = .typing(problem: problem)
                AccessibilityNotification.Announcement(problem).post()
                return
            }
            stage = .renaming
            stage = await rename(name) ? .shown : .typing(problem: nil)
        }
    }
}

/// A file that got another place while the viewer showed it, by which the viewer finds again what it keeps under the old one.
struct PictureFileMove: Equatable {
    let from: VaultPath
    let to: VaultPath
    let fromLocation: URL
    let toLocation: URL

    /// Where the file once at `location` is after `moves`, oldest first.
    static func location(_ location: URL, after moves: some Sequence<PictureFileMove>) -> URL {
        moves.reduce(location) { location, move in location == move.fromLocation ? move.toLocation : location }
    }

    /// The path of the file once at `path` after `moves`, oldest first.
    static func path(_ path: VaultPath, after moves: some Sequence<PictureFileMove>) -> VaultPath {
        moves.reduce(path) { path, move in path == move.from ? move.to : path }
    }
}

/// What the name at the top of the viewer offers for the picture shown.
struct PictureViewerNaming {
    let path: VaultPath
    /// The name while it is typed.
    let model: PictureNaming
    /// The commands of the name's menu, in its order; `PictureCommand.rename` turns the name into a field.
    let commands: [PictureCommand]
    let perform: (PictureCommand) -> Void
    /// Renames the picture to the name typed.
    let finishRenaming: () -> Void
    /// The moves of the files shown since the viewer opened, by which a picture stays in view when it is renamed.
    let fileMoves: [PictureFileMove]
    /// The window's notice, which the viewer covers.
    let notice: Binding<String?>
    /// The last file action, whose Undo stands over the viewer after a rename.
    let fileUndo: FileUndoModel
    let undo: () -> Void

    /// Whether an offer takes back the rename of the picture shown.
    func isOfferForPictureShown(_ offer: FileUndoOffer) -> Bool {
        guard case .move(_, let destination, _) = offer.action else { return false }
        return destination == path
    }
}
