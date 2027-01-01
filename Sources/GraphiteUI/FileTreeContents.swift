/**
 * File: FileTreeContents.swift
 * ----------------------------
 * Layer: UI
 * Description: The file list's rows as one flat list, kept up to date row by row, so tapping a folder or
 *              a folder's listing arriving does not rebuild the whole tree.
 *
 * Authors: Bahey Shalash
 * Version: 1.0
 * Date: 01/01/2027
 */

import Foundation
import Observation
import SwiftUI
import GraphiteCore

/// The tree's rows as one flat list, an expanded folder's contents following it, kept up to date
/// row by row: folding a folder in a root of 24,712 files rebuilds nothing but its own rows.
struct FlattenedFileTree {
    private(set) var rows: [FileTreeRow] = []
    /// Rows made so far, which a test counts.
    private(set) var rowsBuiltCount = 0
    private(set) var rootEntries: [VaultEntry] = []
    private(set) var expandedFolders: Set<VaultPath> = []
    /// Each folder's contents as last listed, kept so a folder opened again draws at once.
    private(set) var childrenByFolder: [VaultPath: [VaultEntry]] = [:]

    /// The root's listing changed, so every row's place may have.
    mutating func setRootEntries(_ entries: [VaultEntry]) {
        guard entries != rootEntries else { return }
        rootEntries = entries
        var rebuiltRows: [FileTreeRow] = []
        rebuiltRows.reserveCapacity(entries.count)
        appendRows(for: entries, depth: 0, to: &rebuiltRows)
        rows = rebuiltRows
    }

    /// Folders opened and closed: only their own rows are added or removed.
    mutating func setExpandedFolders(_ folders: Set<VaultPath>) {
        guard folders != expandedFolders else { return }
        let foldedFolders = expandedFolders.subtracting(folders), openedFolders = folders.subtracting(expandedFolders)
        expandedFolders = folders
        for folder in foldedFolders { removeRows(inside: folder) }
        for folder in openedFolders { insertRows(inside: folder) }
    }

    /// A folder's listing arrived. An unchanged one touches nothing.
    mutating func setChildren(_ children: [VaultEntry], of folder: VaultPath) {
        guard children != childrenByFolder[folder] else { return }
        removeRows(inside: folder)
        childrenByFolder[folder] = children
        insertRows(inside: folder)
    }

    /// The position of a folder's row when its contents show: every folder above it is expanded.
    private func rowPosition(of folder: VaultPath) -> Int? {
        guard expandedFolders.contains(folder) else { return nil }
        return rows.firstIndex { row in row.entry.path == folder }
    }

    private mutating func removeRows(inside folder: VaultPath) {
        guard let position = rows.firstIndex(where: { row in row.entry.path == folder }) else { return }
        let depth = rows[position].depth
        let firstRowInside = position + 1
        var endOfRowsInside = firstRowInside
        while endOfRowsInside < rows.count, rows[endOfRowsInside].depth > depth { endOfRowsInside += 1 }
        if endOfRowsInside > firstRowInside { rows.removeSubrange(firstRowInside..<endOfRowsInside) }
    }

    private mutating func insertRows(inside folder: VaultPath) {
        guard let position = rowPosition(of: folder), let children = childrenByFolder[folder] else { return }
        // Rows may already follow it, as when a folder inside opened at the same moment.
        removeRows(inside: folder)
        var insertedRows: [FileTreeRow] = []
        appendRows(for: children, depth: rows[position].depth + 1, to: &insertedRows)
        rows.insert(contentsOf: insertedRows, at: position + 1)
    }

    private mutating func appendRows(for entries: [VaultEntry], depth: Int, to builtRows: inout [FileTreeRow]) {
        rowsBuiltCount += entries.count
        for entry in entries {
            builtRows.append(FileTreeRow(entry: entry, depth: depth))
            guard entry.isDirectory, expandedFolders.contains(entry.path), let children = childrenByFolder[entry.path] else { continue }
            appendRows(for: children, depth: depth + 1, to: &builtRows)
        }
    }
}

/// What the file tree's rows share: the flat list of rows, the folder a drag is over, the folder
/// revealed, and the filter by name. A folder's listing and a tap on a folder reach the tree only
/// through `rows`, and only when it changes, so one folder's listing does not invalidate the whole tree.
@MainActor @Observable final class FileTreeContents {
    /// Told twice when they change: SwiftUI can draw what an earlier change asked for from inside the first notice, which
    /// Observation sends before the new rows are stored. A view that first read the rows there read the old ones and was
    /// never told of these; the second notice reaches only such a view, which is drawn again with the list.
    private(set) var rows: [FileTreeRow] = [] {
        didSet { withMutation(keyPath: \.rows) {} }
    }
    /// The folder a drop would land in, marked while the drag is held: the folder whose row the drag is over, or the one that
    /// holds the file whose row it is over; the root for a file in no folder.
    private(set) var dropTargetFolder: VaultPath?
    /// The row the drag is over. A drag that goes from one row to the next may tell the new row first, so only this row's
    /// own leaving ends the mark. No view follows it: every row of the list would be updated as the drag moves.
    @ObservationIgnored private(set) var dropTargetRow: VaultPath?

    init(clock: any ApplicationClock) {
        self.clock = clock
    }

    /// Told by a row that a drag came over it, or left it.
    func setDragged(over row: VaultPath, droppingInto folder: VaultPath, isOver: Bool) {
        if isOver {
            dropTargetRow = row
            if dropTargetFolder != folder { dropTargetFolder = folder }
        } else if dropTargetRow == row {
            dropTargetRow = nil
            dropTargetFolder = nil
        }
    }

    /// A folder a search result or the filter revealed, marked as the open file is: the list's
    /// selection holds files only.
    var revealedFolder: VaultPath?
    /// Times the end of a change's motion.
    @ObservationIgnored private let clock: any ApplicationClock
    /// The Files panel's filter by name, on both platforms.
    let filter = FileTreeFilter()
    /// The names the vault search's words match, listed above the notes whose text does, on every platform. Apart from
    /// `filter`, so a search leaves the Files panel's own filter as it was.
    let searchNameFilter = FileTreeFilter()
    /// A new item's or a renamed item's name field in the iPad's and the iPhone's list (`FileTreeRowNaming`).
    let rowNaming = FileTreeRowNaming()
    /// Counts the times a phone's list came to rest in front, the slide from the note over, with its bars over it.
    private(set) var listArrivalCount = 0
    /// Whether a finger is on a phone's list or its throw still runs (`FileListReturnFromNote`).
    private(set) var isListScrolledByFinger = false
    @ObservationIgnored private var tree = FlattenedFileTree()
    /// The iPad's and the iPhone's list's sections, kept from one drawing of the list to the next (`FileTreeRowBlockCutter`).
    @ObservationIgnored var rowBlocks = FileTreeRowBlockCutter()

    /// The rows of a closed folder, which fade out where they are before the rows below move up over their places.
    private(set) var leavingRows: Set<VaultPath> = []
    /// What ends a change's motion: a closing folder's rows are taken away, or the arrived rows are forgotten.
    @ObservationIgnored private var rowsSettling: Task<Void, Never>?
    /// The rows the last change brought into an opened folder, each with how long it waits before it shows.
    @ObservationIgnored private var arrivalDelays: [VaultPath: TimeInterval] = [:]

    /// How long the row of `path` stays clear before it fades in, when it has just arrived; nil for any other row, as one
    /// scrolled to later.
    func arrivalDelay(of path: VaultPath) -> TimeInterval? { arrivalDelays[path] }

    /// Rows made so far, which a test counts.
    var rowsBuiltCount: Int { tree.rowsBuiltCount }

    /// Rows the iPad's and the iPhone's list asked for so far, which a test counts: the rows near the screen, not every one.
    @ObservationIgnored private(set) var listRowsMadeCount = 0

    func listMadeRow() { listRowsMadeCount += 1 }

    /// The rows the list shows: the filter's while it filters, the tree's otherwise.
    var shownRows: [FileTreeRow] { filter.isFiltering ? filter.rows : rows }

    /// Every folder and file listed so far: the root and the folders opened, for the filter to
    /// find folders the index has no file in.
    var listedEntries: [VaultEntry] { tree.rootEntries + tree.childrenByFolder.values.joined() }

    func listCameToRestInFront() { listArrivalCount += 1 }

    func listScrolledByFinger(_ isScrolled: Bool) {
        if isListScrolledByFinger != isScrolled { isListScrolledByFinger = isScrolled }
    }

    /// Waits for the list to lie still: a change that holds up the next frames is not seen then.
    func listLiesStill() async {
        for await isScrolled in Observations({ @MainActor in self.isListScrolledByFinger }) where !isScrolled { return }
    }

    func isShown(_ path: VaultPath) -> Bool { shownRows.contains { row in row.entry.path == path } }

    /// Waits until the list has a row for `path`, whose folders are listed but may not be open in the list yet. False when a
    /// folder above it is closed (`areFoldersOpen`), so no row is on its way, or when the wait was cancelled.
    func hasRow(for path: VaultPath, areFoldersOpen: @escaping @MainActor (VaultPath) -> Bool) async -> Bool {
        enum RowState: Sendable { case shown, onItsWay, folderClosed }
        let states = Observations { @MainActor () -> RowState in
            if self.isShown(path) { return .shown }
            return areFoldersOpen(path) ? .onItsWay : .folderClosed
        }
        for await state in states where state != .onItsWay { return state == .shown }
        return false
    }

    func setChildren(_ children: [VaultEntry], of folder: VaultPath) {
        tree.setChildren(children, of: folder)
        publishRows(rootChanged: false)
    }

    /// Follows the workspace's root listing and open folders for as long as the tree shows.
    /// A view reading them in its body would run for every folder tapped.
    func follow(rootEntries: @escaping @MainActor () -> [VaultEntry], expandedFolders: @escaping @MainActor () -> Set<VaultPath>) async {
        while !Task.isCancelled {
            // A stream's wait ends with the task: one that ended only with a change held a closed window's workspace,
            // whose lists never change again, and all it had open.
            let (nextChange, changed) = AsyncStream.makeStream(of: Void.self)
            let (listedEntries, openFolders) = withObservationTracking {
                (rootEntries(), expandedFolders())
            } onChange: {
                changed.finish()
            }
            apply(rootEntries: listedEntries, expandedFolders: openFolders)
            for await _ in nextChange {}
        }
    }

    func apply(rootEntries: [VaultEntry], expandedFolders: Set<VaultPath>) {
        let rootChanged = rootEntries != tree.rootEntries
        // Contents of the vault left go with it: a same-named folder here lists its own.
        if rootEntries.isEmpty, rootChanged { tree = FlattenedFileTree() }
        tree.setExpandedFolders(expandedFolders)
        tree.setRootEntries(rootEntries)
        publishRows(rootChanged: rootChanged)
    }

    private func publishRows(rootChanged: Bool) {
        // A change that comes while rows fade out starts from the list as it is: a folder opened again keeps its rows.
        guard tree.rows != rows else {
            // Rows on their way in are left to arrive, so that their waits are still forgotten.
            guard !leavingRows.isEmpty else { return }
            leavingRows = []
            if arrivalDelays.isEmpty { rowsSettling?.cancel() }
            return
        }
        rowsSettling?.cancel()
        if !leavingRows.isEmpty { leavingRows = [] }
        arrivalDelays = [:]
        guard FileTreeRowMotion.animates(from: rows.count, to: tree.rows.count, rootChanged: rootChanged) else {
            rows = tree.rows
            return
        }
        #if !os(macOS)
        if !GraphiteMotion.isReduced, FileTreeRowMotion.isResorted(from: rows, to: tree.rows) { return fadeToNewOrder() }
        let leaving = FileTreeRowMotion.leaving(from: rows, to: tree.rows)
        guard leaving.isEmpty || GraphiteMotion.isReduced else { return fadeOut(leaving) }
        #endif
        bringRows()
    }

    /// Moves the rows to their new places, and has those that are new wait for their room.
    private func bringRows() {
        #if !os(macOS)
        arrivalDelays = FileTreeRowMotion.arrivalDelays(from: rows, to: tree.rows)
        settle(after: FileTreeRowMotion.secondsRowsArrive) { contents in contents.arrivalDelays = [:] }
        #endif
        moveRows()
    }

    private func moveRows() {
        withAnimation(GraphiteMotion.animation(for: .control)) { rows = tree.rows }
    }

    /// The list fades a row it takes away as slowly as it moves the others, which then pass over it, so the rows fade first.
    private func fadeOut(_ leaving: Set<VaultPath>) {
        withAnimation(.easeOut(duration: FileTreeRowMotion.secondsRowsFadeOut)) { leavingRows = leaving }
        settle(after: FileTreeRowMotion.secondsRowsFadeOut) { contents in contents.bringRows() }
    }

    /// Rows that travel past one another to a new order are printed over one another, so the list fades to it instead.
    private func fadeToNewOrder() {
        let shown = Set(rows.map(\.entry.path)).union(tree.rows.map(\.entry.path))
        withAnimation(.easeOut(duration: FileTreeRowMotion.secondsRowsFadeOut)) { leavingRows = shown }
        settle(after: FileTreeRowMotion.secondsRowsFadeOut) { contents in
            contents.rows = contents.tree.rows
            withAnimation(.easeIn(duration: 0.12)) { contents.leavingRows = [] }
        }
    }

    private func settle(after seconds: TimeInterval, _ end: @escaping @MainActor (FileTreeContents) -> Void) {
        rowsSettling = Task { [weak self, clock] in
            do { try await clock.sleep(for: .seconds(seconds)) } catch { return } // A later change came, which has its own motion.
            if let self { end(self) }
        }
    }
}

/// A row of an opened folder shows once the rows below have made room, and a row of a closing one is gone before they
/// come back over its place (`FileTreeRowMotion`).
struct FileTreeRowFade: ViewModifier {
    /// How long a row that has just arrived waits before it fades in; nil for any other row.
    let delay: TimeInterval?
    let isLeaving: Bool
    /// True once an arrived row has faded in. The list hands a row that comes back, as one Undo puts back, what it
    /// remembered before, so the row forgets this as it goes. A row that did not arrive never changes it.
    @State private var hasFadedIn = false

    func body(content: Content) -> some View {
        content
            .opacity(!isLeaving && (delay == nil || hasFadedIn || GraphiteMotion.isReduced) ? 1 : 0)
            .onAppear {
                guard let delay, !hasFadedIn else { return }
                withAnimation(.easeIn(duration: 0.12).delay(delay)) { hasFadedIn = true }
            }
            .onDisappear {
                if hasFadedIn { hasFadedIn = false }
            }
    }
}

/// Whether the list's rows travel to their new places or are there at once: a few rows of a list move, and thousands, which
/// no one could follow, do not.
enum FileTreeRowMotion {
    /// The most rows that open or close at once.
    static let mostRowsMoved = 500
    /// The longest list whose new root listing, which can move any row, is animated.
    static let longestListAnimatedAtItsRoot = 3_000

    /// How long the rows of a closing folder take to fade out before the rows below move.
    static let secondsRowsFadeOut: TimeInterval = 0.08
    /// How long after a change a row that came with it still fades in.
    static let secondsRowsArrive: TimeInterval = 0.5
    /// The new rows that are waited for one after another; in a longer run the rows below are soon off the screen.
    private static let rowsSweptPast = 20

    /// The list draws a new row at once where it will be, while the rows below are still sliding away from it, so each new
    /// row waits until they have passed it: the first a little, the last longest.
    static func arrivalDelays(from rows: [FileTreeRow], to newRows: [FileTreeRow]) -> [VaultPath: TimeInterval] {
        let before = Set(rows.map(\.entry.path))
        let arriving = newRows.map(\.entry.path).filter { path in !before.contains(path) }
        let swept = Double(min(arriving.count, rowsSweptPast))
        let delays = arriving.enumerated().map { position, path in (path, 0.05 + 0.15 * min(Double(position + 1) / swept, 1)) }
        return Dictionary(delays, uniquingKeysWith: { first, _ in first })
    }

    /// Whether the change puts many of the rows it keeps in another order, as choosing a sort does. One or two rows out of
    /// place, as a note just saved is in a list sorted by time, still travel there.
    static func isResorted(from rows: [FileTreeRow], to newRows: [FileTreeRow]) -> Bool {
        let positions = Dictionary(rows.enumerated().map { position, row in (row.entry.path, position) }, uniquingKeysWith: { first, _ in first })
        let kept = newRows.compactMap { row in positions[row.entry.path] }
        return zip(kept, kept.dropFirst()).filter { before, after in before > after }.count > 2
    }

    /// The rows a change takes away, which fade out before the others move over their places, as when a folder closes or a
    /// file is renamed to another place in the order. None when each new row is where one of them was, as a file renamed
    /// without moving: no row moves then.
    static func leaving(from rows: [FileTreeRow], to newRows: [FileTreeRow]) -> Set<VaultPath> {
        let before = Set(rows.map(\.entry.path))
        let after = Set(newRows.map(\.entry.path))
        let isReplacedInPlace = rows.count == newRows.count && zip(rows, newRows).allSatisfy { old, new in
            old.entry.path == new.entry.path || (!after.contains(old.entry.path) && !before.contains(new.entry.path))
        }
        return isReplacedInPlace ? [] : before.subtracting(after)
    }

    static func animates(from rowCount: Int, to newRowCount: Int, rootChanged: Bool) -> Bool {
        guard abs(newRowCount - rowCount) <= mostRowsMoved else { return false }
        guard rootChanged else { return true }
        // The first listing is not a change to watch, nor is the last row leaving with its vault.
        return rowCount > 0 && newRowCount > 0 && max(rowCount, newRowCount) <= longestListAnimatedAtItsRoot
    }
}
