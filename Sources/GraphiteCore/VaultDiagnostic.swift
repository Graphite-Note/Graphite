/**
 * File: VaultDiagnostic.swift
 * ---------------------------
 * Layer: Core
 * Description: A problem found in a file of the vault: its rule's stable code, its severity, its place in the text and
 *              the facts of it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// How much a problem matters. Only an error fails a check.
public enum VaultDiagnosticSeverity: String, Codable, CaseIterable, Sendable {
    case error, warning, information
}

/// The rules a file of the vault is checked by. The raw values are printed and stored: they never change, and a rule that
/// goes leaves its code unused.
public enum VaultDiagnosticRule: String, Codable, CaseIterable, Sendable {
    case unresolvedLink = "unresolved-link"
    case unresolvedEmbed = "unresolved-embed"
    case missingHeading = "missing-heading"
    case missingBlock = "missing-block"
    case missingFootnote = "missing-footnote"
    case invalidFrontmatter = "invalid-frontmatter"
    case invalidBase = "invalid-base"
    case invalidCanvas = "invalid-canvas"
    case unreadableFile = "unreadable-file"
    case propertyTypeMismatch = "property-type-mismatch"
    case incompleteBase = "incomplete-base"
    case unreadableTarget = "unreadable-target"
    case drawingWithoutEditingData = "drawing-without-editing-data"
    case unverifiedFile = "unverified-file"
    case unverifiedTarget = "unverified-target"

    public var severity: VaultDiagnosticSeverity {
        switch self {
        case .unresolvedLink, .unresolvedEmbed, .missingHeading, .missingBlock, .missingFootnote, .invalidFrontmatter, .invalidBase,
             .invalidCanvas, .unreadableFile: .error
        case .propertyTypeMismatch, .incompleteBase, .unreadableTarget: .warning
        case .drawingWithoutEditingData, .unverifiedFile, .unverifiedTarget: .information
        }
    }
}

/// Why a file's contents are not known.
public enum UnknownFileContents: Error, Equatable, Sendable {
    /// Only in iCloud: reading it would download it, so it is not read.
    case inTheCloud
    case tooLarge(maximumBytes: Int)
    /// The system refuses to open it: its permissions, or macOS privacy settings.
    case permissionDenied
    case notText
    /// A picture whose file is damaged, so what it holds cannot be told.
    case damagedPicture
    case failed(POSIXErrorCode)

    /// Whether this says something is wrong. A file left in the cloud or too large to read is in order as far as anyone knows.
    public var isAFault: Bool {
        switch self {
        case .inTheCloud, .tooLarge: false
        case .permissionDenied, .notText, .damagedPicture, .failed: true
        }
    }
}

/// What was found, with the facts a message needs.
public enum VaultProblem: Equatable, Sendable {
    /// No file of the vault answers the link; `target` is written as in the note, without the name shown.
    case unresolvedTarget(target: String, isEmbed: Bool)
    case missingSection(subpath: NoteSubpath, note: VaultPath)
    case invalidFrontmatter(FrontmatterProblem)
    case invalidBase(BaseDefinitionError)
    /// The base opens without a part of it. `issue` is a sentence of `BaseDefinition.issues`.
    case incompleteBase(issue: String)
    case invalidCanvas(CanvasFileError)
    case propertyTypeMismatch(key: String, declaredType: PropertyType)
    /// - Parameter wasDiscarded: The file holds editing data that no longer fits its picture, as after another app changed it.
    case drawingWithoutEditingData(wasDiscarded: Bool)
    case unknownFile(UnknownFileContents)
    /// Whether the link reaches what it names is not known. `file` is nil when a folder that may hold it could not be listed.
    case unknownTarget(target: String, file: VaultPath?, contents: UnknownFileContents)

    public var rule: VaultDiagnosticRule {
        switch self {
        case .unresolvedTarget(_, let isEmbed): isEmbed ? .unresolvedEmbed : .unresolvedLink
        case .missingSection(.heading, _): .missingHeading
        case .missingSection(.block, _): .missingBlock
        case .missingSection(.footnote, _): .missingFootnote
        case .invalidFrontmatter: .invalidFrontmatter
        case .invalidBase: .invalidBase
        case .incompleteBase: .incompleteBase
        case .invalidCanvas: .invalidCanvas
        case .propertyTypeMismatch: .propertyTypeMismatch
        case .drawingWithoutEditingData: .drawingWithoutEditingData
        case .unknownFile(let contents): contents.isAFault ? .unreadableFile : .unverifiedFile
        case .unknownTarget(_, _, let contents): contents.isAFault ? .unreadableTarget : .unverifiedTarget
        }
    }

    /// What the problem is about, without its place: a link's target, a property's key. The same problem keeps it when an edit
    /// moves its line.
    public var subject: String {
        switch self {
        case .unresolvedTarget(let target, _), .unknownTarget(let target, _, _): target
        case .missingSection(let subpath, let note): note.rawValue + "#" + subpath.text
        case .propertyTypeMismatch(let key, _): key
        case .incompleteBase(let issue): issue
        case .invalidFrontmatter, .invalidBase, .invalidCanvas, .drawingWithoutEditingData, .unknownFile: ""
        }
    }
}

public struct VaultDiagnostic: Equatable, Sendable {
    public let path: VaultPath
    public let problem: VaultProblem
    /// Nil for a problem of the file as a whole, and for one whose place in the text is not known.
    public let place: TextPlace?

    public init(path: VaultPath, problem: VaultProblem, place: TextPlace? = nil) {
        self.path = path
        self.problem = problem
        self.place = place
    }

    public var rule: VaultDiagnosticRule { problem.rule }
    public var severity: VaultDiagnosticSeverity { rule.severity }
}
