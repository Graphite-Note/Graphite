import CoreGraphics
import Foundation

/// One straight strip of tape over a page: `thickness` wide along the segment from `start` to `end`, in page points from
/// the page's top-left corner. Graphite writes it as its own tape, over everything else on the page.
public struct ImportedTape: Sendable, Equatable {
    public let start: CGPoint
    public let end: CGPoint
    public let thickness: Double
    public let color: NotebookImportColor

    public init(start: CGPoint, end: CGPoint, thickness: Double, color: NotebookImportColor) {
        self.start = start
        self.end = end
        self.thickness = thickness
        self.color = color
    }

    /// False when a damaged source places it, or makes it so wide, beyond `ImportedStroke.greatestDistanceInPoints`.
    var isNearThePage: Bool {
        ImportedStroke.isUsable(start) && ImportedStroke.isUsable(end) && (0...ImportedStroke.greatestDistanceInPoints).contains(thickness)
    }
}
