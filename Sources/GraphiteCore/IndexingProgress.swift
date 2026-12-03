/**
 * File: IndexingProgress.swift
 * ----------------------------
 * Layer: Core
 * Description: How far a scan of the whole vault has come: the files it has looked at, and how many it expects.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import Foundation

/// How far a scan of the whole vault has come: the files it has looked at and, when it can say, how many the vault is
/// expected to have (what the index held before, or the last scan found).
public struct IndexingProgress: Sendable, Equatable {
    public let examinedFiles: Int
    /// Nil for a vault the index has never seen. It is only an expectation, so `examinedFiles` can pass it.
    public let expectedFiles: Int?

    public init(examinedFiles: Int, expectedFiles: Int?) {
        self.examinedFiles = examinedFiles
        self.expectedFiles = expectedFiles
    }
}
