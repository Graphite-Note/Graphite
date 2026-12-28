/**
 * File: BaseQuery.swift
 * ---------------------
 * Layer: Core
 * Description: Runs one view of a base over a bounded set of records: filters, sorting, limit, grouping, cells,
 *              summaries and what each view type needs besides its columns.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 27/12/2026
 */

import Foundation

/// A computed cell: a value, or the reason the expression failed for this row.
public enum BaseCellValue: Hashable, Sendable {
    case value(BaseValue)
    case error(String)

    public var value: BaseValue? {
        if case .value(let value) = self { return value }
        return nil
    }
}

public struct BaseColumn: Hashable, Sendable, Identifiable {
    public let property: BasePropertyIdentifier
    public let displayName: String
    public var id: BasePropertyIdentifier { property }
}

public struct BaseCoordinate: Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double
    public init?(latitude: Double, longitude: Double) {
        guard latitude.isFinite, longitude.isFinite, (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }

    /// The Maps plugin's formats: `[lat, lng]` (numbers or numeric text) or `"lat, lng"`.
    /// Text with any other number of parts, such as decimal commas (`"48,85, 2,35"`),
    /// is not a coordinate: reading its first two parts would misplace the marker.
    public init?(value: BaseValue) {
        func number(_ element: BaseValue) -> Double? {
            switch element {
            case .number(let number): return number
            case .string(let text): return Double(text.trimmingCharacters(in: .whitespaces))
            default: return nil
            }
        }
        switch value {
        case .list(let elements):
            guard elements.count >= 2, let latitude = number(elements[0]), let longitude = number(elements[1]) else { return nil }
            self.init(latitude: latitude, longitude: longitude)
        case .string(let text):
            let parts = text.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")).split(separator: ",")
            guard parts.count == 2, let latitude = Double(parts[0].trimmingCharacters(in: .whitespaces)),
                  let longitude = Double(parts[1].trimmingCharacters(in: .whitespaces)) else { return nil }
            self.init(latitude: latitude, longitude: longitude)
        default:
            return nil
        }
    }

    /// Every place a value holds, each once, in its order: one in the formats above, or several, written as pairs one after
    /// the other (`[lat, lng, lat, lng]`) or as a list of `"lat, lng"` texts. The first is the one Obsidian's Maps plugin
    /// reads from the pairs; it reads a list of texts wrongly, so Graphite writes pairs (`NotePlaceEditing`).
    public static func places(in value: BaseValue) -> [BaseCoordinate] {
        guard case .list(let elements) = value else { return BaseCoordinate(value: value).map { place in [place] } ?? [] }
        let places = placesWrittenAsTexts(elements) ?? placesWrittenAsPairs(elements) ?? BaseCoordinate(value: value).map { place in [place] } ?? []
        var listedPlaces: Set<BaseCoordinate> = []
        return places.filter { place in listedPlaces.insert(place).inserted }
    }

    /// The places of a list whose every item is a `"lat, lng"` text; nil for any other list.
    private static func placesWrittenAsTexts(_ elements: [BaseValue]) -> [BaseCoordinate]? {
        guard !elements.isEmpty else { return nil }
        let places = elements.compactMap { element -> BaseCoordinate? in
            guard case .string = element else { return nil }
            return BaseCoordinate(value: element)
        }
        return places.count == elements.count ? places : nil
    }

    /// The places of a list of two or more pairs of numbers; nil when a number is left over or a pair is no place.
    private static func placesWrittenAsPairs(_ elements: [BaseValue]) -> [BaseCoordinate]? {
        guard elements.count >= 4, elements.count.isMultiple(of: 2) else { return nil }
        let places = stride(from: 0, to: elements.count, by: 2).compactMap { pairStart in
            BaseCoordinate(value: .list(Array(elements[pairStart...pairStart + 1])))
        }
        return places.count * 2 == elements.count ? places : nil
    }
}

/// Where a card's cover comes from.
public enum BaseImageReference: Hashable, Sendable {
    case vaultFile(VaultPath)
    case remote(URL)
    /// A CSS hex color such as `#F54927`, drawn as a solid cover.
    case color(String)
}

/// Values a view needs besides its columns: card covers, map markers and calendar dates.
public struct BaseRowPresentation: Hashable, Sendable {
    public var coverImage: BaseImageReference?
    /// The places the row's coordinates property holds, a marker each.
    public var coordinates: [BaseCoordinate] = []
    /// The first of them.
    public var coordinate: BaseCoordinate? { coordinates.first }
    public var markerIcon: String?
    public var markerColor: String?
    /// A calendar view's `startDate` and `endDate`, when they hold dates.
    public var calendarStart: BaseDate?
    public var calendarEnd: BaseDate?
    public init() {}
}

public struct BaseResultRow: Identifiable, Hashable, Sendable {
    public let path: VaultPath
    /// Aligned with `BaseQueryResult.columns`.
    public let cells: [BaseCellValue]
    public let presentation: BaseRowPresentation
    /// In a view of a type Graphite does not draw (a community plugin's), every formula of the
    /// base that is not a column: Obsidian evaluates any formula a plugin asks a row for
    /// (`getValue('formula.rating')`), such as one a view option names. Empty in other views.
    public var otherFormulaCells: [BasePropertyIdentifier: BaseCellValue] = [:]
    public var id: VaultPath { path }
}

public struct BaseSummaryCell: Hashable, Sendable {
    public let name: String
    public let value: BaseCellValue
}

public struct BaseResultGroup: Identifiable, Hashable, Sendable {
    public let id: Int
    /// The grouping value, or nil when the view is not grouped.
    public let key: BaseCellValue?
    public let rows: [BaseResultRow]
    /// Summaries for this group's rows, by column.
    public let summaries: [BasePropertyIdentifier: BaseSummaryCell]
    /// The group's rows a result keeping only some rows (`keepingRows(at:)`, a printed page)
    /// left out; none otherwise.
    public var leftOutRows = BaseLeftOutRows()
}

public struct BaseQueryResult: Sendable {
    public let view: BaseView
    public let columns: [BaseColumn]
    /// The grouping property's display name, shown before each group's value; nil when
    /// the view is not grouped.
    public let groupDisplayName: String?
    public let groups: [BaseResultGroup]
    /// Summaries over every displayed row.
    public let summaries: [BasePropertyIdentifier: BaseSummaryCell]
    /// Rows that passed the filters, before `limit`.
    public let matchingCount: Int
    /// Problems with the base or its filters, for the user.
    public let problems: [String]
    /// The map view's configured center, evaluated against `this`.
    public let mapCenter: BaseCoordinate?
    /// A filter or formula read a field of a link (`project.status`), so the result can change
    /// with a note that is no row of it.
    public var readsLinkedNotes = false
    public var rows: [BaseResultRow] { groups.flatMap(\.rows) }
    public var displayedCount: Int { groups.reduce(0) { count, group in count + group.rows.count } }
}

/// Runs one view of a base over a bounded set of records: filters, sorting, limit,
/// grouping, cells and summaries. Pure and synchronous; call it off the main actor.
public struct BaseQueryEngine {
    public let definition: BaseDefinition
    public let environment: BaseEvaluationEnvironment
    public let thisRecord: BaseFileRecord?
    public let provider: (any BaseRecordProvider)?

    public init(definition: BaseDefinition, environment: BaseEvaluationEnvironment, thisRecord: BaseFileRecord?, provider: (any BaseRecordProvider)? = nil) {
        self.definition = definition
        self.environment = environment
        self.thisRecord = thisRecord
        self.provider = provider
    }

    public func run(viewIndex: Int, records: [BaseFileRecord], sortOverride: [BaseSortKey]? = nil) -> BaseQueryResult {
        runNamingFilesLeftOut(viewIndex: viewIndex, records: records, sortOverride: sortOverride).result
    }

    /// The same run, with the files its filters left out that the next run need not look at again.
    public func runNamingFilesLeftOut(viewIndex: Int, records: [BaseFileRecord],
                                      sortOverride: [BaseSortKey]? = nil) -> (result: BaseQueryResult, filesLeftOut: BaseFilesLeftOut?) {
        // Obsidian shows a table when a base defines no views.
        let view = definition.views.isEmpty ? BaseView(id: 0, type: .table, name: "Table") : definition.views[min(max(viewIndex, 0), definition.views.count - 1)]
        let evaluator = BaseEvaluator(formulas: definition.formulas, environment: environment, thisRecord: thisRecord, knownRecords: records, provider: provider)
        let columns = view.visibleProperties.map { property in BaseColumn(property: property, displayName: definition.displayName(for: property)) }
        let groupDisplayName = view.groupBy.map { groupKey in definition.displayName(for: groupKey.property) }
        guard !definition.hasUnreadableFilters, !view.hasUnreadableFilters else {
            let problem = "This view's filters could not be fully read. Fix the filters in the base file to see results."
            return (BaseQueryResult(view: view, columns: columns, groupDisplayName: groupDisplayName, groups: [], summaries: [:], matchingCount: 0,
                                    problems: [problem], mapCenter: nil), nil)
        }
        var problems: [String] = []
        let filters = [definition.filters, view.filters].compactMap { filter in filter }
        let filterProblems = Self.syntaxProblems(in: filters, evaluator: evaluator)
        guard filterProblems.isEmpty else {
            return (BaseQueryResult(view: view, columns: columns, groupDisplayName: groupDisplayName, groups: [], summaries: [:], matchingCount: 0,
                                    problems: filterProblems, mapCenter: nil), nil)
        }

        let (matchingRecords, leftOutPaths, filterFailure) = Self.passing(filters, among: records, evaluator: evaluator)
        if let filterFailure { problems.append(filterFailure) }
        // Asked before the rows are worked out: their columns may read other notes, the filters did not.
        let filesLeftOut = BaseFilesLeftOut(paths: leftOutPaths, filters: filters, engine: self, outsideReads: evaluator.outsideReads)
        let sortKeys = sortOverride ?? view.sort
        let sortedRecords = sort(matchingRecords, by: sortKeys, evaluator: evaluator)
        let limitedRecords = view.limit.map { limit in Array(sortedRecords.prefix(limit)) } ?? sortedRecords
        let otherFormulas = formulasBesidesColumns(in: view, columns: columns)
        let rows = limitedRecords.map { record in
            var row = BaseResultRow(path: record.path,
                                    cells: columns.map { column in cell(column.property, for: record, evaluator: evaluator) },
                                    presentation: presentation(for: record, view: view, evaluator: evaluator))
            for formula in otherFormulas { row.otherFormulaCells[formula] = cell(formula, for: record, evaluator: evaluator) }
            return row
        }
        let recordsByPath = Dictionary(limitedRecords.map { record in (record.path, record) }, uniquingKeysWith: { firstRecord, _ in firstRecord })
        let groups = group(rows, view: view, columns: columns, recordsByPath: recordsByPath, evaluator: evaluator)
        let summaries = summaryCells(for: rows, view: view, columns: columns, evaluator: evaluator)
        var mapCenter: BaseCoordinate?
        if view.type == .map, let centerText = view.map.center {
            mapCenter = evaluatedCoordinate(centerText, evaluator: evaluator)
            if mapCenter == nil { problems.append("The map center “\(centerText)” is not a latitude and longitude.") }
        }
        let result = BaseQueryResult(view: view, columns: columns, groupDisplayName: groupDisplayName, groups: groups, summaries: summaries,
                                     matchingCount: matchingRecords.count, problems: problems, mapCenter: mapCenter,
                                     readsLinkedNotes: evaluator.hasReadLinkedNotes)
        return (result, filesLeftOut)
    }

    /// The records the filters let through, the files they left out, and a sentence on those for which a filter failed.
    private static func passing(_ filters: [BaseFilter], among records: [BaseFileRecord],
                                evaluator: BaseEvaluator) -> (matching: [BaseFileRecord], leftOutPaths: [VaultPath], failure: String?) {
        var matchingRecords: [BaseFileRecord] = [], leftOutPaths: [VaultPath] = []
        var failureCount = 0
        var firstFailure: String?
        for record in records {
            do {
                if try filters.allSatisfy({ filter in try evaluator.matches(filter, record: record) }) {
                    matchingRecords.append(record)
                } else {
                    leftOutPaths.append(record.path)
                }
            } catch {
                failureCount += 1
                if firstFailure == nil { firstFailure = "\(record.path.name): \(error.localizedDescription)" }
            }
        }
        let failure = firstFailure.map { firstFailure in
            "\(failureCount) \(failureCount == 1 ? "file was" : "files were") left out because a filter failed. \(firstFailure)"
        }
        return (matchingRecords, leftOutPaths, failure)
    }

    /// Every filter expression must parse before any row is shown: a typo must not
    /// silently widen or empty a view.
    static func syntaxProblems(in filters: [BaseFilter], evaluator: BaseEvaluator) -> [String] {
        var problems: [String] = []
        func visit(_ filter: BaseFilter) {
            switch filter {
            case .expression(let sourceText):
                if case .failure(let error) = evaluator.parsed(sourceText) { problems.append("Filter “\(sourceText)”: \(error.localizedDescription)") }
            case .and(let children), .or(let children), .not(let children):
                children.forEach(visit)
            }
        }
        filters.forEach(visit)
        return problems
    }

    /// The base's formulas a plugin's view may read besides its columns; none for the views
    /// Graphite draws, which show only their columns.
    private func formulasBesidesColumns(in view: BaseView, columns: [BaseColumn]) -> [BasePropertyIdentifier] {
        guard case .unsupported = view.type else { return [] }
        let shownProperties = Set(columns.map(\.property))
        return definition.formulas.map { formula in BasePropertyIdentifier.formula(formula.name) }.filter { formula in !shownProperties.contains(formula) }
    }

    private func cell(_ property: BasePropertyIdentifier, for record: BaseFileRecord, evaluator: BaseEvaluator) -> BaseCellValue {
        do {
            let value = try evaluator.value(of: property, for: record)
            // `image()` may hold a link; resolve it here, where the index is at hand, so
            // views receive a vault path, a URL or a color.
            if case .image(let target) = value, case .vaultFile(let path)? = imageReference(for: .string(target), source: record.path, evaluator: evaluator) {
                return .value(.image(path.rawValue))
            }
            return .value(value)
        } catch {
            return .error(error.localizedDescription)
        }
    }

    // MARK: Sorting

    private func sort(_ records: [BaseFileRecord], by sortKeys: [BaseSortKey], evaluator: BaseEvaluator) -> [BaseFileRecord] {
        // Normalized once per value, so text is read as a number or date consistently.
        var keyValues: [[BaseValue?]] = records.map { record in
            sortKeys.map { sortKey in (try? evaluator.value(of: sortKey.property, for: record))?.normalizedForSorting }
        }
        for keyIndex in sortKeys.indices {
            let filledValues = keyValues.compactMap { values in values[keyIndex] }.filter { value in !value.isEmptyValue }
            guard !filledValues.isEmpty, filledValues.allSatisfy({ value in value.typeName == "boolean" }) else { continue }
            // A note without a checkbox property shows an unticked box, and Obsidian sorts it as one.
            for recordIndex in keyValues.indices where keyValues[recordIndex][keyIndex]?.isEmptyValue ?? true {
                keyValues[recordIndex][keyIndex] = .boolean(false)
            }
        }
        // Without sort keys, and for ties, files are in natural name order. Each file's place in it is worked out once, at
        // the first tie: a base sorted by a status has thousands of them.
        lazy var namePlaces: [Int] = {
            var places = [Int](repeating: 0, count: records.count)
            for (place, index) in Self.indicesInNameOrder(records).enumerated() { places[index] = place }
            return places
        }()
        guard !sortKeys.isEmpty else { return Self.indicesInNameOrder(records).map { index in records[index] } }
        let orderedIndices = records.indices.sorted { leftIndex, rightIndex in
            for (keyIndex, sortKey) in sortKeys.enumerated() {
                let ordering = Self.compareForSorting(keyValues[leftIndex][keyIndex], keyValues[rightIndex][keyIndex], direction: sortKey.direction)
                if ordering != .orderedSame { return ordering == .orderedAscending }
            }
            return namePlaces[leftIndex] < namePlaces[rightIndex]
        }
        return orderedIndices.map { index in records[index] }
    }

    /// The records' positions, by file name and, for files of one name, by path.
    private static func indicesInNameOrder(_ records: [BaseFileRecord]) -> [Int] {
        NaturalNameOrder.sorted(Array(records.indices), name: { index in records[index].path.name }, precedesWithEqualNames: { leftIndex, rightIndex in
            records[leftIndex].path < records[rightIndex].path
        })
    }

    /// Empty values and errors sort last in both directions, as in Obsidian.
    static func compareForSorting(_ leftValue: BaseValue?, _ rightValue: BaseValue?, direction: BaseSortDirection) -> ComparisonResult {
        let isLeftEmpty = leftValue?.isEmptyValue ?? true
        let isRightEmpty = rightValue?.isEmptyValue ?? true
        if isLeftEmpty || isRightEmpty {
            if isLeftEmpty && isRightEmpty { return .orderedSame }
            return isLeftEmpty ? .orderedDescending : .orderedAscending
        }
        guard let leftValue, let rightValue else { return .orderedSame }
        // Values of different kinds order by kind alone, and within the text kind one rule
        // applies to every pair. Mixing rules makes cycles (5 < "3a" < [[4]] < 5), which
        // leave the row order undefined. `sortOrder` ranks the kinds first and compares text
        // as Obsidian does: capitals beside small letters, "Week 2" before "Week 10".
        let ordering = BaseValue.sortOrder(leftValue, rightValue)
        guard direction == .descending else { return ordering }
        switch ordering {
        case .orderedAscending: return .orderedDescending
        case .orderedDescending: return .orderedAscending
        case .orderedSame: return .orderedSame
        }
    }

    // MARK: Grouping and summaries

    private func group(_ rows: [BaseResultRow], view: BaseView, columns: [BaseColumn], recordsByPath: [VaultPath: BaseFileRecord], evaluator: BaseEvaluator) -> [BaseResultGroup] {
        guard let groupBy = view.groupBy else {
            return [BaseResultGroup(id: 0, key: nil, rows: rows, summaries: [:])]
        }
        var groupOrder: [String] = []
        var rowsByGroup: [String: [BaseResultRow]] = [:]
        var keysByGroup: [String: BaseCellValue] = [:]
        // Normalized as for sorting rows, so groups of "10", "9" and "2" follow the same
        // numeric order that sorting by the property gives.
        var sortingValuesByGroup: [String: BaseValue] = [:]
        for row in rows {
            guard let record = recordsByPath[row.path] else { continue }
            let key = cell(groupBy.property, for: record, evaluator: evaluator)
            let identity = groupIdentity(key, source: record.path, evaluator: evaluator)
            if rowsByGroup[identity] == nil {
                groupOrder.append(identity)
                keysByGroup[identity] = key
                sortingValuesByGroup[identity] = key.value?.normalizedForSorting
            }
            rowsByGroup[identity, default: []].append(row)
        }
        let sortedIdentities = groupOrder.sorted { leftIdentity, rightIdentity in
            let ordering = Self.compareForSorting(sortingValuesByGroup[leftIdentity], sortingValuesByGroup[rightIdentity], direction: groupBy.direction)
            if ordering != .orderedSame { return ordering == .orderedAscending }
            return leftIdentity < rightIdentity
        }
        return sortedIdentities.enumerated().map { position, identity in
            let groupRows = rowsByGroup[identity] ?? []
            return BaseResultGroup(id: position, key: keysByGroup[identity], rows: groupRows, summaries: summaryCells(for: groupRows, view: view, columns: columns, evaluator: evaluator))
        }
    }

    /// Rows with equal grouping values share a group. Links group by the file they
    /// resolve to, so `[[Ann]]` and `[[People/Ann]]` share one; a link that resolves to
    /// no single file groups by its written target.
    private func groupIdentity(_ key: BaseCellValue, source: VaultPath, evaluator: BaseEvaluator) -> String {
        switch key {
        case .error(let message): return "error:" + message
        case .value(let value):
            switch value {
            case .null: return "empty"
            case .link(let link):
                if !link.isExternal, let path = evaluator.resolveLink(link, from: source) { return "file:" + path.rawValue }
                return "text:" + BaseEvaluator.normalizedLinkText(link.pathPart)
            case .file(let path): return "file:" + path.rawValue
            case .list(let elements) where elements.isEmpty: return "empty"
            case .string(let text) where text.isEmpty: return "empty"
            // Not by the words of `relative()`: "2 days ago" can be said of two dates.
            case .date(let date): return value.typeName + ":" + BaseValue.date(date.withoutRelativeText).displayText
            default: return value.typeName + ":" + value.displayText
            }
        }
    }

    private func summaryCells(for rows: [BaseResultRow], view: BaseView, columns: [BaseColumn], evaluator: BaseEvaluator) -> [BasePropertyIdentifier: BaseSummaryCell] {
        var summaries: [BasePropertyIdentifier: BaseSummaryCell] = [:]
        for (columnIndex, column) in columns.enumerated() {
            guard let summaryName = view.summaries[column.property] else { continue }
            let values = rows.compactMap { row in row.cells[columnIndex].value }
            let summaryValue: BaseCellValue
            if let formulaText = definition.summaryFormulas[summaryName] {
                do { summaryValue = .value(try evaluator.evaluateSummary(sourceText: formulaText, values: values)) }
                catch { summaryValue = .error(error.localizedDescription) }
            } else if let defaultValue = BaseSummaryCalculator.summarize(summaryName, values: values, calendar: environment.calendar, linkedFile: { link in
                link.isExternal ? nil : evaluator.resolveLink(link)
            }) {
                summaryValue = .value(defaultValue)
            } else {
                summaryValue = .error("There is no summary named “\(summaryName)”.")
            }
            summaries[column.property] = BaseSummaryCell(name: summaryName, value: summaryValue)
        }
        return summaries
    }

    // MARK: Presentation

    private func presentation(for record: BaseFileRecord, view: BaseView, evaluator: BaseEvaluator) -> BaseRowPresentation {
        var presentation = BaseRowPresentation()
        switch view.type {
        case .cards:
            if let imageProperty = view.cards.imageProperty, let value = try? evaluator.value(of: imageProperty, for: record) {
                presentation.coverImage = imageReference(for: value, source: record.path, evaluator: evaluator)
            }
            // A picture's card shows the picture itself when the view's cover property gives it none.
            if presentation.coverImage == nil, DocumentKind(path: record.path) == .image { presentation.coverImage = .vaultFile(record.path) }
        case .map:
            if let coordinatesProperty = view.map.coordinatesProperty, let value = try? evaluator.value(of: coordinatesProperty, for: record) {
                presentation.coordinates = BaseCoordinate.places(in: value)
            }
            // A view that names no icon property draws each note's own icon (`BaseMarkerIconTarget`).
            if let value = try? evaluator.value(of: BaseMarkerIconTarget.drawnProperty(of: view.map), for: record), value.isTruthy {
                presentation.markerIcon = value.displayText
            }
            if let colorProperty = view.map.markerColorProperty, let value = try? evaluator.value(of: colorProperty, for: record), value.isTruthy {
                presentation.markerColor = value.displayText
            }
        case .calendar:
            // Only dates are placed, as Calendar Bases takes only date values.
            func date(of property: BasePropertyIdentifier?) -> BaseDate? {
                guard let property, case .date(let date)? = try? evaluator.value(of: property, for: record) else { return nil } // A failure places nothing.
                return date
            }
            presentation.calendarStart = date(of: view.calendar.startDateProperty)
            presentation.calendarEnd = date(of: view.calendar.endDateProperty)
        default:
            break
        }
        return presentation
    }

    /// Obsidian's cover sources: a vault image (link or path), a URL, or a hex color.
    func imageReference(for value: BaseValue, source: VaultPath, evaluator: BaseEvaluator) -> BaseImageReference? {
        func vaultImage(_ path: VaultPath?) -> BaseImageReference? {
            guard let path, DocumentKind(path: path) == .image else { return nil }
            return .vaultFile(path)
        }
        switch value {
        case .list(let elements):
            return elements.lazy.compactMap { element in imageReference(for: element, source: source, evaluator: evaluator) }.first
        case .file(let path):
            return vaultImage(path)
        case .link(let link):
            if link.isExternal { return Self.webURL(link.target).map(BaseImageReference.remote) }
            return vaultImage(evaluator.resolveLink(link, from: source))
        case .string(let text), .image(let text):
            let trimmedText = text.trimmingCharacters(in: .whitespaces)
            if Self.hexColorPattern.firstMatch(in: trimmedText, range: NSRange(trimmedText.startIndex..., in: trimmedText)) != nil { return .color(trimmedText) }
            if let url = Self.webURL(trimmedText) { return .remote(url) }
            if let link = BaseLink.parse(trimmedText) { return imageReference(for: .link(link), source: source, evaluator: evaluator) }
            if let path = try? VaultPath(trimmedText), !path.rawValue.isEmpty, evaluator.record(at: path) != nil { return vaultImage(path) }
            return vaultImage(evaluator.resolveLink(trimmedText, from: source))
        default:
            return nil
        }
    }

    /// Compiled once: it runs for every card. `\z` rather than `$`, which would also
    /// match before a final line break.
    private static let hexColorPattern = BaseQueryEnginePattern.hexColorPattern.compiled()

    /// Covers load only from the web. A note must not make a card show a local file
    /// from outside the vault (`file://`) or send other kinds of requests.
    private static func webURL(_ text: String) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        return url
    }

    private func evaluatedCoordinate(_ centerText: String, evaluator: BaseEvaluator) -> BaseCoordinate? {
        if let value = try? evaluator.evaluate(sourceText: centerText, for: thisRecord), let coordinate = BaseCoordinate(value: value) {
            return coordinate
        }
        return BaseCoordinate(value: .string(centerText))
    }
}

/// Obsidian's built-in summaries.
public enum BaseSummaryCalculator {
    public static let numberSummaryNames = ["Average", "Min", "Max", "Sum", "Range", "Median", "Stddev"]
    public static let dateSummaryNames = ["Earliest", "Latest", "Range"]
    public static let checkboxSummaryNames = ["Checked", "Unchecked"]
    public static let anySummaryNames = ["Empty", "Filled", "Unique"]

    /// The summary value, or nil for a name that is not a built-in summary.
    /// - Parameter calendar: The time zone a Range of dates is measured in.
    /// - Parameter linkedFile: The file a link resolves to, so that Unique counts links
    ///   to one note once however they are written.
    public static func summarize(_ name: String, values: [BaseValue], calendar: Calendar = BaseDateFormatting.displayCalendar,
                                 linkedFile: (BaseLink) -> VaultPath? = { _ in nil }) -> BaseValue? {
        let numbers = values.compactMap { value -> Double? in if case .number(let number) = value { return number } else { return nil } }
        let dates = values.compactMap { value -> BaseDate? in if case .date(let date) = value { return date } else { return nil } }
        func count(_ predicate: (BaseValue) -> Bool) -> BaseValue { .number(Double(values.filter(predicate).count)) }
        switch name.lowercased() {
        case "average", "mean": return numbers.isEmpty ? .null : .number(numbers.reduce(0, +) / Double(numbers.count))
        case "min": return numbers.min().map(BaseValue.number) ?? .null
        case "max": return numbers.max().map(BaseValue.number) ?? .null
        case "sum": return .number(numbers.reduce(0, +))
        case "median": return median(numbers).map(BaseValue.number) ?? .null
        case "stddev":
            guard !numbers.isEmpty else { return .null }
            // Population standard deviation over the column's numbers.
            let mean = numbers.reduce(0, +) / Double(numbers.count)
            return .number((numbers.map { number in (number - mean) * (number - mean) }.reduce(0, +) / Double(numbers.count)).squareRoot())
        case "range":
            if let minimum = numbers.min(), let maximum = numbers.max() { return .number(maximum - minimum) }
            guard let earliest = dates.min(by: { leftDate, rightDate in leftDate.date < rightDate.date }),
                  let latest = dates.max(by: { leftDate, rightDate in leftDate.date < rightDate.date }) else { return .null }
            return .duration(BaseDateArithmetic.wallClockDuration(from: earliest.date, to: latest.date, calendar: calendar))
        // The date itself, as in Obsidian, also of a column that shows how long ago each is.
        case "earliest": return dates.min { leftDate, rightDate in leftDate.date < rightDate.date }.map { date in .date(date.withoutRelativeText) } ?? .null
        case "latest": return dates.max { leftDate, rightDate in leftDate.date < rightDate.date }.map { date in .date(date.withoutRelativeText) } ?? .null
        case "checked": return count { value in value == .boolean(true) }
        case "unchecked": return count { value in value == .boolean(false) }
        case "empty": return count(\.isEmptyValue)
        case "filled": return count { value in !value.isEmptyValue }
        case "unique":
            let distinctIdentities = Set(values.filter { value in !value.isEmptyValue }.map { value in uniqueIdentity(of: value, linkedFile: linkedFile) })
            return .number(Double(distinctIdentities.count))
        default: return nil
        }
    }

    /// A link's label is not part of what it points to: `[[Ann]]` and `[[Ann|Annie]]` are one value.
    private static func uniqueIdentity(of value: BaseValue, linkedFile: (BaseLink) -> VaultPath?) -> String {
        switch value {
        case .link(let link):
            if let path = linkedFile(link) { return "file:" + path.rawValue }
            return link.isExternal ? "link:" + link.target : "link:" + BaseEvaluator.normalizedLinkText(link.pathPart)
        case .file(let path):
            return "file:" + path.rawValue
        case .date(let date):
            return value.typeName + ":" + BaseValue.date(date.withoutRelativeText).displayText
        default:
            return value.typeName + ":" + value.displayText
        }
    }

    static func median(_ numbers: [Double]) -> Double? {
        guard !numbers.isEmpty else { return nil }
        let sortedNumbers = numbers.sorted()
        let middle = sortedNumbers.count / 2
        return sortedNumbers.count % 2 == 0 ? (sortedNumbers[middle - 1] + sortedNumbers[middle]) / 2 : sortedNumbers[middle]
    }
}
