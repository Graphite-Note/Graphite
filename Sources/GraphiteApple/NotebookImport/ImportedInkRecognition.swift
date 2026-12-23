/**
 * File: ImportedInkRecognition.swift
 * ----------------------------------
 * Layer: Apple
 * Description: Tells the handwriting of an imported notebook from ink drawn in Graphite, by the even timing the import
 *              gives its samples.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import PencilKit

public enum ImportedInkRecognition {
    /// How far a sample's time may be from the import's. A drawing written and read back keeps its times to a few
    /// microseconds, also minutes into a stroke. The samples of a mouse that reports 125 times a second are 8 milliseconds
    /// apart as well, but tens of microseconds off, and a signature drawn with one is no import.
    private static let timingToleranceSeconds = 0.00001

    /// Whether the strokes were imported: most of those with more than one sample have the import's even timing. What the
    /// pixel eraser left of a stroke may not.
    public static func areImported(_ strokes: [PKStroke]) -> Bool {
        let timedStrokes = strokes.filter { stroke in stroke.path.count > 1 }
        return timedStrokes.count { stroke in hasTheImportsTiming(stroke) } * 2 > timedStrokes.count
    }

    private static func hasTheImportsTiming(_ stroke: PKStroke) -> Bool {
        guard let start = stroke.path.first?.timeOffset else { return false }
        return stroke.path.enumerated().allSatisfy { sampleIndex, sample in
            abs(sample.timeOffset - start - Double(sampleIndex) * ImportedStrokeBuilder.secondsBetweenSamples) < timingToleranceSeconds
        }
    }
}
