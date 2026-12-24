/**
 * File: PDFShapeMenu.swift
 * ------------------------
 * Layer: UI
 * Description: The menu of a selected shape on the iPad and the iPhone: its border, fill and width, or, for a strip of
 *              tape, uncovering it and its colour, then deleting it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore
import GraphiteApple

/// The menu of a selected shape on the iPad: Border, Fill (a rectangle's or an oval's) and Line Width, each
/// ticking the shape's own, then Delete Shape. The colours are those of the Mac's markup row, then Other Color… for any
/// colour, as the Mac's row has.
@MainActor
enum PDFShapeMenu {
    /// What a strip of tape's menu starts with: whether it is uncovered now, and what uncovers it or covers it again.
    struct TapeToggle {
        let isUncovered: Bool
        let toggle: @MainActor () -> Void
    }

    /// Opens the system colour picker titled as given, on a hex, handing back the hex picked.
    typealias OtherColorPicker = @MainActor (_ title: String, _ startingHex: String, _ choose: @escaping (String) -> Void) -> Void

    /// - Parameter pickOtherColor: Opens the system colour picker titled as given, on a hex, handing back the hex picked.
    static func menu(for shape: PDFShape, tapeToggle: TapeToggle? = nil, storedPalette: Data?, restyle: @escaping @MainActor (PDFMarkupShapeStyle) -> Void,
                     delete: @escaping @MainActor () -> Void, pickOtherColor: @escaping OtherColorPicker) -> UIMenu {
        if shape.isTape {
            return tapeMenu(for: shape, toggle: tapeToggle, storedPalette: storedPalette, restyle: restyle, delete: delete, pickOtherColor: pickOtherColor)
        }
        let current = PDFMarkupShapeStyle(shape: shape)
        func restyled(_ change: (inout PDFMarkupShapeStyle) -> Void) -> PDFMarkupShapeStyle {
            var style = current
            change(&style)
            return style
        }
        let borderColors = PDFMarkupRowColors.choices(storedPalette: storedPalette, including: shape.borderColor)
        var children: [UIMenuElement] = [
            colorMenu("Border", symbol: "square", chosen: shape.borderColor, choices: borderColors, pickerTitle: "Border Color",
                      pickOtherColor: pickOtherColor) { color in restyle(restyled { style in style.borderColor = color ?? shape.borderColor }) }
        ]
        if shape.kind.canBeFilled {
            children.append(colorMenu("Fill", symbol: "square.fill", chosen: shape.fillColor,
                                      choices: PDFMarkupRowColors.choices(storedPalette: storedPalette, including: shape.fillColor), pickerTitle: "Fill Color",
                                      offersNone: true, startingColor: shape.borderColor, pickOtherColor: pickOtherColor) { color in
                restyle(restyled { style in style.fillColor = color })
            })
        }
        let widths = PDFMarkupInkWidth.allCases.map { width in
            UIAction(title: width.title, state: width == current.width ? .on : .off) { _ in restyle(restyled { style in style.width = width }) }
        }
        children.append(UIMenu(title: "Line Width", image: UIImage(systemName: "lineweight"), children: widths))
        children.append(UIAction(title: "Delete Shape", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in delete() })
        return UIMenu(children: children)
    }

    /// Uncover Tape or Cover Tape, Color and Delete Tape.
    private static func tapeMenu(for strip: PDFShape, toggle: TapeToggle?, storedPalette: Data?, restyle: @escaping @MainActor (PDFMarkupShapeStyle) -> Void,
                                 delete: @escaping @MainActor () -> Void, pickOtherColor: @escaping OtherColorPicker) -> UIMenu {
        var children: [UIMenuElement] = []
        if let toggle {
            children.append(UIAction(title: toggle.isUncovered ? "Cover Tape" : "Uncover Tape",
                                     image: UIImage(systemName: toggle.isUncovered ? "eye.slash" : "eye")) { _ in toggle.toggle() })
        }
        let colors = PDFTapeColorChoice.choices(storedPalette: storedPalette, including: strip.tapeColor)
        children.append(colorMenu("Color", symbol: "square.fill", chosen: strip.tapeColor, choices: colors, pickerTitle: "Tape Color",
                                  pickOtherColor: pickOtherColor) { color in
            var style = PDFMarkupShapeStyle(shape: strip)
            style.tapeColor = color ?? strip.tapeColor
            restyle(style)
        })
        children.append(UIAction(title: "Delete Tape", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in delete() })
        return UIMenu(children: children)
    }

    /// A Border, Fill or Color submenu: No Fill where offered, the colours given with the chosen one ticked, then
    /// Other Color… for any colour; `choose` takes the colour, nil for No Fill.
    private static func colorMenu(_ title: String, symbol: String, chosen: PDFTextColor?,
                                  choices: [(name: String, color: PDFTextColor)], pickerTitle: String,
                                  offersNone: Bool = false, startingColor: PDFTextColor? = nil,
                                  pickOtherColor: @escaping OtherColorPicker,
                                  choose: @escaping @MainActor (PDFTextColor?) -> Void) -> UIMenu {
        let none = UIAction(title: "No Fill", image: UIImage(systemName: "circle.slash"), state: chosen == nil ? .on : .off) { _ in choose(nil) }
        let presets = choices.map { name, color in
            UIAction(title: name, image: swatch(color), state: color == chosen ? .on : .off) { _ in choose(color) }
        }
        let startingHex = (chosen ?? startingColor ?? .black).hex
        let other = UIAction(title: "Other Color…", image: UIImage(systemName: "paintpalette")) { _ in
            pickOtherColor(pickerTitle, startingHex) { hex in
                if let picked = PDFTextColor(hex: hex) { choose(picked) }
            }
        }
        return UIMenu(title: title, image: UIImage(systemName: symbol),
                      children: (offersNone ? [none] : []) + presets + [UIMenu(options: .displayInline, children: [other])])
    }

    private static func swatch(_ color: PDFTextColor) -> UIImage? {
        UIImage(systemName: "circle.fill")?.withTintColor(color.platformColor, renderingMode: .alwaysOriginal)
    }
}
#endif
