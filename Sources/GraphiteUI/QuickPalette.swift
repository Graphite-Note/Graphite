/**
 * File: QuickPalette.swift
 * ------------------------
 * Layer: UI
 * Description: The quick switcher, the command palette and the template picker: a search field over a list of
 *              matches, drawn over the document and beside a display's fold.
 *
 * Authors: Bahey Shalash
 * Version: 0.29
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// A row in the quick switcher or the command palette.
struct PaletteItem: Identifiable {
    let id: String
    let title: String
    /// Characters of `title` that matched the query, as UTF-16 offsets.
    var titleHighlights: [Range<Int>] = []
    var subtitle: String?
    let systemImage: String
    /// A note's own icon, drawn in place of `systemImage`.
    var noteIcon: NoteIcon?
    /// A keyboard shortcut to show, such as "⌘O".
    var shortcut: String?
    /// Return does not choose this item; it must be tapped (or reached with the arrow keys).
    var requiresExplicitChoice = false
    /// The heading of the group this row starts, or belongs to; a row with the same title as the one above joins its group.
    var sectionTitle: String?
    /// Opens a file in a new tab (⌘Return) or on the other side of the split (⌥⌘Return).
    var openElsewhere: ((TabPlacement) -> Void)?
    let run: () -> Void
}

/// Obsidian's quick switcher and command palette: a field, then results to pick with a
/// tap, or with the arrow keys and Return on a keyboard.
struct QuickPalette: View {
    let prompt: String
    @Binding var query: String
    let items: [PaletteItem]
    let emptyMessage: String
    /// True while the items are still for an earlier query; Return then waits for them.
    var isUpdating = false
    /// What the other side of the split is called in the menu of a file; the workspace's wording. Nil on a phone, which has
    /// no other side.
    var otherSideTitle: String? = "Open to the Right"
    /// True where the list opens with its first heading in view: on a phone, the farthest rows that do not fit are left out
    /// until it does (`PalettePhoneLayout.rowsToDrop`), instead of the heading being cut at the panel's top edge. At the
    /// accessibility text sizes nothing is left out: the list scrolls, from the row nearest the field, with the first heading
    /// whole when scrolled to its top, so every recent note stays reachable without typing.
    var fitsItsRows = false
    let close: () -> Void
    @State private var selectedIndex = 0
    @State private var submissions = PaletteSubmissionQueue()
    /// The keys pressed since the last update, in order. The field's own actions may still be those of an earlier update, with
    /// the rows of before the results came in, so they only note the key; `onChange` carries it out with the rows shown.
    @State private var keyPresses: [PaletteKeyPress] = []
    /// Set once Return has run a row, until a key moves the selection or the query changes. A phone's field reports the same
    /// press again as a line break while the panel is still closing, which ran the row twice: a command that shows a panel then
    /// hid it at once (`takeReturnFromField`).
    @State private var hasRunRow = false
    /// Set when the arrow keys moved the selection, so Return chooses exactly that item.
    @State private var hasMovedSelection = false
    @State private var resultsHeight: CGFloat = 0
    /// Whether anything was typed, after which the panel's changes of height move.
    @State private var hasTypedQuery = false
    /// The height of the list with none of its rows left out, as last measured.
    @State private var fullResultsHeight: CGFloat = 0
    /// How many of the last rows `fitsItsRows` has left out so far.
    @State private var droppedRowCount = 0
    /// Whether the results are scrolled to their top, where a swipe down closes the panel.
    @State private var isResultsAtTop = true
    @State private var hasResultsAbove = false
    /// How far a swipe down has taken the panel.
    @State private var swipeOffset: CGFloat = 0
    @State private var panelHeight: CGFloat = 0
    /// Whether the touch on the list is a swipe, which opens no row.
    @State private var isSwipingRows = false
    @FocusState private var isFieldFocused: Bool
    @Environment(\.paletteClosingFromMenu) private var closingFromMenu
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The height the palette's overlay has above the keyboard (`PaletteOverlay`), nil outside one.
    @Environment(\.paletteAvailableHeight) private var paletteAvailableHeight
    private static let maximumResultsHeight: CGFloat = 420
    /// On a phone the keyboard takes the lower half of the screen; the results stay above it. At least this
    /// much, and more where the overlay has the room: a fixed 300 left about 120 points empty above the keyboard.
    private static let maximumCompactResultsHeight: CGFloat = 300
    /// The search field's row, measured (a fixed 96 points for it and the margins left 35 empty above a phone's keyboard, HUNT-278).
    @State private var searchRowHeight: CGFloat = 52
    /// The overlay's margin above the panel (`PaletteOverlay`) and the room left between the panel and the keyboard.
    private static let compactMarginsAboveAndBelow: CGFloat = 8 + 8
    private var maximumResultsHeight: CGFloat {
        guard isCompactWidth else { return Self.maximumResultsHeight }
        let roomAbove = Self.compactMarginsAboveAndBelow + PalettePhoneLayout.tapOutsideStrip
        return max(Self.maximumCompactResultsHeight, (paletteAvailableHeight ?? 0) - searchRowHeight - roomAbove)
    }
    private var isLeavingOutRowsThatDoNotFit: Bool { fitsItsRows && isCompactWidth && !dynamicTypeSize.isAccessibilitySize }
    /// Whether a phone's results all fit: they do not scroll then, and a swipe down on them closes the panel.
    private var resultsFitTheirRoom: Bool { isCompactWidth && resultsHeight > 0 && resultsHeight <= maximumResultsHeight }
    /// The rows listed: all of `items`, less the farthest ones a phone's opening list has no room for.
    private var rows: [PaletteItem] { droppedRowCount > 0 ? Array(items.dropLast(droppedRowCount)) : items }
    private var isCompactWidth: Bool { horizontalSizeClass == .compact }
    /// The section names, subtitles and shortcuts: the explanatory grey, as the secondary label was 3.3:1 on the panel's
    /// glass (measured 2026-12-04).
    private static let secondaryColor = GraphiteChrome.explanatoryText
    @Environment(\.accent) private var accent

    /// How a file's menu is reached: a touch screen has no right button.
    static var moreMenuHint: String {
        #if os(macOS)
        "right-click"
        #else
        "touch and hold"
        #endif
    }

    var body: some View {
        VStack(spacing: 0) {
            // On a phone the field sits at the bottom, over the keyboard, and the results above it, best match nearest the
            // thumb (`PaletteSections`); elsewhere the field is on top.
            if !isCompactWidth { searchRow; Divider() }
            if items.isEmpty {
                Text(emptyMessage).foregroundStyle(Self.secondaryColor).frame(maxWidth: .infinity).padding(24)
            } else {
                resultsList
                // The keyboard shortcuts mean nothing on a phone, where tabs have no sides.
                if !isCompactWidth && items.contains(where: { item in item.openElsewhere != nil }) {
                    Divider()
                    // The text variation selector keeps ↩ from being drawn as an emoji.
                    Text("⌘↩\u{FE0E} new tab    ⌥⌘↩\u{FE0E} other side    \(Self.moreMenuHint) for more")
                        .font(.caption)
                        .foregroundStyle(Self.secondaryColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18).padding(.vertical, 8)
                }
            }
            if isCompactWidth { Divider(); searchRow }
        }
        .frame(maxWidth: 620)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: GraphiteChrome.paletteCornerRadius))
        .overlay(RoundedRectangle(cornerRadius: GraphiteChrome.paletteCornerRadius).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.25), radius: 30, y: 12)
        .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.height } action: { height in panelHeight = height }
        .offset(y: swipeOffset)
        .opacity(1 - min(swipeOffset / (PaletteSwipeToClose.closingDistance * 3), 0.3))
        #if os(macOS)
        // Asked for once the field is in the window, as `InPlaceNameField` does: asked for as it appeared, over a note being
        // written, the note's text view kept the keyboard, so the keys typed went into the note and Escape did not close the
        // switcher (Docs/Mac-UX-todo.md section 9).
        .task {
            await Task.yield()
            isFieldFocused = true
        }
        #else
        // At once on a touch screen: the keyboard rises with the palette as one surface.
        .onAppear { isFieldFocused = true }
        // iPhone Duo opened or closed over the palette: the keyboard left with the other display.
        .onChange(of: horizontalSizeClass) { isFieldFocused = true }
        #endif
        .preference(key: PaletteFieldFocusedPreferenceKey.self, value: isFieldFocused)
        .onChange(of: query) { selectedIndex = 0; hasMovedSelection = false; droppedRowCount = 0; hasRunRow = false }
        .onChange(of: keyPresses) { _, presses in
            guard !presses.isEmpty else { return }
            keyPresses = []
            for press in presses {
                switch press {
                case .move(let move): moveSelection(move)
                case .submit(let submission): runSelected(placement: submission.placement)
                }
            }
        }
        .onChange(of: items.map(\.id)) { droppedRowCount = 0 }
        .onChange(of: dynamicTypeSize) { droppedRowCount = 0 }
        .onChange(of: maximumResultsHeight) {
            // The room changed (the keyboard came up): count again from the height of the whole list, which a list already cut
            // down does not show.
            guard isLeavingOutRowsThatDoNotFit, paletteAvailableHeight != nil else { return }
            let rowsToDrop = PalettePhoneLayout.rowsToDrop(contentHeight: fullResultsHeight, maximumHeight: maximumResultsHeight,
                                                           rowCount: items.count)
            // As many as are out already leaves the list as tall as it is, and nothing would look at it again: in a room that
            // shrank twice, as over iOS 26's keyboard (`clearOfKeyboard`), the first heading stayed out of sight.
            if rowsToDrop == droppedRowCount { dropRowsThatDoNotFit() } else { droppedRowCount = rowsToDrop }
        }
        .onChange(of: isUpdating) { _, isStillUpdating in
            if !isStillUpdating, let submission = submissions.takeWaiting(for: query) { runSelected(placement: submission.placement) }
        }
        .onChange(of: rows.count) { _, count in selectedIndex = min(selectedIndex, max(count - 1, 0)) }
        .onChange(of: query) { hasTypedQuery = true }
    }

    private var searchRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            // The prompt in the explanatory grey: the field's own placeholder grey was 1.7:1 on the panel's glass.
            PaletteQueryField(prompt: prompt, query: $query, promptColor: Self.secondaryColor) { takeReturnFromField() }
                .textFieldStyle(.plain)
                .font(.title3)
                .focused($isFieldFocused)
                .autocorrectionDisabled()
                #if canImport(UIKit)
                .textInputAutocapitalization(.never)
                #endif
                .submitLabel(.go)
                .onSubmit { takeReturnFromField() }
                .onKeyPress(.return, phases: .down) { press in takeReturn(press) }
                // Up goes up the list as it is drawn: on a phone the best match is at the bottom.
                .onFieldKeyPress(phases: [.down, .repeat]) { press in
                    guard let move = PaletteKeyMove(key: press.key, modifiers: press.modifiers) else { return .ignored }
                    keyPresses.append(.move(move))
                    return .handled
                }
                .onFieldKeyPress(.escape) { close(); return .handled }
            // A phone's panel has no escape key: the way out is drawn beside the field.
            if isCompactWidth { PaletteCancelButton(close: close) }
        }
        .padding(.horizontal, 18).padding(.vertical, isCompactWidth ? 4 : 14)
        // The field row is a bar: kept to the largest standard text size on a phone, as the bottom bar is, so Cancel and the field
        // keep their room; the rows above it follow the text size.
        .dynamicTypeSize(...(isCompactWidth ? DynamicTypeSize.xxxLarge : DynamicTypeSize.accessibility5))
        // Kept at one size past that, so a long press on the row shows what it is large, as the bottom bar's buttons do.
        .accessibilityShowsLargeContentViewer { Label(prompt, systemImage: "magnifyingglass") }
        .modifier(PaletteSwipeHandle(isEnabled: isCompactWidth, offset: $swipeOffset, panelHeight: panelHeight, close: close))
        .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.height } action: { height in searchRowHeight = height }
    }

    /// The rows in the order they are drawn, each with its place in `rows` and the heading drawn above it: the order of
    /// `rows` with the field on top, reversed on a phone, where the best match is nearest the field.
    private var drawnRows: [(index: Int, item: PaletteItem, heading: String?)] {
        let headings = PaletteSections.headings(for: rows.map(\.sectionTitle), isReversed: isCompactWidth)
        let indices = isCompactWidth ? Array(rows.indices.reversed()) : Array(rows.indices)
        return indices.map { index in (index, rows[index], headings[index]) }
    }

    private var resultsList: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                resultsStack {
                    ForEach(drawnRows, id: \.item.id) { row in
                        if let heading = row.heading { sectionHeading(heading) }
                        Button { if !isSwipingRows { Self.perform(row.item.run, closing: close) } } label: { self.row(row.item) }
                            .buttonStyle(SuggestionRowButtonStyle(isSelected: row.index == selectedIndex))
                            .id(row.item.id)
                            .contextMenu { openElsewhereMenu(for: row.item) }
                            // VoiceOver reads the best match first, though it is drawn last on a phone.
                            .accessibilitySortPriority(Double(rows.count - row.index))
                    }
                }
                .padding(6)
                .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.height } action: { height in
                    resultsHeight = height
                    if droppedRowCount == 0 { fullResultsHeight = height }
                    dropRowsThatDoNotFit()
                }
            }
            // A phone's list starts at its bottom, at the best match.
            .defaultScrollAnchor(isCompactWidth ? .bottom : .top)
            // A list that fits does not scroll, so a swipe down on it reaches the panel's swipe to close.
            .scrollDisabled(resultsFitTheirRoom)
            .onScrollGeometryChange(for: Bool.self) { scroll in scroll.contentOffset.y + scroll.contentInsets.top > 1 } action: { _, hasAbove in
                hasResultsAbove = hasAbove
                isResultsAtTop = !hasAbove
            }
            .modifier(PaletteTopEdgeFade(hasRowsAbove: isCompactWidth && hasResultsAbove))
            .modifier(PaletteSwipeHandle(isEnabled: resultsFitTheirRoom || (isCompactWidth && isResultsAtTop), offset: $swipeOffset,
                                         isSwiping: $isSwipingRows, panelHeight: panelHeight, close: close))
            .onChange(of: selectedIndex) { _, newIndex in
                guard rows.indices.contains(newIndex) else { return }
                scrollProxy.scrollTo(rows[newIndex].id)
            }
            .onChange(of: rows.first?.id) { _, firstIdentifier in
                guard isCompactWidth, let firstIdentifier else { return }
                scrollProxy.scrollTo(firstIdentifier)
            }
        }
        .modifier(PaletteResultsHeight(height: min(max(resultsHeight, 52), maximumResultsHeight), isAnimated: hasTypedQuery))
    }

    @ViewBuilder private func openElsewhereMenu(for item: PaletteItem) -> some View {
        if let openElsewhere = item.openElsewhere {
            Button("Open in New Tab", systemImage: "plus.rectangle.on.rectangle") {
                performFromMenu { openElsewhere(.newTab) }
            }
            if let otherSideTitle {
                Button(otherSideTitle, systemImage: "rectangle.split.2x1") {
                    performFromMenu { openElsewhere(.otherGroup) }
                }
            }
        }
    }

    /// The rows in a column: all of them at once where the list fits its rows (their height is then exact), else made as scrolled to.
    @ViewBuilder private func resultsStack<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if isLeavingOutRowsThatDoNotFit {
            VStack(spacing: 2, content: content)
        } else {
            LazyVStack(spacing: 2, content: content)
        }
    }

    /// Runs the selected row for a keyboard's Return, with ⌘ in a new tab and with ⌥⌘ on the other side.
    private func takeReturn(_ press: KeyPress) -> KeyPress.Result {
        guard !InputMethodComposition.isUnderWay else { return .ignored }
        if press.modifiers.contains(.command) {
            keyPresses.append(.submit(PaletteSubmission(placement: press.modifiers.contains(.option) ? .otherGroup : .newTab)))
            return .handled
        }
        #if os(macOS)
        return .ignored
        #else
        // Left to the field, a hardware keyboard's Return took the focus from it: with nothing to choose, what was typed
        // next went nowhere (HUNT-1237).
        keyPresses.append(.submit(PaletteSubmission(placement: nil)))
        return .handled
        #endif
    }

    /// Return as the field itself reports it: the only report of the key on the screen, and of the Mac's Return. A hardware
    /// keyboard's Return on a touch screen is taken by `takeReturn` and may come here once more, before its row has run or
    /// after, and a field can report one change twice.
    private func takeReturnFromField() {
        #if !os(macOS)
        if hasRunRow { return }
        if case .submit = keyPresses.last { return }
        #endif
        keyPresses.append(.submit(PaletteSubmission(placement: nil)))
    }

    /// Leaves out the farthest rows of an opening list that is taller than its panel, so the first heading is not cut.
    private func dropRowsThatDoNotFit() {
        guard isLeavingOutRowsThatDoNotFit, paletteAvailableHeight != nil else { return }
        let toDrop = PalettePhoneLayout.rowsToDrop(contentHeight: resultsHeight, maximumHeight: maximumResultsHeight, rowCount: rows.count)
        if toDrop > 0 { droppedRowCount += toDrop }
    }

    private static let minimumTouchHeight: CGFloat = 44
    /// The column of a row's symbol, growing with the text size so a large symbol is not cut off.
    @ScaledMetric private var iconWidth: CGFloat = 22

    private func sectionHeading(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Self.secondaryColor)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ item: PaletteItem) -> some View {
        HStack(spacing: 12) {
            // Label colors, not hierarchical styles: on the translucent panel those were
            // drawn with the material's vibrancy and nearly disappeared.
            Group {
                if let noteIcon = item.noteIcon {
                    NoteIconImage(icon: noteIcon, pointSize: 16)
                } else {
                    Image(systemName: item.systemImage).foregroundStyle(Self.secondaryColor)
                }
            }
            .frame(width: iconWidth)
            VStack(alignment: .leading, spacing: 2) {
                // Two lines on a phone, where "Quick switcher: Open quick switcher" is cut short on one.
                Text(highlighted(item)).lineLimit(isCompactWidth ? 2 : 1).foregroundStyle(Color.primary)
                if let subtitle = item.subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(Self.secondaryColor).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            // A phone has no hardware keyboard to press them on.
            if let shortcut = item.shortcut, !isCompactWidth {
                Text(shortcut).font(.caption.monospaced()).foregroundStyle(Self.secondaryColor)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        // A finger needs 44 points on a phone.
        .frame(maxWidth: .infinity, minHeight: isCompactWidth ? Self.minimumTouchHeight : 0, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The title with its matched characters in the accent color. The ranges come from
    /// whole characters, so no piece splits a character.
    private func highlighted(_ item: PaletteItem) -> AttributedString {
        let codeUnits = Array(item.title.utf16)
        var text = AttributedString()
        var position = 0
        for range in item.titleHighlights.sorted(by: { leftRange, rightRange in leftRange.lowerBound < rightRange.lowerBound })
        where range.lowerBound >= position && range.upperBound <= codeUnits.count {
            text += AttributedString(String(decoding: codeUnits[position..<range.lowerBound], as: UTF16.self))
            var match = AttributedString(String(decoding: codeUnits[range], as: UTF16.self))
            match.foregroundColor = accent
            match.font = .body.bold()
            text += match
            position = range.upperBound
        }
        text += AttributedString(String(decoding: codeUnits[position...], as: UTF16.self))
        return text
    }

    private func moveSelection(_ move: PaletteKeyMove) {
        guard !rows.isEmpty else { return }
        selectedIndex = move.selection(from: selectedIndex, rowCount: rows.count, isDrawnReversed: isCompactWidth)
        hasMovedSelection = true
        hasRunRow = false
    }

    /// Runs the selected item, or opens its file elsewhere for ⌘Return and ⌥⌘Return.
    private func runSelected(placement: TabPlacement? = nil) {
        // Return pressed right after typing picks from the results for what was typed.
        guard submissions.submit(PaletteSubmission(placement: placement), query: query, isUpdating: isUpdating) != nil else { return }
        guard rows.indices.contains(selectedIndex) else { return }
        let item = items[selectedIndex]
        if item.requiresExplicitChoice && !hasMovedSelection { return }
        if let placement {
            guard let openElsewhere = item.openElsewhere else { return }
            hasRunRow = true
            Self.perform({ openElsewhere(placement) }, closing: close)
        } else {
            hasRunRow = true
            Self.perform(item.run, closing: close)
        }
    }

    /// Runs what a row's menu was asked for. The field lets go of the keyboard first: the system had put the keyboard away
    /// for the menu, and otherwise brought it back over the opened note only to take it away again (HUNT-1232).
    private func performFromMenu(_ action: () -> Void) {
        closingFromMenu?.isClosing = true
        isFieldFocused = false
        Self.perform(action, closing: close)
    }

    /// Closes the palette, then runs the chosen action. An action that opens another
    /// palette, such as "Open quick switcher", would otherwise be undone by the close.
    static func perform(_ action: () -> Void, closing close: () -> Void) {
        close()
        action()
    }
}

/// Dims the document behind a palette and closes it when tapped.
struct PaletteOverlay<Palette: View>: View {
    let close: () -> Void
    @ViewBuilder let palette: Palette
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #if os(macOS)
    @Environment(\.controlActiveState) private var windowState
    #endif
    /// The room above the keyboard, which the safe area is shortened by.
    @State private var availableSize: CGSize?
    @State private var closingFromMenu = PaletteClosingFromMenu()

    private var isCompactWidth: Bool { horizontalSizeClass == .compact }

    var body: some View {
        ZStack(alignment: isCompactWidth ? .bottom : .top) {
            Color.black.opacity(0.2).ignoresSafeArea().onTapGesture(perform: close)
            // On a phone, over the keyboard, where the thumb is: the keyboard raises the bottom of the safe area and the
            // palette rises with it as one surface. On a wider screen, under the navigation bar.
            palette.padding(.horizontal, isCompactWidth ? 10 : 16)
                .padding(.top, isCompactWidth ? 8 : 70).padding(.bottom, isCompactWidth ? 8 : 0)
                .placedBesideDisplayFold(alignment: isCompactWidth ? .bottom : .top)
                .modifier(PaletteKeptWithoutKeyboard(isCompactWidth: isCompactWidth, closingFromMenu: closingFromMenu, availableSize: $availableSize))
                .clearOfKeyboard()
        }
        .environment(\.paletteAvailableHeight, availableSize?.height)
        .environment(\.paletteClosingFromMenu, closingFromMenu)
        .keepsScrollsFromViewsBehind()
        // VoiceOver stays in the palette, and its escape gesture closes it: the note and the bars behind were read as
        // though nothing covered them (HUNT-1238).
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        // A phone's palette grows from the keyboard's edge, with the keyboard; the spring comes from the window's change of palette.
        .transition(isCompactWidth ? .opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)) : .opacity)
        #if os(macOS)
        .background { PaletteKeyboardReturn() }
        // Settings, another window or another app taken to the front closes the palette, as Xcode's Open Quickly closes:
        // left open, its window came back with the field's keyboard gone, so Escape no longer closed it.
        .onChange(of: windowState) { previousState, state in
            if PaletteOverlayWindow.closesPalette(windowWas: previousState, windowIs: state) { close() }
        }
        #endif
    }
}

#if os(macOS)
/// When a palette's window leaves the front. Pure values.
enum PaletteOverlayWindow {
    /// True when the window was the key window and is no longer: another of the app's windows or another app took the keys.
    static func closesPalette(windowWas previousState: ControlActiveState, windowIs state: ControlActiveState) -> Bool {
        previousState == .key && state != .key
    }
}
#endif

extension EnvironmentValues {
    /// The height a palette's overlay has above the keyboard, nil outside an overlay or before it is measured.
    @Entry var paletteAvailableHeight: CGFloat? = nil
}

// MARK: Command palette

/// An action the command palette offers, like Obsidian's commands.
struct PaletteCommand: Identifiable {
    /// The identifier the recent commands keep.
    let id: String
    /// The identifier of the command in the shortcut tables (`GraphiteCommand`, or a plugin's
    /// command); nil for a command that has no shortcut.
    let shortcutCommandIdentifier: String?
    private(set) var title: String
    let systemImage: String
    /// The shortcut the vault gives the command, shown beside it.
    private(set) var shortcutCombination: KeyCombination?
    let run: () -> Void

    init(id: String, shortcutCommandIdentifier: String? = nil, title: String, systemImage: String, run: @escaping () -> Void) {
        self.id = id
        self.shortcutCommandIdentifier = shortcutCommandIdentifier
        self.title = title
        self.systemImage = systemImage
        self.run = run
    }

    init(id: String, command: GraphiteCommand?, title: String, systemImage: String, run: @escaping () -> Void) {
        self.init(id: id, shortcutCommandIdentifier: command?.identifier, title: title, systemImage: systemImage, run: run)
    }

    /// A command titled as the list of commands titles it.
    init(id: String, command: GraphiteCommand, systemImage: String, run: @escaping () -> Void) {
        self.init(id: id, shortcutCommandIdentifier: command.identifier, title: command.title, systemImage: systemImage, run: run)
    }

    var shortcut: String? { shortcutCombination?.symbols }

    /// The same command under another name, as the phone's palette names it (`PhoneCommandWording`).
    func titled(_ newTitle: String) -> PaletteCommand {
        var command = self
        command.title = newTitle
        return command
    }

    /// The command with the first shortcut the table gives it.
    func showingShortcut(from table: KeyboardShortcutTable) -> PaletteCommand {
        var command = self
        command.shortcutCombination = shortcutCommandIdentifier.flatMap { identifier in table.combinations(for: identifier).first }
        return command
    }
}

/// Obsidian's command palette: every command, found by a few letters of its name.
/// Empty, it lists recently used commands first.
struct CommandPalette: View {
    let commands: [PaletteCommand]
    @Binding var recentCommandIdentifiers: [String]
    /// How the vault's commands were used, which orders the list (`PaletteRanking`).
    var frecency = Frecency()
    /// Counts one use of a command run from the list.
    var didRunCommand: ((String) -> Void)?
    /// What is in front, which lists its commands first while nothing is typed (`PaletteCommandContext`): the phone's keyboard
    /// bar opens this palette from a note, which must start with the note's commands, not the file list's. Nil lists them in
    /// one order, as the iPad and the Mac do.
    var context: PaletteCommandContext?
    let close: () -> Void
    @State private var query = ""
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        QuickPalette(prompt: "Type a command…", query: $query, items: items, emptyMessage: "No commands match.", close: close)
    }

    private var shownCommands: [PaletteCommand] {
        Self.listed(commands, on: SettingsDevice.current, isCompactWidth: horizontalSizeClass == .compact)
    }

    /// The commands as a device lists them: a phone names them in plain words and leaves out what it does not show. By the
    /// device, not the width: a command keeps its name when iPhone Duo is opened, as in the quick switcher.
    static func listed(_ commands: [PaletteCommand], on device: SettingsDevice, isCompactWidth: Bool) -> [PaletteCommand] {
        device == .phone ? WorkspaceCommandList.phoneCommands(commands, isCompactWidth: isCompactWidth) : commands
    }

    /// The rows as listed, for the tests of their order.
    var items: [PaletteItem] {
        CommandPaletteItems.items(for: shownCommands, matching: query, recentCommandIdentifiers: $recentCommandIdentifiers,
                                  frecency: frecency, now: .now, context: context, didRun: didRunCommand)
    }
}

// MARK: Templates

/// Obsidian's "Insert template": the notes of the Templates folder, found by name, inserted
/// at the cursor of the note being edited.
struct TemplatePicker: View {
    @Bindable var workspace: WorkspaceModel
    /// True where the choice makes a new note from the template (New from Template) instead of inserting it at the cursor.
    var createsNewNote = false
    let close: () -> Void
    @State private var query = ""
    @State private var templates: [VaultPath] = []
    @State private var hasLoaded = false

    var body: some View {
        QuickPalette(prompt: "Find a template…", query: $query, items: items, emptyMessage: emptyMessage,
                     isUpdating: !hasLoaded, close: close)
            .task {
                let workspace = workspace
                templates = workspace.templateFiles()
                hasLoaded = true
            }
    }

    private var emptyMessage: String {
        if !hasLoaded { return "Reading the Templates folder…" }
        if let unreadableSettingsMessage = workspace.unreadableSettingsMessage, workspace.templateSettingsReading.settings == nil {
            return unreadableSettingsMessage
        }
        if workspace.templateSettings.folderPath == nil { return "Choose a Templates folder in Settings › Templates." }
        return templates.isEmpty ? "The Templates folder “\(workspace.templateSettings.folder)” has no notes." : "No templates match."
    }

    /// With no query, the templates by group: the Templates folder's own first, then each folder's under its name, as the
    /// New Notebook sheet groups covers and paper. A query matches the whole name, "Group/Name", as Obsidian lists it.
    private var items: [PaletteItem] {
        let folder = workspace.templateSettings.folder
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        if trimmedQuery.isEmpty {
            return Self.sectioned(templates, in: folder).map { path, section in item(for: path, title: path.stem, sectionTitle: section) }
        }
        return templates.compactMap { path in
            let name = Self.name(of: path, in: folder)
            return FuzzyMatcher.match(trimmedQuery, in: name).map { match in item(for: path, title: name, highlights: match.matchedRanges) }
        }
    }

    private func item(for path: VaultPath, title: String, highlights: [Range<Int>] = [], sectionTitle: String? = nil) -> PaletteItem {
        PaletteItem(id: path.rawValue, title: title, titleHighlights: highlights, systemImage: "doc.on.doc",
                    sectionTitle: sectionTitle) { [workspace, createsNewNote] in
            if createsNewNote { Task { await workspace.createNote(fromTemplate: path) }; return }
            guard let session = workspace.markdownSession else { return }
            Task { await workspace.insertTemplate(path, into: session) }
        }
    }

    /// The templates by group as the list shows them: where there is more than one group, the Templates folder's own are under
    /// the folder's name too, so that on a phone, whose list runs upward from the field, they do not look like the last
    /// group's.
    static func sectioned(_ templates: [VaultPath], in folder: String) -> [(path: VaultPath, section: String?)] {
        let grouped = groupedByFolder(templates, in: folder)
        guard grouped.contains(where: { entry in entry.group != nil }) else { return grouped.map { entry in (entry.path, nil) } }
        let ownTitle = folder.split(separator: "/").last.map(String.init) ?? "Vault"
        return grouped.map { entry in (entry.path, entry.group ?? ownTitle) }
    }

    /// The templates with their group (the folders between the Templates folder and the file, joined by " › "; nil at the
    /// top), the top ones first, then by group and by name.
    static func groupedByFolder(_ templates: [VaultPath], in folder: String) -> [(path: VaultPath, group: String?)] {
        let grouped = templates.map { path -> (path: VaultPath, group: String?) in
            let folders = name(of: path, in: folder).split(separator: "/").dropLast()
            return (path, folders.isEmpty ? nil : folders.joined(separator: " › "))
        }
        return grouped.sorted { left, right in
            switch (left.group, right.group) {
            case (nil, .some): return true
            case (.some, nil): return false
            case let (.some(leftGroup), .some(rightGroup)) where leftGroup != rightGroup:
                return leftGroup.localizedStandardCompare(rightGroup) == .orderedAscending
            default: return left.path.stem.localizedStandardCompare(right.path.stem) == .orderedAscending
            }
        }
    }

    /// The template's path inside the Templates folder, without `.md`, as Obsidian lists it.
    static func name(of path: VaultPath, in folder: String) -> String {
        let relative = folder.isEmpty ? path.rawValue : String(path.rawValue.dropFirst(folder.count + 1))
        return (relative as NSString).deletingPathExtension
    }
}

/// Opens the template list for the note being edited. It always opens the same window's
/// list, so any two values are equal and views that read it do not update needlessly.
struct TemplatePickerAction: Equatable {
    let show: () -> Void
    static func == (leftAction: TemplatePickerAction, rightAction: TemplatePickerAction) -> Bool { true }
}

/// Opens the window's command palette, for the iPhone keyboard bar's Commands button. Like `TemplatePickerAction`, any two
/// values are equal, so views that read it do not update needlessly.
struct CommandPaletteAction: Equatable {
    let show: () -> Void
    static func == (leftAction: CommandPaletteAction, rightAction: CommandPaletteAction) -> Bool { true }
}

extension EnvironmentValues {
    /// Nil where Templates is off.
    @Entry var showTemplatePicker: TemplatePickerAction? = nil
    /// Nil outside a window with a command palette.
    @Entry var showCommandPalette: CommandPaletteAction? = nil
    /// Renames the document on screen, for its More menu where the navigation bar's title
    /// has no Rename menu (a compact width); nil elsewhere.
    @Entry var renameDocument: DocumentRenameAction? = nil
}

/// Asks for a new name for the document on screen. Like `TemplatePickerAction`, any two
/// values are equal, so views that read it do not update needlessly.
struct DocumentRenameAction: Equatable {
    let rename: () -> Void
    static func == (leftAction: DocumentRenameAction, rightAction: DocumentRenameAction) -> Bool { true }
}

/// As tall as the results, up to a limit, instead of filling the screen. The panel's edge follows each query with a short
/// spring, by touch only; the opening panel is sized at once.
private struct PaletteResultsHeight: ViewModifier {
    let height: CGFloat
    let isAnimated: Bool

    func body(content: Content) -> some View {
        content.animation(isAnimated ? GraphiteMotion.commandAnimation(for: .control) : nil) { list in
            list.frame(height: height)
        }
    }
}
