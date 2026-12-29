/**
 * File: GraphViews.swift
 * ----------------------
 * Layer: UI
 * Description: The whole-vault graph, the local graph of a note, and their settings.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.23
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// Obsidian's local graph: the open note and the notes around it, in the right sidebar.
struct LocalGraphPanel: View {
    let session: MarkdownSession
    @Bindable var workspace: WorkspaceModel
    @AppStorage(GraphSettingKey.localDepth) private var depth = GraphSettingDefault.localDepth
    @AppStorage(GraphSettingKey.localFollowsIncomingLinks) private var followsIncomingLinks = GraphSettingDefault.localFollowsIncomingLinks
    @AppStorage(GraphSettingKey.localFollowsOutgoingLinks) private var followsOutgoingLinks = GraphSettingDefault.localFollowsOutgoingLinks
    @AppStorage(GraphSettingKey.localShowsNeighborLinks) private var showsNeighborLinks = GraphSettingDefault.localShowsNeighborLinks
    @AppStorage(GraphSettingKey.localShowsTags) private var showsTags = GraphSettingDefault.localShowsTags
    @AppStorage(GraphSettingKey.localShowsAttachments) private var showsAttachments = GraphSettingDefault.localShowsAttachments
    @AppStorage(GraphSettingKey.localShowsExistingFilesOnly) private var showsExistingFilesOnly = GraphSettingDefault.localShowsExistingFilesOnly
    @State private var neighborhood: (request: LocalGraphRequest, graph: LinkGraph)?
    @State private var vaultGraph: LinkGraph?
    @State private var fitRequest = 0
    @State private var chosenTag: String?
    @State private var groupColoring = GraphGroupColoring()

    private var colorGroupStore: GraphColorGroupStore { workspace.processServices.graphColorGroups }

    /// The open vault's groups, which color the local graph as they color the whole graph.
    private var colorGroups: [GraphColorGroup] {
        workspace.currentVaultIdentifier.map(colorGroupStore.groups(ofVault:)) ?? []
    }

    private var neighborhoodRequest: LocalGraphRequest {
        let filters = GraphFilterOptions(showsTags: showsTags, showsAttachments: showsAttachments, showsExistingFilesOnly: showsExistingFilesOnly)
        let options = LocalGraphOptions(depth: depth, followsIncomingLinks: followsIncomingLinks,
                                        followsOutgoingLinks: followsOutgoingLinks, showsNeighborLinks: showsNeighborLinks)
        return LocalGraphRequest(structure: workspace.vaultStructureKey, center: session.path.rawValue, filters: filters, options: options)
    }

    var body: some View {
        let request = neighborhoodRequest
        // The last answer stays while the next one is worked out, so the canvas keeps its
        // places and zoom instead of showing a spinner at every note or filter change.
        let shown = neighborhood.flatMap { answer in answer.request.canStandIn(for: request) ? answer : nil }
        let localGraph = shown?.graph
        VStack(spacing: 0) {
            header
            Divider()
            if let shown, let localGraph {
                if localGraph.nodes.count <= 1 {
                    ContentUnavailableView("No Links", systemImage: "point.3.connected.trianglepath.dotted",
                                           description: Text(workspace.indexScan.isIndexUsable
                                               ? "This note has no links yet, in either direction." : "Still reading the vault."))
                } else {
                    GraphCanvas(graph: localGraph, subject: shown.request.subject, highlightedIdentifier: shown.request.center,
                                alwaysShowsLabels: localGraph.nodes.count <= 60,
                                open: { node in Task { await workspace.open(node, from: session.path) } }, fitRequest: fitRequest, chosenTag: $chosenTag,
                                groupColoring: groupColoring)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: workspace.currentVaultIdentifier) {
            if let vaultIdentifier = workspace.currentVaultIdentifier { colorGroupStore.loadGroups(ofVault: vaultIdentifier) }
        }
        .task(id: request) {
            guard neighborhood?.request != request else { return }
            guard let graph = await workspace.vaultGraph(), !Task.isCancelled else { return }
            let answer = await request.neighborhood(in: graph)
            guard !Task.isCancelled, request == neighborhoodRequest else { return }
            if neighborhood?.request.structure != request.structure {
                vaultGraph = graph
                recolor()
            }
            neighborhood = (request, answer)
        }
        .onChange(of: colorGroups) { recolor() }
    }

    /// The depth, Show All, the way to the whole graph and the filters, over the graph.
    private var header: some View {
        HStack {
            Stepper("Depth \(depth)", value: $depth, in: 1...5).fixedSize()
            Spacer()
            Button("Show All", systemImage: "arrow.up.left.and.arrow.down.right") { fitRequest += 1 }
                .labelStyle(.iconOnly)
            Button("Show in Graph View", systemImage: "point.3.connected.trianglepath.dotted") { workspace.showGraph(centeredOn: session.path) }
                .labelStyle(.iconOnly)
                .help("Show in Graph View")
            Menu("Filters", systemImage: "line.3.horizontal.decrease.circle") {
                Toggle("Incoming Links", isOn: $followsIncomingLinks)
                Toggle("Outgoing Links", isOn: $followsOutgoingLinks)
                Toggle("Neighbor Links", isOn: $showsNeighborLinks)
                Divider()
                Toggle("Tags", isOn: $showsTags)
                Toggle("Attachments", isOn: $showsAttachments)
                Toggle("Existing Files Only", isOn: $showsExistingFilesOnly)
            }
            .labelStyle(.iconOnly)
        }
        .font(.callout)
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    /// Colors the files as the vault's groups match them, over the whole vault's graph.
    private func recolor() {
        groupColoring = vaultGraph.map { graph in GraphGroupColoring(groups: colorGroups, vaultGraph: graph) } ?? GraphGroupColoring()
    }
}

/// Obsidian's graph view of the whole vault, in a tab of its own: it stays open, beside a
/// note in a split if the person likes, while notes are opened from it.
struct VaultGraphView: View {
    @Bindable var workspace: WorkspaceModel
    /// The graph's tab, which notes opened from the graph leave in place.
    let tabID: UUID
    /// The tab's document, which keeps the filter while other tabs are in front, and
    /// carries a request to center on a note.
    @Bindable var document: TabDocument
    @AppStorage(GraphSettingKey.showsTags) private var showsTags = GraphSettingDefault.showsTags
    @AppStorage(GraphSettingKey.showsAttachments) private var showsAttachments = GraphSettingDefault.showsAttachments
    @AppStorage(GraphSettingKey.showsExistingFilesOnly) private var showsExistingFilesOnly = GraphSettingDefault.showsExistingFilesOnly
    @AppStorage(GraphSettingKey.showsOrphans) private var showsOrphans = GraphSettingDefault.showsOrphans
    @AppStorage(GraphSettingKey.showsArrows) private var showsArrows = GraphSettingDefault.showsArrows
    @AppStorage(GraphSettingKey.nodeSize) private var nodeSizeMultiplier = GraphDisplayOptions().nodeSizeMultiplier
    @AppStorage(GraphSettingKey.linkThickness) private var linkThicknessMultiplier = GraphDisplayOptions().linkThicknessMultiplier
    @AppStorage(GraphSettingKey.nameScale) private var nameScale = GraphDisplayOptions().nameScale
    @AppStorage(GraphSettingKey.linkDistance) private var linkDistance = GraphLayout.Forces().linkDistance
    @AppStorage(GraphSettingKey.repelStrength) private var repelStrength = GraphLayout.Forces().repelStrength
    @AppStorage(GraphSettingKey.centerStrength) private var centerStrength = GraphLayout.Forces().centerStrength
    @State private var vaultGraph: LinkGraph?
    @State private var shownGraph: LinkGraph?
    /// What the corner says the shown graph holds, counted with it.
    @State private var shownGraphSummary = ""
    /// The vault and the filters the shown graph was made with.
    @State private var shownSubject = GraphCanvasSubject()
    @State private var showsSettings = false
    @State private var fitRequest = 0
    @State private var groupColoring = GraphGroupColoring()

    private var filters: GraphFilterOptions {
        GraphFilterOptions(searchText: document.graphFilterText, showsTags: showsTags, showsAttachments: showsAttachments,
                           showsExistingFilesOnly: showsExistingFilesOnly, showsOrphans: showsOrphans)
    }

    private var colorGroupStore: GraphColorGroupStore { workspace.processServices.graphColorGroups }

    /// The open vault's groups, in the order they win in.
    private var colorGroups: [GraphColorGroup] {
        workspace.currentVaultIdentifier.map(colorGroupStore.groups(ofVault:)) ?? []
    }

    private var forces: GraphLayout.Forces {
        GraphLayout.Forces(linkDistance: linkDistance, repelStrength: repelStrength, centerStrength: centerStrength)
    }

    private var display: GraphDisplayOptions {
        GraphDisplayOptions(nodeSizeMultiplier: nodeSizeMultiplier, linkThicknessMultiplier: linkThicknessMultiplier, nameScale: nameScale)
    }

    var body: some View {
        Group {
            if let shownGraph {
                if shownGraph.nodes.isEmpty {
                    let filterText = document.graphFilterText
                    ContentUnavailableView(filterText.isEmpty ? "No Notes" : "No Matches", systemImage: "point.3.connected.trianglepath.dotted",
                                           description: Text(filterText.isEmpty ? "The graph shows notes once the vault is read." : "No file matches “\(filterText)”."))
                } else {
                    // The file opened last keeps its highlight, so the graph shows where the person is.
                    GraphCanvas(graph: shownGraph, subject: shownSubject, highlightedIdentifier: workspace.recentFiles.paths.first?.rawValue, forces: forces,
                                showsArrows: showsArrows, alwaysShowsLabels: shownGraph.nodes.count <= 40,
                                previousPositions: workspace.wholeVaultReadings.graphPositions,
                                open: { node in Task { await workspace.open(node, fromGraphTab: tabID) } },
                                keepPositions: { positions in workspace.wholeVaultReadings.rememberGraphPositions(positions) },
                                fitRequest: fitRequest, centerRequest: document.graphCenterRequest, chosenTag: $document.graphChosenTag,
                                groupColoring: groupColoring, display: display, keptPlace: $document.graphPlace)
                    .overlay(alignment: .bottomLeading) {
                        Text(shownGraphSummary)
                            .font(.caption).foregroundStyle(.secondary)
                            .padding(8).background(.thinMaterial, in: Capsule()).padding(12)
                    }
                }
            } else {
                ProgressView("Reading links…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) { controls }
        .task(id: workspace.currentVaultIdentifier) {
            if let vaultIdentifier = workspace.currentVaultIdentifier { colorGroupStore.loadGroups(ofVault: vaultIdentifier) }
        }
        .task(id: workspace.vaultStructureKey) {
            let readGraph = await workspace.vaultGraph()
            // Stopped because the files changed again: the graph shown stays until the next read, which has begun, ends.
            guard !Task.isCancelled else { return }
            vaultGraph = readGraph
            await showFilteredGraph()
            recolor()
        }
        .task(id: filters) { await showFilteredGraph() }
        .onChange(of: colorGroups) { recolor() }
    }

    /// Filters the vault's graph and counts what it shows away from the main thread, which a
    /// vault of 100,000 notes held for a tenth of a second at each keystroke of the filter.
    private func showFilteredGraph() async {
        // Without the vault's graph (another vault, none read yet) nothing is shown.
        guard let vaultGraph else { shownGraph = nil; return }
        let filters = filters
        let (filtered, summary) = await Task.detached(priority: .userInitiated) { () -> (LinkGraph, String) in
            let filtered = vaultGraph.filtered(by: filters)
            return (filtered, filtered.counts.summary)
        }.value
        // A newer filter or graph replaced this one while it was made.
        guard !Task.isCancelled, filters == self.filters, vaultGraph == self.vaultGraph else { return }
        shownGraph = filtered
        shownGraphSummary = summary
        shownSubject = GraphCanvasSubject(vaultIdentifier: workspace.currentVaultIdentifier, filters: filters)
    }

    /// Colors the files as the vault's groups match them, over the whole vault's graph.
    private func recolor() {
        groupColoring = vaultGraph.map { graph in GraphGroupColoring(groups: colorGroups, vaultGraph: graph) } ?? GraphGroupColoring()
    }

    /// The filter by path, Show All and the settings, over the top of the graph: in a tab the
    /// graph has no bar of its own.
    private var controls: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Filter by path or tag:", text: $document.graphFilterText)
                    .textFieldStyle(.plain)
                    .help("Words of the path, file: for the file name, path:, tag:#name, - before a word to leave it out, OR between alternatives")
                    #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                if !document.graphFilterText.isEmpty {
                    Button("Clear Filter", systemImage: "xmark.circle.fill") { document.graphFilterText = "" }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .frame(maxWidth: 280)
            .background(.regularMaterial, in: Capsule())
            Spacer(minLength: 0)
            // Tags on and off without opening the settings; the same setting as theirs.
            Toggle("Tags", systemImage: "number", isOn: $showsTags)
                .toggleStyle(.button)
                .help(showsTags ? "Hide Tags" : "Show Tags")
                .accessibilityShowsLargeContentViewer()
            Button("Show All", systemImage: "arrow.up.left.and.arrow.down.right") { fitRequest += 1 }
                .accessibilityShowsLargeContentViewer()
            Button("Graph Settings", systemImage: "slider.horizontal.3") { showsSettings = true }
                .accessibilityShowsLargeContentViewer()
                .popover(isPresented: $showsSettings) { settings.modifier(GraphSettingsPhoneSheet(isEnabled: SettingsDevice.current == .phone)) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        // On a phone a bar, kept to the largest standard text size as the bottom bar is: at the accessibility sizes the
        // three buttons left the filter field "Fi…" (checked 2026-12-02). A long press on a button shows it larger.
        .dynamicTypeSize(SettingsDevice.current == .phone ? ...DynamicTypeSize.xxxLarge : ...DynamicTypeSize.accessibility5)
        .padding(12)
    }

    /// Obsidian's Filters, Groups, Display and Forces panels.
    private var settings: some View {
        Form {
            Section("Filters") {
                Toggle("Tags", isOn: $showsTags)
                Toggle("Attachments", isOn: $showsAttachments)
                Toggle("Existing Files Only", isOn: $showsExistingFilesOnly)
                Toggle("Orphans", isOn: $showsOrphans)
            }
            if let vaultIdentifier = workspace.currentVaultIdentifier {
                GraphColorGroupsSection(groups: colorGroups, addGroup: { colorGroupStore.addGroup(toVault: vaultIdentifier) },
                                        update: { group in colorGroupStore.update(group, inVault: vaultIdentifier) },
                                        removeGroup: { identifier in colorGroupStore.removeGroup(identifiedBy: identifier, fromVault: vaultIdentifier) })
            }
            displaySettings
            forceSettings
        }
        .frame(idealWidth: 380, idealHeight: 760)
        .sheetMinimumSize(width: 360, height: 640)
    }

    private var displaySettings: some View {
        Section {
            Toggle("Arrows", isOn: $showsArrows)
            LabeledContent("Names From Zoom") { Slider(value: $nameScale, in: GraphDisplayOptions.nameScales) }
            LabeledContent("Node Size") { Slider(value: $nodeSizeMultiplier, in: GraphDisplayOptions.nodeSizeMultipliers) }
            LabeledContent("Link Thickness") { Slider(value: $linkThicknessMultiplier, in: GraphDisplayOptions.linkThicknessMultipliers) }
            Button("Restore Defaults") {
                let defaults = GraphDisplayOptions()
                nameScale = defaults.nameScale
                nodeSizeMultiplier = defaults.nodeSizeMultiplier
                linkThicknessMultiplier = defaults.linkThicknessMultiplier
            }
        } header: {
            Text("Display")
        } footer: {
            Group {
                Text("Names show from this zoom, tags' from half of it: further right, closer in. Obsidian calls it the text fade threshold.")
            }
            .explanatoryFooterText()
        }
    }

    private var forceSettings: some View {
        Section("Forces") {
            LabeledContent("Center Force") { Slider(value: $centerStrength, in: 0...0.2) }
            LabeledContent("Repel Force") { Slider(value: $repelStrength, in: 20...400) }
            LabeledContent("Link Distance") { Slider(value: $linkDistance, in: 20...200) }
            Button("Restore Defaults") {
                let defaults = GraphLayout.Forces()
                linkDistance = defaults.linkDistance; repelStrength = defaults.repelStrength; centerStrength = defaults.centerStrength
            }
        }
    }
}

extension LinkGraph.Counts {
    /// What the graph's corner says it shows, "4,700 notes · 699 tags · 1,690 links";
    /// attachments, tags and link targets without a file only when there are some.
    var summary: String {
        var parts = [Self.counted(notes, one: "note", many: "notes")]
        if attachments > 0 { parts.append(Self.counted(attachments, one: "attachment", many: "attachments")) }
        if tags > 0 { parts.append(Self.counted(tags, one: "tag", many: "tags")) }
        if unresolved > 0 { parts.append(Self.counted(unresolved, one: "unresolved", many: "unresolved")) }
        parts.append(Self.counted(links, one: "link", many: "links"))
        return parts.joined(separator: " · ")
    }

    private static func counted(_ count: Int, one: String, many: String) -> String {
        count == 1 ? "1 " + one : count.formatted() + " " + many
    }
}
