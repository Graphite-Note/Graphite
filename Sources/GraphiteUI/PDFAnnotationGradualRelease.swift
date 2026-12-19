/**
 * File: PDFAnnotationGradualRelease.swift
 * ---------------------------------------
 * Layer: UI
 * Description: Releases PDFKit annotations a PDF document no longer needs on the main thread, a few hundred at each turn
 *              of the run loop, so freeing a densely written PDF's strokes never takes a frame.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */
import Foundation
import PDFKit
import GraphiteCore

/// PDFKit's annotations must be freed on the main thread (`PDFPageInkRenderer`), and freeing them is most of what
/// freeing a document of densely written pages costs: the ink renderer's copy of a 9-page notebook of 6,000 strokes a
/// page, freed whole on the main thread, took a 300 ms frame in a scroll (`PDFInkOnTheDeviceHostedTests`, iPad simulator,
/// 2026-12-19). Its document goes on another thread, the annotations it read are handed here, and a main-actor task
/// frees `annotationsPerTurn` of them at a time, 4 ms apart, so frames are drawn between turns (the main queue is also
/// served while a scroll tracks).
@MainActor
enum PDFAnnotationGradualRelease {
    /// About 2 ms of freeing on the iPad simulator.
    static let annotationsPerTurn = 300
    private static let timeBetweenTurns = Duration.milliseconds(4)

    /// The annotations not yet freed; the only holder of its array, so each turn frees its share in place.
    private final class Remaining {
        var annotations: [PDFAnnotation]
        init(_ annotations: [PDFAnnotation]) { self.annotations = annotations }
    }

    /// Frees the annotations, the last held first, over the next turns of the main queue.
    static func release(_ annotations: sending [PDFAnnotation], waitingWith clock: any ApplicationClock) {
        guard !annotations.isEmpty else { return }
        let remaining = Remaining(annotations)
        Task { @MainActor in
            while !remaining.annotations.isEmpty {
                remaining.annotations.removeLast(min(annotationsPerTurn, remaining.annotations.count))
                guard !remaining.annotations.isEmpty else { return }
                try? await clock.sleep(for: timeBetweenTurns) // Nothing cancels the task; cancelled, it would free the rest without waiting.
            }
        }
    }
}
