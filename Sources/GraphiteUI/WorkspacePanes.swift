/**
 * File: WorkspacePanes.swift
 * --------------------------
 * Layer: UI
 * Description: The documents area: one group of tabs or two, side by side or one above the other, with a divider
 *              that can be dragged, flicked to a third, a half or two thirds, or held on a display's fold, each side's
 *              tab bar, and the document of its active tab.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.71
 * Date: 24/12/2026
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
    @UnchangingAction var create: (CreationRequest) -> Void
    @UnchangingAction var showQuickSwitcher: () -> Void
    /// False while something covers the panes, such as the quick switcher, so a touch on
    /// it does not focus the side beneath.
    var acceptsFocusTouches = true
    var showsTabBar = true
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.isSidebarBesideDocuments) private var isSidebarBesideDocuments
    @Environment(\.sideBarsEdge) private var sideBarsEdge
    /// The divider drag in progress, whose split the layout takes when it ends.
    @State private var dividerDrag = SplitDividerDrag()
    /// The part of the area the first side takes when the divider sits on a display's fold; nil on every other display.
    @State private var foldFraction: Double?
    /// The area's length along the split, read when the divider is dragged. Kept outside the view's state: it changes at
    /// every step of the window being resized, which the panes need not be updated for.
    @State private var splitLength = SplitLength()
    /// Where each side is in the window, to focus the side a touch lands on.
    @State private var groupFrames: [UUID: CGRect] = [:]
    /// The documents area's width, which decides where documents put Write, Undo and Redo:
    /// the window's toolbar spans this area, whichever side is focused. Kept as its band
    /// (`DocumentToolbarLayout.widthBand`), which changes only where a rule's answer does.
    @State private var detailWidth: CGFloat?
    #if canImport(UIKit)
    /// Whether the panes were on screen already: a side that comes then was opened, and fades in.
    @State private var hasShownPanes = false
    #endif

    private var showsBothGroups: Bool { workspace.layout.isSplit && horizontalSizeClass != .compact }

    private var foldsFindAndPagesFromToolbar: Bool {
        DocumentToolbarLayout.foldsFindAndPages(detailWidth: detailWidth, horizontalSizeClass: horizontalSizeClass, sidebarIsBeside: isSidebarBesideDocuments)
    }

    var body: some View {
        panes
            .onGeometryChange(for: CGFloat.self) { geometry in DocumentToolbarLayout.widthBand(of: geometry.size.width) } action: { band in
                detailWidth = band
            }
            .environment(\.usesDocumentControlRow, DocumentToolbarLayout.usesControlRow(detailWidth: detailWidth, horizontalSizeClass: horizontalSizeClass,
                                                                                        verticalSizeClass: verticalSizeClass,
                                                                                        barsStandOnSide: sideBarsEdge != nil,
                                                                                        showsBothSides: showsBothGroups))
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

    private var panes: some View {
        let sides = showsBothGroups ? workspace.layout.groups : [workspace.layout.focusedGroup]
        let direction = workspace.layout.splitDirection
        let fraction = foldFraction ?? dividerDrag.fraction ?? workspace.layout.splitFraction
        // One layout for one side and for two, and for both directions, and each side known by its group: opening or
        // closing the other side, or turning the split, keeps a side's views, so its editor, its PDF and its toolbar are
        // not built again.
        return SplitSidesLayout(direction: direction, fraction: fraction, dividerThickness: SplitDivider.thickness) {
            ForEach(sides) { group in
                if group.id != sides.first?.id { divider(between: sides, direction: direction, fraction: fraction) }
                pane(for: group)
            }
        }
        .coordinateSpace(.named(SplitDivider.coordinateSpaceName))
        .onGeometryChange(for: CGFloat.self) { geometry in
            direction == .sideBySide ? geometry.size.width : geometry.size.height
        } action: { length in splitLength.points = length }
        #if canImport(UIKit)
        .onAppear { hasShownPanes = true }
        #endif
        // On a partly folded display the divider sits on the fold, as a split view's
        // columns do, so neither side's document runs across it.
        .onGeometryChange(for: Double?.self) { geometry in
            DisplayFoldLayout.splitFraction(dividingAt: DisplayFolds.activeDivisions(in: geometry),
                                            splitLengthPoints: direction == .sideBySide ? geometry.size.width : geometry.size.height,
                                            dividerThicknessPoints: SplitDivider.thickness, direction: direction,
                                            allowedRange: TabLayout.splitFractionRange)
        } action: { fraction in foldFraction = fraction }
    }

    private func divider(between groups: [TabGroup], direction: SplitDirection, fraction: Double) -> some View {
        SplitDivider(direction: direction, fraction: fraction, isHeldByFold: foldFraction != nil) { translation in
            _ = dividerDrag.change(translation: translation, availableLength: splitLength.shared, layoutFraction: workspace.layout.splitFraction,
                                   overshoot: .current)
        } endDrag: { velocity in
            releaseDivider(velocity: velocity, availableLength: splitLength.shared, groups: groups)
        } setFraction: { fraction in
            // A double tap centres the divider: on the iPad it travels there, as it does when a finger lets go of it.
            withAnimation(GraphiteMotion.commandAnimation(for: .thrown)) { workspace.layout.splitFraction = fraction }
        }
    }

    /// Lets go of the divider. On the iPad and the iPhone it lands, with the finger's speed, on the nearest of a third, a
    /// half and two thirds of where the finger was taking it, or closes the side it was pulled over and flicked past
    /// (`SplitDividerRelease`); the Mac keeps it where the pointer let go.
    private func releaseDivider(velocity: CGFloat, availableLength: CGFloat, groups: [TabGroup]) {
        #if canImport(UIKit)
        guard let releasedFraction = dividerDrag.fraction, groups.count > 1 else {
            _ = dividerDrag.end()
            return
        }
        let length = Double(availableLength), speed = Double(velocity)
        switch SplitDividerRelease.decide(releasedAt: releasedFraction, velocityPointsPerSecond: speed, availableLength: length,
                                          allowedRange: TabLayout.splitFractionRange) {
        case .settle(let restingFraction):
            let springVelocity = SplitDividerRelease.springVelocity(from: releasedFraction, to: restingFraction,
                                                                    velocityPointsPerSecond: speed, availableLength: length)
            withAnimation(GraphiteMotion.thrown(relativeVelocity: springVelocity)) {
                _ = dividerDrag.end()
                workspace.layout.splitFraction = restingFraction
            }
        case .close(let side):
            // The divider stays where it was let go while the side saves its tabs; a side whose tabs cannot be saved
            // stays open, and the divider goes back.
            let closingGroupID = side == .first ? groups[0].id : groups[1].id
            Task {
                await workspace.closeGroup(closingGroupID)
                withAnimation(GraphiteMotion.animation(for: .thrown)) { _ = dividerDrag.end() }
            }
        }
        #else
        if let draggedFraction = dividerDrag.end() { workspace.layout.splitFraction = draggedFraction }
        #endif
    }

    private func pane(for group: TabGroup) -> some View {
        TabGroupPane(workspace: workspace, group: group, isFocused: group.id == workspace.layout.focusedGroupID,
                     showsBothGroups: showsBothGroups, showsLinksInspector: $showsLinksInspector,
                     create: create, showQuickSwitcher: showQuickSwitcher, showsTabBar: showsTabBar)
            .id(group.id)
            #if canImport(UIKit)
            // The side that opens fades in; the one that stays takes its new width at once, so its text is laid out once
            // and not for every frame of a slide. A side that closes is gone at once.
            .modifier(OpeningSideFade(fadesIn: hasShownPanes))
            // Only the touch observer reads the frames, and only on the iPad: the Mac kept a frame that changed at every
            // frame of a sidebar's slide, and each change updated the panes.
            .onGeometryChange(for: CGRect.self) { geometry in geometry.frame(in: .global) } action: { frame in groupFrames[group.id] = frame }
            .onDisappear { groupFrames[group.id] = nil }
            #endif
    }
}

#if canImport(UIKit)
/// Fades a side of the split in as it opens. A transition did not: the split changes without an animation, which would slide
/// the side that stays, and SwiftUI then showed the new side at once, also with an animation of the transition's own (seen in
/// the simulator, 2026-12-24).
private struct OpeningSideFade: ViewModifier {
    let fadesIn: Bool
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .opacity(isShown || !fadesIn ? 1 : 0)
            .onAppear {
                guard fadesIn else { return isShown = true }
                withAnimation(GraphiteMotion.animation(for: .surface)) { isShown = true }
            }
    }
}
#endif

/// The length of the documents area along its split, in points.
@MainActor
private final class SplitLength {
    var points: CGFloat = 0
    /// What the divider leaves the two sides.
    var shared: CGFloat { SplitSidesLayout.availableLength(of: points, dividerThickness: SplitDivider.thickness) }
}

/// One side of the split: its tabs, and the active tab's document.
private struct TabGroupPane: View {
    @Bindable var workspace: WorkspaceModel
    let group: TabGroup
    let isFocused: Bool
    let showsBothGroups: Bool
    @Binding var showsLinksInspector: Bool
    @UnchangingAction var create: (CreationRequest) -> Void
    @UnchangingAction var showQuickSwitcher: () -> Void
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

    private var isLibraryOverDocuments: Bool { showsLibraryHome && library?.isShownAsHome == true }

    /// The first side's bar leads with the library's home button in Library mode (`TabBar.showsLibraryHome`).
    private var showsLibraryHomeButton: Bool {
        workspace.preferences.library.presentation == .library && workspace.layout.groups.first?.id == group.id
    }

    private func openFromLibrary(_ path: VaultPath, library: LibraryModel) {
        workspace.focusGroup(group.id)
        let placement = workspace.libraryOpeningPlacement
        library.leaveHome()
        Task { await workspace.open(path, placement: placement) }
    }
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideBarsEdge) private var sideBarsEdge
    /// This side's width, which decides whether its tab bar has room for Write, Undo and
    /// Redo, kept as its band (`DocumentToolbarLayout.widthBand`).
    @State private var width: CGFloat?

    var body: some View {
        let tab = group.activeTab
        let usesControlRow = usesDocumentControlRowSetting ?? DocumentToolbarLayout.usesControlRow(detailWidth: nil, horizontalSizeClass: horizontalSizeClass)
        let showsOwnTabBar = showsTabBar && TabBarVisibility.isShown(on: SettingsDevice.current, tabCount: group.tabs.count, isSplit: workspace.layout.isSplit,
                                                                     isStacked: group.isStacked, showsLibraryHome: showsLibraryHomeButton,
                                                                     holdsDocumentControls: usesControlRow, barsStandOnSide: sideBarsEdge != nil)
        let showsDocumentControlsInTabBar = DocumentToolbarLayout.showsControlsInTabBar(usesControlRow: usesControlRow, showsTabBar: showsOwnTabBar,
                                                                                        tabBarWidth: width, on: SettingsDevice.current)
        VStack(spacing: 0) {
            if showsOwnTabBar {
                TabBar(workspace: workspace, group: group, isFocused: isFocused, showsBothGroups: showsBothGroups,
                       showsDocumentControls: showsDocumentControlsInTabBar)
                Hairline()
            }
            if let library, isLibraryOverDocuments {
                libraryHome(library)
            } else {
                ConflictVersionsBanner(workspace: workspace, path: tab.path)
                tabDocuments(activeTab: tab, showsTabBar: showsOwnTabBar)
                .environment(\.showsDocumentControlsInTabBar, showsDocumentControlsInTabBar)
                // The area the tab overview's thumbnail of this side is captured from.
                .background {
                    if let tabOverview { TabThumbnailArea(groupID: group.id, thumbnails: tabOverview.thumbnails) }
                }
                .onChange(of: TabLoadKey(tabID: tab.id, path: tab.path), initial: true) { captureThumbnailOnceSettled(tab) }
            }
        }
        // The commands on the file in front leave a document under the library alone. The second side, which the library
        // never covers, says nothing.
        .onChange(of: isLibraryOverDocuments, initial: true) { _, isCovered in
            if workspace.layout.groups.first?.id == group.id { workspace.isLibraryOverFirstSide = isCovered }
        }
        // Choosing a tab or opening a file on this side steps back from the library.
        .onChange(of: group.activeTabID) { library?.leaveHome() }
        .onChange(of: workspace.openDocumentChoiceCount) { library?.leaveHome() }
        .onChange(of: group.activeTab.path) { if group.activeTab.path != nil { library?.leaveHome() } }
        .onChange(of: group.activeTab.coreView) { if group.activeTab.coreView != nil { library?.leaveHome() } }
        .onGeometryChange(for: CGFloat.self) { geometry in DocumentToolbarLayout.widthBand(of: geometry.size.width) } action: { band in width = band }
        .onDisappear { tabOverview?.cancelSettledCapture(ofGroup: group.id) }
        #if !canImport(UIKit)
        // A click anywhere on this side focuses it, so the toolbar and new files follow.
        .simultaneousGesture(TapGesture().onEnded { workspace.focusClickedSide(group.id) })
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
                    }, isBesideDocument: showsBothGroups)
    }

    /// Every tab side by side when the side is stacked, as Obsidian's stacked tabs. Otherwise
    /// one view for whichever tab is active, not one per tab: a note's pane, and the toolbar it
    /// declares, stay when another note's tab is chosen, so the window's toolbar items are
    /// updated in place rather than made again.
    @ViewBuilder fileprivate func tabDocuments(activeTab tab: WorkspaceTab, showsTabBar: Bool) -> some View {
        if group.isStacked && showsTabBar {
            StackedTabsView(group: group, isFocused: isFocused, actions: workspace.stackedTabActions(inGroup: group.id)) { stackedTab, isActive in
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
    /// Where a tab dragged over the row would go.
    @State private var insertionMark = TabInsertionMark()
    /// The tabs' places, measured as they are laid out.
    @State private var tabRowGeometry = TabRowGeometry()
    /// The widest a tab gets in the row's width. Kept rather than the width, which changes at every step of a resize.
    @State private var maximumTabWidth = TabRowGeometry.maximumTabWidth
    /// The room of the tab last closed with the pointer, until the pointer leaves the row.
    @State private var closedTabRoom: ClosedTabRoom?
    @State private var isPointerOverTabs = false
    @Environment(\.accent) private var accent
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
    nonisolated private static let tabsInset: CGFloat = 8
    private static let tabSpacing: CGFloat = 2
    private static let tabsCoordinateSpaceName = "TabRow"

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
        // A bar of fixed height, kept to the largest standard text size as the phone's bars are, with the Large Content
        // Viewer on a long press: at the accessibility sizes the tab's title grew past the bar and read "Start…", while the
        // Undo and Redo arrows grew larger than the buttons beside them (second persona review, 2026-12-11).
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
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
        let tabIDs = group.tabs.map(\.id)
        return ScrollViewReader { scrollProxy in
            ScrollView(.horizontal, showsIndicators: false) {
                tabs(tabIDs)
            }
            // Past the last tab, a dropped tab goes to the end.
            .dropDestination(for: TabTransfer.self) { items, _ in moveDroppedTabs(items, to: group.tabs.count) } isTargeted: { isTargeted in
                insertionMark.dragChanged(over: group.tabs.count, isTargeted: isTargeted)
            }
            .onHover { isOver in
                isPointerOverTabs = isOver
                if !isOver, closedTabRoom != nil { withAnimation(GraphiteMotion.animation(for: .control)) { closedTabRoom = nil } }
            }
            .onGeometryChange(for: CGFloat.self) { geometry in
                TabRowGeometry.maximumTabWidth(inRowOfWidth: geometry.size.width, inset: Self.tabsInset)
            } action: { width in maximumTabWidth = width }
            .onChange(of: tabIDs) { _, shownTabIDs in tabRowGeometry.keepExtents(ofTabs: shownTabIDs) }
            .onChange(of: group.activeTabID) { _, activeTabID in
                #if os(macOS)
                // A tab clicked, or the next one coming under the pointer that closed another, stays under the pointer.
                scrollProxy.scrollTo(activeTabID)
                #else
                withAnimation(GraphiteMotion.animation(for: .control)) { scrollProxy.scrollTo(activeTabID, anchor: .center) }
                #endif
            }
            // A restored side opens with its active tab in view, once the bar has its width.
            .task(id: group.id) {
                await Task.yield()
                scrollProxy.scrollTo(group.activeTabID, anchor: .center)
            }
            // The row narrows when a split, the right sidebar or the document's Undo, Redo and
            // Write buttons take room beside it: the active tab is brought back into view, else
            // its title and close button stayed hidden past the row's new end (HUNT-336). Only when it no longer fits: a
            // window being resized changes the width at every step.
            .onScrollGeometryChange(for: TabRowViewport.self) { scroll in
                TabRowViewport(offset: scroll.contentOffset.x + scroll.contentInsets.leading, width: scroll.containerSize.width)
            } action: { previousViewport, viewport in
                guard viewport.width != previousViewport.width,
                      tabRowGeometry.needsScroll(toShow: group.activeTabID, in: viewport.shownRange) else { return }
                scrollProxy.scrollTo(group.activeTabID)
            }
        }
    }

    private func tabs(_ tabIDs: [UUID]) -> some View {
        HStack(spacing: Self.tabSpacing) {
            ForEach(Array(group.tabs.enumerated()), id: \.element.id) { position, tab in
                tabItem(tab, at: position, among: tabIDs)
            }
        }
        .padding(.horizontal, Self.tabsInset)
        .frame(maxHeight: .infinity)
        .coordinateSpace(.named(Self.tabsCoordinateSpaceName))
        // A tab opened, closed or moved: its neighbours slide, at once on the Mac.
        .animation(GraphiteMotion.commandAnimation(for: .control), value: tabIDs)
    }

    private func tabItem(_ tab: WorkspaceTab, at position: Int, among tabIDs: [UUID]) -> some View {
        TabItem(tab: tab, title: workspace.title(ofTab: tab), isActive: tab.id == group.activeTabID && !isLibraryHomeShown,
                marksFocus: isFocused && showsBothGroups, position: position, count: group.tabs.count,
                activate: { library?.leaveHome(); workspace.chooseTab(tab.id) },
                close: { closeFromRow(tab.id) },
                maximumWidth: maximumTabWidth, heldWidth: closedTabRoom?.heldWidth(ofTab: tab.id, among: tabIDs))
            .onGeometryChange(for: CGRect.self) { geometry in geometry.frame(in: .named(Self.tabsCoordinateSpaceName)) } action: { frame in
                tabRowGeometry.setExtent(frame, ofTab: tab.id)
            }
            .overlay { insertionLine(at: position) }
            .tabContextMenu { tabMenu(for: tab) } preview: {
                TabFilePreview(title: workspace.title(ofTab: tab), path: tab.path,
                               reading: { [workspace, dynamicTypeSize] in workspace.linkPreviewReading(at: dynamicTypeSize) })
            }
            .draggable(TabTransfer(tab: tab, vaultIdentifier: workspace.currentVaultIdentifier), contentType: .graphiteTab,
                       opening: tab.path.map { path in .showing(path, inVault: workspace.currentVaultIdentifier) }) {
                tabLabel(tab).padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
            // A tab dropped on another goes before it.
            .dropDestination(for: TabTransfer.self) { items, _ in moveDroppedTabs(items, to: position) } isTargeted: { isTargeted in
                insertionMark.dragChanged(over: position, isTargeted: isTargeted)
            }
            .accessibilityShowsLargeContentViewer { tabLabel(tab) }
            .id(tab.id)
    }

    /// Closes a tab by its own button, VoiceOver's action or the middle button. Under the pointer, the next tab takes its room.
    private func closeFromRow(_ tabID: UUID) {
        if isPointerOverTabs { closedTabRoom = ClosedTabRoom(closing: tabID, among: group.tabs.map(\.id), geometry: tabRowGeometry) }
        Task { await workspace.closeTab(tabID) }
    }

    /// The line between two tabs where a dragged one would go: before the tab at `position`, or after the last one.
    @ViewBuilder private func insertionLine(at position: Int) -> some View {
        let isBefore = insertionMark.position == position
        let isAfterLast = position == group.tabs.count - 1 && insertionMark.position == group.tabs.count
        if isBefore || isAfterLast {
            let lineWidth: CGFloat = 2
            Capsule().fill(accent).frame(width: lineWidth)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: isBefore ? .leading : .trailing)
                .offset(x: (isBefore ? -1 : 1) * Self.tabSpacing)
                .allowsHitTesting(false)
        }
    }

    /// The tab's title and its document's symbol: what a dragged tab shows, and the Large Content Viewer's.
    private func tabLabel(_ tab: WorkspaceTab) -> some View {
        Label(workspace.title(ofTab: tab), systemImage: tab.path.map { path in DocumentKind(path: path).systemImage } ?? "doc")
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
            // The number of open tabs in a square, as the iPhone's and a narrow iPad's bars show it.
            Button { showTabOverview?.show() } label: { TabCountLabel(count: workspace.openTabCount) }
                .disabled(showTabOverview == nil)
                .help("Show All Tabs", command: .showTabOverview)
                .contextMenu { groupMenu }
            Button("New Tab", systemImage: "plus") { workspace.openNewTab(inGroup: group.id) }
                .help("New Tab", command: .newTab)
            if layout.isSplit && !showsBothGroups {
                // Only one side fits; this shows the other one.
                Button("Show Other Side", systemImage: layout.splitDirection == .sideBySide ? "arrow.left.arrow.right" : "arrow.up.arrow.down") {
                    workspace.focusOtherSide()
                }
                .help("Show Other Side", command: .focusOtherSide)
            } else if layout.isSplit {
                Button("Close This Side", systemImage: "xmark.rectangle") { Task { await workspace.closeGroup(group.id) } }
                    .help("Close This Side", command: .closeThisSide)
                    .contextMenu { splitButtons }
            } else {
                Button("Split Right", systemImage: "rectangle.split.2x1") { workspace.splitRight() }
                    .help("Split Right", command: .splitRight)
                    .contextMenu { splitButtons }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(QuietIconButtonStyle())
    }

    @ViewBuilder private var groupMenu: some View {
        Section {
            ForEach(group.tabs) { tab in
                Button { workspace.chooseTab(tab.id) } label: {
                    if tab.id == group.activeTabID { Label(workspace.title(ofTab: tab), systemImage: "checkmark") } else { Text(workspace.title(ofTab: tab)) }
                }
            }
        }
        Button(group.isStacked ? "Unstack Tabs" : "Stack Tabs", systemImage: group.isStacked ? "rectangle" : "rectangle.stack") {
            withAnimation(GraphiteMotion.commandAnimation(for: .control)) { workspace.toggleStackedTabs(inGroup: group.id) }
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
            .disabled(!group.hasOtherTabsToClose(keeping: tab.id))
        if let path = tab.path { OpenInNewWindowButton { Task { await workspace.open(path, placement: .newWindow) } } }
        Divider()
        Button(tab.isPinned ? "Unpin" : "Pin", systemImage: tab.isPinned ? "pin.slash" : "pin") { workspace.togglePin(tab.id) }
        Button(moveTitle, systemImage: moveSymbol) { workspace.moveTabToOtherGroup(tab.id) }
        .disabled(!layout.isSplit && group.tabs.count == 1 && tab.path == nil && tab.coreView == nil)
        if let path = tab.path {
            Divider()
            Button("Reveal in Sidebar", systemImage: "scope") {
                workspace.chooseTab(tab.id)
                workspace.revealCurrentFile()
            }
            RevealInFinderButton(path: path, vaultRoot: workspace.folderAccess?.root)
            Button("Rename…", systemImage: "pencil") { workspace.requestRename(path) }
            CommunityPluginFileActionsButton(host: workspace.communityPlugins, path: path, source: "tab-header", actInWindow: { workspace.pluginsActingHere() })
        }
    }
}

/// A muted icon button with a faint fill while pressed, for the small buttons of bars
/// outside the window's toolbar. It is drawn 36 points square and takes touches over the
/// bar's whole 44-point height; on the Mac, whose bar is 32 points, it is the Mac's control size.
struct QuietIconButtonStyle: ButtonStyle {
    #if os(macOS)
    private static let side = GraphiteChrome.minimumTarget
    private static let touchOutset: CGFloat = 0
    #else
    private static let side: CGFloat = 36
    private static let touchOutset: CGFloat = 4
    #endif

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15))
            .foregroundStyle(.secondary)
            .frame(width: Self.side, height: Self.side)
            .background(configuration.isPressed ? GraphiteChrome.selectedFill : Color.clear,
                        in: RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous))
            .contentShape(Rectangle().inset(by: -Self.touchOutset))
            // The iPad's pointer lights the drawn square, as it does the toolbar's buttons.
            .pointerHoverHighlight(in: RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous))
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
    @UnchangingAction var create: (CreationRequest) -> Void
    @UnchangingAction var showQuickSwitcher: () -> Void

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
            .overlay { if document.isOpening && !isLoadingFirstFile { DelayedProgressView() } }
            .overlay { TabLoadingCover(isLoading: isLoadingFirstFile, earlierWait: restoringWait) }
            // A file that opens in a new tab comes to the front once it is there; a slow one shows here that it is on its way.
            .overlay { if isFocused && workspace.documentsOnTheirWay.tabFilledBehindTheFront != nil { DelayedProgressView() } }
            .task(id: TabLoadKey(tabID: tab.id, path: tab.path)) {
                // A file opened in a tab that showed a plugin's view replaces the view, which closes.
                if tab.path != nil, let pluginViewIdentifier = document.pluginViewIdentifier {
                    document.pluginViewIdentifier = nil
                    workspace.communityPlugins.closeView(pluginViewIdentifier)
                }
                if tab.path != nil { document.restorablePluginView = nil }
                await workspace.loadDocumentIfNeeded(for: tab.id)
                workspace.giveKeyboardAfterLoading(tabID: tab.id)
            }
    }

    /// The wait that began while the vault opened, for the tab it opens on.
    private var restoringWait: DocumentsOnTheirWay? {
        workspace.documentsOnTheirWay.tabBeingRestored == tab.id ? workspace.documentsOnTheirWay : nil
    }

    /// Whether the tab waits for its file with nothing of it, or of the one before, to show.
    private var isLoadingFirstFile: Bool {
        guard let path = tab.path, document.loadedPath != path, document.loadFailure?.path != path else { return false }
        return !(document.isOpening && document.loadedPath != nil)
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
            PDFPane(session: session, viewer: document.pdfViewer, isFocused: isFocused, focus: { workspace.activateTab(tab.id) },
                    linkActions: pdfLinkActions(for: path), isRecording: workspace.isRecordingInAnyWindow) { location in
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
                                     open: { target in workspace.open(target, fromTab: tab.id) },
                                     filesChanged: { paths in workspace.filesSavedOutsideEditors(paths) },
                                     modelCache: document.baseModelCache,
                                     viewRequestApplied: { document.baseViewRequest = nil })
                    .environment(\.communityPluginCodeBlocks, workspace.communityPlugins.hostWhilePluginsAreOn)
                    .environment(\.communityPluginsTurnOnOffer, workspace.communityPlugins.turnOnOfferWhilePluginsAreOff)
                    .environment(\.propertySuggestionLookup, workspace.propertySuggestionLookup).environment(\.baseNoteServices, workspace.baseNoteServices)
                }
            case .media:
                RecordingTabView(path: path, location: location, players: document.recordingPlayers)
            case .image, .pdf:
                // A PDF reaches here only when it is a Graphite drawing (see WorkspaceModel.load).
                // Drawn again when its own file changes, or a file that cannot be told by name (HUNT-426).
                ImagePane(location: location, path: path, drawingVersion: workspace.fileVersion(of: path), isFocused: isFocused, editDrawing: {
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

/// A recording or a video in a tab of its own.
private struct RecordingTabView: View {
    let path: VaultPath
    let location: URL
    /// The tab's player, which a link to a time in the recording may have made and moved before this view shows it.
    let players: ReadingMediaPlayers

    var body: some View {
        // One player per file: its playback, size and duration are not carried over
        // when the tab opens another recording or video.
        Group {
            if DocumentKind.audioFileExtensions.contains(path.fileExtension) {
                EmbeddedAudioPlayer(location: location, name: path.name)
            } else {
                EmbeddedMediaPlayer(location: location)
            }
        }
        .environment(\.readingMediaPlayers, players)
        .onDisappear { players.release(location) }
        .id(path)
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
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
            copyTextLink: { linkedText in
                Task { Pasteboard.copy(await workspace.pdfTextLink(to: pdf, linkedText, showsText: true, for: note?.path)) }
            },
            copyQuote: { quotedText in
                Task { Pasteboard.copy(PDFCitation.quote(quotedText.text, link: await workspace.pdfTextLink(to: pdf, quotedText, showsText: false, for: note?.path))) }
            },
            quoteInNote: note.map { note in
                { quotedText in
                    Task {
                        let quote = PDFCitation.quote(quotedText.text, link: await workspace.pdfTextLink(to: pdf, quotedText, showsText: false, for: note.path))
                        // At the cursor once the person has placed it; else at the end, so
                        // quotes collect in reading order.
                        let endOfNote = NSRange(location: (note.text as NSString).length, length: 0)
                        note.insertBlock(quote, at: note.hasPlacedCursor ? nil : endOfNote, separatedByBlankLines: true)
                        await workspace.saveInsertion(in: note)
                    }
                }
            },
            noteName: note.map { note in workspace.preferences.displayName(for: note.path) },
            liveView: liveViewActions(ofPDF: pdf, besideNote: note),
            addImageToNote: note.map { note in
                { pngData, name in Task { await workspace.addLassoPicture(pngData, named: name, to: note) } }
            },
            sectionLinks: sectionLinkActions(besidePDF: pdf),
            newLinkedNote: document.pdfSession.map { session in
                { pageIndex in Task { await workspace.createLinkedNote(for: pdf, pageIndex: pageIndex, in: session) } }
            },
            markNotes: PDFMarkNoteActions(indexVersion: { workspace.indexVersion }, linksToMarks: { await workspace.linksToPlaces(in: pdf) },
                                          open: { link in Task { await workspace.open(link.note, at: link.match, placement: workspace.placementBeside) } }))
    }

    /// Live views of parts of the PDF's pages, for the note on the other side when there is one.
    private func liveViewActions(ofPDF pdf: VaultPath, besideNote note: MarkdownSession?) -> PDFLiveViewActions {
        let workspace = workspace
        return PDFLiveViewActions(
            embed: { place in await workspace.pdfLiveViewEmbed(of: pdf, place, for: note?.path) },
            addToNote: note.map { note in
                { place in
                    Task {
                        let embed = await workspace.pdfLiveViewEmbed(of: pdf, place, for: note.path)
                        let endOfNote = NSRange(location: (note.text as NSString).length, length: 0)
                        note.insertBlock(embed, at: note.hasPlacedCursor ? nil : endOfNote, separatedByBlankLines: true)
                        await workspace.saveInsertion(in: note)
                    }
                }
            },
            noteName: note.map { note in workspace.preferences.displayName(for: note.path) })
    }

    /// Keeps the PDF's pictures of notes' sections up to date (`PDFSectionPictureRefresh`).
    fileprivate func sectionPictureRefresh(for session: PDFSession) -> some View {
        PDFSectionPictureRefresh(indexVersion: { [workspace] in workspace.indexVersion }, session: session, actions: sectionLinkActions())
    }

    /// The workspace's part in the sections of notes a PDF's pages link to.
    fileprivate func sectionLinkActions(besidePDF pdf: VaultPath? = nil) -> PDFSectionLinkActions {
        let workspace = workspace
        return PDFSectionLinkActions(vaultRoot: workspace.folderAccess?.root,
                                     prepare: { link in try await workspace.preparedSectionPicture(for: link) },
                                     currentDigest: { link in await workspace.currentSectionTextDigest(for: link) },
                                     open: { link in Task { await workspace.openSection(link) } },
                                     openAddress: { url in Task { await workspace.openSectionAddress(url) } },
                                     openNeighbour: { address in
                                         guard let pdf else { return }
                                         Task { await workspace.openNeighbour(at: address, ofPDF: pdf) }
                                     })
    }
}

/// A new tab, as Obsidian shows it: a short column of quiet links to create or find a
/// file, then recent files. It fits a phone's width, where a row of buttons did not.
private struct EmptyTabView: View {
    @Bindable var workspace: WorkspaceModel
    let tabID: UUID
    @UnchangingAction var create: (CreationRequest) -> Void
    @UnchangingAction var showQuickSwitcher: () -> Void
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
                    action("New Note", shortcut: shownShortcut(.newNote)) { focusThen { create(CreationRequest(kind: .note)) } }
                    // The Mac shows a notebook but cannot write in it, so it does not offer to make one (`canBeEditedOnThisDevice`).
                    if CreationKind.notebook.canBeEditedOnThisDevice {
                        action("New Notebook") { focusThen { create(CreationRequest(kind: .notebook)) } }
                    }
                    if workspace.preferences.isEnabled(.bases) {
                        action("New Base") { focusThen { create(CreationRequest(kind: .base)) } }
                    }
                    if workspace.preferences.isEnabled(.canvas) {
                        action("New Canvas") { focusThen { create(CreationRequest(kind: .canvas)) } }
                    }
                    action("Open Quick Switcher…", shortcut: shownShortcut(.quickSwitcher)) { focusThen(showQuickSwitcher) }
                    if canClose {
                        action("Close Tab", shortcut: shownShortcut(.closeTab)) { Task { await workspace.closeTab(tabID) } }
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
