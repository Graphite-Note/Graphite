/**
 * File: BaseNewItemPathCandidates.swift
 * -------------------------------------
 * Layer: Core
 * Description: The vault paths a base's written `newItemTemplate` or `newItemFolder` can mean when the base's folder
 *              is opened from a vault root other than the one the path was written from.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// Where New looks for the template and the folder a base names (`Docs/Bases-relations-todo.md`, section 5).
///
/// A folder opened inside a larger vault and also as a vault of its own sees the same base, but the base's paths are
/// vault paths written from one of those roots. The path as written comes first, so a base whose paths resolve keeps
/// its meaning. Then come the path under each folder above the base file, nearest first, which is how a larger vault
/// sees a path written from a vault inside it, and then the path at the vault root with its leading folders dropped
/// one by one, which is how a vault inside the original one sees it.
public enum BaseNewItemPathCandidates {
    /// The vault paths `written` can mean for the base at `baseFile`, in the order New tries them, without repeats.
    /// - Parameter written: The `newItemTemplate` or `newItemFolder` value as the base file has it.
    /// - Parameter baseFile: The `.base` file, or the note whose code block holds the base.
    /// - Parameter isWrittenFromThisRoot: Whether the path's first folder is in this vault: the path was then written from
    ///   its root, and a file or folder with the name of its end is another one.
    /// - Parameter foldersAboveRoot: The names of the vault's own folder and the ones it is in, outermost first. A vault `Notes`
    ///   that has a folder `Notes` too may see `Notes/places` written from the folder above: its end is tried as well.
    /// - Returns: Empty when `written` names the vault root or no vault path.
    public static func candidates(written: String, baseFile: VaultPath, isWrittenFromThisRoot: Bool = false,
                                  foldersAboveRoot: [String] = []) -> [VaultPath] {
        let normalized = BaseEvaluator.normalizedFolderPath(written)
        guard !normalized.isEmpty, let asWritten = try? VaultPath(normalized) else { return [] } // A path outside the vault: none.
        var candidates = [asWritten]
        var folderAboveBase = baseFile.parent
        while folderAboveBase != .root {
            if let underFolder = try? folderAboveBase.appending(asWritten.rawValue) { candidates.append(underFolder) } // Always valid: both are.
            folderAboveBase = folderAboveBase.parent
        }
        let components = asWritten.rawValue.split(separator: "/")
        let folderKeys = foldersAboveRoot.map(WikiLinkResolver.caseFoldedKey)
        let writtenKeys = components.map { name in WikiLinkResolver.caseFoldedKey(String(name)) }
        for droppedCount in components.indices.dropFirst()
        where !isWrittenFromThisRoot || Array(folderKeys.suffix(droppedCount)) == Array(writtenKeys.prefix(droppedCount)) {
            let shortened = components[droppedCount...].joined(separator: "/")
            if let atRoot = try? VaultPath(shortened) { candidates.append(atRoot) } // Always valid: a tail of a vault path.
        }
        var seen = Set<VaultPath>()
        return candidates.filter { candidate in seen.insert(candidate).inserted }
    }
}
