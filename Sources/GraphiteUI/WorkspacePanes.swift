/**
 * File: WorkspacePanes.swift
 * --------------------------
 * Layer: UI
 * Description: The documents area: one group of tabs or two, side by side or one above the other, with a divider
 *              that can be dragged or held on a display's fold, each side's tab bar, and the document of its active tab.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.55
 * Date: 03/12/2026
 */

import SwiftUI
import UniformTypeIdentifiers
import GraphiteCore
import GraphiteApple

/// The documents area: one group of tabs, or two with a divider that can be dragged, side by
/// side as after Obsidian's "Split right" or one above the other as after its "Split down".
/// In a narrow window only the focused side is shown.
struct WorkspacePanes: View {
    @Bindable var workspace: WorkspaceModel
    @Binding var showsLinksInspector: Bool
    let create: (CreationRequest) -> Void
    let showQuickSwitcher: () -> Void
    /// False while something covers the panes, such as the quick switcher, so a touch on
    /// it does not focus the side beneath.
    var acceptsFocusTouches = true
    var showsTabBar = true
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.isSidebarBesideDocuments) private var isSidebarBesideDocuments
    /// The divider drag in progress, whose split the layout takes when it ends.
    @State private var dividerDrag = SplitDividerDrag()
    /// Where each side is in the window, to focus the side a touch lands on.
    @State private var groupFrames: [UUID: CGRect] = [:]
    /// The documents area's width, which decides where documents put Write, Undo and Redo:
    /// the window's toolbar spans this area, whichever side is focused.
    @State private var detailWidth: CGFloat?

    private var showsBothGroups: Bool { workspace.layout.isSplit && horizontalSizeClass != .compact }

    private var foldsFindAndPagesFromToolbar: Bool {
        DocumentToolbarLayout.foldsFindAndPages(detailWidth: detailWidth, horizontalSizeClass: horizontalSizeClass, sidebarIsBeside: isSidebarBesideDocuments)
    }

    var body: some View {
        panes
            .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in detailWidth = width }
            .environment(\.usesDocumentControlRow, DocumentToolbarLayout.usesControlRow(detailWidth: detailWidth, horizontalSizeClass: horizontalSizeClass,
                                                                                        verticalSizeClass: verticalSizeClass))
            .environment(\.sharesWindowWithOtherSide, showsBothGroups)
            .environment(\.foldsSecondaryToolbarActions, DocumentToolbarLayout.foldsSecondaryActions(detailWidth: detailWidth, horizontalSizeClass: horizontalSizeClass))
            .environment(\.foldsFindAndPagesFromToolbar, foldsFindAndPagesFromToolbar)
            #if canImport(UIKit)
            // A touch anywhere on a side focuses it, so the toolbar and new files follow. The
            // touch is only observed: a SwiftUI gesture over the editor would compete with
            // its own taps, and the cursor would land in the wrong place.
            .background {
                if showsBothGroups && acceptsFocusTouches {
                    WindowTouchObserver { windowPoint in
                        guard let groupID = groupFrames.first(where: { _, frame in frame.contains(windowPoint) })?.key else { return }
                        workspace.focusGroup(groupID)
                    }
                }
            }
            #endif
    }

    @ViewBuilder private var panes: some View {
        if showsBothGroups {
            GeometryReader { geometry in
                // Read again here: the reader's content can update after a side closes and
                // before the check above does.
                let groups = workspace.layout.groups
                let direction = workspace.layout.splitDirection
                let splitLength = direction == .sideBySide ? geometry.size.width : geometry.size.height
                let availableLength = max(splitLength - SplitDivider.thickness, 1)
                // On a partly folded display the divider sits on the fold, as a split view's
                // columns do, so neither side's document runs across it.
                let foldFraction = DisplayFoldLayout.splitFraction(dividingAt: DisplayFolds.activeDivisions(in: geometry),
                                                                   splitLengthPoints: splitLength,
                                                                   dividerThicknessPoints: SplitDivider.thickness,
                                                                   direction: direction,
                                                                   allowedRange: TabLayout.splitFractionRange)
                let fraction = foldFraction ?? dividerDrag.fraction ?? workspace.layout.splitFraction
                let firstSideLength = availableLength * fraction
                if groups.count > 1 {
                    // One layout that changes axis, not a stack of each kind: turning the split
                    // keeps both sides' views, so their editors and PDFs are not built again.
                    let sidesLayout = direction == .sideBySide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                    sidesLayout {
                        pane(for: groups[0])
                            .frame(width: direction == .sideBySide ? firstSideLength : nil,
                                   height: direction == .aboveAndBelow ? firstSideLength : nil)
                        SplitDivider(direction: direction, fraction: fraction, isHeldByFold: foldFraction != nil) { translation in
                            _ = dividerDrag.change(translation: translation, availableLength: availableLength, layoutFraction: workspace.layout.splitFraction)
                        } endDrag: {
                            if let draggedFraction = dividerDrag.end() { workspace.layout.splitFraction = draggedFraction }
                        } setFraction: { fraction in
                            workspace.layout.splitFraction = fraction
                        }
                        pane(for: groups[1])
                    }
                    .coordinateSpace(.named(SplitDivider.coordinateSpaceName))
                } else {
                    pane(for: workspace.layout.focusedGroup)
                }
            }
        } else {
            pane(for: workspace.layout.focusedGroup)
        }
    }

    private func pane(for group: TabGroup) -> some View {
        TabGroupPane(workspace: workspace, group: group, isFocused: group.id == workspace.layout.focusedGroupID,
                     showsBothGroups: showsBothGroups, showsLinksInspector: $showsLinksInspector,
                     create: create, showQuickSwitcher: showQuickSwitcher, showsTabBar: showsTabBar)
            .id(group.id)
            .onGeometryChange(for: CGRect.self) { geometry in geometry.frame(in: .global) } action: { frame in groupFrames[group.id] = frame }
            .onDisappear { groupFrames[group.id] = nil }
    }
}

/// One side of the split: its tabs, and the active tab's document.
private struct TabGroupPane: View {
    @Bindable var workspace: WorkspaceModel
    let group: TabGroup
    let isFocused: Bool
    let showsBothGroups: Bool
    @Binding var showsLinksInspector: Bool
    let create: (CreationRequest) -> Void
    let showQuickSwitcher: () -> Void
    let showsTabBar: Bool
    @Environment(\.usesDocumentControlRow) private var usesDocumentControlRowSetting
    @Environment(TabOverviewModel.self) private var tabOverview: TabOverviewModel?
    @Environment(LibraryModel.self) private var library: LibraryModel?
    /// The library covers the first side as the window's home in Library mode, on the iPad
    /// and the Mac; the iPhone shows it in place of the file list instead.
    private var showsLibraryHome: Bool {
        workspace.preferences.library.presentation == .library && horizontalSizeClass != .compact
            && workspace.store != nil && workspace.layout.groups.first?.id == group.id
    }

    private func openFromLibrary(_ path: VaultPath, library: LibraryModel) {
        workspace.focusGroup(group.id)
        let placement = workspace.libraryOpeningPlacement
        library.leaveHome()
        Task { await workspace.open(path, placement: placement) }
    }
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// This side's width, which decides whether its tab bar has room for Write, Undo and
    /// Redo.
    @State private var width: CGFloat?

    var body: some View {
        let tab = group.activeTab
        let showsDocumentControlsInTabBar = DocumentToolbarLayout.showsControlsInTabBar(
            usesControlRow: usesDocumentControlRowSetting ?? DocumentToolbarLayout.usesControlRow(detailWidth: nil, horizontalSizeClass: horizontalSizeClass),
            showsTabBar: showsTabBar, tabBarWidth: width)
        VStack(spacing: 0) {
            if showsTabBar {
                TabBar(workspace: workspace, group: group, isFocused: isFocused, showsBothGroups: showsBothGroups,
                       showsDocumentControls: showsDocumentControlsInTabBar)
                Hairline()
            }
            if let library, showsLibraryHome, library.isShownAsHome {
                libraryHome(library)
            } else {
                ConflictVersionsBanner(workspace: workspace, path: tab.path)
                tabDocuments(activeTab: tab)
                .environment(\.showsDocumentControlsInTabBar, showsDocumentControlsInTabBar)
                // The area the tab overview's thumbnail of this side is captured from.
                .background {
                    if let tabOverview { TabThumbnailArea(groupID: group.id, thumbnails: tabOverview.thumbnails) }
                }
                .onChange(of: TabLoadKey(tabID: tab.id, path: tab.path), initial: true) { captureThumbnailOnceSettled(tab) }
            }
        }
        // Choosing a tab or opening a file on this side steps back from the library.
        .onChange(of: group.activeTabID) { library?.leaveHome() }
        .onChange(of: group.activeTab.path) { if group.activeTab.path != nil { library?.leaveHome() } }
        .onChange(of: group.activeTab.coreView) { if group.activeTab.coreView != nil { library?.leaveHome() } }
        .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { newWidth in width = newWidth }
        .onDisappear { tabOverview?.cancelSettledCapture(ofGroup: group.id) }
        #if !canImport(UIKit)
        // A click anywhere on this side focuses it, so the toolbar and new files follow.
        .simultaneousGesture(TapGesture().onEnded { workspace.focusGroup(group.id) })
        #endif
    }
}

extension TabGroupPane {
    /// In place of the document, so its toolbar items and the Pencil palette go with it; the
    /// document's session stays open and shows again at once.
    fileprivate func libraryHome(_ library: LibraryModel) -> some View {
        LibraryView(library: library, vault: workspace.libraryVault,
                    actions: workspace.libraryActions(openFile: { path in openFromLibrary(path, library: library) },
                                                      requestCreation: { kind, directory in
                                                          create(CreationRequest(kind: kind, directory: directory, opensInNewTab: true))
                                                      }),
                    entries: workspace.libraryEntryPresentation { kind, directory in
                        create(CreationRequest(kind: kind, directory: directory, opensInNewTab: true))
                    })
    }

    /// Every tab side by side when the side is stacked, as Obsidian's stacked tabs. Otherwise
    /// one view for whichever tab is active, not one per tab: a note's pane, and the toolbar it
    /// declares, stay when another note's tab is chosen, so the window's toolbar items are
    /// updated in place rather than made again.
    @ViewBuilder fileprivate func tabDocuments(activeTab tab: WorkspaceTab) -> some View {
        if group.isStacked && showsTabBar {
            StackedTabsView(group: group, isFocused: isFocused, actions: stackedTabActions) { stackedTab, isActive in
                TabDocumentView(workspace: workspace, tab: stackedTab, document: workspace.document(for: stackedTab.id),
                                isFocused: isFocused && isActive, showsLinksInspector: $showsLinksInspector,
                                create: create, showQuickSwitcher: showQuickSwitcher)
                    .environment(\.isActiveInItsSide, isActive)
            }
        } else {
            TabDocumentView(workspace: workspace, tab: tab, document: workspace.document(for: tab.id), isFocused: isFocused,
                            showsLinksInspector: $showsLinksInspector, create: create, showQuickSwitcher: showQuickSwitcher)
        }
    }

    /// What this side's stacked panes ask of its tabs.
    fileprivate var stackedTabActions: StackedTabActions {
        let workspace = workspace
        let groupID = group.id
        return StackedTabActions(title: workspace.title(ofTab:), activate: workspace.activateTab(_:),
                                 close: { tabID in Task { await workspace.closeTab(tabID) } },
                                 closeOthers: { tabID in Task { await workspace.closeOtherTabs(keeping: tabID) } },
                                 togglePin: workspace.togglePin(_:),
                                 unstack: { withAnimation(GraphiteMotion.animation(for: .control)) { workspace.toggleStackedTabs(inGroup: groupID) } })
    }

    /// Asks for this side's thumbnail once its tab has settled: its file loaded, nothing
    /// typed, and the side not stacked, since a stacked side shows several tabs.
    fileprivate func captureThumbnailOnceSettled(_ tab: WorkspaceTab) {
        guard let tabOverview, !group.isStacked else { return }
        let workspace = workspace
        let groupID = group.id
        tabOverview.captureWhenSettled(groupID: groupID, tabID: tab.id, file: tab.path, vaultIdentifier: workspace.currentVaultIdentifier) {
            let document = workspace.document(for: tab.id)
            let isLoaded = tab.path == nil || document.loadedPath == tab.path
            let isStacked = workspace.layout.groups.first { candidate in candidate.id == groupID }?.isStacked ?? true
            return isLoaded && !isStacked && document.markdownSession?.isTyping != true
        }
    }
}

// MARK: Tab bar

private struct TabBar: View {
    @Bindable var workspace: WorkspaceModel
    let group: TabGroup
    let isFocused: Bool
    let showsBothGroups: Bool
    /// Whether the bar ends with Undo, Redo and Write of the active tab's document.
    let showsDocumentControls: Bool

    @State private var isDropTargeted = false
    @Environment(\.accent) private var accent
    @Environment(\.showTabOverview) private var showTabOverview
    @Environment(LibraryModel.self) private var library: LibraryModel?
    private var layout: TabLayout { workspace.layout }
    /// The first side's bar leads with the library's home button in Library mode.
    private var showsLibraryHome: Bool {
        workspace.preferences.library.presentation == .library && layout.groups.first?.id == group.id
    }
    private var isLibraryHomeShown: Bool { showsLibraryHome && library?.isShownAsHome == true }
    private var groupIndex: Int { layout.groups.firstIndex { candidate in candidate.id == group.id } ?? 0 }
    /// Where a tab's Move sends it: across a split side by side, up or down one above the other.
    private var moveTitle: String {
        switch (layout.splitDirection, groupIndex == 0) {
        case (.sideBySide, true): "Move to the Right"
        case (.sideBySide, false): "Move to the Left"
        case (.aboveAndBelow, true): "Move Below"
        case (.aboveAndBelow, false): "Move Above"
        }
    }
    private var moveSymbol: String {
        switch (layout.splitDirection, groupIndex == 0) {
        case (.sideBySide, true): "rectangle.righthalf.inset.filled.arrow.right"
        case (.sideBySide, false): "rectangle.lefthalf.inset.filled.arrow.left"
        case (.aboveAndBelow, true): "rectangle.bottomhalf.inset.filled"
        case (.aboveAndBelow, false): "rectangle.tophalf.inset.filled"
        }
    }
    /// The room at each end of the row of tabs.
    private static let tabsInset: CGFloat = 8

    var body: some View {
        HStack(spacing: 4) {
            if let library, showsLibraryHome {
                LibraryHomeButton(library: library)
                    .padding(.leading, 6)
            }
            if group.isStacked {
                // The tabs are the stacked panes' spines.
                Spacer(minLength: 0)
            } else {
                tabRow
            }
            // The fixed bar's Pencil tools are not here: they take a row of their own under this
            // bar, centered over the page and whole, in portrait and landscape alike (`PDFPane`).
            if showsDocumentControls && !isLibraryHomeShown {
                TabBarDocumentControls(tab: group.activeTab, document: workspace.document(for: group.activeTabID),
                                       defaultEditingMode: workspace.defaultEditingMode, isFocused: isFocused)
                    .padding(.horizontal, 4)
            }
            if showsDocumentControls && !isLibraryHomeShown {
                Hairline(axis: .vertical).frame(height: 18)
            }
            groupButtons
                .padding(.leading, 2).padding(.trailing, 8)
        }
        .frame(height: GraphiteChrome.barHeight)
        // The page's own color, so the tabs read as the document's header rather than a
        // band of their own.
        .background(isDropTargeted ? AnyShapeStyle(accent.opacity(0.12)) : AnyShapeStyle(GraphiteChrome.barBackground))
        // A file dragged from the sidebar opens in a new tab on this side.
        .dropDestination(for: VaultItemTransfer.self) { items, _ in
            // An item of another window's vault has no tab here; dropping it on a folder copies it.
            let paths = items.compactMap { item in item.path(inVaultAt: workspace.folderAccess?.root) }.filter { path in !workspace.isDirectory(path) }
            guard !paths.isEmpty else { return false }
            workspace.focusGroup(group.id)
            Task { for path in paths { await workspace.open(path, placement: .newTab) } }
            return true
        } isTargeted: { isTargeted in isDropTargeted = isTargeted }
    }

    /// The row of tabs, which scrolls when they do not all fit.
    private var tabRow: some View {
        ScrollViewReader { scrollProxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(group.tabs.enumerated()), id: \.element.id) { position, tab in
                        TabItem(tab: tab, title: workspace.title(ofTab: tab), isActive: tab.id == group.activeTabID && !isLibraryHomeShown,
                                marksFocus: isFocused && showsBothGroups,
                                activate: { library?.leaveHome(); workspace.activateTab(tab.id) },
                                close: { Task { await workspace.closeTab(tab.id) } },
                                maximumWidth: 220)
                            .contextMenu { tabMenu(for: tab) }
                            .draggable(TabTransfer(tab: tab, vaultIdentifier: workspace.currentVaultIdentifier), contentType: .graphiteTab,
                                       opening: tab.path.map { path in .showing(path, inVault: workspace.currentVaultIdentifier) }) {
                                Label(workspace.title(ofTab: tab), systemImage: tab.path.map { path in DocumentKind(path: path).systemImage } ?? "doc")
                                    .padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                            }
                            // A tab dropped on another goes before it.
                            .dropDestination(for: TabTransfer.self) { items, _ in moveDroppedTabs(items, to: position) }
                            .id(tab.id)
                    }
                }
                .padding(.horizontal, Self.tabsInset)
                .frame(maxHeight: .infinity)
            }
            // Past the last tab, a dropped tab goes to the end.
            .dropDestination(for: TabTransfer.self) { items, _ in moveDroppedTabs(items, to: group.tabs.count) }
            .onChange(of: group.activeTabID) { _, activeTabID in
                withAnimation(GraphiteMotion.animation(for: .control)) { scrollProxy.scrollTo(activeTabID, anchor: .center) }
            }
            // A restored side opens with its active tab in view, once the bar has its width.
            .task(id: group.id) {
                await Task.yield()
                scrollProxy.scrollTo(group.activeTabID, anchor: .center)
            }
            // The row narrows when a split, the right sidebar or the document's Undo, Redo and
            // Write buttons take room beside it: the active tab is brought back into view, else
            // its title and close button stayed hidden past the row's new end (HUNT-336).
            .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { _ in
                scrollProxy.scrollTo(group.activeTabID)
            }
        }
    }

    @discardableResult
    private func moveDroppedTabs(_ items: [TabTransfer], to position: Int) -> Bool {
        guard let item = items.first else { return false }
        switch item.drop(in: layout, vaultIdentifier: workspace.currentVaultIdentifier) {
        case .moveTab(let tabID):
            workspace.moveTab(tabID, toGroup: group.id, at: position)
            return true
        case .openFile(let path):
            workspace.focusGroup(group.id)
            Task { await workspace.open(path, placement: .newTab) }
            return true
        case .refused:
            return false
        }
    }

    @ViewBuilder private var groupButtons: some View {
        HStack(spacing: 2) {
            // Safari's tab overview button: every tab as a card. Its menu, held on an iPad or
            // clicked with the right button on a Mac, is Obsidian's tab group menu: the
            // side's tabs, and stacking them.
            Button("Show All Tabs", systemImage: "square.on.square") { showTabOverview?.show() }
                .disabled(showTabOverview == nil)
                .help("Show all tabs (⇧⌘\\); its menu lists this side's tabs and stacks them")
                .contextMenu { groupMenu }
            Button("New Tab", systemImage: "plus") { workspace.openNewTab(inGroup: group.id) }
                .help("New tab (⌘T)")
            if layout.isSplit && !showsBothGroups {
                // Only one side fits; this shows the other one.
                Button("Show Other Side", systemImage: layout.splitDirection == .sideBySide ? "arrow.left.arrow.right" : "arrow.up.arrow.down") {
                    if let other = layout.otherGroup(than: group.id) { workspace.focusGroup(other.id) }
                }
            } else if layout.isSplit {
                Button("Close This Side", systemImage: "xmark.rectangle") { Task { await workspace.closeGroup(group.id) } }
                    .help("Close this side of the split and its tabs; its menu turns the split")
                    .contextMenu { splitButtons }
            } else {
                Button("Split Right", systemImage: "rectangle.split.2x1") { workspace.splitRight() }
                    .help("Open a second side, to keep a note beside a PDF; its menu splits down instead")
                    .contextMenu { splitButtons }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(QuietIconButtonStyle())
    }

    @ViewBuilder private var groupMenu: some View {
        Section {
            ForEach(group.tabs) { tab in
                Button { workspace.activateTab(tab.id) } label: {
                    if tab.id == group.activeTabID { Label(workspace.title(ofTab: tab), systemImage: "checkmark") } else { Text(workspace.title(ofTab: tab)) }
                }
            }
        }
        Button(group.isStacked ? "Unstack Tabs" : "Stack Tabs", systemImage: group.isStacked ? "rectangle" : "rectangle.stack") {
            withAnimation(GraphiteMotion.animation(for: .control)) { workspace.toggleStackedTabs(inGroup: group.id) }
        }
        if showsBothGroups || !layout.isSplit {
            Section { splitButtons }
        }
    }

    /// Split Right and Split Down where the window has no split; on a split, the one that
    /// turns it the other way.
    @ViewBuilder private var splitButtons: some View {
        if !layout.isSplit || layout.splitDirection == .aboveAndBelow {
            Button("Split Right", systemImage: "rectangle.split.2x1") { workspace.splitRight() }
        }
        if !layout.isSplit || layout.splitDirection == .sideBySide {
            Button("Split Down", systemImage: "rectangle.split.1x2") { workspace.splitDown() }
        }
    }

    @ViewBuilder private func tabMenu(for tab: WorkspaceTab) -> some View {
        Button("Close", systemImage: "xmark") { Task { await workspace.closeTab(tab.id) } }
        Button("Close Other Tabs", systemImage: "xmark.square") { Task { await workspace.closeOtherTabs(keeping: tab.id) } }
            .disabled(group.tabs.count == 1)
        if let path = tab.path { OpenInNewWindowButton { Task { await workspace.open(path, placement: .newWindow) } } }
        Divider()
        if let path = tab.path, let navigator = workspace.readAloudNavigator { ReadAloudQueueMenuItems(navigator: navigator, path: path) }
        Button(tab.isPinned ? "Unpin" : "Pin", systemImage: tab.isPinned ? "pin.slash" : "pin") { workspace.togglePin(tab.id) }
        Button(moveTitle, systemImage: moveSymbol) { workspace.moveTabToOtherGroup(tab.id) }
        .disabled(!layout.isSplit && group.tabs.count == 1 && tab.path == nil && tab.coreView == nil)
        if let path = tab.path {
            Divider()
            Button("Reveal in Sidebar", systemImage: "scope") {
                workspace.activateTab(tab.id)
                workspace.revealCurrentFile()
            }
            RevealInFinderButton(path: path, vaultRoot: workspace.folderAccess?.root)
            Button("Rename…", systemImage: "pencil") { workspace.requestRename(path) }
            CommunityPluginFileActionsButton(host: workspace.communityPlugins, path: path, source: "tab-header")
        }
    }
}

/// A tab as Minimal draws one: the name alone, muted until it is the tab in use, which
/// takes full strength text and a faint fill. Notes, which most tabs show, go without an
/// icon; other files keep a small one. The close button shows on the tab in use and under
/// the pointer, and keeps its room on the others so a tab does not change width when it
/// is chosen; by touch every tab shows it. Every tab can be closed from its menu and by VoiceOver.
private struct TabItem: View {
    let tab: WorkspaceTab
    let title: String
    let isActive: Bool
    /// Marks the active tab of the focused side when both sides are shown.
    let marksFocus: Bool
    let activate: () -> Void
    let close: () -> Void
    /// The widest the tab grows; beside the Pencil tools, what their tab area shows, so a
    /// long name ends with an ellipsis and keeps its close button instead of being cut off.
    var maximumWidth: CGFloat = 220
    @Environment(\.accent) private var accent
    @Environment(\.noteIcons) private var noteIcons
    @State private var isPointerOver = false

    private var kindSymbol: String? {
        guard let path = tab.path else { return nil }
        let kind = DocumentKind(path: path)
        return kind == .markdown ? nil : kind.systemImage
    }

    /// By touch there is no pointer to hover, so every tab shows its close button, quieter on the ones not in use;
    /// a long press for the menu collides with the drag that lifts the tab (HUNT-288). On the Mac, the tab in use
    /// and the one under the pointer show it.
    private var showsCloseButton: Bool {
        #if os(iOS)
        true
        #else
        isActive || isPointerOver
        #endif
    }
    private var closeButtonOpacity: Double { isActive || isPointerOver ? 1 : 0.55 }

    var body: some View {
        HStack(spacing: 6) {
            if let noteIcon = tab.path.flatMap({ path in noteIcons?.icon(of: path) }) {
                NoteIconImage(icon: noteIcon, pointSize: 12)
            } else if let kindSymbol {
                Image(systemName: kindSymbol)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            Text(title)
                .interfaceFont(.subheadline)
                .fontWeight(isActive ? .medium : .regular)
                .foregroundStyle(isActive ? .primary : .secondary)
                .lineLimit(1)
            if tab.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("Pinned")
            } else {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 28, height: 28)
                        // 44 points to touch, as the bar's other buttons.
                        .contentShape(Rectangle().inset(by: -8))
                }
                .buttonStyle(.borderless)
                .tint(.secondary)
                .opacity(showsCloseButton ? closeButtonOpacity : 0)
                .allowsHitTesting(showsCloseButton)
                .accessibilityHidden(!showsCloseButton)
                .accessibilityLabel("Close \(title)")
            }
        }
        .padding(.leading, 12).padding(.trailing, tab.isPinned ? 12 : 2)
        .frame(minWidth: min(88, maximumWidth), maxWidth: maximumWidth, minHeight: 32)
        .background(isActive ? GraphiteChrome.selectedFill : Color.clear,
                    in: RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous))
        .overlay(alignment: .bottom) {
            if isActive && marksFocus {
                Capsule().fill(accent).frame(height: 2).padding(.horizontal, 12)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous))
        .onTapGesture(perform: activate)
        .onHover { isOver in isPointerOver = isOver }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        // The tap gesture gives the combined element no action of its own: without this, VoiceOver's press on the Mac
        // (AXPress) left the tab unchosen (HUNT-393).
        .accessibilityAction { activate() }
        .accessibilityAction(named: "Close", close)
    }
}

/// A muted icon button with a faint fill while pressed, for the small buttons of bars
/// outside the window's toolbar. It is drawn 36 points square and takes touches over the
/// bar's whole 44-point height.
struct QuietIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15))
            .foregroundStyle(.secondary)
            .frame(width: 36, height: 36)
            .background(configuration.isPressed ? GraphiteChrome.selectedFill : Color.clear,
                        in: RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous))
            .contentShape(Rectangle().inset(by: -4))
    }
}

// MARK: Divider

/// The line between the two sides; dragging it resizes them, and a double tap evens them.
/// It runs down between sides side by side and across between sides one above the other.
/// Held on a display's fold, it does neither: the fold decides the sides' sizes until the
/// display opens flat, when the sides take back the sizes they had.
private struct SplitDivider: View {
    /// Across the line: its width between sides side by side, its height between sides one
    /// above the other.
    static let thickness: CGFloat = 11
    static let coordinateSpaceName = "WorkspacePanes"
    private static let handleThickness: CGFloat = 5
    private static let handleLength: CGFloat = 40
    let direction: SplitDirection
    let fraction: Double
    let isHeldByFold: Bool
    let drag: (CGFloat) -> Void
    let endDrag: () -> Void
    let setFraction: (Double) -> Void

    private var isSideBySide: Bool { direction == .sideBySide }

    var body: some View {
        ZStack {
            Rectangle().fill(.separator)
                .frame(width: isSideBySide ? 1 : nil, height: isSideBySide ? nil : 1)
            Capsule().fill(.tertiary)
                .frame(width: isSideBySide ? Self.handleThickness : Self.handleLength, height: isSideBySide ? Self.handleLength : Self.handleThickness)
                .opacity(isHeldByFold ? 0 : 1)
        }
        .frame(width: isSideBySide ? Self.thickness : nil, height: isSideBySide ? nil : Self.thickness)
        .frame(maxWidth: isSideBySide ? nil : .infinity, maxHeight: isSideBySide ? .infinity : nil)
        // Drawn thin and touched over 27 points, so a finger finds it without taking the
        // text beside it.
        .contentShape(Rectangle().inset(by: -8))
        .allowsHitTesting(!isHeldByFold)
        // Measured in the panes' space: the divider itself moves while it is dragged.
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.coordinateSpaceName))
            .onChanged { value in drag(isSideBySide ? value.translation.width : value.translation.height) }
            .onEnded { _ in endDrag() })
        .onTapGesture(count: 2) { setFraction(0.5) }
        .accessibilityElement()
        .accessibilityLabel("Divider between the two sides")
        .accessibilityValue(isHeldByFold ? "At the fold" : "\(Int((fraction * 100).rounded())) percent for the \(isSideBySide ? "left" : "top") side")
        .accessibilityAdjustableAction { direction in
            guard !isHeldByFold else { return }
            switch direction {
            case .increment: setFraction(fraction + 0.05)
            case .decrement: setFraction(fraction - 0.05)
            @unknown default: break
            }
        }
    }
}

// MARK: Tab content

/// What `TabDocumentView` loads for: the tab, and the file it shows.
private struct TabLoadKey: Equatable {
    let tabID: UUID
    let path: VaultPath?
}

/// The document of the active tab, loaded when the tab is first shown; in a stacked group,
/// of each tab.
struct TabDocumentView: View {
    @Bindable var workspace: WorkspaceModel
    let tab: WorkspaceTab
    @Bindable var document: TabDocument
    let isFocused: Bool
    @Binding var showsLinksInspector: Bool
    let create: (CreationRequest) -> Void
    let showQuickSwitcher: () -> Void

    /// Drawing on a standalone image saves the drawing beside it; nil where drawings are off
    /// or the file is not a raster image Graphite can decode.
    private func drawOnImageAction(for path: VaultPath) -> (() -> Void)? {
        #if canImport(UIKit)
        guard workspace.preferences.isEnabled(.drawings), DrawableImages.canDrawOn(path) else { return nil }
        return { Task { await workspace.beginDrawingOnImage(at: path, fromNote: nil) } }
        #else
        return nil
        #endif
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { if document.isOpening { DelayedProgressView() } }
            .task(id: TabLoadKey(tabID: tab.id, path: tab.path)) {
                // A file opened in a tab that showed a plugin's view replaces the view, which closes.
                if tab.path != nil, let pluginViewIdentifier = document.pluginViewIdentifier {
                    document.pluginViewIdentifier = nil
                    workspace.communityPlugins.closeView(pluginViewIdentifier)
                }
                if tab.path != nil { document.restorablePluginView = nil }
                await workspace.loadDocumentIfNeeded(for: tab.id)
            }
    }

    @ViewBuilder private var content: some View {
        if let path = tab.path {
            if document.loadedPath == path {
                loadedContent(path)
            } else if let failure = document.loadFailure, failure.path == path, failure.needsPassword {
                PDFPasswordPrompt(fileName: path.name, message: failure.message) { password in
                    Task { await workspace.unlockPDF(inTab: tab.id, password: password) }
                }
            } else if let failure = document.loadFailure, failure.path == path {
                ContentUnavailableView {
                    Label("“\(path.name)” Can't Be Opened", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(failure.message)
                } actions: {
                    HStack {
                        Button("Try Again", systemImage: "arrow.clockwise") { Task { await workspace.retryLoading(tabID: tab.id) } }
                        Button("Close Tab", systemImage: "xmark") { Task { await workspace.closeTab(tab.id) } }
                    }
                    .buttonStyle(.bordered)
                }
            } else if document.isOpening, let shownPath = document.loadedPath {
                // Back and Forward move the tab to its next file before reading it. The file
                // shown until now stays until the next one is ready, as when a file is opened,
                // rather than the pane going blank while the note is read and laid out. What
                // is typed in it meanwhile is saved before the swap.
                loadedContent(shownPath)
            } else {
                // Loading; the overlay shows progress once it takes long enough to notice.
                Color.clear
            }
        } else if tab.coreView == .graph {
            VaultGraphView(workspace: workspace, tabID: tab.id, document: document)
        } else if let pluginViewIdentifier = document.pluginViewIdentifier {
            CommunityPluginViewContent(host: workspace.communityPlugins, viewIdentifier: pluginViewIdentifier, isInFocusedGroup: isFocused)
                .id(pluginViewIdentifier)
        } else {
            EmptyTabView(workspace: workspace, tabID: tab.id, create: create, showQuickSwitcher: showQuickSwitcher)
                .id(tab.id)
        }
    }

    @ViewBuilder private func loadedContent(_ path: VaultPath) -> some View {
        if let note = document.oversizedNote {
            OversizedNotePane(note: note, editAnyway: { Task { await workspace.editOversizedNoteAnyway(inTab: tab.id) } },
                              reload: { Task { await workspace.reloadOversizedNote(inTab: tab.id) } })
        } else if let session = document.markdownSession {
            // The same pane shows the next note; it makes its editor again (see `MarkdownPane`).
            MarkdownPane(session: session, workspace: workspace, document: document, tabID: tab.id, isFocused: isFocused,
                         showsLinksInspector: $showsLinksInspector)
        } else if let session = document.pdfSession {
            PDFPane(session: session, isFocused: isFocused, focus: { workspace.activateTab(tab.id) }, linkActions: pdfLinkActions(for: path),
                    readAloud: workspace.readAloud, readAloudNavigator: workspace.readAloudNavigator,
                    isRecording: workspace.recording.state.isActive) { location in
                Task { await workspace.resolvePDFConflict(opening: location, inTab: tab.id) }
            }
            .environment(\.pdfSignatureStore, workspace.processServices.pdfSignatures)
            .background { sectionPictureRefresh(for: session) }
            // A PDF's pane keeps state of its own (pages shown, a reading start), which
            // another PDF must not take over.
            .id(ObjectIdentifier(session))
        } else if let session = document.canvasSession {
            CanvasPane(session: session, workspace: workspace, tabID: tab.id, isFocused: isFocused)
                .id(ObjectIdentifier(session))
        } else if let root = workspace.folderAccess?.root, let location = try? path.url(in: root) {
            switch DocumentKind(path: path) {
            case .base where workspace.preferences.isEnabled(.bases):
                if let store = workspace.store, let index = workspace.index {
                    BaseDocumentView(path: path, viewName: document.baseViewRequest.flatMap { request in request.path == path ? request.viewName : nil },
                                     store: store, index: index, contentVersion: workspace.indexVersion,
                                     contentChange: workspace.lastIndexChange,
                                     isIndexComplete: workspace.isIndexUsable,
                                     open: { target in Task { await workspace.open(target) } },
                                     filesChanged: { paths in workspace.filesSavedOutsideEditors(paths) },
                                     modelCache: document.baseModelCache,
                                     viewRequestApplied: { document.baseViewRequest = nil })
                    .environment(\.communityPluginCodeBlocks, workspace.communityPlugins.hostWhilePluginsAreOn)
                    .environment(\.communityPluginsTurnOnOffer, workspace.communityPlugins.turnOnOfferWhilePluginsAreOff)
                    .environment(\.propertySuggestionLookup, workspace.propertySuggestionLookup).environment(\.baseNoteServices, workspace.baseNoteServices)
                }
            case .media:
                // One player per file: its playback, size and duration are not carried over
                // when the tab opens another recording or video.
                Group {
                    if DocumentKind.audioFileExtensions.contains(path.fileExtension) {
                        EmbeddedAudioPlayer(location: location, name: path.name)
                    } else {
                        EmbeddedMediaPlayer(location: location)
                    }
                }
                .id(path)
                .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .image, .pdf:
                // A PDF reaches here only when it is a Graphite drawing (see WorkspaceModel.load).
                ImagePane(location: location, path: path, drawingVersion: workspace.drawingVersion, isFocused: isFocused, editDrawing: {
                    #if canImport(UIKit)
                    Task { await workspace.beginEditingDrawing(at: path) }
                    #endif
                }, drawOnImage: drawOnImageAction(for: path))
            default:
                FilePreviewPane(location: location)
            }
        }
    }
}

extension TabDocumentView {
    /// Links to the PDF's pages and quotes from it, for the note on the other side when
    /// there is one, else for the pasteboard.
    fileprivate func pdfLinkActions(for pdf: VaultPath) -> PDFLinkActions {
        let note = workspace.noteOnOtherSide(of: tab.id)
        let workspace = workspace
        return PDFLinkActions(
            copyLink: { pageIndex in
                Task { Pasteboard.copy(await workspace.pdfPageLink(to: pdf, pageIndex: pageIndex, for: note?.path)) }
            },
            copyQuote: { pageIndex, text in
                Task { Pasteboard.copy(PDFCitation.quote(text, link: await workspace.pdfPageLink(to: pdf, pageIndex: pageIndex, for: note?.path))) }
            },
            quoteInNote: note.map { note in
                { pageIndex, text in
                    Task {
                        let quote = PDFCitation.quote(text, link: await workspace.pdfPageLink(to: pdf, pageIndex: pageIndex, for: note.path))
                        // At the cursor once the person has placed it; else at the end, so
                        // quotes collect in reading order.
                        let endOfNote = NSRange(location: (note.text as NSString).length, length: 0)
                        note.insertBlock(quote, at: note.hasPlacedCursor ? nil : endOfNote, separatedByBlankLines: true)
                    }
                }
            },
            noteName: note.map { note in workspace.preferences.displayName(for: note.path) },
            addImageToNote: note.map { note in
                { pngData, name in Task { await workspace.addLassoPicture(pngData, named: name, to: note) } }
            },
            sectionLinks: sectionLinkActions())
    }

    /// Keeps the PDF's pictures of notes' sections up to date (`PDFSectionPictureRefresh`).
    fileprivate func sectionPictureRefresh(for session: PDFSession) -> some View {
        PDFSectionPictureRefresh(indexVersion: { [workspace] in workspace.indexVersion }, session: session, actions: sectionLinkActions())
    }

    /// The workspace's part in the sections of notes a PDF's pages link to.
    fileprivate func sectionLinkActions() -> PDFSectionLinkActions {
        let workspace = workspace
        return PDFSectionLinkActions(vaultRoot: workspace.folderAccess?.root,
                                     prepare: { link in try await workspace.preparedSectionPicture(for: link) },
                                     currentDigest: { link in await workspace.currentSectionTextDigest(for: link) },
                                     open: { link in Task { await workspace.openSection(link) } },
                                     openAddress: { url in Task { await workspace.openSectionAddress(url) } })
    }
}

/// A new tab, as Obsidian shows it: a short column of quiet links to create or find a
/// file, then recent files. It fits a phone's width, where a row of buttons did not.
private struct EmptyTabView: View {
    @Bindable var workspace: WorkspaceModel
    let tabID: UUID
    let create: (CreationRequest) -> Void
    let showQuickSwitcher: () -> Void
    @Environment(\.accent) private var accent
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private static let recentFileCount = 6

    /// None on a phone at compact width, which never shows an empty tab: with nothing open its file list is in front
    /// (`GraphiteRootView.showFileListWhenNothingIsOpen`). Each recent file is looked for on disk at every update, and
    /// Back from a note, which leaves this tab behind the list, spent 6 to 9 ms of the main thread on it in the
    /// simulator (2026-12-03).
    private var recentFiles: [VaultPath] {
        guard !(horizontalSizeClass == .compact && PencilToolbarStyle.isPhone) else { return [] }
        return workspace.existingRecentFiles(limit: Self.recentFileCount, excluding: Set(workspace.layout.allTabs.compactMap(\.path)))
    }

    private var canClose: Bool { workspace.layout.isSplit || workspace.layout.focusedGroup.tabs.count > 1 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("No file is open")
                        .font(.title3.weight(.semibold))
                        .padding(.bottom, 4)
                    action("Create new note", shortcut: shownShortcut(.newNote)) { focusThen { create(CreationRequest(kind: .note)) } }
                    action("Create new notebook") { focusThen { create(CreationRequest(kind: .notebook)) } }
                    if workspace.preferences.isEnabled(.bases) {
                        action("Create new base") { focusThen { create(CreationRequest(kind: .base)) } }
                    }
                    if workspace.preferences.isEnabled(.canvas) {
                        action("Create new canvas") { focusThen { create(CreationRequest(kind: .canvas)) } }
                    }
                    action("Go to file", shortcut: shownShortcut(.quickSwitcher)) { focusThen(showQuickSwitcher) }
                    if canClose {
                        action("Close", shortcut: shownShortcut(.closeTab)) { Task { await workspace.closeTab(tabID) } }
                    }
                }
                // Looked up once per update: each looks for every recent file on disk.
                let shownRecentFiles = recentFiles
                if !shownRecentFiles.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Recent files")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 6)
                        ForEach(shownRecentFiles, id: \.self) { path in
                            Button {
                                focusThen { Task { await workspace.open(path) } }
                            } label: {
                                HStack(spacing: 8) {
                                    Text(workspace.preferences.displayName(for: path))
                                        .foregroundStyle(Color.primary)
                                        .lineLimit(1)
                                    if !path.parent.rawValue.isEmpty {
                                        Text(path.parent.rawValue)
                                            .font(.footnote)
                                            .foregroundStyle(Color.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.head)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(maxWidth: 360, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.vertical, 56)
            .frame(maxWidth: .infinity)
        }
    }

    /// The vault's own shortcut for a command, so a rebinding shows here.
    private func shownShortcut(_ command: GraphiteCommand) -> String? {
        workspace.keyboardShortcuts.shownShortcut(for: command)
    }

    /// A link in the accent, with its keyboard shortcut muted beside it where it has one.
    private func action(_ title: String, shortcut: String? = nil, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(accent)
                // A phone has no keyboard to press them on.
                if let shortcut, horizontalSizeClass != .compact {
                    Text(shortcut)
                        .font(.footnote.monospaced())
                        .foregroundStyle(Color.secondary)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Focuses this tab first, so what is created or chosen opens here.
    private func focusThen(_ action: () -> Void) {
        workspace.activateTab(tabID)
        action()
    }
}

#if canImport(UIKit)
/// Reports where touches begin anywhere in the window, without taking part in gesture
/// recognition: the recognizer fails at once and never delays or cancels a touch.
struct WindowTouchObserver: UIViewRepresentable {
    let touchBegan: (CGPoint) -> Void

    func makeUIView(context: Context) -> ObserverAnchorView {
        let view = ObserverAnchorView()
        view.isUserInteractionEnabled = false
        view.touchBegan = touchBegan
        return view
    }

    func updateUIView(_ view: ObserverAnchorView, context: Context) {
        view.touchBegan = touchBegan
    }

    static func dismantleUIView(_ view: ObserverAnchorView, coordinator: ()) {
        view.removeRecognizer()
    }

    final class ObserverAnchorView: UIView {
        var touchBegan: ((CGPoint) -> Void)? {
            didSet { recognizer.touchBegan = touchBegan }
        }
        private let recognizer = PassiveTouchRecognizer()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            recognizer.view?.removeGestureRecognizer(recognizer)
            window?.addGestureRecognizer(recognizer)
        }

        func removeRecognizer() {
            recognizer.view?.removeGestureRecognizer(recognizer)
        }
    }

    final class PassiveTouchRecognizer: UIGestureRecognizer {
        var touchBegan: ((CGPoint) -> Void)?

        override init(target: Any? = nil, action: Selector? = nil) {
            super.init(target: target, action: action)
            cancelsTouchesInView = false
            delaysTouchesBegan = false
            delaysTouchesEnded = false
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            defer { state = .failed }
            // Only touches on the window's own content: a sheet, a menu, or a popover in
            // front of the panes does not focus the side beneath it.
            guard let touch = touches.first, let window = view as? UIWindow, let rootViewController = window.rootViewController,
                  rootViewController.presentedViewController == nil,
                  let touchedView = touch.view, touchedView.isDescendant(of: rootViewController.view) else { return }
            touchBegan?(touch.location(in: window))
        }

        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    }
}
#endif

/// Appears only when opening takes long enough to notice, avoiding a flash.
struct DelayedProgressView: View {
    @State private var isVisible = false
    var body: some View {
        ProgressView().controlSize(.large)
            .opacity(isVisible ? 1 : 0)
            .task {
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return } // the view went away first
                isVisible = true
            }
    }
}
