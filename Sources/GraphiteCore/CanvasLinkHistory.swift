/**
 * File: CanvasLinkHistory.swift
 * -----------------------------
 * Layer: Core
 * Description: Keeps the undo steps of an open canvas usable after Graphite wrote new paths into its file, as a rename does.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// What a move or rename changes in a canvas: the paths of its cards and group backgrounds, and the links in its text
/// cards. It can be made in any version of the canvas, so also in one that Undo brings back.
public struct CanvasLinkUpdate: Sendable {
    private struct WrittenLink: Hashable {
        let isWiki: Bool
        let path: String
    }

    let oldPath: VaultPath
    let newPath: VaultPath
    /// Paths written in another way than the vault spells them, such as with other capitals.
    private var changedPaths: [String: String] = [:]
    private var changedLinks: [WrittenLink: String] = [:]
    private var names: NamesAfterMove?

    /// What the links in a text card that was not on the board as the item moved are read by, once Undo brings it back.
    public struct NamesAfterMove: Sendable {
        let canvasPath: VaultPath
        /// Whether a folder moved, which no link names: `[[A]]` is a note, also beside a folder `A`.
        let isFolder: Bool
        /// Whether no file has the item's old name any more, so that a link of just that name meant the item.
        let isOldNameFree: Bool
        let isNewNameUnique: Bool
        /// The item's old name as a Wikilink and a Markdown link may write it.
        fileprivate var spellingsOfOldName: Set<String> = []

        public init(canvasPath: VaultPath, isFolder: Bool, isOldNameFree: Bool, isNewNameUnique: Bool) {
            self.canvasPath = canvasPath
            self.isFolder = isFolder
            self.isOldNameFree = isOldNameFree
            self.isNewNameUnique = isNewNameUnique
        }
    }

    /// The move of `oldPath` to `newPath`, as it turned one version of the canvas into another. Nil when anything else
    /// differs between the two, and when the canvas shows the item and was left with its old path.
    public init?(turning previous: CanvasFile, into updated: CanvasFile, byMoving oldPath: VaultPath, to newPath: VaultPath,
                 names: NamesAfterMove? = nil) {
        self.oldPath = oldPath
        self.newPath = newPath
        let oldName = oldPath.stem
        self.names = names
        // A name with nothing to encode has one spelling.
        self.names?.spellingsOfOldName = [oldName, oldName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? oldName]
        let previousSources = previous.linkSources, updatedSources = updated.linkSources
        guard previousSources.count == updatedSources.count else { return nil }
        for (previousSource, updatedSource) in zip(previousSources, updatedSources) where previousSource != updatedSource {
            guard previousSource.kind == updatedSource.kind, previousSource.elementIndex == updatedSource.elementIndex else { return nil }
            guard previousSource.kind == .text else {
                changedPaths[previousSource.value] = updatedSource.value
                continue
            }
            // Links that cannot be read are not told apart from another change.
            guard let previousLinks = try? NoteLinkScanner.links(in: previousSource.value), // see above
                  let updatedLinks = try? NoteLinkScanner.links(in: updatedSource.value), // see above
                  previousLinks.count == updatedLinks.count else { return nil }
            for (previousLink, updatedLink) in zip(previousLinks, updatedLinks) where previousLink.target != updatedLink.target {
                let writtenLink = WrittenLink(isWiki: previousLink.isWiki, path: LinkRewriter.writtenPath(of: previousLink))
                changedLinks[writtenLink] = LinkRewriter.writtenPath(of: updatedLink)
            }
        }
        if previous.applying(self).file.bytes == updated.bytes { return }
        guard names != nil else { return nil }
        // The move read a link of this canvas in another way, so none is guessed at.
        self.names = nil
        guard previous.applying(self).file.bytes == updated.bytes else { return nil }
    }

    /// The new path part of a link the canvas did not hold as the item moved, when it plainly named the item or a file in it.
    private func pathPart(ofLinkBroughtBack link: NoteLink) -> String? {
        guard let names else { return nil }
        let writtenPath = LinkRewriter.writtenPath(of: link)
        let variants = WikiLinkResolver.fileNameVariants(for: writtenPath.hasPrefix("/") ? String(writtenPath.dropFirst()) : writtenPath)
        // Not a path of the vault: no file of it.
        var previousTarget = variants.lazy.compactMap { variant in try? VaultPath(variant) } // see above
            .first { path in path.isInside(oldPath) && !(names.isFolder && path == oldPath) }
        if previousTarget == nil, names.isOldNameFree, !names.isFolder,
           variants.contains(where: { name in WikiLinkResolver.caseFoldedKey(name) == WikiLinkResolver.caseFoldedKey(oldPath.name) }) { previousTarget = oldPath }
        guard let previousTarget, let target = try? previousTarget.replacingPrefix(oldPath, with: newPath) else { return nil } // Cannot be named there.
        return LinkRewriter.pathPart(linkingTo: target, from: names.canvasPath, writtenPath: writtenPath, isWiki: link.isWiki,
                                     previousTarget: previousTarget, previousSource: names.canvasPath, isNameUnique: names.isNewNameUnique)
    }

    /// Whether a text card may link to the item: its links are looked for only then.
    private func mayNameItem(_ text: String) -> Bool {
        guard let names, text.utf8.contains(UInt8(ascii: "[")) else { return false }
        return names.spellingsOfOldName.contains { spelling in text.range(of: spelling, options: .caseInsensitive) != nil }
    }

    /// What `source` holds after the move; nil when it stays as it is.
    func newValue(of source: CanvasLinkSource) -> String? {
        switch source.kind {
        case .filePath, .groupBackground:
            if let changedPath = changedPaths[source.value] { return changedPath }
            guard let path = try? VaultPath(source.value), path.isInside(oldPath), // Not a path of the vault: no file of it.
                  let movedPath = try? path.replacingPrefix(oldPath, with: newPath) else { return nil } // Cannot be named there: left as it is.
            return movedPath.rawValue
        case .text:
            guard !changedLinks.isEmpty || mayNameItem(source.value), let links = try? NoteLinkScanner.links(in: source.value) else { return nil } // Unreadable: left as it is.
            let text = source.value as NSString
            let replacements = links.compactMap { link -> (range: NSRange, text: String)? in
                let writtenLink = WrittenLink(isWiki: link.isWiki, path: LinkRewriter.writtenPath(of: link))
                guard link.length > 0, let newPathPart = changedLinks[writtenLink] ?? pathPart(ofLinkBroughtBack: link), newPathPart != writtenLink.path,
                      let replacement = LinkRewriter.replacingPath(inLinkText: text.substring(with: link.range), isWiki: link.isWiki, newPathPart: newPathPart)
                else { return nil }
                return (link.range, replacement)
            }
            return replacements.isEmpty ? nil : LinkRewriter.applying(replacements, to: source.value)
        }
    }
}

extension CanvasFile {
    /// The canvas with the paths `update` changes, and the patches to that version and back. A canvas it cannot be made in
    /// stays as it is.
    func applying(_ update: CanvasLinkUpdate) -> (file: CanvasFile, patch: CanvasPatch, undoPatch: CanvasPatch) {
        let replacements = linkSources.compactMap { source in update.newValue(of: source).map { newValue in (source: source, newValue: newValue) } }
        guard let splices = try? splices(replacing: replacements), !splices.isEmpty, // see above
              case let patch = CanvasPatch(steps: [splices]),
              let updated = try? applying(patch) else { return (self, CanvasPatch(steps: []), CanvasPatch(steps: [])) } // see above
        return (updated.file, patch, updated.undoPatch)
    }
}

/// The link updates made in an open canvas since its oldest undo step. A step changes the bytes of one version of the file:
/// one made before an update is taken back by going through the version it was made in, and making the update again after it.
public struct CanvasLinkHistory: Sendable {
    /// A link update, and how to take it back from the versions next to the older undo steps and the older redo steps. The
    /// two differ once a step has been undone since.
    private struct MadeUpdate {
        let update: CanvasLinkUpdate
        var patchBackAtUndoSteps: CanvasPatch
        var patchBackAtRedoSteps: CanvasPatch
    }

    private var madeUpdates: [MadeUpdate] = []

    public init() {}

    /// Increases with each update. A step belongs to the version it was made in.
    public var version: Int { madeUpdates.count }

    /// Makes `update` in the canvas as it is now. The steps before it stay usable.
    public mutating func makeUpdate(_ update: CanvasLinkUpdate, in file: CanvasFile) -> CanvasFile {
        let result = file.applying(update)
        madeUpdates.append(MadeUpdate(update: update, patchBackAtUndoSteps: result.undoPatch, patchBackAtRedoSteps: result.undoPatch))
        return result.file
    }

    /// Once no step is left.
    public mutating func forgetUpdates() { madeUpdates = [] }

    /// Takes the newest undo or redo step back.
    /// - Parameter stepVersion: The `version` the step was made in.
    /// - Returns: The canvas after it, and the patch back, which belongs to the version of now.
    public mutating func applying(_ patch: CanvasPatch, madeIn stepVersion: Int, isRedo: Bool,
                                  to file: CanvasFile) throws -> (file: CanvasFile, undoPatch: CanvasPatch) {
        guard stepVersion < version else { return try file.applying(patch) }
        let patchesBack = isRedo ? \MadeUpdate.patchBackAtRedoSteps : \MadeUpdate.patchBackAtUndoSteps
        var steps = madeUpdates[stepVersion...].reversed().flatMap { madeUpdate in madeUpdate[keyPath: patchesBack].steps } + patch.steps
        var currentFile = try file.applying(CanvasPatch(steps: steps)).file
        var newPatchesBack: [CanvasPatch] = []
        for madeUpdate in madeUpdates[stepVersion...] {
            let result = currentFile.applying(madeUpdate.update)
            steps += result.patch.steps
            newPatchesBack.append(result.undoPatch)
            currentFile = result.file
        }
        let result = try file.applying(CanvasPatch(steps: steps))
        for (updateIndex, patchBack) in zip(stepVersion..., newPatchesBack) { madeUpdates[updateIndex][keyPath: patchesBack] = patchBack }
        return result
    }
}
