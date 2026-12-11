/**
 * File: NewNotebookSheetControls.swift
 * ------------------------------------
 * Layer: UI
 * Description: The controls of the New Notebook sheet: the first page preview, size, page count, paper color (any color
 *              through the rainbow swatch) and cover settings.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 11/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The notebook's first page as it will be made, with the paper's name under it.
struct NotebookFirstPagePreview: View {
    let picture: CGImage?
    let pageSize: CGSize
    let title: String
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        VStack(spacing: 10) {
            NotebookPaperPicture(picture: picture, pageSize: pageSize, displayScale: displayScale)
                .frame(maxHeight: 260)
            Text(title)
                .font(.subheadline.weight(.medium))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("First page: \(title)")
    }
}

/// A picture of paper at its page's proportions, or a plain sheet while it is drawn.
struct NotebookPaperPicture: View {
    let picture: CGImage?
    let pageSize: CGSize
    let displayScale: CGFloat

    var body: some View {
        Group {
            if let picture {
                Image(decorative: picture, scale: displayScale).resizable()
            } else {
                Color.white
            }
        }
        .aspectRatio(max(pageSize.width, 1) / max(pageSize.height, 1), contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
    }
}

/// Size and orientation in one menu, as Goodnotes has them: Portrait and Landscape above
/// the named sizes, and Custom below them.
struct NotebookPageSizeMenu: View {
    @Binding var pageSize: NotebookPageSizeChoice

    private enum SizeSelection: Hashable {
        case named(NotebookPageSize), custom
    }

    var body: some View {
        Menu {
            Picker("Orientation", selection: orientation) {
                ForEach(PageOrientation.allCases) { orientation in Text(orientation.title).tag(orientation) }
            }
            .pickerStyle(.inline)
            Picker("Size", selection: sizeSelection) {
                ForEach(NotebookPageSize.allCases) { size in Text(size.title).tag(SizeSelection.named(size)) }
                Text("Custom").tag(SizeSelection.custom)
            }
            .pickerStyle(.inline)
        } label: {
            LabeledContent("Size") {
                HStack(spacing: 4) {
                    Text(summary)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                }
                .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 12)
    }

    private var summary: String {
        switch pageSize {
        case .named(let size, let orientation): "\(size.title), \(orientation.title)"
        case .custom: "Custom"
        }
    }

    private var orientation: Binding<PageOrientation> {
        Binding(get: { PageOrientation(of: pageSize.pointSize) }, set: { orientation in
            switch pageSize {
            case .named(let size, _): pageSize = .named(size, orientation)
            case .custom(let widthPoints, let heightPoints):
                let turnedSize = orientation.applied(to: CGSize(width: widthPoints, height: heightPoints))
                pageSize = .custom(widthPoints: turnedSize.width, heightPoints: turnedSize.height)
            }
        })
    }

    private var sizeSelection: Binding<SizeSelection> {
        Binding(get: {
            switch pageSize {
            case .named(let size, _): .named(size)
            case .custom: .custom
            }
        }, set: { selection in
            let currentOrientation = PageOrientation(of: pageSize.pointSize)
            switch selection {
            case .named(let size): pageSize = .named(size, currentOrientation)
            case .custom:
                // Custom starts from the size shown, to be edited from there.
                let currentSize = pageSize.pointSize
                pageSize = .custom(widthPoints: currentSize.width, heightPoints: currentSize.height)
            }
        })
    }
}

/// Width and height in points, shown only for a custom size.
struct NotebookCustomSizeFields: View {
    @Binding var pageSize: NotebookPageSizeChoice

    var body: some View {
        if case .custom(let widthPoints, let heightPoints) = pageSize {
            NotebookSettingsCard {
                TextField("Width in points", value: Binding(get: { widthPoints }, set: { width in
                    pageSize = .custom(widthPoints: width, heightPoints: heightPoints)
                }), format: .number)
                    .padding(.vertical, 12)
                Divider()
                TextField("Height in points", value: Binding(get: { heightPoints }, set: { height in
                    pageSize = .custom(widthPoints: widthPoints, heightPoints: height)
                }), format: .number)
                    .padding(.vertical, 12)
            }
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
        }
    }
}

/// The notebook's number of pages: typed as a number, or changed one page at a time with the stepper. A number outside
/// the range is not clamped while it is typed; the sheet says why it cannot be made (`NewNotebookOptions.problem`).
struct NotebookPageCountControl: View {
    @Binding var pageCount: Int

    var body: some View {
        LabeledContent("Pages") {
            HStack(spacing: 8) {
                TextField("Pages", value: $pageCount, format: .number)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 64)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                Stepper("Pages", value: $pageCount, in: NewNotebookOptions.pageCountRange)
                    .labelsHidden()
            }
        }
    }
}

/// The paper's color, with a swatch of each color offered, and beside it the rainbow swatch for any color (asked
/// 2026-12-11), which the paper is then drawn in.
struct NotebookPaperColorMenu: View {
    @Binding var paperColorHex: String?

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("Paper Color", selection: $paperColorHex) {
                    ForEach(DrawingBackground.notebookPaperColors) { paperColor in
                        Label { Text(paperColor.title) } icon: { NotebookPaperColorSwatch(hex: paperColor.colorHex) }
                            .tag(DrawingBackground.storedNotebookPaperHex(of: paperColor))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                LabeledContent("Color") {
                    HStack(spacing: 6) {
                        NotebookPaperColorSwatch(hex: paperColorHex)
                        Text(DrawingBackground.notebookPaperColorTitle(hex: paperColorHex))
                        Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                    }
                    .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            OtherColorSwatch(title: "Other Paper Color…", startingHex: paperColorHex ?? DrawingBackground.white.colorHex, diameter: 22) { hex in
                paperColorHex = TextColorMarkup.canonicalHex(hex) == DrawingBackground.white.colorHex ? nil : TextColorMarkup.canonicalHex(hex)
            }
        }
        .padding(.vertical, 12)
    }
}

/// A small circle of a paper color, outlined so white shows on a light background; white when `hex` is nil.
struct NotebookPaperColorSwatch: View {
    let hex: String?

    init(hex: String?) { self.hex = hex }

    init(paperColor: DrawingBackground) { hex = paperColor.colorHex }

    var body: some View {
        Circle()
            .fill(Color(graphiteHex: hex ?? "#ffffff") ?? .white)
            .overlay(Circle().strokeBorder(.secondary.opacity(0.5), lineWidth: 0.5))
            .frame(width: 16, height: 16)
    }
}

/// Spacing, line color and line strength, folded away as Settings already chose them.
struct NotebookPaperStyleSettings: View {
    @Binding var paperStyle: PaperSpecification
    let showsLineSettings: Bool

    var body: some View {
        if showsLineSettings {
            DisclosureGroup("Lines") {
                NotebookSettingsCard {
                    Picker("Spacing", selection: $paperStyle.spacing) {
                        ForEach(NotebookPaperSpacing.choices, id: \.self) { spacing in Text(NotebookPaperSpacing.title(of: spacing)).tag(spacing) }
                    }
                    .padding(.vertical, 6)
                    Divider()
                    Picker("Line Color", selection: $paperStyle.lineColor) {
                        ForEach(DrawingPaperLineColor.allCases) { lineColor in Text(lineColor.title).tag(lineColor) }
                    }
                    .padding(.vertical, 6)
                    Divider()
                    Picker("Line Strength", selection: $paperStyle.lineStrength) {
                        ForEach(DrawingPaperLineStrength.allCases) { strength in Text(strength.title).tag(strength) }
                    }
                    .padding(.vertical, 6)
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 4)
            .padding(.top, 8)
        }
    }
}

extension DrawingBackground {
    /// The colors a notebook's paper can have: every paper color except none.
    static var notebookPaperColors: [DrawingBackground] {
        allCases.filter { paperColor in paperColor != .transparent }
    }

    /// The offered paper color stored as `hex` (nil for white); nil for a color picked that none of them is.
    static func notebookPaperColor(hex: String?) -> DrawingBackground? {
        let storedHex = hex.flatMap(TextColorMarkup.canonicalHex) ?? DrawingBackground.white.colorHex
        return notebookPaperColors.first { paperColor in paperColor.colorHex == storedHex }
    }

    /// What a notebook's paper stores for an offered color: nil for white, the default, else its hex.
    static func storedNotebookPaperHex(of paperColor: DrawingBackground) -> String? {
        paperColor == .white ? nil : paperColor.colorHex
    }

    /// The paper color's name, or "Custom" for a color picked that none of the offered colors is.
    static func notebookPaperColorTitle(hex: String?) -> String {
        notebookPaperColor(hex: hex)?.title ?? "Custom"
    }
}

extension NotebookPageSize {
    var title: String {
        switch self {
        case .a3: "A3"
        case .a4: "A4"
        case .a5: "A5"
        case .a6: "A6"
        case .a7: "A7 (iPhone)"
        case .letter: "Letter"
        case .tabloid: "Tabloid"
        }
    }
}

extension PageOrientation {
    var title: String {
        switch self {
        case .portrait: "Portrait"
        case .landscape: "Landscape"
        }
    }
}

extension NotebookPaperChoice {
    var title: String {
        switch self {
        case .blank: "Blank"
        case .dotted: "Dotted Paper"
        case .squared: "Squared Paper"
        case .ruledNarrow: "Ruled Narrow"
        case .ruledWide: "Ruled Wide"
        case .cornell: "Cornell"
        case .engineering: "Engineering"
        case .isometric: "Isometric"
        case .music: "Music Paper"
        }
    }
}

extension NotebookPaperSection {
    var title: String {
        switch self {
        case .essentials: "Essentials"
        case .study: "Study"
        case .music: "Music"
        }
    }
}
