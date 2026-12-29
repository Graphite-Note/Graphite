/**
 * File: VaultUseCounts.swift
 * --------------------------
 * Layer: Core
 * Description: A tag or a property's value with how many of the vault's notes use it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

/// A tag and how many files use it.
public struct TagCount: Hashable, Sendable {
    public let tag: String
    public let fileCount: Int

    public init(tag: String, fileCount: Int) {
        self.tag = tag
        self.fileCount = fileCount
    }
}

/// A value a property takes in the vault, and how many notes give it that value.
public struct PropertyValueCount: Hashable, Sendable {
    public let value: String
    public let fileCount: Int
    /// Whether most notes write it in quotes, as text: `"1.10"`, which without them is the number 1.1.
    public var isText: Bool

    public init(value: String, fileCount: Int, isText: Bool = false) {
        self.value = value
        self.fileCount = fileCount
        self.isText = isText
    }
}
