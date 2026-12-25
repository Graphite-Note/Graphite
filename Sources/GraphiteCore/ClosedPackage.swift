/**
 * File: ClosedPackage.swift
 * -------------------------
 * Layer: Core
 * Description: Folders that are one document or one app, whose contents are not the vault's files.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import Foundation

/// A folder the system shows as one item: an app, an RTFD document. What is in it is no file of the vault.
///
/// Its extension is what makes a folder one, and any app may claim any extension: with one installed that calls “md” a package,
/// every note in a folder named “Lectures.md” was gone from the index. A folder named as a kind of file Graphite opens is one
/// to look into all the same.
public enum ClosedPackage {
    /// Whether the folder at `location` is one. Asked of folders alone.
    public static func isAt(_ location: URL) -> Bool {
        let fileExtension = location.pathExtension
        guard !fileExtension.isEmpty, DocumentKind(fileExtension: fileExtension) == .other else { return false }
        return (try? location.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true // Gone meanwhile: nothing to look into.
    }
}
