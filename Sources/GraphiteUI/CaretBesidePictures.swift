/**
 * File: CaretBesidePictures.swift
 * -------------------------------
 * Layer: UI
 * Description: In Live Preview, a tap beside, between, above or below the pictures of a line puts the cursor there; on the
 *              iPhone and the iPad the pictures' own edges count too, as a finger cannot hit the few points between two.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

extension EnvironmentValues {
    /// True for the pictures of a Live Preview line of pictures, whose edges take a tap for the text beside them; elsewhere a
    /// picture's edges are the picture's.
    @Entry var picturesGiveTheirEdgesToTheText = false
}

/// Where a tap or a command beside the pictures of a line puts the note's cursor.
enum NoteWritingPlace {
    case caret(Int)
    /// Between the photos of the iPhone's grid, which stays as it is (`PictureGridCaret`): the gap, and its place in the text.
    case gap(PictureGap, location: Int)
    /// On the line an edit makes room for.
    case newLine(MarkdownTextEdit)
}

/// Gives the block of a line of pictures a tap everywhere its pictures and text have none: it puts the cursor beside the
/// nearest picture, on the side tapped (`PictureCaretPlace`). Before, a tap there did nothing. Its pictures' menu gets Write
/// Before and Write After.
struct CaretBesidePictures: ViewModifier {
    let block: LivePreviewBlock
    let sourceEditing: RenderedBlockSourceEditing?
    let runsFromRightToLeft: Bool
    @Environment(\.renderedBlockMenuContext) private var menuContext

    func body(content: Content) -> some View {
        // A block's view keeps its kind and its editing, so the choice never changes for a view.
        if let sourceEditing, block.kind.showsPicturesOfALine {
            let _ = menuContext?.placeCaretBesidePicture = { [weak menuContext, runsFromRightToLeft] point in
                Self.placeCaret(at: point, among: menuContext?.drawnPictures?.frames.map(\.frame) ?? [], runsFromRightToLeft: runsFromRightToLeft,
                                sourceEditing: sourceEditing)
            }
            let _ = menuContext?.writingItemsOfPicture = { [weak menuContext, line = block.markdown] index in
                Self.writingItems(ofPicture: index, among: menuContext?.drawnPictures?.frames.map(\.path.name) ?? [], onLine: line,
                                  sourceEditing: sourceEditing)
            }
            content
                .environment(\.picturesGiveTheirEdgesToTheText, true)
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .named(LivePreviewTableEditor.blockCoordinateSpaceName)) { point in
                    menuContext?.placeCaretBesidePicture?(point)
                }
        } else {
            content
        }
    }

    private static func placeCaret(at point: CGPoint, among frames: [CGRect], runsFromRightToLeft: Bool, sourceEditing: RenderedBlockSourceEditing) {
        let place = PictureCaretPlace(nearest: point, pictureFrames: frames, runsFromRightToLeft: runsFromRightToLeft)
        sourceEditing.writeInNote { source, blockRange in
            let pictureCount = EmbedMoveEditing.pictureEmbeds(onLineAt: blockRange.location, in: source).count
            // A picture still being looked up has no frame, and the frames then say nothing about which picture is which.
            let writingPlace = (pictureCount == frames.count ? place : nil) ?? .endOfLine
            if let emptyLine = writingPlace.emptyLineLocation(besideLineAt: blockRange.location, in: source) { return .caret(emptyLine) }
            if SettingsDevice.current == .phone, let locations = PictureGap.locations(onLineAt: blockRange.location, in: source) {
                let gap = PictureGap(at: writingPlace, pictureCount: pictureCount)
                return .gap(gap, location: locations[gap.index])
            }
            return .caret(writingPlace.caretLocation(onLineAt: blockRange.location, in: source))
        }
    }

    /// Write Before and Write After for the picture drawn at `index`; none on a line that cannot be split, as a list item's.
    private static func writingItems(ofPicture index: Int, among fileNames: [String], onLine line: String,
                                     sourceEditing: RenderedBlockSourceEditing) -> [RenderedBlockMenuItem] {
        guard fileNames.indices.contains(index), PictureLineSplitting.splits(line: line.trimmingCharacters(in: .newlines)) else { return [] }
        return PictureWritingCommand.allCases.map { command in
            RenderedBlockMenuItem(title: command.title, symbolName: command.symbolName, action: {
                sourceEditing.writeInNote { source, blockRange in
                    guard let start = PictureRemoval.location(ofDrawnPicture: index, among: fileNames, inBlock: blockRange, of: source),
                          let picture = EmbedMoveEditing.pictureEmbeds(onLineAt: start, in: source).first(where: { picture in picture.range.location == start })
                    else { return nil }
                    let location = command == .writeBefore ? start : NSMaxRange(picture.range)
                    return PictureLineSplitting.openingLine(at: location, in: source).map(NoteWritingPlace.newLine)
                }
            })
        }
    }
}

/// The commands of a picture's menu that make room beside it to write in.
enum PictureWritingCommand: CaseIterable {
    case writeBefore, writeAfter

    var title: String {
        switch self {
        case .writeBefore: "Write Before"
        case .writeAfter: "Write After"
        }
    }

    var symbolName: String {
        switch self {
        case .writeBefore: "text.line.first.and.arrowtriangle.forward"
        case .writeAfter: "text.line.last.and.arrowtriangle.forward"
        }
    }
}

extension LivePreviewBlock.Kind {
    /// Whether the block is a line that shows pictures of the vault.
    fileprivate var showsPicturesOfALine: Bool {
        switch self {
        case .imageLine: true
        case .embed(let embed):
            DocumentKind(fileExtension: (WikiLinkResolver.pathPart(embed.target) as NSString).pathExtension) == .image
        case .frontmatter, .table, .mathBlock, .baseDefinition, .horizontalRule, .callout, .pluginCodeBlock, .mermaidDiagram, .webFrame, .htmlTable:
            false
        }
    }
}

/// On the iPhone and the iPad, takes the taps on a narrow band inside a picture's edges for the text around it. Two photos
/// of a line are 4 points apart and photos written one under another 8, less than a finger can hit; the bands make about
/// 28 points of it. The rest of the picture opens it as before, and its long press is the block's on the band too.
struct PictureEdgeTapBand: ViewModifier {
    /// The band's width on a picture large enough for it.
    static let widestBand: CGFloat = 12
    /// The most of a small picture's side a band takes, so that most of it still opens the picture.
    static let largestShare: CGFloat = 0.12

    @Environment(\.picturesGiveTheirEdgesToTheText) private var givesEdgesToTheText
    @Environment(\.renderedBlockMenuContext) private var menuContext

    static func bandWidth(for size: CGSize) -> CGFloat {
        min(widestBand, min(size.width, size.height) * largestShare)
    }

    func body(content: Content) -> some View {
        #if os(iOS)
        content.overlay {
            if givesEdgesToTheText {
                Color.clear
                    .contentShape(.interaction, PictureEdgeShape(), eoFill: true)
                    .onTapGesture(coordinateSpace: .named(LivePreviewTableEditor.blockCoordinateSpaceName)) { point in
                        menuContext?.placeCaretBesidePicture?(point)
                    }
                    .accessibilityHidden(true)
            }
        }
        #else
        content
        #endif
    }
}

/// The band inside a picture's edges: its frame with the middle left out by the even-odd rule.
private struct PictureEdgeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let bandWidth = PictureEdgeTapBand.bandWidth(for: rect.size)
        var path = Path(rect)
        path.addRect(rect.insetBy(dx: bandWidth, dy: bandWidth))
        return path
    }
}
