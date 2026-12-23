/**
 * File: PDFMarkupRowOptions.swift
 * -------------------------------
 * Layer: UI
 * Description: The choices the Mac's markup row shows for its chosen tool: the Draw tool's colours and line widths,
 *              and the Text Box tool's font, size, faces, colour, alignment, fill (any colour through the colour panel)
 *              and border, laid out in the row or
 *              folded into menus where the pane is narrow; the text menus' items, with the change each makes,
 *              as plain values.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

#if os(macOS)
import SwiftUI
import AppKit
import GraphiteCore
import GraphiteApple

extension Color {
    /// A text or ink colour of a PDF page, as the iPad's format controls make it.
    init(textColor: PDFTextColor) {
        self.init(.sRGB, red: textColor.red, green: textColor.green, blue: textColor.blue)
    }
}

extension PDFTextColor {
    /// The colour for the colour panel.
    var panelColor: NSColor { NSColor(srgbRed: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: 1) }

    /// A colour chosen in the colour panel, in sRGB as the row's colours are.
    init(panelColor: NSColor) {
        let sRGBColor = panelColor.usingColorSpace(.sRGB) ?? panelColor
        self.init(red: Double(sRGBColor.redComponent), green: Double(sRGBColor.greenComponent), blue: Double(sRGBColor.blueComponent))
    }
}

/// Images for the labels of the row's folded menus, which AppKit draws from an image, not
/// from a SwiftUI shape: made as images, they keep their colour, and their edge follows the
/// appearance, so black shows on a dark row.
enum PDFMarkupRowImages {
    private static let side: CGFloat = 14
    private static let edgeOpacity: CGFloat = 0.45
    private static let lineLength: CGFloat = 16

    static func swatch(_ color: PDFTextColor) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { rectangle in
            NSColor(srgbRed: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: 1).setFill()
            NSBezierPath(ovalIn: rectangle.insetBy(dx: 0.5, dy: 0.5)).fill()
            NSColor.labelColor.withAlphaComponent(edgeOpacity).setStroke()
            NSBezierPath(ovalIn: rectangle.insetBy(dx: 0.5, dy: 0.5)).stroke()
            return true
        }
    }

    static func line(_ width: PDFMarkupInkWidth) -> NSImage {
        NSImage(size: NSSize(width: lineLength, height: side), flipped: false) { rectangle in
            let thickness = max(1, CGFloat(width.points))
            NSColor.labelColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: (rectangle.height - thickness) / 2, width: rectangle.width, height: thickness),
                         xRadius: thickness / 2, yRadius: thickness / 2).fill()
            return true
        }
    }
}

/// The Draw tool's colours and line widths: swatches and width buttons in a wide row, one
/// menu each in a narrow one.
struct PDFMarkupInkOptions: View {
    @Binding var inkStyle: PDFMarkupInkStyle
    let isFolded: Bool
    @AppStorage(GraphitePreferences.colorPaletteKey) private var storedColorPalette: Data?

    var body: some View {
        HStack(spacing: PDFMarkupRowMetrics.itemSpacing) {
            if isFolded {
                colorMenu
                widthMenu
            } else {
                ForEach(PDFMarkupRowColors.choices(storedPalette: storedColorPalette, including: inkStyle.color), id: \.name) { choice in
                    colorButton(choice.name, choice.color)
                }
                PDFMarkupColorPanelButton(title: "Other Ink Color…", color: inkStyle.color.panelColor) {
                    [inkStyle = $inkStyle, storedPalette = $storedColorPalette] chosen in
                    Self.useChosen(PDFTextColor(panelColor: chosen), inkStyle: inkStyle, storedPalette: storedPalette)
                }
                Divider().frame(height: PDFMarkupRowMetrics.dividerHeight).padding(.horizontal, 4)
                ForEach(PDFMarkupInkWidth.allCases) { width in widthButton(width) }
            }
        }
    }

    /// Draws in a colour chosen in the colour panel and keeps it with the favorite colors, as the iPad bar's plus keeps
    /// one, so the row offers it again.
    private static func useChosen(_ chosen: PDFTextColor, inkStyle: Binding<PDFMarkupInkStyle>, storedPalette: Binding<Data?>) {
        inkStyle.wrappedValue.color = chosen
        storedPalette.wrappedValue = PDFMarkupRowColors.keeping(chosen, inStoredPalette: storedPalette.wrappedValue)
    }

    private func colorButton(_ name: String, _ color: PDFTextColor) -> some View {
        let isInUse = inkStyle.color == color
        return Button { inkStyle.color = color } label: {
            PDFMarkupSwatch(color: Color(textColor: color), isInUse: isInUse)
        }
        .buttonStyle(.plain)
        .help("Ink \(name)")
        .accessibilityLabel("Ink \(name)")
        .accessibilityAddTraits(isInUse ? .isSelected : [])
    }

    private var colorMenu: some View {
        Menu {
            ForEach(PDFMarkupRowColors.choices(storedPalette: storedColorPalette, including: inkStyle.color), id: \.name) { choice in
                Button(choice.name) { inkStyle.color = choice.color }
            }
            Button("Other Color…") {
                MacMarkupColorPanel.shared.open(with: inkStyle.color.panelColor) { [inkStyle = $inkStyle, storedPalette = $storedColorPalette] chosen in
                    Self.useChosen(PDFTextColor(panelColor: chosen), inkStyle: inkStyle, storedPalette: storedPalette)
                }
            }
        } label: {
            Image(nsImage: PDFMarkupRowImages.swatch(inkStyle.color))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Ink Color")
    }

    private func widthButton(_ width: PDFMarkupInkWidth) -> some View {
        let isInUse = inkStyle.width == width
        return Button { inkStyle.width = width } label: {
            Self.widthSample(width)
                .frame(width: PDFMarkupRowMetrics.toolSide, height: PDFMarkupRowMetrics.toolSide)
                .background(PDFMarkupRowMetrics.chosenBackground(isInUse))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(width.title) Line")
        .accessibilityLabel("\(width.title) Line")
        .accessibilityAddTraits(isInUse ? .isSelected : [])
    }

    private var widthMenu: some View {
        Menu {
            ForEach(PDFMarkupInkWidth.allCases) { width in Button("\(width.title) Line") { inkStyle.width = width } }
        } label: {
            Image(nsImage: PDFMarkupRowImages.line(inkStyle.width))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Line Width")
    }

    /// A short line as thick as the width, at most the row's room.
    private static let sampleLength: CGFloat = 14
    private static func widthSample(_ width: PDFMarkupInkWidth) -> some View {
        Capsule().fill(Color.primary).frame(width: sampleLength, height: max(1, CGFloat(width.points)))
    }
}

/// What the Text Box tool's controls format: the box selected or typed in, through the
/// PDF view's text box tool, or, with none, the look the next new box takes.
struct PDFMarkupTextFormatSource {
    /// The format of the box selected or typed in; nil while none is.
    let boxFormat: PDFTextBoxDefaults?
    private let currentBoxFormatting: @MainActor () -> ((PDFTextBoxFormatChange) -> Void)?

    /// Formats the box selected or typed in; nil while none is. Asked for at each choice: the colour panel stays open while
    /// another box is selected, or none.
    @MainActor var applyToBox: ((PDFTextBoxFormatChange) -> Void)? { currentBoxFormatting() }

    @MainActor init(boxFormat: PDFTextBoxDefaults?, applyToBox: ((PDFTextBoxFormatChange) -> Void)?) {
        self.boxFormat = boxFormat
        currentBoxFormatting = { applyToBox }
    }

    @MainActor init(session: PDFSession) {
        boxFormat = session.textBoxFormat
        currentBoxFormatting = { [weak session] in
            guard let session, session.textBoxActivity != .idle else { return nil }
            return session.applyTextBoxFormat
        }
    }
}

/// An item of one of the Text Box tool's format menus: its title and the change choosing it makes.
struct PDFMarkupTextFormatChoice: Identifiable {
    let title: String
    let change: PDFTextBoxFormatChange
    var id: String { title }
}

/// The items of the Text Box tool's format menus, in their order, as the row shows them.
enum PDFMarkupTextFormatMenus {
    /// The offered families, with the current one first when it is none of them.
    static func fonts(current family: String) -> [PDFMarkupTextFormatChoice] {
        let families = PDFTextBoxFonts.offeredFamilies.contains(family) ? PDFTextBoxFonts.offeredFamilies : [family] + PDFTextBoxFonts.offeredFamilies
        return families.map { offered in PDFMarkupTextFormatChoice(title: offered, change: .fontFamily(offered)) }
    }

    /// Sizes offered, in points, as on the iPad.
    static let sizes: [PDFMarkupTextFormatChoice] = [8, 10, 12, 14, 16, 18, 20, 24, 28, 32, 40, 48, 64, 72].map { size in
        PDFMarkupTextFormatChoice(title: "\(sizeText(size)) pt", change: .fontSize(size))
    }

    static func sizeText(_ size: Double) -> String {
        size.rounded() == size ? String(Int(size)) : size.formatted(.number.precision(.fractionLength(1)))
    }

    /// Black and the favourite colours, with the current one last when it is none of them.
    static func colors(storedPalette: Data?, current: PDFTextColor) -> [PDFMarkupTextFormatChoice] {
        PDFMarkupRowColors.choices(storedPalette: storedPalette, including: current).map { choice in
            PDFMarkupTextFormatChoice(title: choice.name, change: .color(choice.color))
        }
    }

    /// No Fill, then light fills that keep black text readable, as on the iPad.
    static let fills: [PDFMarkupTextFormatChoice] = [PDFMarkupTextFormatChoice(title: "No Fill", change: .fill(nil))] + [
        ("White", PDFTextColor(red: 1, green: 1, blue: 1)), ("Yellow", PDFTextColor(red: 1, green: 0.96, blue: 0.62)),
        ("Green", PDFTextColor(red: 0.83, green: 0.95, blue: 0.8)), ("Blue", PDFTextColor(red: 0.82, green: 0.9, blue: 1)),
        ("Pink", PDFTextColor(red: 1, green: 0.85, blue: 0.9)),
    ].map { name, color in PDFMarkupTextFormatChoice(title: "\(name) Fill", change: .fill(color)) }

    /// The alignments, as the folded menu's picker names them.
    static let alignments: [PDFMarkupTextFormatChoice] = PDFTextAlignment.allCases.map { alignment in
        PDFMarkupTextFormatChoice(title: alignment.rawValue.capitalized, change: .alignment(alignment))
    }
}

/// The Text Box tool's format controls in the row: font, size, bold, italic and underline,
/// colour, alignment, fill and border. They format the box selected or typed in, or, with
/// none, the next new box, whose look is kept on the device (`PDFTextBoxDefaults`).
struct PDFMarkupTextFormatControls: View {
    let source: PDFMarkupTextFormatSource
    let isFolded: Bool
    @AppStorage(PDFTextBoxDefaults.preferenceKey) private var storedDefaults: Data?
    @AppStorage(GraphitePreferences.colorPaletteKey) private var storedColorPalette: Data?

    private var format: PDFTextBoxDefaults { source.boxFormat ?? PDFTextBoxDefaults.stored(decoding: storedDefaults) }

    var body: some View {
        HStack(spacing: PDFMarkupRowMetrics.groupSpacing) {
            fontMenu
            sizeMenu
            faceButtons
            colorMenu
            if isFolded {
                paragraphMenu
            } else {
                alignmentPicker
                fillMenu
                borderToggle
            }
        }
        .controlSize(.small)
    }

    private func apply(_ change: PDFTextBoxFormatChange) {
        if let applyToBox = source.applyToBox {
            applyToBox(change)
            return
        }
        let current = PDFTextBoxDefaults.stored(decoding: storedDefaults)
        let changed = PDFTextBoxDefaults(attributes: change.applied(to: current.attributes),
                                         boxStyle: change.applied(to: current.boxStyle, textColor: current.attributes.color))
        if let encoded = changed.encoded { storedDefaults = encoded }
    }

    private var fontMenu: some View {
        Menu {
            ForEach(PDFMarkupTextFormatMenus.fonts(current: format.attributes.fontFamily)) { choice in
                Toggle(choice.title, isOn: Binding(get: { choice.title == format.attributes.fontFamily }, set: { _ in apply(choice.change) }))
            }
        } label: {
            Text(format.attributes.fontFamily).lineLimit(1)
        }
        .fixedSize()
        .help("Font")
        .accessibilityLabel("Font")
        .accessibilityValue(format.attributes.fontFamily)
    }

    private var sizeMenu: some View {
        Menu {
            ForEach(PDFMarkupTextFormatMenus.sizes) { choice in Button(choice.title) { apply(choice.change) } }
        } label: {
            Text("\(PDFMarkupTextFormatMenus.sizeText(format.attributes.fontSize)) pt").monospacedDigit()
        }
        .fixedSize()
        .help("Size")
        .accessibilityLabel("Size")
        .accessibilityValue("\(PDFMarkupTextFormatMenus.sizeText(format.attributes.fontSize)) points")
    }

    private var faceButtons: some View {
        HStack(spacing: PDFMarkupRowMetrics.itemSpacing) {
            faceToggle("Bold", systemImage: "bold", isOn: format.attributes.isBold) { apply(.bold(!format.attributes.isBold)) }
            faceToggle("Italic", systemImage: "italic", isOn: format.attributes.isItalic) { apply(.italic(!format.attributes.isItalic)) }
            faceToggle("Underline", systemImage: "underline", isOn: format.attributes.isUnderlined) { apply(.underline(!format.attributes.isUnderlined)) }
        }
    }

    private func faceToggle(_ title: String, systemImage: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: PDFMarkupRowMetrics.toolSide - 4, height: PDFMarkupRowMetrics.toolSide - 4)
                .background(PDFMarkupRowMetrics.chosenBackground(isOn))
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
    }

    private var colorMenu: some View {
        Menu {
            ForEach(PDFMarkupTextFormatMenus.colors(storedPalette: storedColorPalette, current: format.attributes.color)) { choice in
                Button(choice.title) { apply(choice.change) }
            }
            Button("Other Color…") {
                // The box selected when the colour is chosen, or the next new box.
                let apply = apply
                MacMarkupColorPanel.shared.open(with: format.attributes.color.panelColor) { [storedPalette = $storedColorPalette] chosen in
                    let color = PDFTextColor(panelColor: chosen)
                    apply(.color(color))
                    storedPalette.wrappedValue = PDFMarkupRowColors.keeping(color, inStoredPalette: storedPalette.wrappedValue)
                }
            }
        } label: {
            Image(nsImage: PDFMarkupRowImages.swatch(format.attributes.color))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Text Color")
        .accessibilityLabel("Text Color")
    }

    private var alignmentPicker: some View {
        Picker("Alignment", selection: Binding(get: { format.boxStyle.alignment }, set: { alignment in apply(.alignment(alignment)) })) {
            ForEach(PDFTextAlignment.allCases, id: \.self) { alignment in
                Image(systemName: Self.symbolName(of: alignment)).accessibilityLabel(alignment.rawValue.capitalized).tag(alignment)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("Alignment")
    }

    private static func symbolName(of alignment: PDFTextAlignment) -> String {
        switch alignment {
        case .left: "text.alignleft"
        case .center: "text.aligncenter"
        case .right: "text.alignright"
        case .justified: "text.justify"
        }
    }

    @ViewBuilder private var fillItems: some View {
        ForEach(PDFMarkupTextFormatMenus.fills) { choice in Button(choice.title) { apply(choice.change) } }
        Button("Other Fill Color…") {
            // The box selected when the colour is chosen, or the next new box, as Other Color… does.
            let apply = apply
            MacMarkupColorPanel.shared.open(with: (format.boxStyle.fillColor ?? PDFTextColor(red: 1, green: 1, blue: 1)).panelColor) { chosen in
                apply(.fill(PDFTextColor(panelColor: chosen)))
            }
        }
    }

    private var fillMenu: some View {
        Menu { fillItems } label: {
            Image(systemName: format.boxStyle.fillColor == nil ? "square.dashed" : "square.fill")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Fill")
        .accessibilityLabel("Fill")
    }

    private var borderToggle: some View {
        faceToggle("Border", systemImage: "square", isOn: format.boxStyle.hasBorder) {
            apply(.border(width: format.boxStyle.hasBorder ? 0 : PDFTextBoxFormatChange.standardBorderWidth))
        }
    }

    /// Alignment, fill and border in one menu, for a narrow row.
    private var paragraphMenu: some View {
        Menu {
            Picker("Alignment", selection: Binding(get: { format.boxStyle.alignment }, set: { alignment in apply(.alignment(alignment)) })) {
                ForEach(PDFTextAlignment.allCases, id: \.self) { alignment in Text(alignment.rawValue.capitalized).tag(alignment) }
            }
            Section { fillItems }
            Toggle("Border", isOn: Binding(get: { format.boxStyle.hasBorder },
                                           set: { hasBorder in apply(.border(width: hasBorder ? PDFTextBoxFormatChange.standardBorderWidth : 0)) }))
        } label: {
            Image(systemName: "text.alignleft")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Alignment, Fill and Border")
        .accessibilityLabel("Box Format")
    }
}
#endif
