/**
 * File: PropertySuggestionList.swift
 * ----------------------------------
 * Layer: UI
 * Description: The suggestions under a Properties panel field while a name, a value, a tag or a link is typed: every
 *              match in a list that scrolls above the keyboard, chosen by a tap or with the arrows, Return or Tab;
 *              Escape closes it.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// What a Properties panel field suggests and which row the keyboard has chosen. Each field has one while it is focused.
@MainActor @Observable
final class PropertySuggestionState {
    private(set) var suggestions: [PropertySuggestions.Suggestion] = []
    /// The row the keyboard has moved to; nil until the arrows move, where the first row is not taken by itself.
    private(set) var highlightedIndex: Int?
    /// Whether the first row starts highlighted, so Return takes it (the iPad and the Mac, with the arrows at hand). On
    /// the phone what was typed wins: Return writes it, and a suggestion is taken only when tapped.
    private let highlightsFirstSuggestion: Bool
    /// The query the person closed with Escape: nothing is suggested again until the text changes.
    private var dismissedQuery: String?
    /// The query the shown suggestions were found for; an answer for an older one is dropped.
    private var currentQuery: String?
    /// The query whose matches are listed, for which the list starts again at its first row.
    private(set) var listedQuery: String?
    /// The most rows listed since the field's list opened, whose room the list keeps while letters typed leave fewer.
    private(set) var reservedRowCount = 0

    var isShowing: Bool { !suggestions.isEmpty }
    /// Whether the rows are files, which have a second line for their folder.
    var listsFiles: Bool { suggestions.first?.path != nil }
    var highlighted: PropertySuggestions.Suggestion? {
        guard let highlightedIndex, suggestions.indices.contains(highlightedIndex) else { return nil }
        return suggestions[highlightedIndex]
    }

    init(highlightsFirstSuggestion: Bool = SettingsDevice.current != .phone) {
        self.highlightsFirstSuggestion = highlightsFirstSuggestion
    }

    /// Finds the suggestions for `query` with `find`, or clears them when the field is not focused. Before anything is
    /// typed no row is highlighted: Return in an empty field would take the first of them.
    func update(query: String, isFocused: Bool, find: () async -> [PropertySuggestions.Suggestion]) async {
        currentQuery = query
        guard isFocused, query != dismissedQuery else { clear(); return }
        if dismissedQuery != nil { dismissedQuery = nil }
        let found = await find()
        guard currentQuery == query else { return }
        suggestions = found
        listedQuery = query
        reservedRowCount = found.isEmpty ? 0 : max(reservedRowCount, found.count)
        let typedText = PropertyLinkTyping.openLink(in: query)?.query ?? query
        highlightedIndex = highlightsFirstSuggestion && !typedText.isEmpty && !found.isEmpty ? 0 : nil
    }

    func moveHighlight(by offset: Int) {
        guard !suggestions.isEmpty else { return }
        guard let highlightedIndex else {
            self.highlightedIndex = offset > 0 ? 0 : suggestions.count - 1
            return
        }
        self.highlightedIndex = (highlightedIndex + offset + suggestions.count) % suggestions.count
    }

    func dismiss(query: String) {
        dismissedQuery = query
        clear()
    }

    func clear() {
        suggestions = []
        listedQuery = nil
        reservedRowCount = 0
        highlightedIndex = nil
    }
}

/// Every match under a field, as wide as the panel: the name or value with the typed letters marked and how many notes use
/// it, or a file with its picture and its folder. The rows scroll in a room that stays above the keyboard, with half a row
/// showing where more follow, and the room stays as high as it was while the letters typed leave fewer matches, so the note
/// under it is not laid out again at each key (asked for 2026-12-28).
struct PropertySuggestionList: View {
    let state: PropertySuggestionState
    let query: String
    let choose: (PropertySuggestions.Suggestion) -> Void
    /// The height the list can take below its field; nil until it is measured, once the keyboard has come.
    @State private var room: CGFloat?
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

    var body: some View {
        let rowHeight = Self.rowHeight(listsFiles: state.listsFiles) * max(1, textScale)
        let shownRowCount = room == nil ? 0 : state.suggestions.count
        let reservedRowCount = shownRowCount == 0 ? 0 : max(shownRowCount, state.reservedRowCount)
        let height = PropertySuggestionListHeight.height(rowCount: shownRowCount, rowHeight: rowHeight, room: room)
        let reservedHeight = PropertySuggestionListHeight.height(rowCount: reservedRowCount, rowHeight: rowHeight, room: room)
        VStack(alignment: .leading, spacing: 0) {
            if shownRowCount > 0 {
                PropertySuggestionRows(state: state, query: query, rowHeight: rowHeight, height: height, choose: choose)
            }
        }
        .frame(maxWidth: .infinity, minHeight: reservedHeight, maxHeight: reservedHeight, alignment: .top)
        .padding(.top, shownRowCount > 0 ? 4 : 0)
        .background { PropertySuggestionListPlacer(listHeight: reservedHeight) { measuredRoom in room = measuredRoom } }
    }

    /// A row a finger can take on a touch screen, with a picture as large as one, and a menu row's height on the Mac; a
    /// file's row has its folder on a second line.
    static func rowHeight(listsFiles: Bool) -> CGFloat {
        #if canImport(UIKit)
        listsFiles ? 52 : 44
        #else
        listsFiles ? 36 : 26
        #endif
    }
}

/// How high the list under a field is.
enum PropertySuggestionListHeight {
    /// The room between the list's edge and its rows.
    static let edgePadding: CGFloat = 4
    static let rowCornerRadius = GraphiteChrome.menuCornerRadius - edgePadding
    /// The list's corners and its rows' share a centre.
    static let cornerRadius = rowCornerRadius + edgePadding
    /// The rows shown at once on a screen with room for more: the note stays in sight under them.
    static let maximumShownRows: CGFloat = 6

    /// All the rows where they fit `room`, else as many whole ones as fit with half a row after them, which says that the
    /// list goes on. At least one row, however little room the keyboard leaves.
    static func height(rowCount: Int, rowHeight: CGFloat, room: CGFloat?) -> CGFloat {
        guard rowCount > 0 else { return 0 }
        let availableHeight = min((room ?? .infinity) - 2 * edgePadding, (maximumShownRows + 0.5) * rowHeight)
        let heightOfAllRows = CGFloat(rowCount) * rowHeight
        guard heightOfAllRows > availableHeight else { return heightOfAllRows + 2 * edgePadding }
        let wholeRows = (availableHeight / rowHeight - 0.5).rounded(.down)
        return (wholeRows >= 1 ? wholeRows + 0.5 : 1) * rowHeight + 2 * edgePadding
    }
}

/// The rows of `PropertySuggestionList`, made as they scroll in.
private struct PropertySuggestionRows: View {
    let state: PropertySuggestionState
    let query: String
    let rowHeight: CGFloat
    let height: CGFloat
    let choose: (PropertySuggestions.Suggestion) -> Void
    @Environment(\.accent) private var accent

    var body: some View {
        ScrollViewReader { scrolling in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    // By position: each key typed gives the rows other matches, and comparing thousands of names says no more.
                    ForEach(state.suggestions.indices, id: \.self) { position in row(at: position) }
                }
                .padding(PropertySuggestionListHeight.edgePadding)
                .frame(minHeight: height, alignment: .top)
                #if canImport(UIKit)
                .background { DragKeptInList() }
                #endif
            }
            // A drag on the list moves the list, also where all its rows show: the note's own drag would put the keyboard away.
            .scrollBounceBehavior(.always)
            .scrollDismissesKeyboard(.never)
            .onChange(of: state.highlightedIndex) { _, highlightedIndex in
                if let highlightedIndex { scrolling.scrollTo(highlightedIndex) }
            }
            .onChange(of: state.listedQuery) { scrolling.scrollTo(0, anchor: .top) }
        }
        .frame(height: height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: PropertySuggestionListHeight.cornerRadius))
        .clipShape(RoundedRectangle(cornerRadius: PropertySuggestionListHeight.cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: PropertySuggestionListHeight.cornerRadius).strokeBorder(.separator))
    }

    @ViewBuilder private func row(at position: Int) -> some View {
        // The rows are drawn from the list as it is now, which a key may have shortened.
        if state.suggestions.indices.contains(position) {
            let suggestion = state.suggestions[position]
            Button { choose(suggestion) } label: {
                PropertySuggestionRow(suggestion: suggestion, query: query)
                    .frame(maxWidth: .infinity, minHeight: rowHeight, maxHeight: rowHeight, alignment: .leading)
                    .background(position == state.highlightedIndex ? accent.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: PropertySuggestionListHeight.rowCornerRadius))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(suggestion.shownTitle)
            .accessibilityValue(suggestion.detailText)
        }
    }
}

#if canImport(UIKit)
/// Keeps a finger's drag in the list around it: at the list's first and last row UIKit hands the drag on to the note, which
/// then moves and can put the keyboard away.
private struct DragKeptInList: UIViewRepresentable {
    func makeUIView(context: Context) -> DragKeptInListView { DragKeptInListView() }

    func updateUIView(_ view: DragKeptInListView, context: Context) {}
}

private final class DragKeptInListView: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        isUserInteractionEnabled = false
        enclosingScrollView?.transfersVerticalScrollingToParent = false
    }
}
#endif

private struct PropertySuggestionRow: View {
    let suggestion: PropertySuggestions.Suggestion
    let query: String
    @Environment(\.accent) private var accent

    #if canImport(UIKit)
    private static let pictureSide: CGFloat = 44
    #else
    private static let pictureSide: CGFloat = 28
    #endif

    var body: some View {
        HStack(spacing: 10) {
            if let pictureLocation = suggestion.pictureLocation {
                VaultPictureThumbnail(location: pictureLocation, size: CGSize(width: Self.pictureSide, height: Self.pictureSide))
            } else {
                // A file's symbol stands in the middle of a picture's column, so the names line up.
                Image(systemName: suggestion.systemImage).foregroundStyle(.secondary).frame(width: suggestion.path == nil ? 18 : Self.pictureSide)
            }
            VStack(alignment: .leading, spacing: 1) {
                // A camera's names differ in their last digits.
                Text(highlighted(suggestion.shownTitle)).lineLimit(1).truncationMode(.middle)
                if let folderText = suggestion.folderText {
                    Text(folderText).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            if !suggestion.countText.isEmpty { Text(suggestion.countText).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 8)
    }

    /// The text with the letters typed shown in the accent, as the editor's suggestions show them.
    private func highlighted(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        let typedText = PropertyLinkTyping.openLink(in: query)?.query ?? query
        guard !typedText.isEmpty, let range = text.range(of: typedText, options: [.caseInsensitive, .diacriticInsensitive]),
              let attributedRange = Range(range, in: attributed) else { return attributed }
        attributed[attributedRange].foregroundColor = accent
        attributed[attributedRange].inlinePresentationIntent = .stronglyEmphasized
        return attributed
    }
}

/// A `[[` link typed in a property's value: the notes it can name are suggested instead of the property's values.
enum PropertyLinkTyping {
    /// The text before an unclosed `[[`, and what is typed after it; nil when no link is being typed.
    static func openLink(in text: String) -> (prefix: String, query: String)? {
        guard let opening = text.range(of: "[[", options: .backwards), !text[opening.upperBound...].contains("]]") else { return nil }
        return (String(text[..<opening.lowerBound]), String(text[opening.upperBound...]))
    }

    /// The text a Link property's field starts with, so the notes to link to are listed at once.
    static let startingText = "[["

    /// What a value's field writes: nothing for a link started and never written (`[[` alone), else the text typed.
    static func writtenText(ofDraft draft: String) -> String {
        draft.trimmingCharacters(in: .whitespaces) == startingText ? "" : draft
    }

    /// The item a list's field adds: the text typed without the spaces around it, nothing for a link started and never written.
    static func writtenListItem(ofDraft draft: String) -> String {
        writtenText(ofDraft: draft.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// What leaving the field writes while the link `before` was being changed (Change Link): `before` again while the
    /// new link is unfinished, its `[[` still open, else what was typed.
    static func textAfterChanging(_ before: String, draft: String) -> String {
        openLink(in: draft) != nil ? before : draft
    }

    /// The value once a note is chosen: its link closed, as Obsidian writes a link in a property.
    static func completed(prefix: String, with suggestion: PropertySuggestions.Suggestion) -> String {
        prefix + (suggestion.link ?? "[[" + suggestion.text + "]]")
    }
}

extension View {
    /// The keys a field with suggestions answers: the arrows move the highlight, Tab chooses it, Escape closes the
    /// suggestions without leaving the field. Return chooses it through the field's own submit (`choosesOnSubmit`).
    func propertySuggestionKeys(_ state: PropertySuggestionState, query: String, choose: @escaping (PropertySuggestions.Suggestion) -> Void) -> some View {
        onFieldKeyPress(.downArrow) {
            guard state.isShowing else { return .ignored }
            state.moveHighlight(by: 1)
            return .handled
        }
        .onFieldKeyPress(.upArrow) {
            guard state.isShowing else { return .ignored }
            state.moveHighlight(by: -1)
            return .handled
        }
        .onFieldKeyPress(.tab) {
            guard let highlighted = state.highlighted else { return .ignored }
            choose(highlighted)
            return .handled
        }
        .onFieldKeyPress(.escape) {
            guard state.isShowing else { return .ignored }
            state.dismiss(query: query)
            return .handled
        }
    }
}
