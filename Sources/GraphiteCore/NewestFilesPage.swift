/**
 * File: NewestFilesPage.swift
 * ---------------------------
 * Layer: Core
 * Description: A page of the vault's files by the time they last changed, as the index reads them and a picture picker
 *              shows them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation

/// A page of files, newest first.
public struct NewestFilesPage: Sendable, Equatable {
    /// Where a page ends: the next one starts with the file after it, also when files were added or removed meanwhile.
    public struct End: Sendable, Hashable {
        public let modified: Double
        public let path: String

        public init(modified: Double, path: String) {
            self.modified = modified
            self.path = path
        }
    }

    public let files: [VaultPath]
    /// Where the page ends; nil when no file comes after it.
    public let end: End?

    public init(files: [VaultPath], end: End?) {
        self.files = files
        self.end = end
    }
}
