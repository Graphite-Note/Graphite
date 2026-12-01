/**
 * File: QuickPalette.swift
 * ------------------------
 * Layer: UI
 * Description: The quick switcher, the command palette and the template picker: a search field over a list of
 *              matches, drawn over the document and beside a display's fold.
 *
 * Authors: Bahey Shalash
 * Version: 0.14
 * Date: 16/11/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteIndex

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
    let close: () -> Void
    @State private var selectedIndex = 0
    @State private var isSubmitPending = false
    /// Set when the arrow keys moved the selection, so Return chooses exactly that item.
    @State private var hasMovedSelection = false
    @State private var resultsHeight: CGFloat = 0
    @FocusState private var isFieldFocused: Bool
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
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
        return max(Self.maximumCompactResultsHeight, (paletteAvailableHeight ?? 0) - searchRowHeight - Self.compactMarginsAboveAndBelow)
    }
    private var isCompactWidth: Bool { horizontalSizeClass == .compact }
    #if canImport(UIKit)
    private static let secondaryColor = Color(uiColor: .secondaryLabel)
    #else
    private static let secondaryColor = Color(nsColor: .secondaryLabelColor)
    #endif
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
                Text(emptyMessage).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(24)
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
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.25), radius: 30, y: 12)
        .onAppear { isFieldFocused = true }
        .onChange(of: query) { selectedIndex = 0; hasMovedSelection = false }
        .onChange(of: isUpdating) { _, isStillUpdating in
            if !isStillUpdating && isSubmitPending { isSubmitPending = false; runSelected() }
        }
        .onChange(of: items.count) { _, count in selectedIndex = min(selectedIndex, max(count - 1, 0)) }
    }

    private var searchRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $query)
                .textFieldStyle(.plain)
                .font(.title3)
                .focused($isFieldFocused)
                .autocorrectionDisabled()
                #if canImport(UIKit)
                .textInputAutocapitalization(.never)
                #endif
                .submitLabel(.go)
                .onSubmit { runSelected() }
                .onKeyPress(.return, phases: .down) { press in
                    guard press.modifiers.contains(.command) else { return .ignored }
                    runSelected(placement: press.modifiers.contains(.option) ? .otherGroup : .newTab)
                    return .handled
                }
                // Up goes up the list as it is drawn: on a phone the best match is at the bottom.
                .onKeyPress(.downArrow) { moveSelection(by: isCompactWidth ? -1 : 1); return .handled }
                .onKeyPress(.upArrow) { moveSelection(by: isCompactWidth ? 1 : -1); return .handled }
                .onKeyPress(.escape) { close(); return .handled }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.height } action: { height in searchRowHeight = height }
    }

    /// The rows in the order they are drawn, each with its place in `items` and the heading drawn above it: the order of
    /// `items` with the field on top, reversed on a phone, where the best match is nearest the field.
    private var drawnRows: [(index: Int, item: PaletteItem, heading: String?)] {
        let headings = PaletteSections.headings(for: items.map(\.sectionTitle), isReversed: isCompactWidth)
        let indices = isCompactWidth ? Array(items.indices.reversed()) : Array(items.indices)
        return indices.map { index in (index, items[index], headings[index]) }
    }

    private var resultsList: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(drawnRows, id: \.item.id) { row in
                        if let heading = row.heading { sectionHeading(heading) }
                        self.row(row.item, isSelected: row.index == selectedIndex)
                            .id(row.item.id)
                            .onTapGesture { Self.perform(row.item.run, closing: close) }
                            .contextMenu {
                                if let openElsewhere = row.item.openElsewhere {
                                    Button("Open in New Tab", systemImage: "plus.rectangle.on.rectangle") {
                                        Self.perform({ openElsewhere(.newTab) }, closing: close)
                                    }
                                    if let otherSideTitle {
                                        Button(otherSideTitle, systemImage: "rectangle.split.2x1") {
                                            Self.perform({ openElsewhere(.otherGroup) }, closing: close)
                                        }
                                    }
                                }
                            }
                            // VoiceOver reads the best match first, though it is drawn last on a phone.
                            .accessibilitySortPriority(Double(items.count - row.index))
                    }
                }
                .padding(6)
                .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.height } action: { height in resultsHeight = height }
            }
            // A phone's list starts at its bottom, at the best match.
            .defaultScrollAnchor(isCompactWidth ? .bottom : .top)
            .onChange(of: selectedIndex) { _, newIndex in
                guard items.indices.contains(newIndex) else { return }
                scrollProxy.scrollTo(items[newIndex].id)
            }
            .onChange(of: items.first?.id) { _, firstIdentifier in
                guard isCompactWidth, let firstIdentifier else { return }
                scrollProxy.scrollTo(firstIdentifier)
            }
        }
        // As tall as the results, up to a limit, instead of filling the screen.
        .frame(height: min(max(resultsHeight, 52), maximumResultsHeight))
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

    private func row(_ item: PaletteItem, isSelected: Bool) -> some View {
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
        .background(isSelected ? accent.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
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

    private func moveSelection(by offset: Int) {
        guard !items.isEmpty else { return }
        selectedIndex = (selectedIndex + offset + items.count) % items.count
        hasMovedSelection = true
    }

    /// Runs the selected item, or opens its file elsewhere for ⌘Return and ⌥⌘Return.
    private func runSelected(placement: TabPlacement? = nil) {
        // Return pressed right after typing picks from the results for what was typed.
        if isUpdating { isSubmitPending = placement == nil; return }
        guard items.indices.contains(selectedIndex) else { return }
        let item = items[selectedIndex]
        if item.requiresExplicitChoice && !hasMovedSelection { return }
        if let placement {
            guard let openElsewhere = item.openElsewhere else { return }
            Self.perform({ openElsewhere(placement) }, closing: close)
        } else {
            Self.perform(item.run, closing: close)
        }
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
    @State private var availableHeight: CGFloat?

    private var isCompactWidth: Bool { horizontalSizeClass == .compact }

    var body: some View {
        ZStack(alignment: isCompactWidth ? .bottom : .top) {
            Color.black.opacity(0.2).ignoresSafeArea().onTapGesture(perform: close)
            // On a phone, over the keyboard, where the thumb is: the keyboard raises the bottom of the safe area and the
            // palette rises with it as one surface. On a wider screen, under the navigation bar.
            palette.padding(.horizontal, isCompactWidth ? 10 : 16)
                .padding(.top, isCompactWidth ? 8 : 70).padding(.bottom, isCompactWidth ? 8 : 0)
                .placedBesideDisplayFold(alignment: isCompactWidth ? .bottom : .top)
        }
        // The room above the keyboard, which the safe area is shortened by.
        .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.height } action: { height in availableHeight = height }
        .environment(\.paletteAvailableHeight, availableHeight)
        // A phone's palette grows from the keyboard's edge, with the keyboard; the spring comes from the window's change of palette.
        .transition(isCompactWidth ? .opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)) : .opacity)
    }
}

extension EnvironmentValues {
    /// The height a palette's overlay has above the keyboard, nil outside an overlay or before it is measured.
    @Entry var paletteAvailableHeight: CGFloat? = nil
}

// MARK: Quick switcher

/// Opens any file by a few letters of its name, alias or path, or creates a note, as
/// Obsidian's quick switcher does. Empty, it lists recent files.
struct QuickSwitcher: View {
    @Bindable var workspace: WorkspaceModel
    /// The iPhone's extras (`QuickSwitcherPhone`); nil on the iPad and the Mac.
    var phone: QuickSwitcherPhone?
    let close: () -> Void
    @Environment(\.noteIcons) private var noteIcons
    @State private var query = ""
    /// Whether the Templates core plugin is on and its folder has notes, read when the switcher opens.
    @State var hasTemplates = false
    @State private var matches: [QuickSwitcherMatch] = []
    /// The headings of notes that hold the query's words, listed under the notes on the phone.
    @State var headingMatches: [QuickSwitcherHeadingMatch] = []
    /// The query `matches` were found for.
    @State private var matchedQuery = ""

    var body: some View {
        QuickPalette(prompt: phone == nil ? "Find or create a note…" : QuickSwitcherPhone.prompt, query: $query, items: items,
                     emptyMessage: emptyMessage,
                     isUpdating: !fieldMode.isCommands && matchedQuery != query, otherSideTitle: workspace.otherSideTitleIfOffered, close: close)
            .task {
                // Only the phone's start rows offer New from Template, so only the phone lists the templates folder.
                guard phone != nil else { return }
                hasTemplates = workspace.preferences.isEnabled(.templates) && !workspace.templateFiles().isEmpty
            }
            .task(id: query) {
                guard !fieldMode.isCommands else { return } // Commands are listed at once, with no lookup.
                do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
                let searchedQuery = query
                let noteQuery = SwitcherQuery(searchedQuery).noteQuery
                let foundMatches = try? await workspace.index?.quickSwitcherMatches(for: noteQuery) // A failed lookup lists nothing.
                // The phone lists the headings that hold the words too, so none needs a "#" typed.
                let foundHeadings = await headings(matching: SwitcherQuery(searchedQuery))
                // A lookup cancelled because the query changed found nothing; storing that
                // would flash "No files match." for the old query.
                guard !Task.isCancelled else { return }
                matches = foundMatches ?? []
                headingMatches = foundHeadings
                matchedQuery = searchedQuery
            }
    }

    private var fieldMode: FindFieldMode { FindFieldMode(fieldText: query, acceptsCommands: phone != nil) }

    private var emptyMessage: String {
        if fieldMode.isCommands { return "No commands match." }
        return query.isEmpty ? "Files you open appear here." : "No files match."
    }

    private var items: [PaletteItem] {
        if case .commands(let filter) = fieldMode, let phone {
            return CommandPaletteItems.items(for: phone.commands, matching: filter, recentCommandIdentifiers: phone.recentCommandIdentifiers,
                                             frecency: workspace.commandFrecency, now: .now, didRun: workspace.recordCommandUse)
        }
        let switcher = SwitcherQuery(query)
        if switcher.noteQuery.isEmpty {
            if let phone { return phoneStartItems(phone) }
            return workspace.existingRecentFiles(limit: 20, excluding: Set([workspace.selection].compactMap { path in path })).map { path in
                fileItem(path, title: workspace.preferences.displayName(for: path), highlights: [], alias: nil, switcher: switcher)
            }
        }
        // Recent files rank a little higher, as Obsidian ranks them, and files opened often and lately higher still.
        let recentPaths = Set(workspace.recentFiles.paths.prefix(10))
        let rankedMatches = PaletteRanking.rankedFileMatches(Self.uniqueMatches(matches), path: \.path, tier: \.tier, score: \.score,
                                                             recentPaths: recentPaths, frecency: workspace.fileFrecency, at: .now)
        var ranked = rankedMatches.map { match in
            fileItem(match.path, title: Self.title(of: match, foundFor: matchedQuery), highlights: match.matchedRanges, alias: match.alias, switcher: switcher)
        }
        if phone != nil { ranked += headingItems(switcher: switcher) }
        let typedPath = switcher.noteQuery.hasPrefix("/") ? String(switcher.noteQuery.dropFirst()) : switcher.noteQuery
        let isExistingNote = matches.contains { match in
            guard match.alias == nil else { return false }
            let isNameOnly = switcher.folder == nil && !typedPath.contains("/")
            let existingText = isNameOnly ? VaultIndex.switcherName(match.path) : VaultIndex.switcherPathText(match.path.rawValue)
            return existingText.caseInsensitiveCompare(typedPath) == .orderedSame
        }
        if !isExistingNote { ranked.append(creationItem(for: switcher)) }
        return ranked
    }

    /// The text a match is listed under. It follows the query the match was found for, not
    /// the one being typed, since the match's highlighted ranges are offsets into that text.
    static func title(of match: QuickSwitcherMatch, foundFor matchedQuery: String) -> String {
        if let alias = match.alias { return alias }
        return SwitcherQuery(matchedQuery).noteQuery.contains("/") ? match.path.rawValue : VaultIndex.switcherName(match.path)
    }

    /// The matches without repeats, since each row's identifier must be unique. A note can
    /// list the same alias twice in its properties.
    static func uniqueMatches(_ matches: [QuickSwitcherMatch]) -> [QuickSwitcherMatch] {
        var seenIdentifiers: Set<String> = []
        return matches.filter { match in seenIdentifiers.insert(match.id).inserted }
    }

    /// - Parameter systemImage: The symbol drawn in place of the file's own icon, such as a pin for a pinned note.
    func fileItem(_ path: VaultPath, title: String, highlights: [Range<Int>], alias: String?, switcher: SwitcherQuery,
                  systemImage: String? = nil) -> PaletteItem {
        let folder = path.parent.rawValue
        let subtitle = alias != nil ? workspace.preferences.displayName(for: path) + (folder.isEmpty ? "" : " — " + folder) : (folder.isEmpty ? nil : folder)
        var item = PaletteItem(id: path.rawValue + "|" + (alias ?? ""), title: title, titleHighlights: highlights, subtitle: subtitle,
                               systemImage: systemImage ?? (alias != nil ? "arrow.turn.down.right" : DocumentKind(path: path).systemImage)) { [workspace] in
            // `Note#Heading` goes to the heading, `Note#^block` to the block.
            if let target = switcher.linkTarget(to: path) {
                Task { await workspace.follow(target, from: path, isWiki: true) }
            } else {
                Task { await workspace.open(path) }
            }
        }
        if alias == nil, systemImage == nil { item.noteIcon = noteIcons?.icon(of: path) }
        item.openElsewhere = { [workspace] placement in
            if let target = switcher.linkTarget(to: path) {
                Task { await workspace.follow(target, from: path, isWiki: true, placement: placement) }
            } else {
                Task { await workspace.open(path, placement: placement) }
            }
        }
        return item
    }
}

extension DocumentKind {
    var systemImage: String {
        switch self {
        case .markdown: "doc.text"
        case .pdf: "doc.richtext"
        case .image: "photo"
        case .media: "play.rectangle"
        case .base: "tablecells"
        case .canvas: "rectangle.3.group"
        case .other: "doc"
        }
    }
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
    let close: () -> Void
    @State private var query = ""
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        QuickPalette(prompt: "Type a command…", query: $query, items: items, emptyMessage: "No commands match.", close: close)
    }

    /// The commands as this device lists them: a phone names them in plain words and leaves out what it does not show.
    private var shownCommands: [PaletteCommand] {
        horizontalSizeClass == .compact && SettingsDevice.current == .phone ? WorkspaceCommandList.phoneCommands(commands) : commands
    }

    private var items: [PaletteItem] {
        CommandPaletteItems.items(for: shownCommands, matching: query, recentCommandIdentifiers: $recentCommandIdentifiers,
                                  frecency: frecency, now: .now, didRun: didRunCommand)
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

    private var items: [PaletteItem] {
        let folder = workspace.templateSettings.folder
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        let matched: [(VaultPath, [Range<Int>])] = templates.compactMap { path in
            let name = Self.name(of: path, in: folder)
            if trimmedQuery.isEmpty { return (path, []) }
            return FuzzyMatcher.match(trimmedQuery, in: name).map { match in (path, match.matchedRanges) }
        }
        return matched.map { path, highlights in
            PaletteItem(id: path.rawValue, title: Self.name(of: path, in: folder), titleHighlights: highlights,
                        systemImage: "doc.on.doc") { [workspace, createsNewNote] in
                if createsNewNote { Task { await workspace.createNote(fromTemplate: path) }; return }
                guard let session = workspace.markdownSession else { return }
                Task { await workspace.insertTemplate(path, into: session) }
            }
        }
    }

    /// The template's path inside the Templates folder, without `.md`, as Obsidian lists it.
    private static func name(of path: VaultPath, in folder: String) -> String {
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

extension EnvironmentValues {
    /// Nil where Templates is off.
    @Entry var showTemplatePicker: TemplatePickerAction? = nil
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
