/**
 * File: InkPreset.swift
 * ---------------------
 * Layer: UI
 * Description: One drawing tool of the Pencil bar: an ink with its color, width, opacity and three widths, and the
 *              widths the tool had as the other inks it has been.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 27/12/2026
 */

import SwiftUI
import GraphiteCore

/// One drawing tool of the bar as its owner set it up: an ink with its color, width and
/// opacity, and the three widths the bar offers for it. The bar starts with three tools and
/// holds up to `PencilToolbox.maximumPresetCount`.
struct InkPreset: Codable, Equatable, Identifiable {
    var id = UUID()
    var ink: PencilInk
    var colorHex: String
    var width: Double
    var opacity = 1.0
    /// The tool's three sizes on the bar, from the ink's own (`PencilInk.widthChoices`); a
    /// second tap on the size in use changes its width.
    var widthChoices: [Double]
    /// The sizes this tool was given as the other inks it has been, one entry for each, so a tool turned from a fountain
    /// pen into a pencil and back draws as it did before.
    private(set) var sizesOfOtherInks: [InkSizes] = []

    /// The width and the three sizes a tool has as one ink.
    struct InkSizes: Codable, Equatable {
        var ink: PencilInk
        var width: Double
        var widthChoices: [Double]
    }

    static let opacityRange = 0.1...1.0

    init(ink: PencilInk) {
        self.ink = ink
        colorHex = ink.defaultColorHex
        width = ink.mediumWidth
        widthChoices = ink.widthChoices
    }

    private enum CodingKeys: String, CodingKey {
        case id, ink, colorHex, width, opacity, widthChoices, sizesOfOtherInks
    }

    /// A tool saved before its sizes could be changed has the ink's own, and one saved before it remembered the sizes
    /// it had as other inks, or with an ink this build does not know among them, remembers none.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        ink = try container.decode(PencilInk.self, forKey: .ink)
        colorHex = try container.decode(String.self, forKey: .colorHex)
        width = try container.decode(Double.self, forKey: .width)
        opacity = try container.decode(Double.self, forKey: .opacity)
        widthChoices = try container.decodeIfPresent([Double].self, forKey: .widthChoices) ?? ink.widthChoices
        sizesOfOtherInks = (try? container.decodeIfPresent([InkSizes].self, forKey: .sizesOfOtherInks)) ?? []
    }

    /// Turns the tool into another ink. It keeps its color, and takes the width and sizes it last had as that ink. The
    /// first time they are the ink's own: a pen's width would be a hairline for watercolor.
    mutating func become(_ newInk: PencilInk) {
        guard newInk != ink else { return }
        // A highlighter in the pen's black hides what it marks, and a pen in highlighter
        // yellow is hard to read: a color that is still the old ink's default follows.
        if colorHex == ink.defaultColorHex { colorHex = newInk.defaultColorHex }
        let sizesBefore = InkSizes(ink: ink, width: width, widthChoices: widthChoices)
        let rememberedSizes = sizesOfOtherInks.first { sizes in sizes.ink == newInk }
        sizesOfOtherInks.removeAll { sizes in sizes.ink == newInk || sizes.ink == sizesBefore.ink }
        sizesOfOtherInks.append(sizesBefore)
        ink = newInk
        width = rememberedSizes?.width ?? newInk.mediumWidth
        widthChoices = rememberedSizes?.widthChoices ?? newInk.widthChoices
    }

    /// The preset with every value one the bar can show: a stored state written by another
    /// build, or by hand, may hold others.
    var validated: InkPreset {
        var preset = self
        preset.colorHex = TextColorMarkup.canonicalHex(colorHex) ?? ink.defaultColorHex
        preset.opacity = opacity.isFinite ? min(max(opacity, Self.opacityRange.lowerBound), Self.opacityRange.upperBound) : 1
        let sizes = InkSizes(ink: ink, width: width, widthChoices: widthChoices).validated
        preset.width = sizes.width
        preset.widthChoices = sizes.widthChoices
        var inksSeen: Set<PencilInk> = [ink]
        preset.sizesOfOtherInks = sizesOfOtherInks.filter { sizes in inksSeen.insert(sizes.ink).inserted }.map(\.validated)
        return preset
    }
}

private extension InkPreset.InkSizes {
    /// The sizes with every width one the ink draws.
    var validated: InkPreset.InkSizes {
        let widthRange = ink.widthRange
        func drawableWidth(_ width: Double, otherwise fallbackWidth: Double) -> Double {
            width.isFinite ? min(max(width, widthRange.lowerBound), widthRange.upperBound) : fallbackWidth
        }
        var sizes = self
        sizes.width = drawableWidth(width, otherwise: ink.mediumWidth)
        sizes.widthChoices = widthChoices.count == ink.widthChoices.count
            ? zip(widthChoices, ink.widthChoices).map { storedWidth, inkWidth in drawableWidth(storedWidth, otherwise: inkWidth) }
            : ink.widthChoices
        return sizes
    }
}

#if canImport(UIKit)
import UIKit
import PencilKit

extension InkPreset {
    var inkingTool: PKInkingTool {
        let inkType = ink.inkType
        let validWidths = inkType.validWidthRange
        // The fountain pen draws thinner than its ink type names (`PencilInk.widthRange`).
        let leastWidth = min(validWidths.lowerBound, CGFloat(ink.widthRange.lowerBound))
        let color = (UIColor(graphiteHex: colorHex) ?? .black).withAlphaComponent(CGFloat(opacity))
        return PKInkingTool(inkType, color: color, width: min(max(CGFloat(width), leastWidth), validWidths.upperBound))
    }
}
#endif
