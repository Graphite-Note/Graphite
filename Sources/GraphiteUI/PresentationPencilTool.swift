/**
 * File: PresentationPencilTool.swift
 * ----------------------------------
 * Layer: UI
 * Description: What Apple Pencil does on a presented slide, the laser or ink that fades, and the ink's colours (four,
 *              or any colour), kept on the device; and the mapping of a point between a screen's slide and the
 *              slide's canvas.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 18/12/2026
 */

import SwiftUI
import GraphiteCore

/// What Apple Pencil does on a presented slide (decision 9). Neither leaves anything in the note.
enum PresentationPencilTool: String, CaseIterable, Identifiable {
    /// Graphite's laser of pages and drawings, as its dot or line style is set.
    case laser
    /// Ink in a colour, which fades a moment after the Pencil lifts.
    case fadingInk

    static let preferenceKey = "GraphitePresentationPencilTool"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .laser: "Laser Pointer"
        case .fadingInk: "Fading Ink"
        }
    }

    /// The symbols of the Pencil bar's tools, so a tool looks the same on a slide as on a page: the laser's is only the
    /// fallback of its own glyph (`image`), and fading ink is an ink.
    var symbolName: String {
        switch self {
        case .laser: PencilToolKind.laser.symbolName
        case .fadingInk: PencilToolKind.ink.symbolName
        }
    }

    #if canImport(UIKit)
    /// The tool's picture in the presentation's menu: the laser pointer's own glyph, as the Pencil bar and the floating
    /// palette draw it (asked 2026-12-11: the same icon for a tool everywhere), else the tool's symbol.
    @MainActor var image: Image {
        switch self {
        case .laser: LaserPointerGlyph.templateImage().map { glyph in Image(uiImage: glyph) } ?? Image(systemName: symbolName)
        case .fadingInk: Image(systemName: symbolName)
        }
    }
    #endif

    /// The tool kept in `defaults`: the laser when none, or one this build does not know, is kept.
    static func stored(in defaults: UserDefaults) -> PresentationPencilTool {
        defaults.string(forKey: preferenceKey).flatMap(PresentationPencilTool.init(rawValue:)) ?? .laser
    }
}

/// The colours fading ink is written in: four that read on light and dark slides alike, or any colour picked with the
/// system's colour picker (asked 2026-12-11), kept on the device as its name or its `#rrggbb`.
enum PresentationInkColor: Hashable, Identifiable, RawRepresentable {
    case red, blue, green, orange
    /// Any colour, as sRGB components from 0 to 1.
    case custom(red: Double, green: Double, blue: Double)

    static let preferenceKey = "GraphitePresentationInkColor"

    /// The colours the menu offers, in its order.
    static let presets: [PresentationInkColor] = [.red, .blue, .green, .orange]

    /// A name of the offered colours, or any colour written `#rrggbb`; nil for anything else.
    init?(rawValue: String) {
        if let preset = Self.presets.first(where: { preset in preset.rawValue == rawValue }) {
            self = preset
        } else if rawValue.hasPrefix("#"), let canonicalHex = TextColorMarkup.canonicalHex(rawValue), canonicalHex.count == 7,
                  let packed = UInt32(canonicalHex.dropFirst(), radix: 16) {
            self = .custom(red: Double(packed >> 16 & 0xFF) / 255, green: Double(packed >> 8 & 0xFF) / 255, blue: Double(packed & 0xFF) / 255)
        } else {
            return nil
        }
    }

    var rawValue: String {
        switch self {
        case .red: "red"
        case .blue: "blue"
        case .green: "green"
        case .orange: "orange"
        case .custom: hex
        }
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .red: "Red"
        case .blue: "Blue"
        case .green: "Green"
        case .orange: "Orange"
        case .custom: "Color \(hex)"
        }
    }

    /// The colour's red, green and blue components, from 0 to 1.
    var components: (red: Double, green: Double, blue: Double) {
        switch self {
        case .red: (0.92, 0.2, 0.18)
        case .blue: (0.16, 0.45, 0.95)
        case .green: (0.18, 0.7, 0.33)
        case .orange: (0.98, 0.58, 0.1)
        case .custom(let red, let green, let blue): (red, green, blue)
        }
    }

    /// `#rrggbb` in lowercase.
    var hex: String {
        func byte(_ component: Double) -> Int { Int((min(max(component, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(components.red), byte(components.green), byte(components.blue))
    }

    var color: Color { Color(red: components.red, green: components.green, blue: components.blue) }

    static func stored(in defaults: UserDefaults) -> PresentationInkColor {
        defaults.string(forKey: preferenceKey).flatMap(PresentationInkColor.init(rawValue:)) ?? .red
    }
}

/// The Pencil's choices a presentation starts with, read from the device's preferences when it starts.
struct PresentationPencilChoices: Equatable {
    var tool: PresentationPencilTool
    var inkColor: PresentationInkColor
    var laserStyle: LaserPointerStyle

    static func stored(in defaults: UserDefaults) -> PresentationPencilChoices {
        PresentationPencilChoices(tool: .stored(in: defaults), inkColor: .stored(in: defaults), laserStyle: .stored(in: defaults))
    }
}

/// Where a point of a screen's slide is on the slide's canvas, and back: the marks of the Pencil travel between
/// the device and an external display in canvas points, so they land on the same words on both.
struct PresentationCanvasMapping: Equatable {
    /// Where the canvas is drawn in the view, in the view's points (`NoteSlideView.canvasFrame(in:)`).
    let canvasFrame: CGRect
    /// The view's points per canvas point.
    let scale: CGFloat

    init(viewSize: CGSize, canvasShape: SlideCanvasShape = .widescreen) {
        canvasFrame = NoteSlideView.canvasFrame(in: viewSize, shape: canvasShape)
        let canvasWidth = canvasShape.canvasSize(in: viewSize).width
        scale = canvasWidth > 0 ? canvasFrame.width / canvasWidth : 1
    }

    func canvasPoint(fromViewPoint viewPoint: CGPoint) -> CGPoint {
        guard scale > 0 else { return viewPoint }
        return CGPoint(x: (viewPoint.x - canvasFrame.minX) / scale, y: (viewPoint.y - canvasFrame.minY) / scale)
    }

    func viewPoint(fromCanvasPoint canvasPoint: CGPoint) -> CGPoint {
        CGPoint(x: canvasFrame.minX + canvasPoint.x * scale, y: canvasFrame.minY + canvasPoint.y * scale)
    }
}
