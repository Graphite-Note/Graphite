/**
 * File: BaseDocumentModel.swift
 * -----------------------------
 * Layer: UI
 * Description: The state of one open or embedded base: loading, running its view, following vault changes, and
 *              editing it.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 30/12/2026
 */

import Foundation
import Observation
import GraphiteCore
import GraphiteIndex

/// Where a base's definition comes from.
public enum BaseSource: Hashable, Sendable {
    /// A `.base` file in the vault.
    case file(VaultPath)
    /// The YAML of a ```` ```base ```` code block.
    case inline(String)
}

/// Which files changed for one version of a base's vault content, from Graphite's own save.
public struct BaseContentChange: Sendable {
    public let version: Int
    public let paths: Set<VaultPath>

    public init(version: Int, paths: Set<VaultPath>) {
        self.version = version
        self.paths = paths
    }
}

/// The day and the time zone a base's rows were worked out in.
struct BaseRunDay: Equatable {
    let day: CalendarDay
    let timeZone: TimeZone

    init(at date: Date) {
        let calendar = BaseDateFormatting.displayCalendar
        day = CalendarDay(date, in: calendar)
        timeZone = calendar.timeZone
    }
}

/// State of one open or embedded base. Reading, pre-filtering, evaluation and
/// sorting run off the main actor; only finished results are published here.
@MainActor @Observable
final class BaseDocumentModel {
    /// Notes larger than the editor's budget are not rewritten from a base.
    private static let maximumEditableNoteBytes = 8 * 1_048_576

    private(set) var source: BaseSource
    /// The file `this` refers to: the base itself, or the note embedding it.
    private(set) var contextPath: VaultPath
    /// Internal for the model's own extensions (relations, rollups, new notes), which read and save through them.
    let store: VaultStore
    let index: VaultIndex
    /// The relation picker's read port into the index (BaseDocumentModelRelations.swift).
    var relationLookup: any BaseRelationLookup { index }
    /// The pickers' and the first table's read port into the index (BaseVaultChoices.swift).
    var vaultLookup: any BaseVaultLookup { index }
    /// What the index knows of a base in the cloud (BaseCloudWait.swift).
    var cloudFiles: any BaseCloudFiles { index }
    /// Tells the app which vault file the base just saved.
    let didSaveFile: (VaultPath) -> Void
    /// Saves a note's open editor before this base writes into the note's file (`BaseNoteServices.saveOpenNote`):
    /// text typed a moment ago and not saved yet would otherwise find the file changed and be a conflict.
    @ObservationIgnored var saveOpenNote: (@MainActor (VaultPath) async -> Void)?
    private(set) var definition: BaseDefinition?
    /// Set while the base's file is only in the cloud (`BaseCloudWait.swift`).
    private(set) var cloudWait: BaseCloudWait?
    private(set) var loadErrorMessage: String?
    private(set) var viewSelectionErrorMessage: String?
    private(set) var result: BaseQueryResult? { didSet { emptyCellKinds = [:] } }
    /// The editors `kindOfEmptyCell` found for the result's columns, since every empty cell looks its own up.
    @ObservationIgnored private var emptyCellKinds: [BasePropertyIdentifier: BasePropertyEditorKind] = [:]
    private(set) var isLoading = false
    /// A run following a change in the vault, while the rows stay on screen: the toolbar stays still.
    private var isRefreshingBehindRows = false
    /// Whether the toolbar shows that the base is at work.
    var showsProgress: Bool { isLoading && !isRefreshingBehindRows }
    var actionErrorMessage: String?
    private(set) var selectedViewIndex = 0
    /// A sort chosen from the column headers; nil uses the view's own sort.
    private(set) var sortOverride: [BaseSortKey]?
    private(set) var declaredTypes: [String: PropertyType] = [:]
    /// `declaredTypes` by case-folded name, since every editable cell looks its type up.
    @ObservationIgnored private var declaredTypesByFoldedName: [String: PropertyType] = [:]
    /// Checkbox values asked for that the base does not show yet, by edit request, so a
    /// quick second tap toggles from the value the first tap asked for.
    private(set) var requestedCheckboxValues: [String: Bool] = [:]
    /// Property writes run one after another, so each reads the note the previous one saved.
    @ObservationIgnored private var propertyWrites: Task<Void, Never>?
    /// The newest save of a note's properties. The next save waits for it: two at once would both start from the note as
    /// it was, and the second be refused.
    @ObservationIgnored private var newestPropertySave: Task<PropertySaveOutcome, Never>?
    /// Calendar moves the shown rows do not have yet, by note (`BaseDocumentModelCalendar.swift`).
    @ObservationIgnored var calendarMoves: [VaultPath: BaseCalendarMoveUnderWay] = [:]
    /// Note property names seen in the loaded records, for choosing columns.
    private(set) var availablePropertyKeys: [String] = []
    /// The revision `definition` was parsed from. Set together with `definition`, so an
    /// edit whose revision check passes also acts on the views the person saw.
    private(set) var sourceRevision: FileRevision?
    /// The text `definition` was parsed from, so a reload after an unrelated index change
    /// does not parse an unchanged base again.
    private(set) var parsedSourceText: String?
    private var preferredViewName: String?
    /// Reloads overlap when index changes arrive quickly; only the newest one publishes.
    private var reloadGeneration = 0
    private var queryGeneration = 0
    /// The query now running, cancelled when a newer run supersedes it.
    private var runningQuery: Task<QueryOutcome, any Error>?
    /// The records the last published run loaded. The next run reads again only the files
    /// whose index rows changed, so a save elsewhere or a header tap does not reload them all.
    private var loadedRecords = LoadedBaseRecords()
    /// False while the base is off screen: what the next run would save does not justify
    /// holding up to 5,000 records for a note that may not come back.
    @ObservationIgnored private var keepsLoadedRecords = true
    /// The record `this` was read as in the last published run.
    private var lastThisRecord: BaseFileRecord?
    /// The vault content version the last completed reload read, set by the view that owns
    /// this model, so a view appearing again does not reload unchanged content.
    @ObservationIgnored var loadedContentVersion: Int?
    /// The version of the vault's property types this base last followed (`BaseNoteServices.propertyTypesVersion`).
    @ObservationIgnored private var followedPropertyTypesVersion: Int?
    /// The day the shown rows were worked out on.
    @ObservationIgnored private var runDay: BaseRunDay?
    @ObservationIgnored var currentDate: @MainActor () -> Date = { .now }
    /// The edits this base saved, newest last, for Undo (`BaseDocumentModelLiveEditing.swift`).
    let editHistory = BaseEditHistory()
    /// Keeps the property list for the view editor small on vaults with many keys.
    private nonisolated static let maximumAvailablePropertyKeys = 300

    /// A base that came on screen keeps what its runs load, for the next run to reuse.
    func startKeepingLoadedRecords() {
        keepsLoadedRecords = true
    }

    /// A base inside a note left the screen: its result stays for when it comes back, and its
    /// loaded records go.
    func releaseLoadedRecords() {
        keepsLoadedRecords = false
        loadedRecords = LoadedBaseRecords()
    }

    /// The base, the note embedding it or a note edited in it was moved or renamed: the view chosen and the edits to undo stay.
    func followMove(from oldPath: VaultPath, to newPath: VaultPath) {
        editHistory.followMove(from: oldPath, to: newPath)
        func movedPath(of path: VaultPath) -> VaultPath? {
            path.isInside(oldPath) ? try? path.replacingPrefix(oldPath, with: newPath) : nil // One that cannot be named there keeps its path.
        }
        if case .file(let basePath) = source, let movedPath = movedPath(of: basePath) { source = .file(movedPath) }
        if let movedPath = movedPath(of: contextPath) { contextPath = movedPath }
    }

    /// Roughly what the model holds in memory, for the cache of bases off screen.
    var estimatedHeldBytes: Int {
        let cellCount = (result?.groups ?? []).reduce(0) { total, group in total + group.rows.reduce(0) { rowTotal, row in rowTotal + row.cells.count + 1 } }
        return cellCount * Self.estimatedBytesPerResultCell + loadedRecords.recordCount * Self.estimatedBytesPerLoadedRecord
            + loadedRecords.leftOutCount * Self.estimatedBytesPerFileLeftOut
    }

    /// A row's cell, with its text and its place in the row.
    private static let estimatedBytesPerResultCell = 128
    /// A record, with its path, properties, tags and links.
    private static let estimatedBytesPerLoadedRecord = 2_048
    /// A path, and the numbers of its index row.
    private static let estimatedBytesPerFileLeftOut = 160

    init(source: BaseSource, contextPath: VaultPath, store: VaultStore, index: VaultIndex, preferredViewName: String? = nil,
         didSaveFile: @escaping (VaultPath) -> Void = { _ in }) {
        self.source = source
        self.didSaveFile = didSaveFile
        self.contextPath = contextPath
        self.store = store
        self.index = index
        self.preferredViewName = preferredViewName
    }

    var views: [BaseView] { definition?.views ?? [] }
    var selectedView: BaseView? { views.indices.contains(selectedViewIndex) ? views[selectedViewIndex] : nil }
    var effectiveSort: [BaseSortKey] { sortOverride ?? selectedView?.sort ?? [] }
    var vaultRoot: URL { store.root }

    // MARK: Loading

    /// Follows a new version of the vault's content. Most saves cannot change what this base
    /// shows (the words typed in the note it is embedded in, or in another), and running the
    /// whole query at every autosave for each base in the note is what would otherwise happen.
    func followVaultChange(to contentVersion: Int, change: BaseContentChange?) async {
        if let change, change.version == contentVersion, loadedContentVersion == contentVersion - 1, await showsTheSame(after: change.paths) {
            if !Task.isCancelled { loadedContentVersion = contentVersion }
            return
        }
        isRefreshingBehindRows = result != nil
        defer { isRefreshingBehindRows = false }
        await reload()
        if !Task.isCancelled, loadErrorMessage == nil { loadedContentVersion = contentVersion }
    }

    /// Runs the base again when a property was given another type since: no note changes with it, and cells went on being shown
    /// and edited in the old one. The first version is the one the base is being read with.
    func followPropertyTypes(to version: Int?) async {
        guard let followedPropertyTypesVersion else { followedPropertyTypesVersion = version; return }
        guard followedPropertyTypesVersion != version else { return }
        if await store.propertyTypes() != declaredTypes {
            isRefreshingBehindRows = result != nil
            defer { isRefreshingBehindRows = false }
            await reload()
        }
        if !Task.isCancelled { self.followedPropertyTypesVersion = version }
    }

    /// Runs the view again when its rows are of an earlier day, now and at each midnight until cancelled: a base of today's
    /// tasks left open overnight, or opened again the next morning, went on showing the day before's.
    func followDays() async {
        await followDay()
        for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged) { await followDay() }
    }

    /// The same for the time zone, as after a flight: times are shown in the new one and were read in the old one.
    func followTimeZones() async {
        for await _ in NotificationCenter.default.notifications(named: .NSSystemTimeZoneDidChange) { await followDay() }
    }

    func followDay() async {
        guard isOfAnEarlierDay else { return }
        isRefreshingBehindRows = result != nil
        defer { isRefreshingBehindRows = false }
        await runQuery()
    }

    /// Whether the shown rows were worked out on another day, for a base that asks which day it is, or in another time zone.
    private var isOfAnEarlierDay: Bool {
        guard let runDay, let parsedSourceText else { return false }
        let today = BaseRunDay(at: currentDate())
        return runDay.timeZone != today.timeZone
            || (runDay.day != today.day && Self.dayReadingFunctions.contains(where: parsedSourceText.lowercased().contains))
    }

    /// What a formula or filter writes to ask which day it is.
    private static let dayReadingFunctions = ["today(", "now(", "relative("]

    /// Whether saved files leave this base as it is: not its definition, no row's or `this`'s
    /// properties, tags or links, and no other file now matching its filters. A base that
    /// shows files' sizes or times is run again, since every save changes those.
    /// With its records released, a base off screen cannot tell what its rows read, so it runs.
    func showsTheSame(after paths: Set<VaultPath>) async -> Bool {
        guard !loadedRecords.isEmpty else { return false }
        guard let definition, !definition.views.isEmpty, result != nil, loadErrorMessage == nil, let parsedSourceText,
            paths.count <= Self.maximumCheckedChangedFiles else { return false }
        if case .file(let basePath) = source, paths.contains(basePath) { return false }
        // Names count whatever their capitals.
        let lowercasedText = parsedSourceText.lowercased()
        if ["file.size", "file.mtime", "file.ctime"].contains(where: lowercasedText.contains) { return false }
        // A formula that reads other notes (a rollup through backlinks or links) changes with notes no row is.
        if result?.readsLinkedNotes == true { return false }
        if isOfAnEarlierDay { return false }
        if Self.otherNotesReadingFunctions.contains(where: lowercasedText.contains) { return false }
        let environment = BaseEvaluationEnvironment(now: .now, calendar: BaseDateFormatting.displayCalendar, declaredTypes: declaredTypes)
        for path in paths {
            guard let record = try? await index.baseRecord(at: path) else { return false } // Not known: the base runs.
            if path == contextPath {
                guard let lastThisRecord, Self.hasSameContent(record, lastThisRecord) else { return false }
            }
            if let loadedRecord = loadedRecords.record(at: path) {
                guard Self.hasSameContent(loadedRecords.contents.compacted(record), loadedRecord) else { return false }
            } else {
                // The columns the view editor offers are those of the files left out too.
                if loadedRecords.leftOut(path), !offersEveryProperty(of: record) { return false }
                // Not a row, and no file this view keeps: does it now pass the filters?
                let thisRecord = lastThisRecord ?? BaseFileRecord(path: contextPath, size: 0, createdDate: .now, modifiedDate: .now)
                let engine = BaseQueryEngine(definition: definition, environment: environment, thisRecord: thisRecord, provider: index.baseRecordProvider)
                let viewIndex = selectedViewIndex
                let matches = await Task.detached(priority: .userInitiated) { !engine.run(viewIndex: viewIndex, records: [record],
                    sortOverride: nil).rows.isEmpty }.value
                if matches { return false }
            }
        }
        return true
    }

    private func offersEveryProperty(of record: BaseFileRecord) -> Bool {
        let offeredKeys = Set(availablePropertyKeys)
        return offeredKeys.count >= Self.maximumAvailablePropertyKeys || record.properties.allSatisfy { property in offeredKeys.contains(property.key) }
    }

    /// What a formula writes to read notes other than its row: backlinks, a link's file, a link's links, a named file.
    private static let otherNotesReadingFunctions = ["backlinks", "asfile(", "linksto(", "file("]

    /// More files saved at once than this runs the base, rather than looking at each.
    private static let maximumCheckedChangedFiles = 16

    private nonisolated static func hasSameContent(_ first: BaseFileRecord, _ second: BaseFileRecord) -> Bool {
        first.properties == second.properties && first.tags == second.tags && first.links == second.links
    }

    /// Re-reads the definition and runs the selected view again. The selected view is
    /// kept by name, so a view another app inserts or removes does not move the
    /// selection, a header sort or an edit onto a different view.
    func reload() async {
        reloadGeneration += 1
        let generation = reloadGeneration
        isLoading = true
        do {
            let reading = try await readSource()
            guard let sourceText = reading.text else {
                guard generation == reloadGeneration else { return }
                cloudWait = reading.cloudWait
                loadErrorMessage = nil
                isLoading = false
                return
            }
            let parsedDefinition: BaseDefinition
            if let definition, sourceText == parsedSourceText {
                parsedDefinition = definition
            } else {
                parsedDefinition = try await Task.detached(priority: .userInitiated) { try BaseDefinition.parse(sourceText) }.value
            }
            let loadedDeclaredTypes = await store.propertyTypes()
            // A newer reload started while this one read or parsed; its definition wins.
            guard generation == reloadGeneration else { return }
            let previousViews = views
            sourceRevision = reading.revision
            cloudWait = reading.cloudWait
            parsedSourceText = sourceText
            declaredTypes = loadedDeclaredTypes
            declaredTypesByFoldedName = Dictionary(loadedDeclaredTypes.map { name, type in (Self.foldedPropertyName(name), type) },
                                                   uniquingKeysWith: { firstType, _ in firstType })
            definition = parsedDefinition
            loadErrorMessage = nil
            restoreSelection(in: parsedDefinition, previousViews: previousViews)
        } catch {
            guard generation == reloadGeneration else { return }
            if error is CancellationError {
                isLoading = false
                return
            }
            // A query still running for the old definition must not publish after this.
            runningQuery?.cancel()
            queryGeneration += 1
            definition = nil
            cloudWait = nil
            parsedSourceText = nil
            sourceRevision = nil
            result = nil
            loadErrorMessage = error.localizedDescription
            isLoading = false
            return
        }
        await runQuery()
    }

    private func restoreSelection(in parsedDefinition: BaseDefinition, previousViews: [BaseView]) {
        let views = parsedDefinition.views
        let previouslySelectedView = previousViews.indices.contains(selectedViewIndex) ? previousViews[selectedViewIndex] : nil
        if let preferredViewName {
            self.preferredViewName = nil
            // Two views may have one name: the shown one stays shown when it has it, such as after an edit of it.
            if previouslySelectedView != nil, selectedView?.name == preferredViewName {
                viewSelectionErrorMessage = nil
                return
            }
            if let namedIndex = views.firstIndex(where: { view in view.name == preferredViewName }) {
                if namedIndex != selectedViewIndex {
                    // Another view is shown, such as one just added: the former one's header sort and rows are not its own.
                    selectedViewIndex = namedIndex
                    sortOverride = nil
                    result = nil
                }
                viewSelectionErrorMessage = nil
                return
            }
            viewSelectionErrorMessage = "This base has no view named “\(preferredViewName)”. Showing “\(views.first?.name ?? "Table")” instead."
            selectedViewIndex = 0
            sortOverride = nil
            return
        }
        guard previouslySelectedView != nil else {
            selectedViewIndex = max(0, min(selectedViewIndex, views.count - 1))
            return
        }
        if let shownIndex = BaseView.index(ofViewAt: selectedViewIndex, of: previousViews, in: views) {
            selectedViewIndex = shownIndex
            return
        }
        // The selected view is gone: its header sort belongs to no remaining view.
        selectedViewIndex = max(0, min(selectedViewIndex, views.count - 1))
        sortOverride = nil
        result = nil
    }

    /// Runs the selected view over the index. A newer run supersedes an older one and
    /// cancels it, as does cancelling the task that awaits this run.
    func runQuery() async {
        guard let definition, !definition.views.isEmpty else { return }
        runningQuery?.cancel()
        queryGeneration += 1
        let generation = queryGeneration
        isLoading = true
        let viewIndex = selectedViewIndex
        let sortOverride = sortOverride
        let runDate = currentDate()
        let environment = BaseEvaluationEnvironment(now: runDate, calendar: BaseDateFormatting.displayCalendar, declaredTypes: declaredTypes)
        let contextPath = contextPath
        let index = index
        let previouslyLoadedRecords = loadedRecords
        let sourceText = parsedSourceText
        let ownFile: VaultPath? = if case .file(let basePath) = source { basePath } else { nil }
        // Detached: record lookups through the provider read SQLite synchronously. A
        // detached task does not inherit cancellation, so it is cancelled explicitly.
        let queryTask = Task.detached(priority: .userInitiated) { () throws -> QueryOutcome in
            let indexedContext = try await index.baseRecord(at: contextPath)
            try Task.checkCancellation()
            let thisRecord = indexedContext ?? BaseFileRecord(path: contextPath, size: 0, createdDate: .now, modifiedDate: .now)
            let view = definition.views[viewIndex]
            if definition.hasUnreadableFilters || view.hasUnreadableFilters {
                let engine = BaseQueryEngine(definition: definition, environment: environment, thisRecord: thisRecord, provider: index.baseRecordProvider)
                return QueryOutcome(result: engine.run(viewIndex: viewIndex, records: [], sortOverride: sortOverride),
                                    availablePropertyKeys: [], loadedRecords: LoadedBaseRecords(),
                                        thisRecord: thisRecord)
            }
            let recordContents = sourceText.map { sourceText in
                // A header's sort is not in the text; its property is kept too.
                let sortedNames = (sortOverride ?? []).map { sortKey in
                    if case .note(let name) = sortKey.property { return name }
                    return ""
                }
                return BaseRecordContents(baseSourceText: ([sourceText] + sortedNames).joined(separator: "\n"), viewTypes: definition.views.map(\.type))
            } ?? .everything
            // The notes its formulas follow links to are read like its rows: only what the base's text can name.
            let provider = index.baseRecordProvider(contents: recordContents)
            let filters = [definition.filters, view.filters].compactMap { filter in filter }
            let prefilter = BaseRecordPrefilter.extract(from: filters, definition: definition, environment: environment, thisRecord: thisRecord, provider: provider)
            let engine = BaseQueryEngine(definition: definition, environment: environment, thisRecord: thisRecord, provider: provider)
            // Every file that can match is loaded as a compact record, except those the last run left out and that are unchanged.
            let (batch, loadedRecords) = try await index.baseRecords(matching: prefilter, contents: recordContents, reusing: previouslyLoadedRecords,
                                                                             conditions: BaseFilterConditions(filters: filters, engine: engine))
            try Task.checkCancellation()
            let propertyKeys = try await index.basePropertyKeys(of: batch, limit: Self.maximumAvailablePropertyKeys)
            let sortedKeys = propertyKeys.sorted { leftKey, rightKey in leftKey.localizedStandardCompare(rightKey) == .orderedAscending }
            // A base never lists its own file: a new base of every file would otherwise show itself among its notes.
            let records = ownFile.map { ownFile in batch.records.filter { record in record.path != ownFile } } ?? batch.records
            let (queryResult, filesLeftOut) = engine.runNamingFilesLeftOut(viewIndex: viewIndex, records: records, sortOverride: sortOverride)
            // The evaluator cannot throw, so a lookup the database failed read as a missing
            // record or link; the rows computed from it are not shown.
            try provider.throwIfLookupFailed()
            return QueryOutcome(result: queryResult, availablePropertyKeys: sortedKeys, loadedRecords: loadedRecords.lettingGo(of: filesLeftOut),
                                thisRecord: thisRecord)
        }
        runningQuery = queryTask
        do {
            let outcome = try await withTaskCancellationHandler {
                try await queryTask.value
            } onCancel: {
                queryTask.cancel()
            }
            guard generation == queryGeneration else { return }
            loadedRecords = keepsLoadedRecords ? outcome.loadedRecords : LoadedBaseRecords()
            lastThisRecord = outcome.thisRecord
            runDay = BaseRunDay(at: runDate)
            // Publishing an identical result would lay out every visible row again.
            if !(result.map { shownResult in Self.hasSameContent(shownResult, outcome.result) } ?? false) { result = outcome.result }
            calendarMoves = calendarMoves.filter { _, move in !move.isSaved }
            availablePropertyKeys = outcome.availablePropertyKeys
            actionErrorMessage = nil
        } catch is CancellationError {
        } catch {
            guard generation == queryGeneration else { return }
            actionErrorMessage = error.localizedDescription
        }
        if generation == queryGeneration {
            isLoading = false
            runningQuery = nil
        }
    }

    private struct QueryOutcome: Sendable {
        let result: BaseQueryResult
        let availablePropertyKeys: [String]
        let loadedRecords: LoadedBaseRecords
        let thisRecord: BaseFileRecord
    }

    nonisolated static func hasSameContent(_ leftResult: BaseQueryResult, _ rightResult: BaseQueryResult) -> Bool {
        leftResult.matchingCount == rightResult.matchingCount && leftResult.view == rightResult.view && leftResult.columns == rightResult.columns
            && leftResult.problems == rightResult.problems && leftResult.mapCenter == rightResult.mapCenter
            && leftResult.summaries == rightResult.summaries && leftResult.groups == rightResult.groups
            && leftResult.readsLinkedNotes == rightResult.readsLinkedNotes
    }

    /// Shows the view with this name, as a `[[Books.base#Gallery]]` link asks; before the
    /// definition loads, the name is kept for the first load.
    func selectView(named viewName: String) async {
        guard definition != nil else {
            preferredViewName = viewName
            return
        }
        guard let viewIndex = views.firstIndex(where: { view in view.name == viewName }) else {
            viewSelectionErrorMessage = "This base has no view named “\(viewName)”. Showing “\(selectedView?.name ?? "Table")” instead."
            return
        }
        await selectView(viewIndex)
    }

    func selectView(_ viewIndex: Int) async {
        guard views.indices.contains(viewIndex) else { return }
        viewSelectionErrorMessage = nil
        guard viewIndex != selectedViewIndex else { return }
        selectedViewIndex = viewIndex
        sortOverride = nil
        // The rows of the view left stay until the chosen one's are there: the page went blank between the two.
        await runQuery()
        guard !isLoading, let result, result.view.id != selectedView?.id else { return }
        self.result = nil // The query failed: the rows left are not the chosen view's.
    }

    /// Header taps cycle ascending → descending → the view's own sort. When the view's own
    /// sort already puts this column first in descending order, returning to it would change
    /// nothing, so the tap sorts ascending instead and every tap changes the order.
    func toggleSort(on property: BasePropertyIdentifier) async {
        sortOverride = Self.sortOverride(afterTappingHeaderOf: property, effectiveSort: effectiveSort, viewSort: selectedView?.sort ?? [])
        await runQuery()
    }

    nonisolated static func sortOverride(afterTappingHeaderOf property: BasePropertyIdentifier, effectiveSort: [BaseSortKey],
                                         viewSort: [BaseSortKey]) -> [BaseSortKey]? {
        let ascending = [BaseSortKey(property: property, direction: .ascending)]
        let descending = [BaseSortKey(property: property, direction: .descending)]
        guard let current = effectiveSort.first, current.property == property else { return ascending }
        if current.direction == .ascending { return descending }
        return viewSort.first == descending.first ? ascending : nil
    }

    func setSort(on property: BasePropertyIdentifier, direction: BaseSortDirection) async {
        sortOverride = [BaseSortKey(property: property, direction: direction)]
        await runQuery()
    }

    func resetSort() async {
        sortOverride = nil
        await runQuery()
    }

    // MARK: Editing the base

    /// Only `.base` files are edited from here; a code block belongs to its note's editor.
    var canEditDefinition: Bool {
        if case .file = source, definition != nil, cloudWait == nil { return true }
        return false
    }

    /// Applies an edit to the `.base` file with a revision-checked save, then reloads.
    /// Refuses when the file changed since it was loaded, so another app's edit is
    /// never overwritten, and when `target` no longer names the same view, so an edit
    /// prepared on one view (such as in the view editor) never lands on another.
    /// - Returns: The edit's result, or nil when nothing was saved.
    /// - Parameter selectingViewNamed: The view to keep selected afterwards, such as the
    ///   new name of a renamed view.
    func editDefinition<EditResult: Sendable>(target: BaseViewTarget? = nil, selectingViewNamed viewNameAfterEdit: String? = nil,
                                              _ change: @escaping @Sendable (inout BaseDefinitionEditor) throws -> EditResult) async -> EditResult? {
        guard case .file(let path) = source else { return nil }
        do {
            let snapshot = try await store.read(path, maximumBytes: BaseDefinition.maximumSourceBytes)
            guard let sourceRevision, snapshot.revision == sourceRevision else {
                await reload()
                throw GraphiteError.invalidFile("This base changed in another window or app, so Graphite reloaded it. Make the change again.")
            }
            if let target, !(definition?.views.contains(where: target.matches) ?? false) {
                throw GraphiteError.invalidFile("The view “\(target.name)” changed in another window or app. Make the change again.")
            }
            guard let fileText = UTF8FileText(snapshot.data) else { throw NoteTextEncoding.unreadableText(of: "This base", snapshot.data) }
            let text = fileText.text
            let (updatedText, editResult) = try await Task.detached(priority: .userInitiated) {
                var editor = try BaseDefinitionEditor(yaml: text)
                let editResult = try change(&editor)
                return (try editor.yaml(), editResult)
            }.value
            // `sourceRevision` keeps naming the text `definition` was parsed from until the
            // reload below parses the saved text, so an edit started meanwhile is refused
            // rather than checked against views this edit replaced.
            let savedRevision = try await store.save(fileText.encoded(updatedText), at: path, expecting: .revision(snapshot.revision))
            editHistory.record(BaseEditStep(file: .definition, previousText: text, savedRevision: savedRevision))
            didSaveFile(path)
            if let viewNameAfterEdit, !viewNameAfterEdit.isEmpty { preferredViewName = viewNameAfterEdit }
            await reload()
            return editResult
        } catch {
            actionErrorMessage = error.localizedDescription
            return nil
        }
    }

    // `selectedViewIndex` counts the views shown in the menu. The file's editor counts
    // entries of the `views` list, which can include entries that are not views, so it
    // is given `BaseView.id`, the view's position in that list.

    /// Selects the view at `position` in the file's `views` list, after an edit added it.
    private func selectView(atPosition position: Int) async {
        guard let viewIndex = views.firstIndex(where: { view in view.id == position }) else { return }
        await selectView(viewIndex)
    }

    /// Writes the header sort into the view, as Obsidian saves sort changes.
    func saveSortToView() async {
        guard let sortOverride, let view = selectedView else { return }
        let viewPosition = view.id
        if await editDefinition(target: BaseViewTarget(view), { editor in try editor.setSort(sortOverride, forViewAt: viewPosition) }) != nil {
            self.sortOverride = nil
            await runQuery()
        }
    }

    /// Writes a table column's width into the selected view's `columnSize`, as Obsidian
    /// does when a column's edge is dragged. Nil removes the width, so the column takes
    /// its default one again.
    /// - Returns: Whether the base was saved.
    @discardableResult
    func setColumnWidth(_ width: Double?, of property: BasePropertyIdentifier) async -> Bool {
        guard let view = selectedView else { return false }
        let viewPosition = view.id
        return await editDefinition(target: BaseViewTarget(view), { editor in try editor.setColumnWidth(width, of: property, forViewAt: viewPosition) }) != nil
    }

    /// Shows the new view at once, with the shown view's properties. The vault's own reload after the save can supersede the edit's reload, so the new
    /// view is chosen by name for whichever reload reads the saved file, as well as by its position afterwards.
    /// - Parameter viewName: What to call it; a built-in type's usual name otherwise.
    func addView(type: BaseViewType, named viewName: String? = nil) async {
        let name = uniqueViewName(viewName ?? type.defaultViewName)
        // The new view lists the properties the shown one does: a card of a file's name alone says little.
        let order = selectedView.map { view in view.order.isEmpty ? [.file("name")] : view.order } ?? [.file("name")]
        if let newPosition = await editDefinition(selectingViewNamed: name, { editor in editor.addView(type: type, name: name, order: order) }) {
            await selectView(atPosition: newPosition)
        }
    }

    func duplicateSelectedView() async {
        guard let view = selectedView else { return }
        let viewPosition = view.id
        let name = uniqueViewName(view.name + " copy")
        if let newPosition = await editDefinition(target: BaseViewTarget(view), selectingViewNamed: name, { editor in
            try editor.duplicateView(at: viewPosition, name: name)
        }) {
            await selectView(atPosition: newPosition)
        }
    }

    /// Deletes the view the person confirmed, even if the selection moved since.
    func deleteView(_ target: BaseViewTarget) async {
        guard views.count > 1 else { return }
        let viewPosition = target.position
        let viewIndex = selectedViewIndex
        let wasSelected = selectedView.map(target.matches) ?? false
        if await editDefinition(target: target, { editor in try editor.removeView(at: viewPosition) }) != nil {
            guard wasSelected else { return }
            selectedViewIndex = max(0, min(viewIndex, views.count - 1))
            sortOverride = nil
            result = nil
            await runQuery()
        }
    }

    private func uniqueViewName(_ baseName: String) -> String {
        let existingNames = Set(views.map(\.name))
        guard existingNames.contains(baseName) else { return baseName }
        for suffixNumber in 2...1_000 where !existingNames.contains("\(baseName) \(suffixNumber)") { return "\(baseName) \(suffixNumber)" }
        return baseName
    }

    // MARK: Links

    /// The file a link cell points to, if exactly one, resolved by the index as the base
    /// resolves it (`asFile()`): beside the note first, then from the vault root, then by
    /// name. The index lists files only, so a folder is never a link's destination and
    /// `[[Books]]` reaches `Books.md` even beside a `Books` folder.
    /// - Throws: When the index cannot be read, so that is not reported as a link with
    ///   no match.
    func resolve(_ link: BaseLink) async throws -> VaultPath? {
        guard !link.isExternal else { return nil }
        let source = link.source ?? contextPath
        return try await index.resolve(link.target, from: source, isWiki: link.isWiki).first
    }

    /// Where the vault's placed notes are, by the properties the Map View reads, for a map view
    /// with no markers and no center to open on (`BaseMapView`). Without them (an index that
    /// cannot be read) the map opens where MapKit opens one, so a failure here is not reported.
    func vaultPlaceCoordinates() async -> [BaseCoordinate] {
        let vaultRoot = store.root
        let propertyNames = await Task.detached(priority: .userInitiated) { PlacedNote.propertyNames(vaultRoot: vaultRoot) }.value
        return ((try? await index.placedNotes(propertyNames: propertyNames)) ?? []).map(\.coordinate)
    }

    // MARK: Editing

    /// Whether a cell's property can be edited from the base: note properties only,
    /// never the note that embeds this base (its open editor owns that text). For a
    /// base opened on its own, `contextPath` is the `.base` file, which is never a row
    /// that can be edited.
    func canEdit(_ property: BasePropertyIdentifier, of path: VaultPath) -> Bool {
        guard case .note = property, DocumentKind(path: path) == .markdown else { return false }
        return path != contextPath
    }

    /// Whether a value can round-trip through the property editor. A mapping, or a list
    /// holding mappings or lists, would be rewritten as its display text and lose its
    /// nested structure, so it is edited in the note instead.
    nonisolated static func canEditValue(_ value: BaseValue?) -> Bool {
        switch value {
        case .object: false
        case .list(let elements): !elements.contains { element in
            switch element {
            case .object, .list: true
            default: false
            }
        }
        default: true
        }
    }

    func editorKind(for property: BasePropertyIdentifier, currentValue: BaseValue?) -> BasePropertyEditorKind {
        let declaredType = declaredTypes[property.name] ?? declaredTypesByFoldedName[Self.foldedPropertyName(property.name)]
        switch declaredType {
        case .number: return .number
        case .checkbox: return .checkbox
        case .date: return .date
        case .datetime: return .dateTime
        case .multitext, .tags, .aliases: return .list
        case .text: return .text
        case nil: break
        }
        return Self.editorKind(for: currentValue) ?? kindOfEmptyCell(of: property)
    }

    /// The editor of an empty cell of a property without a declared type: the one of the first value in its column, as
    /// Obsidian takes the type from the property's other values. A number typed there as text would be written in quotes.
    private func kindOfEmptyCell(of property: BasePropertyIdentifier) -> BasePropertyEditorKind {
        // `tags`, `aliases` and `cssclasses` are lists by their names.
        if NoteProperties.defaultType(forKey: property.name.lowercased()) != nil { return .list }
        if let knownKind = emptyCellKinds[property] { return knownKind }
        var kind = BasePropertyEditorKind.text
        if let result, let column = result.columns.firstIndex(where: { column in column.property == property }) {
            kind = result.groups.lazy.flatMap(\.rows).compactMap { row in Self.editorKind(for: row.cells[column].value) }.first ?? .text
        }
        emptyCellKinds[property] = kind
        return kind
    }

    /// The editor of a value by what it is; nil for an empty one.
    private nonisolated static func editorKind(for value: BaseValue?) -> BasePropertyEditorKind? {
        switch value {
        case nil, .null: return nil
        case .boolean: return .checkbox
        case .number: return .number
        case .date(let date): return date.hasTime ? .dateTime : .date
        case .list: return .list
        default: return .text
        }
    }

    private nonisolated static func foldedPropertyName(_ name: String) -> String {
        name.folding(options: .caseInsensitive, locale: nil)
    }

    /// Checks or unchecks a checkbox cell, starting from the value the person sees: the
    /// value an earlier tap asked for while its save is running, otherwise `shownValue`.
    func toggleCheckbox(_ request: BaseEditRequest, shownValue: Bool) async {
        let isChecked = !(requestedCheckboxValues[request.id] ?? shownValue)
        requestedCheckboxValues[request.id] = isChecked
        let previousWrite = propertyWrites
        let write = Task {
            await previousWrite?.value
            await self.setProperty(request.property, of: request.path, to: .checkbox(isChecked))
        }
        propertyWrites = write
        await write.value
        if requestedCheckboxValues[request.id] == isChecked { requestedCheckboxValues[request.id] = nil }
    }

    /// Writes one property into the note's frontmatter with a revision-checked save,
    /// refreshes that note's index rows, and runs the view again.
    /// - Returns: Whether the note was saved (or already had this value).
    @discardableResult
    func setProperty(_ property: BasePropertyIdentifier, of path: VaultPath, to value: PropertyValue?) async -> Bool {
        await setProperties([BasePropertyWrite(property: property, value: value)], of: path)
    }

    /// Writes several properties into the note's frontmatter in one revision-checked save, as a calendar's move
    /// writes a start and an end together, so the note never holds one without the other.
    /// - Returns: Whether the note was saved (or already had these values).
    @discardableResult
    func setProperties(_ writes: [BasePropertyWrite], of path: VaultPath) async -> Bool {
        await setProperties(writes.map(\.property), of: path) { _ in writes }
    }

    /// Writes `properties` with the values `writes` finds for the note's text, read once every earlier save has ended.
    /// - Returns: Whether the note was saved (or already had these values).
    func setProperties(_ properties: [BasePropertyIdentifier], of path: VaultPath,
                       writes: @escaping @Sendable (_ noteText: String) -> [BasePropertyWrite]) async -> Bool {
        guard !properties.isEmpty, properties.allSatisfy({ property in canEdit(property, of: path) }) else { return false }
        let previousSave = newestPropertySave
        let save = Task {
            _ = await previousSave?.value
            return await self.saveProperties(of: path, writes: writes)
        }
        newestPropertySave = save
        switch await save.value {
        case .failed: return false
        case .unchanged: return true
        case .saved: break
        }
        // The note is saved from here on, so a failure to refresh the index is reported as
        // that, never as a failed edit that the person might repeat.
        didSaveFile(path)
        var indexErrorMessage: String?
        do {
            try await index.refresh(paths: [path], root: store.root)
        } catch {
            indexErrorMessage = "The change was saved to “\(path.name)”, but the base can't show it"
                + " until the vault index updates. \(error.localizedDescription)"
        }
        await runQuery()
        if let indexErrorMessage { actionErrorMessage = indexErrorMessage }
        return true
    }

    private enum PropertySaveOutcome {
        case saved, unchanged, failed
    }

    private func saveProperties(of path: VaultPath, writes: @escaping @Sendable (_ noteText: String) -> [BasePropertyWrite]) async -> PropertySaveOutcome {
        let store = store
        let declaredTypes = declaredTypes
        await saveOpenNote?(path)
        do {
            let snapshot = try await store.read(path, maximumBytes: Self.maximumEditableNoteBytes)
            guard let noteFileText = UTF8FileText(snapshot.data) else { throw NoteTextEncoding.unreadableText(of: "This note", snapshot.data) }
            let noteText = noteFileText.text
            let updatedText = try await Task.detached(priority: .userInitiated) {
                try writes(noteText).reduce(noteText) { text, write in
                    try BasePropertyEditing.settingProperty(write.property.name, to: write.value, typedItemPositions: write.typedItemPositions, in: text,
                                                            declaredTypes: declaredTypes)
                }
            }.value
            guard updatedText != noteText else { return .unchanged }
            let savedRevision = try await store.save(noteFileText.encoded(updatedText), at: path, expecting: .revision(snapshot.revision))
            editHistory.record(BaseEditStep(file: .note(path), previousText: noteText, savedRevision: savedRevision))
            return .saved
        } catch {
            actionErrorMessage = error.localizedDescription
            return .failed
        }
    }

    // MARK: Moving cards between a board's columns

    /// Whether a board's card can move to another column: the view groups by a note
    /// property, which moving writes, and the card is a note the base may edit. Obsidian
    /// also moves no card of a board grouped by a formula or a file property.
    func canMoveToGroup(_ path: VaultPath) -> Bool {
        guard let groupBy = selectedView?.groupBy else { return false }
        return canEdit(groupBy.property, of: path)
    }

    /// Moves a card to the column of `groupKey` by writing that value into the note's
    /// grouped property, as Obsidian does when a card is dragged. The write is the
    /// property edit every view makes, with its checks.
    /// - Returns: Whether the note was saved (or already had this value).
    @discardableResult
    func moveToGroup(_ path: VaultPath, groupKey: BaseCellValue) async -> Bool {
        guard let groupBy = selectedView?.groupBy, canMoveToGroup(path), let value = Self.propertyValue(forGroupKey: groupKey) else { return false }
        let write = BasePropertyWrite(property: groupBy.property, value: value, typedItemPositions: Self.typedItemPositions(ofGroupKey: groupKey))
        return await setProperties([write], of: path)
    }

    /// The property value that puts a note into the group with this key: the key itself,
    /// written as a note property holds it, or no value for the column of empty values.
    /// Nil for a key no property value reads back as, such as an error or a file.
    nonisolated static func propertyValue(forGroupKey groupKey: BaseCellValue) -> PropertyValue? {
        guard case .value(let value) = groupKey else { return nil }
        if value.isEmptyValue { return .empty }
        switch value {
        case .string(let text): return .text(text)
        case .number(let number): return .number(number)
        case .boolean(let isTrue): return .checkbox(isTrue)
        case .date(let date):
            let dateText = BaseDateFormatting.defaultText(for: date, calendar: BaseDateFormatting.displayCalendar)
            return date.hasTime ? .dateTime(dateText) : .date(dateText)
        case .link: return .text(BasePropertyDraft.sourceText(value))
        case .list(let elements):
            let items = elements.compactMap { element -> String? in
                switch element {
                case .string, .number, .boolean, .link: BasePropertyDraft.sourceText(element)
                default: nil
                }
            }
            return items.count == elements.count ? .list(items) : nil
        default: return nil
        }
    }

    /// The property as written in the note's frontmatter. A base value cannot tell an
    /// embed or a Markdown link from a Wikilink, or show a date's written separator, so
    /// the cell editor starts from this text to keep them. Nil when the note or its
    /// frontmatter cannot be read, or the note has no such property.
    func writtenPropertyNode(_ property: BasePropertyIdentifier, of path: VaultPath) async -> BaseFrontmatterNode? {
        guard let snapshot = try? await store.read(path, maximumBytes: Self.maximumEditableNoteBytes),
              let noteText = UTF8FileText(snapshot.data)?.text else { return nil }
        return await Task.detached(priority: .userInitiated) { Self.writtenNode(of: property, in: noteText) }.value
    }

    nonisolated static func writtenNode(of property: BasePropertyIdentifier, in noteText: String) -> BaseFrontmatterNode? {
        let propertyName = property.name.trimmingCharacters(in: .whitespaces)
        guard let yaml = BasePropertyEditing.frontmatterYAML(in: noteText),
              let entries = BaseFrontmatter.entries(fromYAML: yaml) else { return nil }
        // The same entry `BasePropertyEditing.settingProperty` changes on saving.
        let entry = entries.first { entry in entry.key == propertyName }
            ?? entries.first { entry in entry.key.caseInsensitiveCompare(propertyName) == .orderedSame }
        return entry?.node
    }
}

/// A value to write into one property of a note; nil removes the property.
struct BasePropertyWrite: Sendable {
    let property: BasePropertyIdentifier
    let value: PropertyValue?
    /// Which items of a list are numbers or checkboxes (`NoteProperty.typedItemPositions`).
    var typedItemPositions: Set<Int>?
}

/// One view of a base as the person saw it: its position in the file's `views` list and
/// its name. An edit prepared on a view checks both, so it never lands on another view.
struct BaseViewTarget: Hashable {
    let position: Int
    let name: String

    init(_ view: BaseView) {
        self.init(position: view.id, name: view.name)
    }

    init(position: Int, name: String) {
        self.position = position
        self.name = name
    }

    func matches(_ view: BaseView) -> Bool { view.id == position && view.name == name }
}

/// The text of a UTF-8 file and whether it began with a byte order mark. Decoding drops a
/// leading mark, so saving only `Data(text.utf8)` would remove one the person never
/// edited; `encoded(_:)` puts it back.
struct UTF8FileText {
    private static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
    let text: String
    let hasByteOrderMark: Bool

    init?(_ data: Data) {
        guard !TextEncodingProblem.isUTF16(data) else { return nil } // Without a mark it is valid UTF-8 as well.
        hasByteOrderMark = data.starts(with: Self.byteOrderMark)
        guard let decodedText = String(data: hasByteOrderMark ? Data(data.dropFirst(Self.byteOrderMark.count)) : data, encoding: .utf8) else { return nil }
        text = decodedText
    }

    func encoded(_ updatedText: String) -> Data {
        (hasByteOrderMark ? Data(Self.byteOrderMark) : Data()) + Data(updatedText.utf8)
    }
}

enum BasePropertyEditorKind {
    case text, number, checkbox, date, dateTime, list
}

extension BaseDocumentModel {
    /// Runs `evaluate` off the main actor with the context note's record and the index's record provider, then throws
    /// the first lookup the index could not answer, so work outside a query run (New) evaluates the base's formulas
    /// as a run does. Detached: the provider's lookups read the index's database synchronously.
    func evaluatingWithIndexRecords<Answer: Sendable>(
        _ evaluate: @escaping @Sendable (_ thisRecord: BaseFileRecord?, _ provider: any BaseRecordProvider) throws -> Answer
    ) async throws -> Answer {
        let index = index
        let provider = index.baseRecordProvider
        let contextPath = contextPath
        return try await Task.detached(priority: .userInitiated) { () throws -> Answer in
            let answer = try evaluate(try await index.baseRecord(at: contextPath), provider)
            try provider.throwIfLookupFailed()
            return answer
        }.value
    }
}

extension BaseViewType {
    /// The name Obsidian gives a new view of this type.
    var defaultViewName: String {
        switch self {
        case .table: "Table"
        case .cards: "Cards"
        case .list: "List"
        case .map: "Map"
        case .kanban: "Kanban"
        case .calendar: "Calendar"
        case .unsupported(let name): name.capitalized
        }
    }
}
