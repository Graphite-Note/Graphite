/**
 * File: TabLayout.swift
 * ---------------------
 * Layer: Core
 * Description: The open tabs, in one group or two side by side or one above the other, and how opening, closing and
 *              moving them changes the layout.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.13
 * Date: 23/12/2026
 */

import Foundation

/// One tab: the file it shows (none in a new tab), whether it is pinned, and its own back
/// and forward history, as each tab has in Obsidian.
public struct WorkspaceTab: Identifiable, Equatable, Sendable {
    /// The views of Obsidian's core plugins that a tab shows in place of a file, named as
    /// Obsidian names their view types.
    public enum CoreView: String, Sendable {
        /// The whole vault's graph.
        case graph
    }

    public let id: UUID
    public fileprivate(set) var path: VaultPath?
    /// A pinned tab keeps its file: opening another file from it uses a new tab.
    public fileprivate(set) var isPinned: Bool
    public fileprivate(set) var history: NavigationHistory
    /// The core plugin view the tab shows in place of a file; nil for a file's tab and for
    /// an empty one. The tab keeps it as files are opened from it, as a pinned tab keeps
    /// its file.
    public fileprivate(set) var coreView: CoreView?

    init(path: VaultPath? = nil, isPinned: Bool = false, coreView: CoreView? = nil) {
        id = UUID()
        self.path = path
        self.isPinned = isPinned
        self.coreView = path == nil ? coreView : nil
        history = NavigationHistory()
        if let path { history.visit(path) }
    }

    /// Whether a file opened "here" may replace what the tab shows.
    var takesFilesOpenedHere: Bool { !(isPinned && path != nil) && coreView == nil }
}

/// The tabs of one side of the split. A group always has at least one tab.
public struct TabGroup: Identifiable, Equatable, Sendable {
    public let id: UUID
    public fileprivate(set) var tabs: [WorkspaceTab]
    public fileprivate(set) var activeTabID: UUID
    /// Obsidian's "Stack tabs": the group shows its tabs side by side as sliding panes
    /// (`StackedPaneGeometry`) rather than the active tab alone.
    public fileprivate(set) var isStacked = false

    fileprivate init(tabs: [WorkspaceTab], activeTabID: UUID? = nil) {
        id = UUID()
        let tabs = tabs.isEmpty ? [WorkspaceTab()] : tabs
        self.tabs = tabs
        self.activeTabID = activeTabID.flatMap { identifier in tabs.contains { tab in tab.id == identifier } ? identifier : nil } ?? tabs[0].id
    }

    public var activeTab: WorkspaceTab { tabs.first { tab in tab.id == activeTabID } ?? tabs[0] }
    public var activeTabIndex: Int { tabs.firstIndex { tab in tab.id == activeTabID } ?? 0 }

    /// Whether Close Other Tabs has a tab to close: pinned ones stay.
    public func hasOtherTabsToClose(keeping tabID: UUID) -> Bool { tabs.contains { tab in tab.id != tabID && !tab.isPinned } }
}

/// How the two sides of a split share the window: Obsidian's "Split right" puts them side by
/// side, its "Split down" one above the other.
public enum SplitDirection: String, Sendable {
    case sideBySide
    case aboveAndBelow
}

/// The open tabs, in one group or two, side by side or one above the other, as in Obsidian's
/// workspace after "Split right" or "Split down". Only the layout lives here; the documents
/// open in the tabs belong to the app.
///
/// A file is open in at most one tab of each side: opening it again on the side that shows it
/// switches to its tab. The two sides can show the same file, two views of one open document,
/// which the app keeps from saving over each other (one text for a note, one session for a PDF).
public struct TabLayout: Equatable, Sendable {
    public static let maximumGroupCount = 2
    public static let maximumClosedTabCount = 20
    /// The first group's share of the width (side by side) or of the height (one above the
    /// other), when split.
    public static let splitFractionRange = 0.25...0.75

    public private(set) var groups: [TabGroup]
    public private(set) var focusedGroupID: UUID
    public var splitFraction: Double {
        didSet { splitFraction = min(max(splitFraction, Self.splitFractionRange.lowerBound), Self.splitFractionRange.upperBound) }
    }
    /// How the two groups share the window when split. It is kept while there is one group,
    /// so a side opened again, by "Open to the right" or moving a tab, goes where the last
    /// split put it.
    public private(set) var splitDirection: SplitDirection = .sideBySide
    /// Files of recently closed tabs, the most recent last, for "Reopen closed tab".
    public private(set) var closedPaths: [VaultPath] = []
    /// The plugin views restored empty tabs showed (`SavedTabLayout.Tab.pluginView`), by tab;
    /// the app opens them again once their plugins load. Not part of `saved`.
    public private(set) var pluginViewsToRestore: [UUID: SavedTabLayout.PluginView] = [:]

    public init() {
        let group = TabGroup(tabs: [WorkspaceTab()])
        groups = [group]
        focusedGroupID = group.id
        splitFraction = 0.5
    }

    // MARK: Reading

    public var isSplit: Bool { groups.count > 1 }
    public var focusedGroup: TabGroup { groups.first { group in group.id == focusedGroupID } ?? groups[0] }
    public var activeTab: WorkspaceTab { focusedGroup.activeTab }
    public var allTabs: [WorkspaceTab] { groups.flatMap(\.tabs) }

    public func tab(withID identifier: UUID) -> WorkspaceTab? {
        allTabs.first { tab in tab.id == identifier }
    }

    public func group(containing tabID: UUID) -> TabGroup? {
        groups.first { group in group.tabs.contains { tab in tab.id == tabID } }
    }

    /// The tab showing a core plugin's view, if one does.
    public func tabID(showing coreView: WorkspaceTab.CoreView) -> UUID? {
        allTabs.first { tab in tab.coreView == coreView }?.id
    }

    /// The group other than `groupID`, when split.
    public func otherGroup(than groupID: UUID) -> TabGroup? {
        groups.first { group in group.id != groupID }
    }

    // MARK: Focus

    /// Makes the tab active in its group and its group focused.
    public mutating func focus(tabID: UUID) {
        guard let location = location(of: tabID) else { return }
        groups[location.groupIndex].activeTabID = tabID
        focusedGroupID = groups[location.groupIndex].id
    }

    /// Makes the tab active in its group without moving focus, as when a link shows a
    /// file already open on the other side.
    public mutating func activateWithoutFocus(tabID: UUID) {
        guard let location = location(of: tabID) else { return }
        groups[location.groupIndex].activeTabID = tabID
    }

    public mutating func focus(groupID: UUID) {
        guard groups.contains(where: { group in group.id == groupID }) else { return }
        focusedGroupID = groupID
    }

    /// Activates the next or previous tab of the focused group, wrapping around.
    public mutating func activateNeighborTab(forward: Bool) {
        let group = focusedGroup
        guard group.tabs.count > 1 else { return }
        let index = (group.activeTabIndex + (forward ? 1 : group.tabs.count - 1)) % group.tabs.count
        focus(tabID: group.tabs[index].id)
    }

    /// Activates the tab at `position` (zero-based) of the focused group; a position past
    /// the end activates the last tab, as ⌘9 does.
    public mutating func activateTab(atPosition position: Int) {
        let tabs = focusedGroup.tabs
        focus(tabID: tabs[min(max(position, 0), tabs.count - 1)].id)
    }

    // MARK: Adding tabs and groups

    /// Adds a tab after the active tab of the group (the focused group when nil), makes it
    /// active and focused, and returns it. `continuedHistory`, when given, is the new tab's
    /// history in place of a fresh one: the phone's Home closes the file it leaves for the file
    /// list with an empty tab in its place that goes on with the closed tab's history (HUNT-401),
    /// so the next file opened there is added after the closed one and Back from it goes to it.
    /// With `becomesActive` false the active tab stays in front, for a file that is loaded into the new
    /// tab first: an empty tab in front would show between the two files.
    @discardableResult
    public mutating func addTab(inGroup groupID: UUID? = nil, showing path: VaultPath? = nil, continuedHistory: NavigationHistory? = nil,
                                becomesActive: Bool = true) -> UUID {
        let groupIndex = groups.firstIndex { group in group.id == (groupID ?? focusedGroupID) } ?? 0
        var tab = WorkspaceTab(path: path)
        if let continuedHistory { tab.history = continuedHistory }
        groups[groupIndex].tabs.insert(tab, at: groups[groupIndex].activeTabIndex + 1)
        guard becomesActive else { return tab.id }
        groups[groupIndex].activeTabID = tab.id
        focusedGroupID = groups[groupIndex].id
        return tab.id
    }

    /// The tab a file opened "here" goes into: the active tab, or a new tab beside it when
    /// the active tab is pinned to a file or shows a core plugin's view. `becomesActive` as in `addTab`.
    public mutating func tabForOpeningHere(becomesActive: Bool = true) -> UUID {
        let tab = activeTab
        return tab.takesFilesOpenedHere ? tab.id : addTab(becomesActive: becomesActive)
    }

    /// The tab a file opened from `keptTabID` goes into while that tab keeps what it shows,
    /// as a note opened from the graph: the other side's active tab when split, else the tab
    /// beside it in its group, its right neighbor first. A new tab there when that tab is
    /// pinned or shows a view, or when there is none. The returned tab's group is focused.
    public mutating func tabForOpening(besideTab keptTabID: UUID) -> UUID {
        guard let location = location(of: keptTabID) else { return tabForOpeningHere() }
        if isSplit {
            let otherGroup = groups[location.groupIndex == 0 ? 1 : 0]
            focusedGroupID = otherGroup.id
            return otherGroup.activeTab.takesFilesOpenedHere ? otherGroup.activeTab.id : addTab(inGroup: otherGroup.id)
        }
        let tabs = groups[location.groupIndex].tabs
        let neighborIndices = [location.tabIndex + 1, location.tabIndex - 1].filter(tabs.indices.contains)
        if let neighborIndex = neighborIndices.first(where: { index in tabs[index].takesFilesOpenedHere }) {
            return tabs[neighborIndex].id
        }
        groups[location.groupIndex].activeTabID = keptTabID
        return addTab(inGroup: groups[location.groupIndex].id)
    }

    /// Shows a core plugin's view: focuses the tab that shows it, else shows it in
    /// `emptyTabID` when the app gives an empty tab to use, else in a new tab beside the
    /// active one. Returns the view's tab.
    @discardableResult
    public mutating func showCoreView(_ coreView: WorkspaceTab.CoreView, inEmptyTab emptyTabID: UUID? = nil) -> UUID {
        if let tabID = tabID(showing: coreView) {
            focus(tabID: tabID)
            return tabID
        }
        if let emptyTabID, let location = location(of: emptyTabID), groups[location.groupIndex].tabs[location.tabIndex].path == nil {
            groups[location.groupIndex].tabs[location.tabIndex].coreView = coreView
            focus(tabID: emptyTabID)
            return emptyTabID
        }
        let tabID = addTab()
        if let location = location(of: tabID) { groups[location.groupIndex].tabs[location.tabIndex].coreView = coreView }
        return tabID
    }

    /// Splits the layout in `direction`, as Obsidian's "Split right" and "Split down": with one
    /// group, opens the second (focused, with an empty tab); split the other way, turns the
    /// split so the two groups keep their tabs and focus; split this way already, focuses the
    /// other group, as Split right always did. Returns the group focused.
    @discardableResult
    public mutating func split(_ direction: SplitDirection) -> UUID {
        guard !isSplit || splitDirection == direction else {
            splitDirection = direction
            return focusedGroupID
        }
        splitDirection = direction
        return openOtherGroup()
    }

    /// Focuses the other group (on the right, or below), creating it with an empty tab when
    /// there is only one group, and returns it.
    @discardableResult
    public mutating func openOtherGroup() -> UUID {
        if let other = otherGroup(than: focusedGroupID) {
            focusedGroupID = other.id
            return other.id
        }
        let group = TabGroup(tabs: [WorkspaceTab()])
        groups.append(group)
        focusedGroupID = group.id
        return group.id
    }

    /// The tab a file opened "to the right" goes into: the other group's active tab when it
    /// is empty, else a new tab there. The other group is created when needed.
    public mutating func tabForOpeningInOtherGroup() -> UUID {
        let groupID = openOtherGroup()
        let active = focusedGroup.activeTab
        return active.path == nil && active.coreView == nil ? active.id : addTab(inGroup: groupID)
    }

    // MARK: Showing files

    /// Records that `tabID` now shows `path`. Following a link or choosing a file records
    /// it in the tab's history; going back or forward has already moved through it.
    public mutating func show(_ path: VaultPath, inTab tabID: UUID, recordsHistory: Bool) {
        guard let location = location(of: tabID) else { return }
        groups[location.groupIndex].tabs[location.tabIndex].path = path
        groups[location.groupIndex].tabs[location.tabIndex].coreView = nil
        if recordsHistory { groups[location.groupIndex].tabs[location.tabIndex].history.visit(path) }
    }

    /// The file going back (or forward) in the tab's history would show, without moving.
    public func historyTarget(ofTab tabID: UUID, forward: Bool) -> VaultPath? { historyTarget(ofTab: tabID, steps: forward ? 1 : -1) }

    /// Moves back or forward in the tab's history and returns the file to show there.
    public mutating func moveInHistory(ofTab tabID: UUID, forward: Bool) -> VaultPath? { moveInHistory(ofTab: tabID, steps: forward ? 1 : -1) }

    /// The file `steps` entries away in the tab's history (back when negative), without moving.
    public func historyTarget(ofTab tabID: UUID, steps: Int) -> VaultPath? { tab(withID: tabID)?.history.entry(steps: steps) }

    /// Moves `steps` entries in the tab's history at once and returns the file to show there.
    public mutating func moveInHistory(ofTab tabID: UUID, steps: Int) -> VaultPath? {
        guard let location = location(of: tabID) else { return nil }
        return groups[location.groupIndex].tabs[location.tabIndex].history.move(steps: steps)
    }

    /// Forgets a history entry that could not be opened.
    public mutating func removeFromHistory(inside path: VaultPath, ofTab tabID: UUID) {
        guard let location = location(of: tabID) else { return }
        groups[location.groupIndex].tabs[location.tabIndex].history.remove(inside: path)
    }

    public mutating func setPinned(_ isPinned: Bool, tabID: UUID) {
        guard let location = location(of: tabID) else { return }
        groups[location.groupIndex].tabs[location.tabIndex].isPinned = isPinned
    }

    // MARK: Closing

    /// Closes a tab. The tab to its right becomes active, else the one to its left. A group
    /// left without tabs closes when the layout is split, else it gets an empty tab.
    public mutating func closeTab(_ tabID: UUID) {
        guard let removedTab = removeTab(tabID) else { return }
        remember(closedPath: removedTab.path)
    }

    /// Closes every other unpinned tab of the tab's group, and returns the closed tabs.
    /// `onlyClosing`, when given, limits it to those tabs: the ones saved before closing,
    /// so a tab opened meanwhile is not closed unsaved.
    @discardableResult
    public mutating func closeOtherTabs(keeping tabID: UUID, onlyClosing allowedTabs: Set<UUID>? = nil) -> [UUID] {
        guard let group = group(containing: tabID) else { return [] }
        let closedTabs = group.tabs.filter { tab in tab.id != tabID && !tab.isPinned && allowedTabs?.contains(tab.id) != false }
        for tab in closedTabs { closeTab(tab.id) }
        focus(tabID: tabID)
        return closedTabs.map(\.id)
    }

    /// Closes a whole group and its tabs, and returns the closed tabs. The last group is
    /// left with one empty tab.
    @discardableResult
    public mutating func closeGroup(_ groupID: UUID) -> [UUID] {
        guard let group = groups.first(where: { group in group.id == groupID }) else { return [] }
        for tab in group.tabs {
            if let path = tab.path { remember(closedPath: path) }
        }
        if isSplit {
            groups.removeAll { candidate in candidate.id == groupID }
            focusedGroupID = groups[0].id
        } else {
            groups = [TabGroup(tabs: [WorkspaceTab()])]
            focusedGroupID = groups[0].id
        }
        return group.tabs.map(\.id)
    }

    /// The file of the most recently closed tab that is not open again and still exists,
    /// removed from the list. Paths passed over are dropped: a file open again needs no
    /// reopening, and one deleted elsewhere cannot be reopened.
    public mutating func popClosedPath(fileExists: (VaultPath) -> Bool) -> VaultPath? {
        while let path = closedPaths.popLast() {
            if !isOpenWhereReopened(path), fileExists(path) { return path }
        }
        return nil
    }

    /// Whether a closed tab's file can be reopened: some closed file is not open again. Whether
    /// it still exists is found out when it is reopened.
    public var canReopenClosedTab: Bool {
        closedPaths.contains { path in !isOpenWhereReopened(path) }
    }

    /// The tabs a window shows at once: each side's active tab, and every tab of a side whose
    /// tabs are stacked, since a stacked side shows its tabs side by side.
    public var shownTabIDs: Set<UUID> {
        Set(groups.flatMap { group in group.isStacked ? group.tabs.map(\.id) : [group.activeTabID] })
    }

    // MARK: Moving tabs

    /// Moves a tab into the other group, creating the split when there is only one group.
    public mutating func moveTabToOtherGroup(_ tabID: UUID) {
        guard let sourceGroup = group(containing: tabID), let tab = tab(withID: tabID) else { return }
        // A lone tab of a lone group has nowhere to come from: the split gets it, and the
        // group it leaves gets an empty tab.
        let destinationID = otherGroup(than: sourceGroup.id)?.id
        removeTab(tabID)
        let destinationIndex: Int
        if let destinationID, let index = groups.firstIndex(where: { group in group.id == destinationID }) {
            destinationIndex = index
            groups[index].tabs.insert(tab, at: groups[index].activeTabIndex + 1)
        } else {
            groups.append(TabGroup(tabs: [tab]))
            destinationIndex = groups.count - 1
        }
        groups[destinationIndex].activeTabID = tab.id
        focusedGroupID = groups[destinationIndex].id
    }

    /// Moves a tab to `position` in a group, as when its tab is dragged there.
    public mutating func moveTab(_ tabID: UUID, toGroup groupID: UUID, at position: Int) {
        guard let tab = tab(withID: tabID), let source = location(of: tabID),
              let destinationIndex = groups.firstIndex(where: { group in group.id == groupID }) else { return }
        if groups[source.groupIndex].id == groupID {
            var tabs = groups[destinationIndex].tabs
            tabs.remove(at: source.tabIndex)
            // Positions count the tabs before the move.
            let insertionIndex = min(max(position > source.tabIndex ? position - 1 : position, 0), tabs.count)
            tabs.insert(tab, at: insertionIndex)
            groups[destinationIndex].tabs = tabs
        } else {
            let destinationGroupID = groups[destinationIndex].id
            removeTab(tabID)
            guard let index = groups.firstIndex(where: { group in group.id == destinationGroupID }) else { return }
            groups[index].tabs.insert(tab, at: min(max(position, 0), groups[index].tabs.count))
        }
        focus(tabID: tabID)
    }

    // MARK: Files that moved or went away

    /// Follows a rename or move of a file or folder in every tab and history.
    public mutating func replacePrefix(_ oldPath: VaultPath, with newPath: VaultPath) {
        for groupIndex in groups.indices {
            for tabIndex in groups[groupIndex].tabs.indices {
                if let path = groups[groupIndex].tabs[tabIndex].path {
                    groups[groupIndex].tabs[tabIndex].path = (try? path.replacingPrefix(oldPath, with: newPath)) ?? path
                }
                groups[groupIndex].tabs[tabIndex].history.replacePrefix(oldPath, with: newPath)
            }
        }
        closedPaths = closedPaths.map { path in (try? path.replacingPrefix(oldPath, with: newPath)) ?? path }
    }

    /// Closes the tabs of a deleted file or folder and forgets it everywhere; returns the closed tabs.
    @discardableResult
    public mutating func removeTabs(inside removedPath: VaultPath) -> [UUID] {
        let removedTabs = allTabs.filter { tab in tab.path?.isInside(removedPath) == true }.map(\.id)
        for tabID in removedTabs { removeTab(tabID) }
        for groupIndex in groups.indices {
            for tabIndex in groups[groupIndex].tabs.indices {
                groups[groupIndex].tabs[tabIndex].history.remove(inside: removedPath)
            }
        }
        closedPaths.removeAll { path in path.isInside(removedPath) }
        return removedTabs
    }

    // MARK: Stacking

    /// Stacks or unstacks a group's tabs, as Obsidian's "Stack tabs" does for a tab group.
    public mutating func setStacked(_ isStacked: Bool, inGroup groupID: UUID) {
        guard let groupIndex = groups.firstIndex(where: { group in group.id == groupID }) else { return }
        groups[groupIndex].isStacked = isStacked
    }

    // MARK: Saving

    public var saved: SavedTabLayout {
        SavedTabLayout(groups: groups.map { group in
            SavedTabLayout.Group(tabs: group.tabs.map { tab in
                SavedTabLayout.Tab(path: tab.path?.rawValue, isPinned: tab.isPinned, coreView: tab.coreView?.rawValue)
            },
                                 activeTabIndex: group.activeTabIndex, isStacked: group.isStacked)
        }, focusedGroupIndex: groups.firstIndex { group in group.id == focusedGroupID } ?? 0, splitFraction: splitFraction,
           splitDirection: splitDirection)
    }

    /// Restores a saved layout. Tabs of files that no longer exist are left out, and a
    /// file is kept in its first tab of each side only.
    public init(saved: SavedTabLayout, fileExists: (VaultPath) -> Bool) {
        self.init()
        var restoredGroups: [TabGroup] = []
        var focusedGroupIndex = 0
        for (savedIndex, savedGroup) in saved.groups.prefix(Self.maximumGroupCount).enumerated() {
            var seenPaths = Set<VaultPath>()
            var tabs: [WorkspaceTab] = []
            var activeTabID: UUID?
            for (tabIndex, savedTab) in savedGroup.tabs.enumerated() {
                let path = savedTab.path.flatMap { rawPath in try? VaultPath(rawPath) }
                if savedTab.path != nil {
                    guard let path, fileExists(path), seenPaths.insert(path).inserted else { continue }
                }
                let coreView = savedTab.coreView.flatMap(WorkspaceTab.CoreView.init(rawValue:))
                // A pin keeps what a tab shows: a tab left with nothing to show is not pinned.
                let showsSomething = path != nil || coreView != nil || savedTab.pluginView != nil
                let tab = WorkspaceTab(path: path, isPinned: savedTab.isPinned && showsSomething, coreView: coreView)
                tabs.append(tab)
                if path == nil, let pluginView = savedTab.pluginView { pluginViewsToRestore[tab.id] = pluginView }
                if tabIndex <= savedGroup.activeTabIndex || activeTabID == nil { activeTabID = tab.id }
            }
            guard !tabs.isEmpty else { continue }
            if savedIndex == saved.focusedGroupIndex { focusedGroupIndex = restoredGroups.count }
            var group = TabGroup(tabs: tabs, activeTabID: activeTabID)
            group.isStacked = savedGroup.isStacked == true
            restoredGroups.append(group)
        }
        if !restoredGroups.isEmpty {
            groups = restoredGroups
            focusedGroupID = restoredGroups[min(focusedGroupIndex, restoredGroups.count - 1)].id
        }
        splitFraction = saved.splitFraction
        splitDirection = saved.splitDirection.flatMap(SplitDirection.init(rawValue:)) ?? .sideBySide
    }

    // MARK: Private

    private func location(of tabID: UUID) -> (groupIndex: Int, tabIndex: Int)? {
        for (groupIndex, group) in groups.enumerated() {
            if let tabIndex = group.tabs.firstIndex(where: { tab in tab.id == tabID }) { return (groupIndex, tabIndex) }
        }
        return nil
    }

    /// Removes a tab, keeping every group non-empty, and returns it.
    @discardableResult
    private mutating func removeTab(_ tabID: UUID) -> WorkspaceTab? {
        guard let location = location(of: tabID) else { return nil }
        let removedTab = groups[location.groupIndex].tabs.remove(at: location.tabIndex)
        if groups[location.groupIndex].tabs.isEmpty {
            if isSplit {
                let removedGroupID = groups[location.groupIndex].id
                groups.remove(at: location.groupIndex)
                if focusedGroupID == removedGroupID { focusedGroupID = groups[0].id }
            } else {
                let emptyTab = WorkspaceTab()
                groups[location.groupIndex].tabs = [emptyTab]
                groups[location.groupIndex].activeTabID = emptyTab.id
            }
        } else if groups[location.groupIndex].activeTabID == tabID {
            let tabs = groups[location.groupIndex].tabs
            groups[location.groupIndex].activeTabID = tabs[min(location.tabIndex, tabs.count - 1)].id
        }
        return removedTab
    }

    private mutating func remember(closedPath: VaultPath?) {
        guard let closedPath else { return }
        closedPaths.removeAll { path in path == closedPath }
        closedPaths.append(closedPath)
        if closedPaths.count > Self.maximumClosedTabCount { closedPaths.removeFirst(closedPaths.count - Self.maximumClosedTabCount) }
    }
}

/// A tab layout as saved between launches, per vault.
public struct SavedTabLayout: Codable, Equatable, Sendable {
    public struct Group: Codable, Equatable, Sendable {
        public var tabs: [Tab]
        public var activeTabIndex: Int
        /// True for a stacked group; absent otherwise, so layouts saved before stacking
        /// existed, and unstacked ones, read and write as they did.
        public var isStacked: Bool?
        public init(tabs: [Tab], activeTabIndex: Int, isStacked: Bool = false) {
            self.tabs = tabs
            self.activeTabIndex = activeTabIndex
            self.isStacked = isStacked ? true : nil
        }
    }

    public struct Tab: Codable, Equatable, Sendable {
        /// The file's vault path; nil for an empty tab.
        public var path: String?
        public var isPinned: Bool
        /// The community plugin view an empty tab showed, opened again when its plugin loads.
        public var pluginView: PluginView?
        /// The core plugin view a tab without a file showed (`WorkspaceTab.CoreView`, as
        /// `graph`). One this build does not know, saved by a newer one, restores an empty tab.
        public var coreView: String?
        public init(path: String?, isPinned: Bool, pluginView: PluginView? = nil, coreView: String? = nil) {
            self.path = path; self.isPinned = isPinned; self.pluginView = pluginView; self.coreView = coreView
        }
    }

    /// A community plugin's view as Obsidian's workspace keeps it: its type and the state
    /// the view gave (`getState`), which open it again.
    public struct PluginView: Codable, Equatable, Sendable {
        public var viewType: String
        /// The view's state as JSON.
        public var state: String
        public init(viewType: String, state: String) { self.viewType = viewType; self.state = state }
    }

    public var groups: [Group]
    public var focusedGroupIndex: Int
    public var splitFraction: Double
    /// `SplitDirection.aboveAndBelow`'s name for a split one above the other; absent for one
    /// side by side, so layouts saved before Split down existed read and write as they did.
    /// A name this build does not know, saved by a newer one, reads as side by side.
    public var splitDirection: String?
    /// Plugins' views in the sidebar, opened again unless their plugin opens them itself.
    public var sidebarPluginViews: [PluginView]?
    /// The type of the plugin view the sidebar showed, if it showed one.
    public var shownSidebarPluginViewType: String?

    public init(groups: [Group], focusedGroupIndex: Int, splitFraction: Double, splitDirection: SplitDirection = .sideBySide) {
        self.groups = groups
        self.focusedGroupIndex = focusedGroupIndex
        self.splitFraction = splitFraction
        self.splitDirection = splitDirection == .sideBySide ? nil : splitDirection.rawValue
    }
}
