/**
 * File: CompletionPopup.swift
 * ---------------------------
 * Layer: UI
 * Description: The list of link, tag, property and slash command suggestions beside the cursor: where it goes in the
 *              pane, as wide as the phone's screen on an iPhone, and how it springs in and out.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI

/// Link suggestions over the note, next to the cursor. A view of its own: read in the pane's
/// body, the suggestions, which change at every keystroke, rebuilt the whole pane. On a phone
/// the list is as wide as the note, less a margin on each side, as the keyboard's own
/// suggestions are; it grows in from the cursor's line and shrinks back with the control spring.
struct CompletionPopupOverlay: View {
    let model: CompletionModel
    /// Over a phone's note that runs under the navigation bar, the height the bar covers (`PhoneDocumentUnderBars`).
    @Environment(\.phoneBarsCoveredInsets) private var phoneBarsCoveredInsets

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                if model.isVisible {
                    let placement = CompletionPopupPlacement(caret: model.caretRect, paneSize: geometry.size, itemCount: model.items.count,
                                                             fillsWidth: SettingsDevice.current == .phone, topInset: phoneBarsCoveredInsets.top)
                    CompletionPopup(model: model, width: placement.frame.width, height: placement.frame.height)
                        .transition(.scale(scale: 0.94, anchor: placement.opensAbove ? .bottom : .top).combined(with: .opacity))
                        .offset(x: placement.frame.minX, y: placement.frame.minY)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(GraphiteMotion.animation(for: .control), value: model.isVisible)
        }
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
    /// A row's height and the list's padding.
    static let rowHeight: CGFloat = 48
    static let padding: CGFloat = 8

    /// - Parameter fillsWidth: The phone's list, as wide as the pane less a margin on each side,
    ///   rather than a fixed width beside the cursor.
    /// - Parameter topInset: The height the phone's navigation bar covers over a note that runs under it
    ///   (`PhoneDocumentUnderBars`): the list never opens up under the bar.
    init(caret: CGRect, paneSize: CGSize, itemCount: Int, fillsWidth: Bool = false, topInset: CGFloat = 0) {
        let width = fillsWidth ? max(paneSize.width - 2 * Self.margin, Self.rowHeight) : CompletionPopup.width
        let wholeHeight = min(CompletionPopup.maximumHeight, CGFloat(itemCount) * Self.rowHeight + Self.padding)
        let roomBelow = paneSize.height - Self.margin - (caret.maxY + Self.gapToCaret)
        let roomAbove = caret.minY - Self.gapToCaret - Self.margin - topInset
        let x = fillsWidth ? Self.margin : min(max(caret.minX - 12, Self.margin), max(paneSize.width - width - Self.margin, Self.margin))
        let height: CGFloat
        let y: CGFloat
        if wholeHeight <= roomBelow || (wholeHeight > roomAbove && roomBelow >= roomAbove) {
            height = min(wholeHeight, max(roomBelow, Self.rowHeight))
            y = caret.maxY + Self.gapToCaret
            opensAbove = false
        } else {
            height = min(wholeHeight, max(roomAbove, Self.rowHeight))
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
    static let width: CGFloat = 360
    static let maximumHeight: CGFloat = 280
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
                        row(item, isSelected: itemIndex == model.selectedIndex)
                            .id(item.id)
                            .onTapGesture { model.accept(itemIndex) }
                            .accessibilityAction { model.accept(itemIndex) }
                    }
                }
                .padding(4)
            }
            .onChange(of: model.selectedIndex) { _, newIndex in
                guard model.items.indices.contains(newIndex) else { return }
                scrollProxy.scrollTo(model.items[newIndex].id)
            }
        }
        .frame(width: width, height: height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.2), radius: 16, y: 6)
    }

    private func row(_ item: CompletionItem, isSelected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.systemImage).foregroundStyle(Self.secondaryColor).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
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
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        .background(isSelected ? accent.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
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
