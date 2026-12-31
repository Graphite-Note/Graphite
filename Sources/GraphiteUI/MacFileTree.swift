/**
 * File: MacFileTree.swift
 * -----------------------
 * Layer: UI
 * Description: The Mac's file tree on AppKit's outline view, with its dragging and dropping.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.15
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import GraphiteCore

/// The Mac's file tree: AppKit's outline view, as in Finder's and NetNewsWire's sidebars.
///
/// The outline view asks for a row only when it is about to show it, so a vault with tens of
/// thousands of files at its root lists at once. SwiftUI's list kept a view for every row on
/// the Mac: with 24,712 files at the root, the main thread stayed busy 7 to 10 s after the
/// vault opened (measured 2026-10-15). Folders list their contents when they first expand,
/// and again when the vault changes on disk while they are expanded.
struct MacFileTree: NSViewRepresentable {
    @Bindable var workspace: WorkspaceModel
    let typography: NoteTypography
    /// A file to show, with the folders above it expanded; set back to nil once shown.
    @Binding var fileToReveal: FileToReveal?
    let keptTree: KeptFileTree
    let requestCreation: (CreationKind, VaultPath) -> Void
    @Environment(\.noteIcons) private var noteIcons

    func makeCoordinator() -> FileTreeController {
        keptTree.controller(forVault: workspace.currentVaultIdentifier) { FileTreeController(workspace: workspace) }
    }

    func makeNSView(context: Context) -> NSScrollView { context.coordinator.enterSidebar() }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: FileTreeController) {
        coordinator.leaveSidebar()
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let controller = context.coordinator
        controller.requestCreation = requestCreation
        controller.noteIconImages.catalog = noteIcons
        // Read here, so a change to any of them updates the tree, and only to them.
        controller.update(FileTreeController.State(
            rootEntries: workspace.listings.rootEntries,
            expandedFolders: workspace.expandedFolders,
            selection: workspace.selection,
            directoryVersion: workspace.listings.everyFolderVersion,
            folderListingVersions: workspace.listings.folderVersions,
            sortOrder: workspace.vaultSettings.fileSortOrder,
            conflictedPaths: workspace.conflictVersions.conflictedPaths,
            showsFileExtensions: workspace.preferences.showsFileExtensions,
            typography: typography,
            noteIcons: noteIcons?.iconsByPath ?? [:]))
        // After the tree's state, so clearing the filter shows the tree as it now is.
        let filter = workspace.fileTreeContents.filter
        controller.filterExpansionChanged = { folder, expands in filter.setExpanded(folder, expands) }
        controller.showFilter(FilteredFileTree.Filter(isFiltering: filter.isFiltering, result: filter.result, expandedFolders: filter.expandedFolders))
        if let fileToReveal {
            controller.reveal(fileToReveal.path)
            DispatchQueue.main.async { if self.fileToReveal == fileToReveal { self.fileToReveal = nil } }
        }
    }
}

/// The outline view's data source and delegate.
@MainActor
final class FileTreeController: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
    /// What the tree shows, from the workspace.
    struct State: Equatable {
        var rootEntries: [VaultEntry] = []
        var expandedFolders: Set<VaultPath> = []
        var selection: VaultPath?
        var directoryVersion = 0
        var folderListingVersions: [VaultPath: Int] = [:]
        var sortOrder = FileSortOrder.alphabetical
        var conflictedPaths: Set<VaultPath> = []
        var showsFileExtensions = false
        var typography = NoteTypography.standard
        /// The notes' icons (`NoteIconCatalog`), empty in a vault without them.
        var noteIcons: [VaultPath: NoteIcon] = [:]
    }

    let noteIconImages = NoteIconImages()

    let workspace: WorkspaceModel
    var requestCreation: (CreationKind, VaultPath) -> Void = { _, _ in }
    /// The person opened or closed a folder while filtering, which the filter records (`FileTreeFilter`).
    var filterExpansionChanged: (VaultPath, Bool) -> Void = { _, _ in }
    private(set) var outlineView: FileTreeOutlineView?
    private(set) var scrollView: NSScrollView?
    /// Whether the sidebar shows the tree now, and the vault it was made for (`KeptFileTree`).
    var isInSidebar = false
    let vaultIdentifier: UUID?
    /// What the outline shows; while filtering, the tree's rows as they were before it.
    private(set) var state = State()
    /// The rows shown while the Files panel's filter narrows the tree, in place of the tree's own.
    private var filteredTree: FilteredFileTree?
    private var shownFilter = FilteredFileTree.Filter()
    /// The workspace's latest state while filtering, applied to the tree once the filter is cleared.
    var stateWhileFiltering: State?
    /// What the person picked last: the rows chosen in the tree, a folder revealed (`revealFolder`), or another file they
    /// opened. While the tree has the keyboard nothing else is ever highlighted (`showHighlight`), as its keys act on the
    /// highlight: with the open file's row highlighted in place of one deleted, moved or folded away, the next ⌘⌫ deleted
    /// that file.
    var pickedPaths: [VaultPath] = []
    /// Where the highlight was last, from which the arrow keys go on once nothing is highlighted.
    var rowLastHighlighted: Int?
    /// The rename or move made last, for the items picked to be found under their new paths.
    var latestMove: (path: VaultPath, newPath: VaultPath)?
    /// The vault the picked paths are of, and the tab that showed the open file: gone, it was closed.
    weak var storeOfPickedPaths: VaultStore?
    var tabOfOpenFile: UUID?
    /// The save of the items being dragged, with what stopped it.
    private var saveOfDraggedItems: Task<(any Error)?, Never>?
    private(set) var rootNodes: [FileTreeNode] = []
    /// Every node listed, by path, so a listing reuses the nodes already made.
    private(set) var nodesByPath: [VaultPath: FileTreeNode] = [:]
    /// A rename or a new item named in a row (`MacFileTreeNaming.swift`).
    var namingPhase = FileTreeNamingPhase.idle
    /// Making or renaming the item named last.
    var workOfLatestNaming: Task<Void, Never>?
    /// While a name is typed the rows stay as they are, so a listing does not take the field away: the latest
    /// state and the folders listed meanwhile are shown once the field is left.
    private var stateHeldWhileNaming: State?
    private var foldersToListAfterNaming: Set<VaultPath> = []
    /// Folders whose contents are being listed.
    private var foldersBeingListed: Set<VaultPath> = []
    /// Folders the person unfolded before their contents were listed: their rows slide in when they are.
    private var foldersUnfoldedUnlisted: Set<VaultPath> = []
    /// Folders that changed, or whose order changed, while they were being listed: the listing under way may have read
    /// them before, so they are listed once more after it.
    private var foldersToListAgain: Set<VaultPath> = []
    /// Set while the tree expands, folds or selects rows itself, so the delegate does not
    /// take that for the person's doing.
    var isApplyingState = false
    /// A file to show once the folders above it are listed.
    private var pendingReveal: VaultPath?
    var waitsToReveal: Bool { pendingReveal != nil }

    static let cellIdentifier = NSUserInterfaceItemIdentifier("FileTreeCell")
    /// The new item's row has a cell of its own, which no listed row reuses.
    static let newItemCellIdentifier = NSUserInterfaceItemIdentifier("FileTreeNewItemCell")
    static let vaultItemType = NSPasteboard.PasteboardType(UTType.graphiteVaultItem.identifier)

    init(workspace: WorkspaceModel) {
        self.workspace = workspace
        vaultIdentifier = workspace.currentVaultIdentifier
    }

    func makeScrollView() -> NSScrollView {
        let outlineView = FileTreeOutlineView()
        outlineView.controller = self
        outlineView.autoresizingMask = [.width]
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Name"))
        column.resizingMask = .autoresizingMask
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.style = .sourceList
        // The system's sidebar row size (System Settings › Appearance › Sidebar icon size).
        outlineView.rowSizeStyle = .default
        outlineView.floatsGroupRows = false
        outlineView.indentationPerLevel = 14
        outlineView.autoresizesOutlineColumn = false
        outlineView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outlineView.backgroundColor = .clear
        outlineView.allowsEmptySelection = true
        // ⌘-click and ⇧-click choose several rows, as in Finder (`MacFileTreeKeyboard.swift`).
        outlineView.allowsMultipleSelection = true
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.target = self
        outlineView.action = #selector(rowClicked(_:))
        outlineView.setAccessibilityLabel("Files")
        // Its own items, and files from the Finder, Photos and Mail.
        outlineView.registerForDraggedTypes([Self.vaultItemType] + MacDroppedFiles.pasteboardTypes)
        outlineView.setDraggingSourceOperationMask([.move], forLocal: true)
        // Other apps copy the file: a move would take it out of the vault.
        outlineView.setDraggingSourceOperationMask([.copy], forLocal: false)
        self.outlineView = outlineView

        let scrollView = NSScrollView()
        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        // The sidebar's material shows through, as behind SwiftUI's sidebar list.
        scrollView.drawsBackground = false
        self.scrollView = scrollView
        return scrollView
    }

    // MARK: Following the workspace

    func update(_ newState: State) {
        if case .editing = namingPhase {
            stateHeldWhileNaming = newState
            return
        }
        if filteredTree != nil {
            openFileChanged(from: (stateWhileFiltering ?? state).selection, to: newState.selection)
            stateWhileFiltering = newState
            return showHighlight()
        }
        guard newState != state, let outlineView else { return }
        openFileChanged(from: state.selection, to: newState.selection)
        let previousState = state
        state = newState
        isApplyingState = true
        defer { isApplyingState = false }
        // The root's rows change when what it lists did, and folders list themselves off the
        // main thread and update only when they differ; nothing here costs a row otherwise.
        let sortOrderChanged = newState.sortOrder != previousState.sortOrder
        let listsEveryFolderAgain = newState.directoryVersion != previousState.directoryVersion || sortOrderChanged
        if listsEveryFolderAgain { forgetContentsOfFoldersOutsideTree() }
        showChanges(from: previousState, in: outlineView, listsRootAgain: newState.rootEntries != previousState.rootEntries || sortOrderChanged)
        if listsEveryFolderAgain {
            listExpandedFoldersAgain()
        } else if newState.folderListingVersions != previousState.folderListingVersions {
            listAgain(foldersChangedBetween: previousState.folderListingVersions, and: newState.folderListingVersions)
        }
        showHighlight()
        publishKeyboardSelection()
    }

    /// The root's rows, the folders unfolded and what the rows draw, each only where it changed.
    private func showChanges(from previousState: State, in outlineView: FileTreeOutlineView, listsRootAgain: Bool) {
        if listsRootAgain {
            let previousNodes = rootNodes
            rootNodes = nodes(for: state.rootEntries, parent: nil, reusing: previousNodes)
            if outlineView.showRows(of: nil, from: previousNodes, to: rootNodes) { return expandFolders(state.expandedFolders) }
        }
        for path in previousState.expandedFolders.subtracting(state.expandedFolders) {
            if let node = nodesByPath[path] { outlineView.collapseItem(node) }
        }
        if listsRootAgain || state.expandedFolders != previousState.expandedFolders { expandFolders(state.expandedFolders) }
        if state.conflictedPaths != previousState.conflictedPaths || state.showsFileExtensions != previousState.showsFileExtensions
            || state.typography != previousState.typography || state.noteIcons != previousState.noteIcons {
            // What the rows draw changed: the rows on screen are drawn again.
            outlineView.reloadData(forRowIndexes: IndexSet(integersIn: 0..<outlineView.numberOfRows), columnIndexes: IndexSet(integer: 0))
        }
    }

    /// The nodes for a listing, reusing the node already made for each path still listed.
    private func nodes(for entries: [VaultEntry], parent: FileTreeNode?, reusing previousNodes: [FileTreeNode]) -> [FileTreeNode] {
        let listedPaths = Set(entries.map(\.path))
        for node in previousNodes where !listedPaths.contains(node.path) { forget(node) }
        return entries.map { entry in
            if let node = nodesByPath[entry.path], node.entry.isDirectory == entry.isDirectory {
                node.entry = entry
                node.parent = parent
                return node
            }
            let node = FileTreeNode(entry: entry, parent: parent)
            nodesByPath[entry.path] = node
            return node
        }
    }

    private func forget(_ node: FileTreeNode) {
        nodesByPath[node.path] = nil
        for child in node.children ?? [] { forget(child) }
    }

    /// A folder folded while the vault changed is listed again when it next expands.
    private func forgetContentsOfFoldersOutsideTree() {
        for node in nodesByPath.values where node.children != nil && !state.expandedFolders.contains(node.path) { forgetContents(of: node) }
    }

    private func forgetContents(of node: FileTreeNode) {
        for child in node.children ?? [] { forget(child) }
        node.children = nil
    }

    private func listExpandedFoldersAgain() {
        for path in state.expandedFolders {
            if let node = nodesByPath[path], node.children != nil { list(node) }
        }
    }

    /// Lists again only the folders a change named: at once when expanded, and when next
    /// expanded when folded.
    private func listAgain(foldersChangedBetween previousVersions: [VaultPath: Int], and newVersions: [VaultPath: Int]) {
        for (folder, version) in newVersions where previousVersions[folder] != version {
            guard let node = nodesByPath[folder], node.children != nil else { continue }
            if state.expandedFolders.contains(folder) { list(node) } else { forgetContents(of: node) }
        }
    }

    /// Expands every folder in `folders` whose parent is expanded, outermost first, listing
    /// those not listed yet; the others expand once their parent's listing arrives.
    private func expandFolders(_ folders: Set<VaultPath>) {
        guard let outlineView else { return }
        // One update for all of them, or the outline view lays the rows on screen out again for each folder.
        outlineView.beginUpdates()
        defer { outlineView.endUpdates() }
        for path in folders.sorted(by: { leftPath, rightPath in leftPath.rawValue.count < rightPath.rawValue.count }) {
            guard let node = nodesByPath[path], node.entry.isDirectory, isShown(node) else { continue }
            if node.children == nil { list(node) }
            if !outlineView.isItemExpanded(node) { outlineView.expandItem(node) }
        }
    }

    /// Whether every folder above the node is expanded, so its row can show.
    private func isShown(_ node: FileTreeNode) -> Bool {
        var ancestor = node.parent
        while let folder = ancestor {
            guard outlineView?.isItemExpanded(folder) == true else { return false }
            ancestor = folder.parent
        }
        return true
    }

    /// Lists a folder's contents in the background, and shows them once they differ.
    private func list(_ node: FileTreeNode) {
        let workspace = workspace
        guard let store = workspace.store else { return }
        guard foldersBeingListed.insert(node.path).inserted else {
            foldersToListAgain.insert(node.path)
            return
        }
        let sortOrder = state.sortOrder
        Task { [weak self] in
            defer { self?.listingEnded(of: node) }
            do {
                let listedEntries = try await workspace.listings.children(of: node.path, in: store, sortedBy: sortOrder)
                self?.show(listedEntries, in: node)
            } catch {
                // A folder another app removed or renamed goes away with its parent's next
                // listing; that is not an error to report.
                guard let self, self.workspace.isDirectory(node.path) else { return }
                self.workspace.errorMessage.report(error)
            }
        }
    }

    private func listingEnded(of node: FileTreeNode) {
        foldersBeingListed.remove(node.path)
        if foldersToListAgain.remove(node.path) != nil, nodesByPath[node.path] === node { list(node) }
    }

    private func show(_ listedEntries: [VaultEntry], in node: FileTreeNode) {
        guard nodesByPath[node.path] === node, let outlineView else { return }
        if case .editing = namingPhase {
            foldersToListAfterNaming.insert(node.path)
            return
        }
        workspace.conflictVersions.check(listedFiles: listedEntries.lazy.filter { entry in !entry.isDirectory }.map(\.path))
        if let children = node.children, children.map(\.entry) == listedEntries { return revealPendingFile() }
        isApplyingState = true
        defer { isApplyingState = false }
        let previousNodes = node.children ?? []
        let listing = nodes(for: listedEntries, parent: node, reusing: previousNodes)
        node.children = listing
        let slidesIn = foldersUnfoldedUnlisted.remove(node.path) != nil && !GraphiteMotion.isReduced
        // While filtering, the outline shows the filter's own nodes and has no row of this folder.
        if filteredTree == nil { outlineView.showRows(of: node, from: previousNodes, to: listing, slidingIn: slidesIn) }
        expandFolders(state.expandedFolders)
        showHighlight()
        revealPendingFile()
        startNamingWaitingFor(node)
    }

    /// Shows what was held back while a name was typed.
    func applyChangesHeldWhileNaming() {
        let heldState = stateHeldWhileNaming, foldersListed = foldersToListAfterNaming
        stateHeldWhileNaming = nil
        foldersToListAfterNaming = []
        if let heldState { update(heldState) }
        for path in foldersListed {
            if let node = nodesByPath[path], node.children != nil { list(node) }
        }
    }

    // MARK: Revealing a file

    /// Shows a file's row: the folders above it expand, which the workspace has already
    /// recorded (`revealCurrentFile`), and the row scrolls to the middle once it exists.
    func reveal(_ path: VaultPath) {
        pendingReveal = path
        // The open file asked for is highlighted again, also after a deletion.
        if path == (stateWhileFiltering ?? state).selection {
            pickedPaths = [path]
            showHighlight()
        }
        revealPendingFile()
    }

    /// Also called by the outline view once it has been laid out.
    func revealPendingFile() {
        guard let path = pendingReveal, let outlineView, let node = shownNode(for: path) else { return }
        let row = outlineView.row(forItem: node)
        guard row >= 0 else { return }
        // A tree just made for the vault that opened has no height yet: the middle of nothing cut the row at the list's top edge
        // and left every row before it out of sight.
        if let clipView = outlineView.enclosingScrollView?.contentView, clipView.bounds.height <= 0 { return outlineView.needsLayout = true }
        pendingReveal = nil
        if node.entry.isDirectory, path == workspace.fileTreeContents.revealedFolder {
            pickedPaths = [path]
            latestMove = nil
            let wasApplyingState = isApplyingState
            isApplyingState = true
            outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            isApplyingState = wasApplyingState
        }
        guard let scrollView = outlineView.enclosingScrollView else { return }
        let clipView = scrollView.contentView
        let rowFrame = outlineView.rect(ofRow: row)
        // The list scrolls under the sidebar's top bar: its top is at minus the inset, and the row goes to the middle of
        // what shows below the bar. An origin of 0 left a row near the top half under the Filter field.
        let insets = clipView.contentInsets
        let shownHeight = clipView.bounds.height - insets.top - insets.bottom
        let lowestOrigin = -insets.top
        let highestOrigin = max(lowestOrigin, outlineView.bounds.height - clipView.bounds.height + insets.bottom)
        clipView.scroll(to: NSPoint(x: 0, y: min(highestOrigin, max(lowestOrigin, rowFrame.midY - insets.top - shownHeight / 2))))
        scrollView.reflectScrolledClipView(clipView)
    }

    // MARK: Filtering

    /// Shows the filter's rows in place of the tree's while it filters, and the tree again, as it now is, once cleared.
    func showFilter(_ filter: FilteredFileTree.Filter) {
        guard filter != shownFilter, let outlineView else { return }
        shownFilter = filter
        guard filter.isFiltering else { return showTreeAgain() }
        isApplyingState = true
        defer { isApplyingState = false }
        let filteredTree = filteredTree ?? FilteredFileTree()
        self.filteredTree = filteredTree
        filteredTree.show(filter, in: outlineView)
        showHighlight()
    }

    /// The tree's own rows back, with its expanded folders, then whatever changed while filtering.
    private func showTreeAgain() {
        guard let outlineView, filteredTree != nil else { return }
        filteredTree = nil
        isApplyingState = true
        outlineView.reloadData()
        expandFolders(state.expandedFolders)
        isApplyingState = false
        if let latestState = stateWhileFiltering {
            stateWhileFiltering = nil
            update(latestState)
        }
        showHighlight()
        revealPendingFile()
    }

    /// The node of a row shown: the filter's while it filters, the tree's otherwise.
    func shownNode(for path: VaultPath) -> FileTreeNode? {
        filteredTree.map { tree in tree.nodesByPath[path] } ?? nodesByPath[path]
    }

    // MARK: Data source

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if item is FileTreeNewItemRow { return 0 }
        let folder = item as? FileTreeNode
        if let filteredTree {
            guard let node = folder else { return filteredTree.rootNodes.count }
            return filteredTree.children(of: node).count
        }
        let listedCount = folder.map { node in node.children?.count ?? 0 } ?? rootNodes.count
        return listedCount + (newItemRow.map { row in row.folder === folder ? 1 : 0 } ?? 0)
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        let folder = item as? FileTreeNode
        // A filtered tree names nothing in its rows (`beginNaming`), so it has no new item's row.
        if let filteredTree {
            guard let node = folder else { return filteredTree.rootNodes[index] }
            let children = filteredTree.children(of: node)
            return children.indices.contains(index) ? children[index] : node
        }
        var listedIndex = index
        if let newItemRow, newItemRow.folder === folder {
            if index == newItemRow.index { return newItemRow }
            if index > newItemRow.index { listedIndex -= 1 }
        }
        guard let node = folder else { return rootNodes[listedIndex] }
        // A folder not listed yet has no children to ask for.
        guard let children = node.children, children.indices.contains(listedIndex) else { return node }
        return children[listedIndex]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? FileTreeNode)?.entry.isDirectory ?? false
    }

    // MARK: Delegate

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        if let newItemRow = item as? FileTreeNewItemRow {
            let cell = outlineView.makeView(withIdentifier: Self.newItemCellIdentifier, owner: self) as? FileTreeCellView ?? FileTreeCellView()
            cell.identifier = Self.newItemCellIdentifier
            cell.configure(title: "", extensionSuffix: nil, hasConflictVersions: false, font: rowFont)
            if let nameField = nameField(for: newItemRow) { cell.showNameField(nameField.field, extensionSuffix: nameField.extensionSuffix) }
            return cell
        }
        guard let node = item as? FileTreeNode else { return nil }
        if !node.entry.isDirectory { workspace.conflictVersions.checkRowShown(node.path) }
        let cell = outlineView.makeView(withIdentifier: Self.cellIdentifier, owner: self) as? FileTreeCellView ?? FileTreeCellView()
        cell.identifier = Self.cellIdentifier
        let drawnState = stateWhileFiltering ?? state
        let title = node.entry.isDirectory ? node.path.name : node.path.stem, suffix = extensionSuffix(of: node.entry)
        let highlightedRange = filteredTree?.result.flatMap { result in Self.filterHighlightRange(of: result.text, inTitle: title, extensionSuffix: suffix) }
        cell.configure(title: title, extensionSuffix: suffix, highlightedRange: highlightedRange,
                       icon: drawnState.noteIcons.isEmpty ? nil : drawnState.noteIcons[node.path].map { icon in (icon, noteIconImages) },
                       hasConflictVersions: drawnState.conflictedPaths.contains(node.path),
                       font: rowFont)
        cell.setAccessibilityLabel(workspace.preferences.displayName(for: node.path))
        // A reused cell may still hold the field of the row it showed before.
        if let nameField = nameField(for: node) {
            cell.showNameField(nameField.field, extensionSuffix: nameField.extensionSuffix)
        } else {
            cell.removeNameField()
        }
        return cell
    }

    /// The rows' font, which the name field takes too.
    var rowFont: NSFont {
        NoteTypography.font((stateWhileFiltering ?? state).typography.interfaceFamily, size: NSFont.systemFontSize, weight: .regular)
    }

    /// Whether the Files panel's filter narrows the tree, whose rows then name nothing.
    var isFiltering: Bool { filteredTree != nil }

    /// The row of a new item being named is the field, not an item to select.
    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        item is FileTreeNode
    }

    /// The extension after the name, muted so the name reads first: always for files other
    /// than notes, and for notes where Settings shows extensions.
    private func extensionSuffix(of entry: VaultEntry) -> String? {
        guard !entry.isDirectory else { return nil }
        let fileExtension = (entry.path.name as NSString).pathExtension
        guard !fileExtension.isEmpty else { return nil }
        if entry.kind == .markdown && !(stateWhileFiltering ?? state).showsFileExtensions { return nil }
        return "." + fileExtension
    }

    func outlineView(_ outlineView: NSOutlineView, typeSelectStringFor tableColumn: NSTableColumn?, item: Any) -> String? {
        (item as? FileTreeNode)?.path.name
    }

    /// Picking a file opens it, with the mouse or the arrow keys, as a note does in Notes; choosing several opens none.
    func outlineViewSelectionDidChange(_ notification: Notification) {
        publishKeyboardSelection()
        guard !isApplyingState, let outlineView else { return }
        // A folder picked stays selected when it unfolds: the tree's next update otherwise put the selection back on
        // the open note, and Return renamed the note instead of the folder.
        let nodes = chosenNodes()
        pickedPaths = nodes.map(\.path)
        latestMove = nil
        if let row = outlineView.selectedRowIndexes.first { rowLastHighlighted = row }
        guard nodes.count == 1, let node = nodes.first, !node.entry.isDirectory, node.path != workspace.selection else { return }
        Task { await workspace.open(node.path) }
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard let node = notification.userInfo?["NSObject"] as? FileTreeNode else { return }
        // While filtering, a folder shows what the vault's names hold: nothing is listed.
        if filteredTree != nil {
            if !isApplyingState { filterExpansionChanged(node.path, true) }
            return
        }
        if node.children == nil {
            if !isApplyingState { foldersUnfoldedUnlisted.insert(node.path) }
            list(node)
        }
        guard !isApplyingState else { return }
        state.expandedFolders.insert(node.path)
        workspace.expandedFolders.insert(node.path)
    }

    /// The highlight folded away with its folder leaves its place to the row after that folder.
    func outlineViewItemWillCollapse(_ notification: Notification) {
        guard let outlineView, let node = notification.userInfo?["NSObject"] as? FileTreeNode else { return }
        let row = outlineView.row(forItem: node)
        if row >= 0, pickedPaths.contains(where: { path in path != node.path && path.isInside(node.path) }) { rowLastHighlighted = row + 1 }
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard !isApplyingState, let node = notification.userInfo?["NSObject"] as? FileTreeNode else { return }
        if filteredTree != nil { return filterExpansionChanged(node.path, false) }
        state.expandedFolders.remove(node.path)
        workspace.expandedFolders.remove(node.path)
    }

    /// A click on a folder's name folds or unfolds it, as in Obsidian; a click on its
    /// disclosure triangle is the outline view's own.
    @objc private func rowClicked(_ sender: NSOutlineView) {
        let row = sender.clickedRow
        guard row >= 0, let node = sender.item(atRow: row) as? FileTreeNode, node.entry.isDirectory,
              let event = NSApp.currentEvent else { return }
        let clickLocation = sender.convert(event.locationInWindow, from: nil)
        guard !sender.frameOfOutlineCell(atRow: row).contains(clickLocation) else { return }
        outlineView?.toggleExpansion(of: node)
    }

    // MARK: Dragging

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        guard let node = item as? FileTreeNode,
              let data = try? JSONEncoder().encode(VaultItemTransfer(path: node.path.rawValue, vaultRoot: workspace.folderAccess?.root)) else { return nil }
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setData(data, forType: Self.vaultItemType)
        // The file itself for Finder, Mail and other apps; Graphite's own drops read the vault item first.
        if let root = workspace.folderAccess?.root, let location = try? node.path.url(in: root) { // A path outside the vault gives no file.
            pasteboardItem.setString(location.absoluteString, forType: .fileURL)
        }
        return pasteboardItem
    }

    func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint,
                     forItems items: [Any]) {
        saveDraggedItems(items.compactMap { item in (item as? FileTreeNode)?.path })
    }

    func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint,
                     operation: NSDragOperation) {
        let windowNumber = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0)
        let isTakenByAnotherApp = !operation.isEmpty && NSApp.window(withWindowNumber: windowNumber) == nil
        Task { await draggedItemsWereLetGo(isTakenByAnotherApp: isTakenByAnotherApp) }
    }

    /// The drag gives the Finder the files themselves, so their last edits are saved while it is on its way.
    func saveDraggedItems(_ paths: [VaultPath]) {
        saveOfDraggedItems = Task { [workspace] in
            do { try await workspace.saveEditsInEveryWindow(of: paths) } catch { return error }
            return nil
        }
    }

    /// Tells a failed save once the files are with another app. Told at once, its message lay over the window while the drag
    /// was still on its way to a note or a folder there; a drop in Graphite needs no file.
    func draggedItemsWereLetGo(isTakenByAnotherApp: Bool) async {
        let save = saveOfDraggedItems
        saveOfDraggedItems = nil
        if isTakenByAnotherApp, let failure = await save?.value { workspace.errorMessage.report(failure) }
    }

    /// A drop on a folder moves into it; on a file, into the file's folder, as in Obsidian;
    /// elsewhere, to the vault's root. The folder that would receive the drop is highlighted.
    func outlineView(_ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        let destination = dropDestination(for: item as? FileTreeNode)
        // Files from other apps are copied in, never moved out of their app.
        if draggedItems(in: info).isEmpty {
            guard MacDroppedFiles.isOffered(on: info.draggingPasteboard) else { return [] }
            outlineView.setDropItem(destination, dropChildIndex: NSOutlineViewDropOnItemIndex)
            return .copy
        }
        let paths = draggedItems(in: info).compactMap { item in item.path(inVaultAt: workspace.folderAccess?.root) }
        let hasItemOfAnotherVault = draggedItems(in: info).contains { item in item.isFromAnotherVault(than: workspace.folderAccess?.root) }
        guard hasItemOfAnotherVault || paths.contains(where: { path in Self.canMove(path, into: destination?.path ?? .root) }) else { return [] }
        outlineView.setDropItem(destination, dropChildIndex: NSOutlineViewDropOnItemIndex)
        return .move
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        let folder = dropDestination(for: item as? FileTreeNode)?.path ?? .root
        let items = draggedItems(in: info)
        guard items.isEmpty else { return workspace.takeDroppedItems(items, into: folder) { path in Self.canMove(path, into: folder) } }
        return MacDroppedFiles.takeFiles(on: info.draggingPasteboard) { [workspace] batch in
            await workspace.importFiles(from: batch.locations, into: folder, stagedCopies: batch)
        }
    }

    private func dropDestination(for node: FileTreeNode?) -> FileTreeNode? {
        guard let node else { return nil }
        return node.entry.isDirectory ? node : node.parent
    }

    private func draggedItems(in info: any NSDraggingInfo) -> [VaultItemTransfer] {
        (info.draggingPasteboard.pasteboardItems ?? []).compactMap { pasteboardItem in
            guard let data = pasteboardItem.data(forType: Self.vaultItemType) else { return nil }
            return try? JSONDecoder().decode(VaultItemTransfer.self, from: data) // An unreadable item moves nothing.
        }
    }


    /// An item moves only to another folder, and never into itself.
    static func canMove(_ path: VaultPath, into folder: VaultPath) -> Bool {
        path.parent != folder && path != folder && !folder.rawValue.hasPrefix(path.rawValue + "/")
    }
}

#endif
