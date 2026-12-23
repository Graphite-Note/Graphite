/**
 * File: PicturePage.swift
 * -----------------------
 * Layer: UI
 * Description: Which pictures are shown on a white page: those with see-through parts, whose black lines would vanish on
 *              the zoom's black backdrop or in a dark window.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import CoreGraphics
import Foundation
import GraphiteApple

/// The page behind a picture with see-through parts. A note shows such a picture on its own page: a diagram drawn in
/// black without a background reads on a light note, and one drawn in white on a dark note. A Graphite drawing without
/// paper is drawn for white paper, and shown on white in a dark note too.
enum PicturePage {
    /// Whether the zoom, whose backdrop is black, shows the picture on white.
    static func isWhiteInZoom(isSeeThrough: Bool, isDrawing: Bool, isNoteDark: Bool) -> Bool {
        isSeeThrough && (isDrawing || !isNoteDark)
    }

    /// Whether a picture in a note, on a canvas or in a tab of its own is shown on white: the window is its page already
    /// where it is light.
    static func isWhiteInWindow(isDrawing: Bool, isWindowDark: Bool) -> Bool {
        isDrawing && isWindowDark
    }
}

extension CGImage {
    /// Whether some of the picture may be see-through. A picture stored without transparency never is.
    var maySeeThrough: Bool {
        switch alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        case .premultipliedLast, .premultipliedFirst, .last, .first, .alphaOnly: true
        @unknown default: true
        }
    }
}

/// A picture read for the zoom, off the main actor.
struct ZoomedPictureContent: Sendable {
    let image: CGImage
    /// Whether the file is a Graphite drawing whose strokes can be edited.
    let isDrawing: Bool

    static func load(from location: URL, maximumPixelDimension: Int) async throws -> ZoomedPictureContent {
        let image = try await ImageFileService().displayImage(at: location, maximumPixelDimension: maximumPixelDimension)
        // Only a drawing without paper is see-through: another picture is not read twice.
        guard image.maySeeThrough else { return ZoomedPictureContent(image: image, isDrawing: false) }
        let isDrawing = await Task.detached(priority: .userInitiated) { DrawingMetadataReader.hasEditableStrokes(at: location) }.value
        return ZoomedPictureContent(image: image, isDrawing: isDrawing)
    }

    func isOnWhite(isNoteDark: Bool) -> Bool {
        PicturePage.isWhiteInZoom(isSeeThrough: image.maySeeThrough, isDrawing: isDrawing, isNoteDark: isNoteDark)
    }
}
