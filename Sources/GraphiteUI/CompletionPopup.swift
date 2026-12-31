/**
 * File: CompletionPopup.swift
 * ---------------------------
 * Layer: UI
 * Description: The list of link, tag, property and slash command suggestions beside the cursor: where it goes in the
 *              pane, as wide as the phone's screen on an iPhone, and how it springs in and out; on the Mac it is there
 *              at once, in rows of a menu's height. The side of the line and the left edge are chosen as the list opens
 *              and held until it closes.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// Link suggestions over the note, next to the cursor. A view of its own: read in the pane's
/// body, the suggestions, which change at every keystroke, rebuilt the whole pane. On a phone
/// the list is as wide as the note, less a margin on each side, as the keyboard's own
/// suggestions are; it grows in from the cursor's line and shrinks back with the control spring. On the Mac, where typing
/// shows and hides it many times a minute, it doesn't move.
struct CompletionPopupOverlay: View {
    let model: CompletionModel
    /// Over a phone's note that runs under the bars and the keyboard, the heights they cover (`PhoneDocumentUnderBars`).
    @Environment(\.phoneBarsCoveredInsets) private var phoneBarsCoveredInsets
    /// The height of a row's line of text at the reader's text size: at the largest sizes a fixed 48-point row cut the
    /// suggestion's name off at its top and bottom on a phone (checked 2026-12-02). The iPad and the Mac keep the fixed row.
    @ScaledMetric(relativeTo: .body) private var scaledLineHeight = CompletionPopupPlacement.lineHeight
    /// Where the open list was put, kept while it stays open.
    @State private var listHold = CompletionListHold()

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                if model.isVisible {
                    let isPhone = SettingsDevice.current == .phone
                    let placement = listHold.placement(listStart: model.context?.listStart, caret: model.caretRect) { anchor in
                        CompletionPopupPlacement(caret: model.caretRect, paneSize: geometry.size, itemCount: model.items.count,
                                                 fillsWidth: isPhone, topInset: phoneBarsCoveredInsets.top,
                                                 bottomInset: phoneBarsCoveredInsets.bottom,
                                                 rowHeight: isPhone ? CompletionPopupPlacement.rowHeight(lineHeight: scaledLineHeight)
                                                                    : CompletionPopupPlacement.deviceRowHeight, anchor: anchor)
                    }
                    CompletionPopup(model: model, width: placement.frame.width, height: placement.frame.height)
                        .transition(Self.transition(opensAbove: placement.opensAbove))
                        .offset(x: placement.frame.minX, y: placement.frame.minY)
                } else {
                    let _ = listHold.release()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(GraphiteMotion.commandAnimation(for: .control), value: model.isVisible)
        }
    }

    private static func transition(opensAbove: Bool) -> AnyTransition {
        #if os(macOS)
        .identity
        #else
        .scale(scale: 0.94, anchor: opensAbove ? .bottom : .top).combined(with: .opacity)
        #endif
    }
}

/// Where the suggestions go in the pane: below the cursor's line when they fit, else above it,
/// else on the side with more room, made shorter to fit there (the list scrolls), so the line
/// being typed always shows. On an iPhone with its keyboard up, neither side holds the whole list.
struct CompletionPopupPlacement: Equatable {
    let frame: CGRect
    /// Whether the list is above the cursor's line, where it grows upwards from.
    let opensAbove: Bool

    /// The space kept between the list, the cursor's line and the pane's edges.
    static let margin: CGFloat = 8
    static let gapToCaret: CGFloat = 6
    /// A row's height at the standard text size, and the list's padding.
    static let rowHeight: CGFloat = 48
    /// A row's height under a pointer: one line, with the folder after the name, as a Mac's menus and Xcode's completions.
    static let pointerRowHeight: CGFloat = 28
    /// The row's height on this device at the standard text size.
    @MainActor static var deviceRowHeight: CGFloat { SettingsDevice.current == .mac ? pointerRowHeight : rowHeight }
    /// The part of a row the line of text takes at the standard size; the rest is the row's padding.
    static let lineHeight: CGFloat = 22

    /// A row's height when its line of text is `lineHeight` tall: the padding stays, the line grows with the text.
    static func rowHeight(lineHeight scaledLineHeight: CGFloat) -> CGFloat { rowHeight - lineHeight + scaledLineHeight }
    static let padding: CGFloat = 8

    /// Whether an open list stays on its side of the line: with room for two rows, or all of a shorter list, or no less room than the other side.
    static func keepsSide(room: CGFloat, otherRoom: CGFloat, rowHeight: CGFloat, wholeHeight: CGFloat) -> Bool {
        room >= min(wholeHeight, 2 * rowHeight + padding) || (room >= rowHeight && room >= otherRoom)
    }

    /// - Parameter fillsWidth: The phone's list, as wide as the pane less a margin on each side,
    ///   rather than a fixed width beside the cursor.
    /// - Parameter topInset: The height the phone's navigation bar covers over a note that runs under it
    ///   (`PhoneDocumentUnderBars`): the list never opens up under the bar.
    /// - Parameter bottomInset: The height the keyboard covers over it: the list never opens down behind the keyboard.
    /// - Parameter rowHeight: A row's height, larger than `rowHeight` at the larger text sizes. The list is never shorter
    ///   than one row, and may grow past its usual largest height to show two.
    /// - Parameter anchor: Where this list was put when it opened. Its side of the line is kept as `keepsSide`
    ///   says, and its left edge stays by where the cursor was then.
    init(caret: CGRect, paneSize: CGSize, itemCount: Int, fillsWidth: Bool = false, topInset: CGFloat = 0, bottomInset: CGFloat = 0,
         rowHeight: CGFloat = Self.rowHeight, anchor: CompletionListAnchor? = nil) {
        let width = fillsWidth ? max(paneSize.width - 2 * Self.margin, Self.rowHeight) : CompletionPopup.width
        let largestHeight = max(CompletionPopup.maximumHeight, 2 * rowHeight + Self.padding)
        let wholeHeight = min(largestHeight, CGFloat(itemCount) * rowHeight + Self.padding)
        let roomBelow = paneSize.height - bottomInset - Self.margin - (caret.maxY + Self.gapToCaret)
        let roomAbove = caret.minY - Self.gapToCaret - Self.margin - topInset
        let anchorX = anchor?.caretX ?? caret.minX
        let x = fillsWidth ? Self.margin : min(max(anchorX - 12, Self.margin), max(paneSize.width - width - Self.margin, Self.margin))
        let height: CGFloat
        let y: CGFloat
        let goesBelow: Bool
        // Its side is kept while that side has room for two rows, or all of a shorter list, or no less room than the other.
        if let held = anchor, CompletionPopupPlacement.keepsSide(room: held.opensAbove ? roomAbove : roomBelow,
                                                                 otherRoom: held.opensAbove ? roomBelow : roomAbove,
                                                                 rowHeight: rowHeight, wholeHeight: wholeHeight) {
            goesBelow = !held.opensAbove
        } else {
            goesBelow = wholeHeight <= roomBelow || (wholeHeight > roomAbove && roomBelow >= roomAbove)
        }
        if goesBelow {
            height = min(wholeHeight, max(roomBelow, rowHeight))
            y = caret.maxY + Self.gapToCaret
            opensAbove = false
        } else {
            height = min(wholeHeight, max(roomAbove, rowHeight))
            y = caret.minY - Self.gapToCaret - height
            opensAbove = true
        }
        frame = CGRect(x: x, y: y, width: width, height: height)
    }
}

/// The list of suggestions under the cursor.
struct CompletionPopup: View {
    @Bindable var model: CompletionModel
    /// The width and height the pane leaves it (`CompletionPopupPlacement`).
    var width: CGFloat = CompletionPopup.width
    var height: CGFloat
    @Environment(\.accent) private var accent
    nonisolated static let width: CGFloat = 360
    nonisolated static let maximumHeight: CGFloat = 280
    private var isPhone: Bool { SettingsDevice.current == .phone }
    #if canImport(UIKit)
    private static let secondaryColor = Color(uiColor: .secondaryLabel)
    #else
    private static let secondaryColor = Color.secondary
    #endif

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { itemIndex, item in
                        Button { model.accept(itemIndex) } label: { row(item) }
                            .buttonStyle(SuggestionRowButtonStyle(isSelected: itemIndex == model.selectedIndex))
                            .id(item.id)
                    }
                }
                .padding(4)
            }
            .onChange(of: model.selectedIndex) { _, newIndex in
                guard model.items.indices.contains(newIndex) else { return }
                scrollProxy.scrollTo(model.items[newIndex].id)
            }
            // A list scrolled by hand goes back to the chosen row as typing goes on: the first row can be the chosen one
            // before and after, and the newer suggestions then stood scrolled away from the one Return inserts.
            .onChange(of: model.context) {
                guard model.items.indices.contains(model.selectedIndex) else { return }
                scrollProxy.scrollTo(model.items[model.selectedIndex].id)
            }
        }
        .frame(width: width, height: height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: GraphiteChrome.menuCornerRadius))
        .overlay(RoundedRectangle(cornerRadius: GraphiteChrome.menuCornerRadius).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.2), radius: 16, y: 6)
    }

    private func row(_ item: CompletionItem) -> some View {
        HStack(spacing: 10) {
            // On a phone the icon takes its own width, which at the largest text sizes is more than 18 points: a fixed slot
            // let it run over the name.
            if let pictureLocation = item.pictureLocation {
                // A picture shows itself, so the one to link or embed is seen before it is chosen.
                VaultPictureThumbnail(location: pictureLocation, size: CGSize(width: Self.pictureSide, height: Self.pictureSide))
            } else {
                Image(systemName: item.systemImage).foregroundStyle(Self.secondaryColor)
                    .frame(width: isPhone ? nil : 18)
                    .frame(minWidth: isPhone ? 18 : nil)
            }
            nameAndPlace {
                Text(Self.highlightedTitle(item.title, highlights: item.titleHighlights, accent: accent)).lineLimit(1).foregroundStyle(Color.primary)
                if let subtitle = item.subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(Self.secondaryColor).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let shortcut = item.shortcut {
                Text(shortcut).font(.callout.monospaced()).foregroundStyle(Self.secondaryColor).lineLimit(1).fixedSize()
            }
        }
        .padding(.horizontal, 10).padding(.vertical, Self.verticalPadding)
        // Two points less than the row's room, for the space between rows.
        .frame(maxWidth: .infinity, minHeight: CompletionPopupPlacement.deviceRowHeight - 2, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    #if os(macOS)
    private static let pictureSide: CGFloat = 20
    private static let verticalPadding: CGFloat = 3
    #else
    private static let pictureSide: CGFloat = 30
    private static let verticalPadding: CGFloat = 6
    #endif

    /// The name over its folder, or on the Mac beside it on one line.
    private func nameAndPlace(@ViewBuilder content: () -> some View) -> some View {
        #if os(macOS)
        HStack(alignment: .firstTextBaseline, spacing: 8, content: content)
        #else
        VStack(alignment: .leading, spacing: 1, content: content)
        #endif
    }

    /// The title with the characters the query matched in the accent color, as the quick
    /// switcher shows them. Ranges that do not fit the title are left out.
    static func highlightedTitle(_ title: String, highlights: [Range<Int>], accent: Color) -> AttributedString {
        let codeUnits = Array(title.utf16)
        var highlightedText = AttributedString()
        var position = 0
        for range in highlights.sorted(by: { leftRange, rightRange in leftRange.lowerBound < rightRange.lowerBound })
        where range.lowerBound >= position && range.upperBound <= codeUnits.count {
            highlightedText += AttributedString(String(decoding: codeUnits[position..<range.lowerBound], as: UTF16.self))
            var match = AttributedString(String(decoding: codeUnits[range], as: UTF16.self))
            match.foregroundColor = accent
            match.font = .body.bold()
            highlightedText += match
            position = range.upperBound
        }
        highlightedText += AttributedString(String(decoding: codeUnits[position...], as: UTF16.self))
        return highlightedText
    }
}
