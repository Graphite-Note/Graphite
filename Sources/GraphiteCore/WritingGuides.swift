/**
 * File: WritingGuides.swift
 * -------------------------
 * Layer: Core
 * Description: The lines or dots shown on a PDF's pages while writing, remembered for each PDF of a vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

/// The lines or dots a PDF's pages show while they are written on. They are never part of the file.
public struct WritingGuides: Codable, Equatable, Sendable {
    public var pattern: DrawingPaperPattern
    public var spacing: DrawingPaperSpacing

    public init(pattern: DrawingPaperPattern, spacing: DrawingPaperSpacing = .standard) {
        self.pattern = pattern
        self.spacing = spacing
    }

    public static let plain = WritingGuides(pattern: .plain)

    /// The guides as a paper to draw under the ink: light gray, so they stay behind the page's own content.
    public var paper: DrawingPaper {
        DrawingPaper(pattern: pattern, appearsInSavedDrawing: false, spacing: spacing, lineColor: .gray, lineStrength: .light)
    }
}

/// The guides chosen for the PDFs of one vault. Kept on the device, as the places documents were left at are
/// (`DocumentPlaceMemory`), never in the vault. The most recently chosen `maximumDocumentCount` are kept.
public struct WritingGuideMemory: Codable, Equatable, Sendable {
    public static let maximumDocumentCount = 400

    private struct ChosenGuides: Codable, Equatable, Sendable {
        var guides: WritingGuides
        /// Higher than those of the guides chosen before.
        var choiceNumber: Int
    }

    private var guidesByPath: [String: ChosenGuides] = [:]

    public init() {}

    public var documentCount: Int { guidesByPath.count }

    /// The guides of a PDF, none until some are chosen for it.
    public func guides(of path: VaultPath) -> WritingGuides {
        guidesByPath[path.rawValue]?.guides ?? .plain
    }

    /// Remembers the guides chosen for a PDF; choosing none forgets it. Those chosen longest ago make way beyond the bound.
    public mutating func choose(_ guides: WritingGuides, for path: VaultPath) {
        guard guides.pattern != .plain else {
            guidesByPath[path.rawValue] = nil
            return
        }
        let latestChoiceNumber = guidesByPath.values.map(\.choiceNumber).max() ?? 0
        guidesByPath[path.rawValue] = ChosenGuides(guides: guides, choiceNumber: latestChoiceNumber + 1)
        guard guidesByPath.count > Self.maximumDocumentCount,
              let oldestPath = guidesByPath.min(by: { entry, other in entry.value.choiceNumber < other.value.choiceNumber })?.key else { return }
        guidesByPath[oldestPath] = nil
    }

    /// Keeps the guides with their PDFs when a file or folder is renamed or moved.
    public mutating func followMove(from oldPath: VaultPath, to newPath: VaultPath) {
        for (rawPath, chosenGuides) in guidesByPath {
            guard let path = try? VaultPath(rawPath), path.isInside(oldPath), // A damaged path names no file that moved.
                  let movedPath = try? path.replacingPrefix(oldPath, with: newPath) else { continue } // No place for it: it stays.
            guidesByPath[rawPath] = nil
            guidesByPath[movedPath.rawValue] = chosenGuides
        }
    }

    public mutating func forget(inside removedPath: VaultPath) {
        for rawPath in guidesByPath.keys where (try? VaultPath(rawPath))?.isInside(removedPath) == true { // A damaged path is inside nothing.
            guidesByPath[rawPath] = nil
        }
    }
}
