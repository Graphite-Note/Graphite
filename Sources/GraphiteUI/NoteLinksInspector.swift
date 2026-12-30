/**
 * File: NoteLinksInspector.swift
 * ------------------------------
 * Layer: UI
 * Description: The right sidebar of a note: outline, backlinks, outgoing links, tags, footnotes and the local graph
 *              and map.
 *
 * Authors: felixchvl, Bahey Shalash
 * Version: 0.22
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// Obsidian's right sidebar: outline, backlinks, outgoing links, tags.
struct NoteLinksInspector: View {
    let session: MarkdownSession
    @Bindable var workspace: WorkspaceModel
    /// False while the sidebar is closed. SwiftUI keeps a closed sidebar's views, which then keep what they show and read
    /// nothing: otherwise every letter typed read the whole note again for a panel nobody sees.
    var isShown = true
    @State private var outgoing: [OutgoingLink] = []
    @State private var linkedMentions: [MentionGroup] = []
    /// How many notes link here, those past the limit of `linkedMentions` included.
    @State private var linkingNoteCount = 0
    @State private var unlinkedMentions: [MentionGroup] = []
    /// Whether there are more notes that mention this one than are listed.
    @State private var unlinkedMentionsAreCut = false
    /// The notes whose linked and unlinked mentions the lists hold: until they are found the panel does not say there are
    /// none, which it did for a quarter of a second at every note.
    @State private var linkedMentionsReadPath: VaultPath?
    @State private var unlinkedMentionsReadPath: VaultPath?
    @State private var tags: [String] = []
    @State private var footnotes: [(note: Footnotes.Note, location: Int)] = []
    @Environment(\.accent) private var accent
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.closesLinksPanelBesideNote) private var closesPanelBesideNote
    @State private var outline: [OutlineHeading] = []
    /// The note whose outline, links, tags and footnotes are read: until they are, the panels say nothing rather than
    /// "No headings", which showed for a moment at every note opened.
    @State private var notePartsReadPath: VaultPath?

    struct OutlineHeading: Identifiable, Sendable {
        let id: Int
        let level: Int
        let text: String
        /// The heading without its Markdown: its words, and its formulas, which the outline draws.
        let shownParts: [HeadingShownText.Part]
        let anchor: String
        /// Which of the headings with `anchor` this is, from zero, for notes where several headings read the same.
        let occurrence: Int
        /// The heading's words as VoiceOver reads them, a formula as its source.
        var shownText: String { HeadingShownText.text(of: shownParts) }
    }

    /// Reads the note's links, tags, footnotes and outline away from the main thread (a long note's outline took 25 to
    /// 38 ms of it at every switch), a moment after typing pauses, and a note just opened at once: at a switch the wait
    /// left the panel empty for a quarter of a second.
    private func readNoteParts() async {
        do {
            if Self.waitsForTyping(readPath: notePartsReadPath, shownPath: session.path) { try await Task.sleep(for: .milliseconds(250)) }
            let path = session.path
            let parts = try await Self.readParts(of: session.text)
            // A detached task goes on after this one is cancelled, and its result is for the note it was started on.
            guard !Task.isCancelled, session.path == path else { return }
            outgoing = parts.outgoing; tags = parts.tags
            footnotes = parts.footnotes
            outline = parts.outline
            notePartsReadPath = path
        } catch is CancellationError {
        } catch { workspace.errorMessage.report(error) }
    }

    /// Whether a read waits for typing to pause: only when the parts shown are the shown note's, whose text is typed.
    nonisolated static func waitsForTyping(readPath: VaultPath?, shownPath: VaultPath) -> Bool { readPath == shownPath }

    /// What the sidebar lists of a note, all read from its text.
    struct NoteParts: Sendable {
        let outgoing: [OutgoingLink]
        let tags: [String]
        let footnotes: [(note: Footnotes.Note, location: Int)]
        let outline: [OutlineHeading]
    }

    /// The note's parts, read by `reading` in a detached task, so never on the main thread even when asked from the main
    /// actor, as the view's task asks; tests pass a `reading` that records where it ran.
    nonisolated static func readParts(of text: String,
                                      reading: @escaping @Sendable (String) throws -> NoteParts = { text in try parts(of: text) }) async throws -> NoteParts {
        try await Task.detached { try reading(text) }.value
    }

    /// The note's parts, read where this is called.
    nonisolated static func parts(of text: String) throws -> NoteParts {
        let semantics = try MarkdownSemantics.parse(text)
        let properties = semantics.frontmatter.flatMap(BaseFrontmatter.entries(fromYAML:)) ?? []
        return NoteParts(outgoing: outgoingLinks(in: semantics.links, properties: properties), tags: semantics.tags,
                         footnotes: Footnotes.listed(in: text), outline: outlineHeadings(in: semantics.body))
    }

    enum InspectorPanel: String, CaseIterable, Identifiable {
        case outline, backlinks, outgoingLinks, tags, footnotes, graph, map
        var id: String { rawValue }
        var plugin: CorePlugin {
            switch self {
            case .outline: .outline
            case .backlinks: .backlinks
            case .outgoingLinks: .outgoingLinks
            case .tags: .tags
            case .footnotes: .footnotes
            case .graph: .graph
            case .map: .map
            }
        }
    }

    /// The window's own panel, which commands set to open one.
    private var selectedPanel: InspectorPanel { workspace.sidePanels.inspectorPanel }
    private var showsUnlinkedMentions: Bool { workspace.sidePanels.showsUnlinkedMentions }

    private var availablePanels: [InspectorPanel] { InspectorPanel.allCases.filter { panel in workspace.preferences.isEnabled(panel.plugin) } }

    /// The folded headings of the note shown.
    private var foldedOutlineHeadings: Binding<Set<OutlineHeadingKey>> {
        Binding(get: {
            let folded = workspace.sidePanels.foldedOutline
            return folded?.path == session.path ? folded?.headings ?? [] : []
        }, set: { headings in workspace.sidePanels.foldedOutline = WindowSidePanels.FoldedOutline(path: session.path, headings: headings) })
    }

    /// The iPhone's sheet: half height, labelled tabs, snippets drawn as text, and a jump that closes the sheet first.
    private var isPhone: Bool { SettingsDevice.current == .phone }

    /// Runs a jump into the note, or to another one; on a phone the sheet closes first, so the jump is seen, not hidden
    /// behind it. The panel beside the note hides nothing and stays.
    private func jump(_ action: @escaping () -> Void) {
        if isPhone && closesPanelBesideNote == nil { dismiss() }
        action()
    }

    private func close() {
        if let closesPanelBesideNote { closesPanelBesideNote() } else { dismiss() }
    }

    var body: some View {
        VStack(spacing: 0) {
            if availablePanels.isEmpty {
                ContentUnavailableView("No Panels", systemImage: "sidebar.right",
                                       description: Text("Turn on Outline, Backlinks, Outgoing Links, or Tags View in \(SettingsDevice.corePluginsPath)."))
            } else if isPhone {
                NoteLinksInspectorPhoneTabs(panels: availablePanels, selection: Bindable(workspace.sidePanels).inspectorPanel, done: close,
                                            isBesideNote: closesPanelBesideNote != nil)
                panelBody
            } else if DocumentToolbarLayout.Toolbar.current == .mac {
                // The sidebar's row of icons: seven segments ran past the inspector's edge (2026-12-12).
                SidebarNavigatorBar(tabs: availablePanels.map { panel in
                    SidebarNavigatorTab(choice: panel, title: panel.tabTitle, systemImage: panel.plugin.systemImage)
                }, selection: Bindable(workspace.sidePanels).inspectorPanel, accessibilityName: "Inspector")
                panelBody
            } else {
                HStack(spacing: 10) {
                    Picker("Panel", selection: Bindable(workspace.sidePanels).inspectorPanel) {
                        ForEach(availablePanels) { panel in
                            Image(systemName: panel.plugin.systemImage).help(panel.tabTitle).tag(panel).accessibilityLabel(panel.tabTitle)
                        }
                    }
                    // The Mac otherwise writes the picker's own name, "Panel", before it.
                    .pickerStyle(.segmented).labelsHidden()
                    // On a phone this is a sheet, and the graph tab pans under a drag, so a swipe down
                    // does not close it: the way out is a button, in the picker's row.
                    if horizontalSizeClass == .compact { Button("Done") { dismiss() } }
                }
                .padding(10)
                panelBody
            }
        }
        .modifier(NoteLinksInspectorPhoneDetents(isEnabled: isPhone && closesPanelBesideNote == nil))
        .onAppear { selectAvailablePanel() }
        // Settings can turn off the shown panel's plugin while the sidebar stays open.
        .onChange(of: availablePanels) { selectAvailablePanel() }
        // The text is read behind the panel, not here: each letter typed laid out the panel and its list again.
        .background { NoteTextFollower(session: session, isFollowing: isShown) { await readNoteParts() } }
        // Opened again: what changed in the note meanwhile shows at once, without the wait for a pause in typing.
        .onChange(of: isShown) { notePartsReadPath = nil }
        // Mentions are in other notes: they change when the index takes in new contents of
        // another note, or this note's name or aliases change, not as this note is typed.
        .task(id: isShown ? "\(selectedPanel)-\(workspace.indexChangeLog.newestVersionAffectingBacklinks(of: session.path))-\(session.path.rawValue)" : nil) {
            guard isShown, selectedPanel == .backlinks else { return }
            await loadLinkedMentions()
            if showsUnlinkedMentions { await loadUnlinkedMentions() }
        }
        .onChange(of: showsUnlinkedMentions) { _, showsMentions in
            if showsMentions { Task { await loadUnlinkedMentions() } }
        }
        // Another note's outline, links and mentions are not shown under this one while
        // its own are read. The same note under another name keeps what was read of it.
        .onChange(of: PanelNote(session: ObjectIdentifier(session), path: session.path)) { earlier, shown in
            if shown.isRenamed(from: earlier) {
                keepNoteParts(of: earlier.path, under: shown.path)
            } else if shown.path != earlier.path {
                outline = []; outgoing = []; tags = []; footnotes = []
                linkedMentions = []; linkingNoteCount = 0; unlinkedMentions = []; unlinkedMentionsAreCut = false
            }
        }
    }

    /// A renamed or moved note: its text is the same, so the panels stay as they are. Taken for another note, the outline
    /// was gone for the frames it took to read it again (film audit, F6).
    private func keepNoteParts(of earlierPath: VaultPath, under path: VaultPath) {
        if notePartsReadPath == earlierPath { notePartsReadPath = path }
        if linkedMentionsReadPath == earlierPath { linkedMentionsReadPath = path }
        if unlinkedMentionsReadPath == earlierPath { unlinkedMentionsReadPath = path }
        if let folded = workspace.sidePanels.foldedOutline, folded.path == earlierPath {
            workspace.sidePanels.foldedOutline = WindowSidePanels.FoldedOutline(path: path, headings: folded.headings)
        }
    }

    @ViewBuilder private var panelBody: some View {
        if selectedPanel == .graph {
            LocalGraphPanel(session: session, workspace: workspace)
        } else if selectedPanel == .map {
            LocalMapPanel(session: session, workspace: workspace)
        } else {
            List {
                panelContent
                    #if os(macOS)
                    // No lines between rows, as the Mac's sidebars and Obsidian's outline: the inset list parted every heading.
                    .listRowSeparator(.hidden)
                    #else
                    // Beside the note the system gives the cards no margin on the note's side. The window's side keeps the
                    // system's, which clears the bars at the edge of an iPhone Duo: a margin of the app's put rows under them.
                    .listSectionMargins(.leading, closesPanelBesideNote == nil ? nil : 12)
                    #endif
            }
        }
    }

    private func selectAvailablePanel() {
        if !availablePanels.contains(selectedPanel), let firstPanel = availablePanels.first { workspace.sidePanels.inspectorPanel = firstPanel }
    }

    /// The mentions found are shown only while the note they were found for is: another
    /// note opened during a slow search kept the old note's list, and Link on one of its
    /// lines wrote a link to the wrong note.
    private func loadLinkedMentions() async {
        let path = session.path
        let names = await WorkspaceModel.mentionNames(of: path, text: session.text)
        guard !Task.isCancelled else { return }
        let result = await workspace.linkedMentions(of: path, names: names)
        guard !Task.isCancelled, session.path == path else { return }
        linkedMentions = result.groups
        linkingNoteCount = result.linkingNoteCount
        linkedMentionsReadPath = path
    }

    private func loadUnlinkedMentions() async {
        let path = session.path
        let names = await WorkspaceModel.mentionNames(of: path, text: session.text)
        let result = await workspace.unlinkedMentions(of: path, names: names)
        guard !Task.isCancelled, session.path == path else { return }
        unlinkedMentions = result.groups
        unlinkedMentionsAreCut = result.isCut
        unlinkedMentionsReadPath = path
    }

    private func linkMention(_ match: SearchMatch, in source: VaultPath) {
        Task {
            // A mention that was not linked stays listed; the alert says why.
            guard await workspace.linkMention(match, in: source, to: session.path) else { return }
            // The linked note leaves this list, and its link joins the linked mentions.
            unlinkedMentions = unlinkedMentions.compactMap { group in
                guard group.path == source else { return group }
                let remaining = group.matches.filter { remainingMatch in remainingMatch != match }
                return remaining.isEmpty ? nil : MentionGroup(path: group.path, matches: remaining)
            }
        }
    }

    /// A note that mentions this one, with its lines; each line opens the note there.
    @ViewBuilder private func mentionGroup(_ group: MentionGroup, linksMentions: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { jump { Task { await workspace.open(group.path) } } } label: {
                HStack {
                    Text(workspace.preferences.displayName(for: group.path)).interfaceFont(.body).lineLimitForTextSize(1).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    if group.matches.count > 1 {
                        Text(group.matches.count.formatted()).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            .contextMenu { FileOpenMenuItems(actions: workspace.listedFileMenuActions(for: group.path)) }
            ForEach(group.matches, id: \.self) { match in
                HStack(alignment: .top, spacing: 6) {
                    Button { jump { Task { await workspace.open(group.path, at: match) } } } label: {
                        // Read as text on every platform, as the sidebar's search results (2026-12-12).
                        Text(match.readableExcerpt().highlightedExcerpt(accent: accent))
                            .interfaceFont(.caption).foregroundStyle(Color.secondary).lineLimitForTextSize(4)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .matchingLineBackground()
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityHint("Opens the note at this line")
                    if linksMentions {
                        Button("Link") { linkMention(match, in: group.path) }
                            .font(.caption)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityHint("Turns these words into a link to this note")
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// A link of the note: a web address opens in the browser, as it names no file of the vault; a note's opens it.
    @ViewBuilder private func outgoingLinkRow(_ link: OutgoingLink) -> some View {
        if let location = link.externalLocation {
            Link(link.target, destination: location)
                .contextMenu { Button("Copy Link", systemImage: "doc.on.doc") { Pasteboard.copy(location.absoluteString) } }
        } else {
            Button { jump { Task { await workspace.follow(link.followedTarget, from: session.path, isWiki: link.isWiki) } } } label: {
                Text(link.target).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .listRowButton()
                .contextMenu { workspace.noteLinkMenuItems(target: link.followedTarget, isWiki: link.isWiki, source: session.path) }
        }
    }

    private var notePartsAreRead: Bool { notePartsReadPath == session.path }

    /// What stands in the place of mentions there are none of, or none found yet.
    @ViewBuilder private func mentionsStandIn(_ standIn: MentionsStandIn?, none: String) -> some View {
        switch standIn {
        case .searching: ProgressView().frame(maxWidth: .infinity).appearsAfterDelay()
        case .noMentions: Text(none).foregroundStyle(.secondary)
        case nil: EmptyView()
        }
    }

    @ViewBuilder private var panelContent: some View {
        switch selectedPanel {
        case .outline:
            NoteOutlineSection(outline: outline, notePartsAreRead: notePartsAreRead, collapsed: foldedOutlineHeadings,
                               jumpToHeading: { heading in
                                   jump { workspace.headingScrollRequest = HeadingScrollRequest(anchor: heading.anchor, occurrence: heading.occurrence) }
                               }, headingMenu: { heading in headingBookmarkButton(heading) })
        case .backlinks:
            Section("Linked Mentions") {
                mentionsStandIn(MentionsStandIn(isEmpty: linkedMentions.isEmpty, readPath: linkedMentionsReadPath, shownPath: session.path),
                                none: "No other notes link here")
                ForEach(linkedMentions) { group in mentionGroup(group, linksMentions: false) }
                if linkingNoteCount > linkedMentions.count {
                    Text("Showing \(linkedMentions.count.formatted()) of the \(linkingNoteCount.formatted()) notes that link here.")
                        .foregroundStyle(.secondary).interfaceFont(.caption)
                }
            }
            Section {
                DisclosureGroup(isExpanded: Bindable(workspace.sidePanels).showsUnlinkedMentions) {
                    mentionsStandIn(MentionsStandIn(isEmpty: unlinkedMentions.isEmpty, readPath: unlinkedMentionsReadPath, shownPath: session.path),
                                    none: "No other notes name this one without linking it")
                    ForEach(unlinkedMentions) { group in mentionGroup(group, linksMentions: true) }
                    if unlinkedMentionsAreCut {
                        Text("Showing the first \(unlinkedMentions.count.formatted()) notes. More notes mention this one.")
                            .foregroundStyle(.secondary).interfaceFont(.caption)
                    }
                } label: {
                    Text("Unlinked Mentions")
                }
            } footer: {
                if showsUnlinkedMentions {
                    Text("Places where this note's name or an alias is written as text. Link turns the words into a link to this note.").explanatoryFooterText()
                }
            }
        case .outgoingLinks:
            Section("Outgoing Links") {
                if outgoing.isEmpty && notePartsAreRead { Text("This note has no links").foregroundStyle(.secondary) }
                ForEach(outgoing, id: \.self) { link in outgoingLinkRow(link).rowHoverHighlight() }
            }
        case .footnotes:
            Section("Footnotes") {
                if footnotes.isEmpty && notePartsAreRead { Text("No footnotes").foregroundStyle(.secondary) }
                ForEach(footnotes, id: \.note.number) { entry in
                    Button {
                        // Shows the footnote's reference in the note, marked.
                        jump { workspace.headingScrollRequest = HeadingScrollRequest(anchor: "", textRange: NSRange(location: entry.location, length: 0)) }
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(entry.note.number)").font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(accent)
                            // Emphasis, code and links read as in the note; blocks are not expected in a footnote.
                            Text((try? AttributedString(markdown: entry.note.text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(entry.note.text))
                                .font(.callout).foregroundStyle(Color.primary).lineLimit(4).multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).rowHoverHighlight()
                }
            }
        case .tags:
            Section("Tags") {
                if tags.isEmpty && notePartsAreRead { Text("No tags").foregroundStyle(.secondary) }
                ForEach(tags, id: \.self) { tag in
                    // The results are in the sidebar, which this tap brings forward; on a phone the sheet gives way to it.
                    InspectorPlainRow(action: { workspace.searchForTagAndShowResults(tag); if horizontalSizeClass == .compact { dismiss() } }) {
                        Text("#" + tag).foregroundStyle(accent)
                    }
                    .contextMenu {
                        TagMenuItems(tag: tag, search: { workspace.searchForTagAndShowResults(tag) },
                                     addToSearch: { workspace.addTagToSearch(tag); workspace.searchResultsRevealRequest += 1 },
                                     showInGraph: workspace.preferences.isEnabled(.graph) ? { workspace.showGraph(filteredBy: "tag:#" + tag) } : nil)
                    }
                }
            }
        case .graph, .map:
            // Drawn in place of the list; see `body`.
            EmptyView()
        }
    }
}

/// The note a side panel shows: the session that holds it, which a rename keeps, and the path it has now.
struct PanelNote: Equatable {
    let session: ObjectIdentifier
    let path: VaultPath

    func isRenamed(from earlier: PanelNote) -> Bool { session == earlier.session && path != earlier.path }
}
