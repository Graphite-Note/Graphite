/**
 * File: PDFShownInkCombining.swift
 * --------------------------------
 * Layer: Apple
 * Description: Finds, in a PDF's bytes, the ink strokes a shown document leaves out of its pages, and the update,
 *              appended to a copy of the file only, that leaves them out: each densely written Graphite ink group, and
 *              each long run of other apps' strokes, keeps its first stroke, which draws them all.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 22/12/2026
 */
import Foundation
import PDFKit

/// The shown document's level of detail for densely written pages (HUNT-015, HUNT-347).
///
/// PDFKit's work on a page grows with its annotations, whatever they draw: on the iPad, scrolling a notebook of pages
/// written with 6,000 strokes each stopped the main thread for 450 to 620 ms as each page came on screen, in PDFKit's
/// own walks over the page's annotations (`-[PDFView _updateAnnotations]`, `-[PDFPage containsFormFields]`), and reading
/// a page's 6,000 annotations took 205 to 277 ms, taking them off the page again 482 to 494 ms (Mac, 2026-11-18). So a
/// page must not hold its strokes one by one while it is shown, and taking them off once PDFKit has read them costs
/// more than it saves.
///
/// Here the file's bytes are read for each page's Graphite ink groups (their strokes' annotation objects in the page's
/// `/Annots`, in order). A group of at least `minimumStrokeCount` strokes that follow each other in `/Annots` keeps
/// only its first stroke, the one that carries the group's re-editing record; the update that says so is appended to a
/// copy of the file the shown document is read from. The file itself, the baseline that saving replays edits on, and
/// everything saving, export and sharing write keep one `/Ink` annotation per stroke: what is combined lives in memory
/// only (`PDFCombinedInkGroup`).
///
/// Ink other apps wrote (Apple's Markup writes one `/Ink` annotation per stroke) has no Graphite group, and Graphite
/// never edits it: a run of at least `minimumStrokeCount` such strokes that follow each other in `/Annots` keeps its
/// first stroke too, which draws the run (`Group.otherAppsInk`). The picture is shown over everything PDFKit draws on
/// the page, so a run is combined only when nothing after it on the page is drawn by PDFKit: after it come only links,
/// pop-ups and the strokes of combined groups and runs, drawn in order with it. Such a run held 1,500 strokes a page in
/// a 100-page notebook, whose layers took the app's settled memory from 165 to 447 MB (Docs/Memory-and-speed-iPad-todo.md
/// section 8).
///
/// Only the single-section, uncompressed cross-reference table PDFKit writes is understood; any other file is shown
/// as it is, one annotation per stroke.
public enum PDFShownInkCombining {
    /// A group with fewer strokes is shown one annotation per stroke, as before.
    public static let minimumStrokeCount = 64

    /// A stroke the shown page leaves out, as its annotation said.
    public struct Stroke: Sendable, Equatable {
        public let name: String?
        public let author: String?
        public let multipliesOverPage: Bool
        public var isMonoline = false
        /// Where the file has the annotation's rectangle, read only when the page's ink is edited (`PDFInkPlacement`);
        /// zero when it has none.
        var rectangleOffset = 0
    }

    /// A page's ink group shown by its first stroke.
    public struct Group: Sendable, Equatable {
        /// The Graphite group, or for other apps' ink a name of the run's own (`otherAppsInkGroupPrefix`), which no
        /// annotation carries.
        public let group: String
        /// Every stroke of the group in the page's order, the first (the one kept on the page) included.
        public let strokes: [Stroke]
        /// Where a run of other apps' ink is; nil for a Graphite group.
        public var otherAppsInk: OtherAppsInkRun?
    }

    /// A run of other apps' strokes, which carry no Graphite group, by their places among the page's `/Ink` annotations
    /// without a group, counted from zero in the page's order.
    public struct OtherAppsInkRun: Sendable, Equatable {
        /// The run's strokes among those of the page in the file.
        public let placesInFile: Range<Int>
        /// The place of the stroke kept, which draws the run, among those the shown page holds.
        public let placeOnShownPage: Int

        public init(placesInFile: Range<Int>, placeOnShownPage: Int) {
            self.placesInFile = placesInFile
            self.placeOnShownPage = placeOnShownPage
        }
    }

    /// Begins the name of a run of other apps' ink (`Group.group`).
    public static let otherAppsInkGroupPrefix = "OtherAppsInk-"

    /// What the shown document leaves out, and the update that leaves it out.
    public struct Plan: Sendable {
        /// Bytes to append to a copy of the file.
        public let update: Data
        /// The combined groups of each page, by zero-based page index.
        public let groupsByPageIndex: [Int: [Group]]
        /// How many `/Ink` annotations without a Graphite group the shown page holds, for each page with a combined run
        /// of them: a page PDFKit reads otherwise is not the page planned.
        public let otherAppsInkCountsByPageIndex: [Int: Int]
    }

    /// The `/Ink` annotations of a page that carry no Graphite group (other apps' ink), in the page's order.
    public static func otherAppsInk(of annotations: [PDFAnnotation]) -> [PDFAnnotation] {
        annotations.filter { annotation in
            annotation.type == PDFShownInkAnnotation.annotationTypeName && annotation.value(forAnnotationKey: PDFPageManager.groupKey) == nil
        }
    }

    /// The plan for the file's bytes, or nil when no page has a group to combine or the file is not in the form PDFKit
    /// writes.
    public static func plan(for fileData: Data) -> Plan? {
        fileData.withUnsafeBytes { bytes in
            var planner = Planner(bytes: bytes)
            return planner.plan()
        }
    }

    /// Writes a copy of the file at `source` with the plan's update appended at `destination` (an APFS clone, so the
    /// copy costs only the update's bytes). Returns nil, and leaves nothing at `destination`, when there is no plan.
    public static func writeShownCopy(of source: URL, to destination: URL) throws -> Plan? {
        let fileData = try Data(contentsOf: source, options: .alwaysMapped)
        guard let plan = plan(for: fileData) else { return nil }
        try FileManager.default.copyItem(at: source, to: destination)
        do {
            let handle = try FileHandle(forWritingTo: destination)
            defer { try? handle.close() } // Closing a file written to whole loses nothing.
            try handle.seekToEnd()
            try handle.write(contentsOf: plan.update)
        } catch {
            try? FileManager.default.removeItem(at: destination) // A copy left in the temporary folder harms nothing.
            throw error
        }
        return plan
    }
}

// MARK: Planning

private struct Planner {
    /// Bounds memory and time on a damaged file.
    private static let maximumObjectCount = 10_000_000
    private static let maximumPageTreeDepth = 64
    private static let trailerSearchDistance = 4_096

    static let inkSubtype = "Ink"
    /// Links and pop-ups: PDFKit draws nothing of them on the page.
    private static let subtypesDrawingNothing: Set<String> = ["Link", "Popup"]
    /// An annotation's `/F` flags Hidden and NoView.
    private static let hiddenFlags = 2 | 32
    private static let groupKey = PDFPageManager.groupKey.rawValue
    private static let nameKey = PDFPageManager.annotationNameKey.rawValue
    private static let multipliesKey = PDFPageManager.inkMultipliesKey.rawValue
    private static let monolineKey = PDFPageManager.inkMonolineKey.rawValue

    let bytes: UnsafeRawBufferPointer
    private var offsets: [Int: (offset: Int, generation: Int)] = [:]

    init(bytes: UnsafeRawBufferPointer) { self.bytes = bytes }

    /// What `/Annots` a page is shown with: a new array object, or the page object itself written again when its
    /// `/Annots` is written in it.
    private struct Replacement {
        let number: Int
        let generation: Int
        let bytes: Data
    }

    mutating func plan() -> PDFShownInkCombining.Plan? {
        guard let crossReferenceOffset = findCrossReferenceOffset(), crossReferenceOffset < bytes.count,
              let trailer = readCrossReferenceTable(at: crossReferenceOffset),
              case .reference(let rootNumber)? = trailer.dictionary.entries["Root"],
              case .dictionary(let catalog)? = object(rootNumber)?.value,
              case .reference(let pagesNumber)? = catalog.entries["Pages"] else { return nil }
        var pageNumbers: [Int] = []
        var visited = Set<Int>()
        collectPages(pagesNumber, depth: 0, into: &pageNumbers, visited: &visited)
        guard !pageNumbers.isEmpty else { return nil }
        var replacements: [Replacement] = []
        var groupsByPageIndex: [Int: [PDFShownInkCombining.Group]] = [:]
        var otherAppsInkCountsByPageIndex: [Int: Int] = [:]
        for (pageIndex, pageNumber) in pageNumbers.enumerated() {
            guard let (replacement, combined) = combinedPage(pageNumber) else { continue }
            replacements.append(replacement)
            groupsByPageIndex[pageIndex] = combined.groups
            if let otherAppsInkCount = combined.otherAppsInkCountOnShownPage { otherAppsInkCountsByPageIndex[pageIndex] = otherAppsInkCount }
        }
        guard !replacements.isEmpty, let trailerText = trailerText(trailer, previousCrossReference: crossReferenceOffset) else { return nil }
        return PDFShownInkCombining.Plan(update: update(replacements, trailerText: trailerText), groupsByPageIndex: groupsByPageIndex,
                                         otherAppsInkCountsByPageIndex: otherAppsInkCountsByPageIndex)
    }

    /// The page written again without its combined groups' strokes after their first (its `/Annots` array, or the page
    /// object itself when the array is written in it), and those groups; nil when no group of the page is combined.
    private func combinedPage(_ pageNumber: Int) -> (Replacement, CombinedAnnotations)? {
        guard let page = object(pageNumber), case .dictionary(let pageDictionary) = page.value,
              let annotations = pageDictionary.entries["Annots"] else { return nil }
        let elements: [PDFSyntaxValue]
        let arrayObject: (number: Int, generation: Int)?
        switch annotations {
        case .array(let inline):
            elements = inline
            arrayObject = nil
        case .reference(let number):
            guard let arrayValue = object(number), case .array(let referenced) = arrayValue.value else { return nil }
            elements = referenced
            arrayObject = (number, arrayValue.generation)
        case .integer, .otherNumber, .boolean, .null, .name, .string, .dictionary:
            return nil
        }
        guard let combined = combine(elements) else { return nil }
        var arrayText = Data("[ ".utf8)
        for element in combined.keptElements {
            arrayText.append(text(of: element))
            arrayText.append(UInt8(ascii: " "))
        }
        arrayText.append(UInt8(ascii: "]"))
        if let arrayObject { return (Replacement(number: arrayObject.number, generation: arrayObject.generation, bytes: arrayText), combined) }
        guard let valueRange = pageDictionary.sourceRanges["Annots"], let pageRange = page.valueRange else { return nil }
        var pageText = Data(UnsafeRawBufferPointer(rebasing: bytes[pageRange.lowerBound..<valueRange.lowerBound]))
        pageText.append(arrayText)
        pageText.append(Data(UnsafeRawBufferPointer(rebasing: bytes[valueRange.upperBound..<pageRange.upperBound])))
        return (Replacement(number: pageNumber, generation: page.generation, bytes: pageText), combined)
    }

    /// A page's annotations as the shown page holds them, and what it combines.
    private struct CombinedAnnotations {
        let keptElements: [PDFSyntaxValue]
        let groups: [PDFShownInkCombining.Group]
        /// How many of other apps' strokes the shown page holds, when it combines a run of them.
        let otherAppsInkCountOnShownPage: Int?
    }

    /// What an element of `/Annots` is, for the order the shown page draws in.
    private enum AnnotationKind {
        case graphiteInk(group: String)
        case otherAppsInk
        /// A link or a pop-up, which PDFKit draws nothing of on the page.
        case drawsNothing
        /// Anything else, or an element not read.
        case drawn
    }

    /// Strokes of a group that follow each other, or not, in `/Annots`.
    private struct Run {
        var firstIndex: Int
        var lastIndex: Int
        var strokes: [PDFShownInkCombining.Stroke]
        var isContiguous = true
        /// For other apps' ink: the first stroke's place among the page's strokes without a group.
        var firstPlace = 0

        /// Adds the group's next stroke, the element at `index`.
        mutating func append(_ stroke: PDFShownInkCombining.Stroke, at index: Int) {
            if !strokes.isEmpty, lastIndex != index - 1 { isContiguous = false }
            lastIndex = index
            strokes.append(stroke)
        }
    }

    /// The page's annotations without the combined groups' and runs' strokes after their first, and those; nil when
    /// nothing of the page is combined.
    private func combine(_ elements: [PDFSyntaxValue]) -> CombinedAnnotations? {
        let read = read(elements)
        // Strokes of another group or other annotations between a group's strokes would be drawn in another order.
        let combined = read.groupOrder.compactMap { group in
            read.runs[group].flatMap { run in run.isContiguous && run.strokes.count >= PDFShownInkCombining.minimumStrokeCount ? (group, run) : nil }
        }
        let combinedOtherAppsRuns = otherAppsRunsShownInOrder(read.otherAppsRuns, kinds: read.kinds, combinedGroups: Set(combined.map { group, _ in group }))
        guard !combined.isEmpty || !combinedOtherAppsRuns.isEmpty else { return nil }
        var leftOut = Set<Int>()
        for (_, run) in combined { leftOut.formUnion((run.firstIndex + 1)...run.lastIndex) }
        var otherAppsGroups: [PDFShownInkCombining.Group] = []
        var otherAppsStrokesLeftOut = 0
        for run in combinedOtherAppsRuns {
            leftOut.formUnion((run.firstIndex + 1)...run.lastIndex)
            let placement = PDFShownInkCombining.OtherAppsInkRun(placesInFile: run.firstPlace..<(run.firstPlace + run.strokes.count),
                                                                 placeOnShownPage: run.firstPlace - otherAppsStrokesLeftOut)
            otherAppsGroups.append(PDFShownInkCombining.Group(group: PDFShownInkCombining.otherAppsInkGroupPrefix + String(run.firstPlace),
                                                              strokes: run.strokes, otherAppsInk: placement))
            otherAppsStrokesLeftOut += run.strokes.count - 1
        }
        let kept = elements.enumerated().compactMap { index, element in leftOut.contains(index) ? nil : element }
        let graphiteGroups = combined.map { group, run in PDFShownInkCombining.Group(group: group, strokes: run.strokes) }
        return CombinedAnnotations(keptElements: kept, groups: graphiteGroups + otherAppsGroups,
                                   otherAppsInkCountOnShownPage: otherAppsGroups.isEmpty ? nil : read.otherAppsInkCount - otherAppsStrokesLeftOut)
    }

    /// A page's `/Annots` as read: what each element is, Graphite's groups' strokes and other apps' runs.
    private struct ReadAnnotations {
        var kinds: [AnnotationKind] = []
        var runs: [String: Run] = [:]
        var groupOrder: [String] = []
        var otherAppsRuns: [Run] = []
        var otherAppsInkCount = 0
    }

    private func read(_ elements: [PDFSyntaxValue]) -> ReadAnnotations {
        var read = ReadAnnotations()
        for (index, element) in elements.enumerated() {
            guard let dictionary = annotationDictionary(of: element), case .name(let subtype)? = dictionary.entries["Subtype"] else {
                read.kinds.append(.drawn)
                continue
            }
            guard subtype == Self.inkSubtype else {
                read.kinds.append(Self.subtypesDrawingNothing.contains(subtype) ? .drawsNothing : .drawn)
                continue
            }
            let stroke = PDFShownInkCombining.Stroke(name: Self.text(dictionary.entries[Self.nameKey]) ?? Self.text(dictionary.entries["NM"]),
                                                     author: Self.text(dictionary.entries["T"]),
                                                     multipliesOverPage: dictionary.entries[Self.multipliesKey] != nil,
                                                     isMonoline: dictionary.entries[Self.monolineKey] != nil,
                                                     rectangleOffset: dictionary.sourceRanges["Rect"]?.lowerBound ?? 0)
            guard let group = Self.text(dictionary.entries[Self.groupKey]) else {
                // A stroke the file hides draws nothing, and a run it began would be hidden with it.
                let isHidden: Bool = if case .integer(let flags)? = dictionary.entries["F"] { flags & Self.hiddenFlags != 0 } else { false }
                read.kinds.append(isHidden ? .drawsNothing : .otherAppsInk)
                defer { read.otherAppsInkCount += 1 }
                guard !isHidden else { continue }
                if let last = read.otherAppsRuns.indices.last, read.otherAppsRuns[last].lastIndex == index - 1 {
                    read.otherAppsRuns[last].lastIndex = index
                    read.otherAppsRuns[last].strokes.append(stroke)
                } else {
                    read.otherAppsRuns.append(Run(firstIndex: index, lastIndex: index, strokes: [stroke], firstPlace: read.otherAppsInkCount))
                }
                continue
            }
            read.kinds.append(.graphiteInk(group: group))
            if read.runs[group] == nil { read.groupOrder.append(group) }
            read.runs[group, default: Run(firstIndex: index, lastIndex: index - 1, strokes: [])].append(stroke, at: index)
        }
        return read
    }

    /// An element of `/Annots`: a reference to its annotation, or the annotation written in the array itself, as some
    /// programs write their links and PDFKit leaves them.
    private func annotationDictionary(of element: PDFSyntaxValue) -> PDFSyntaxDictionary? {
        let value: PDFSyntaxValue? = if case .reference(let number) = element { object(number)?.value } else { element }
        guard case .dictionary(let dictionary)? = value else { return nil }
        return dictionary
    }

    /// The runs of other apps' strokes long enough to combine whose picture, shown over everything PDFKit draws on the
    /// page, keeps the page's order: after each come only annotations that draw nothing, and the strokes of combined
    /// groups and runs, which the overlay draws in order with it. Read from the last run back, as a run not combined is
    /// drawn by PDFKit under the runs before it.
    private func otherAppsRunsShownInOrder(_ otherAppsRuns: [Run], kinds: [AnnotationKind], combinedGroups: Set<String>) -> [Run] {
        guard !otherAppsRuns.isEmpty else { return [] }
        var lastIndexDrawnByPDFKit = kinds.lastIndex { kind in
            switch kind {
            case .drawn: true
            case .graphiteInk(let group): !combinedGroups.contains(group)
            case .otherAppsInk, .drawsNothing: false
            }
        } ?? -1
        var shownInOrder: [Run] = []
        for run in otherAppsRuns.reversed() {
            if run.strokes.count >= PDFShownInkCombining.minimumStrokeCount, lastIndexDrawnByPDFKit < run.firstIndex {
                shownInOrder.append(run)
            } else {
                lastIndexDrawnByPDFKit = max(lastIndexDrawnByPDFKit, run.lastIndex)
            }
        }
        return shownInOrder.reversed()
    }

    private func collectPages(_ number: Int, depth: Int, into pageNumbers: inout [Int], visited: inout Set<Int>) {
        guard depth < Self.maximumPageTreeDepth, visited.insert(number).inserted, case .dictionary(let node)? = object(number)?.value else { return }
        if case .array(let kids)? = node.entries["Kids"] {
            for kid in kids { if case .reference(let kidNumber) = kid { collectPages(kidNumber, depth: depth + 1, into: &pageNumbers, visited: &visited) } }
        } else if case .name("Page")? = node.entries["Type"] {
            pageNumbers.append(number)
        }
    }

    // MARK: Objects

    private struct ReadObject {
        let generation: Int
        let value: PDFSyntaxValue
        /// Where the value's text is, after `obj`.
        let valueRange: Range<Int>?
    }

    private func object(_ number: Int) -> ReadObject? {
        guard let entry = offsets[number], entry.offset < bytes.count else { return nil }
        var scanner = PDFSyntaxScanner(bytes: bytes)
        scanner.position = entry.offset
        guard scanner.readUnsignedInteger() == number, scanner.readUnsignedInteger() == entry.generation, scanner.readKeyword() == "obj" else { return nil }
        let valueStart = scanner.skipWhitespaceAndComments()
        guard let value = scanner.readObjectValue() else { return nil }
        return ReadObject(generation: entry.generation, value: value, valueRange: valueStart..<scanner.position)
    }

    private struct Trailer {
        let dictionary: PDFSyntaxDictionary
        let range: Range<Int>
    }

    private mutating func readCrossReferenceTable(at crossReferenceOffset: Int) -> Trailer? {
        var scanner = PDFSyntaxScanner(bytes: bytes)
        scanner.position = crossReferenceOffset
        guard scanner.readKeyword() == "xref" else { return nil }
        while true {
            let keywordStart = scanner.position
            if scanner.readKeyword() == "trailer" { break }
            scanner.position = keywordStart
            guard let firstNumber = scanner.readUnsignedInteger(), let count = scanner.readUnsignedInteger(),
                  offsets.count + count <= Self.maximumObjectCount else { return nil }
            for entryIndex in 0..<count {
                guard let offset = scanner.readUnsignedInteger(), let generation = scanner.readUnsignedInteger() else { return nil }
                let kind = scanner.readKeyword()
                guard kind == "n" || kind == "f" else { return nil }
                if kind == "n" { offsets[firstNumber + entryIndex] = (offset, generation) }
            }
        }
        let trailerStart = scanner.skipWhitespaceAndComments()
        guard case .dictionary(let dictionary)? = scanner.readValue(),
              dictionary.entries["Prev"] == nil, dictionary.entries["XRefStm"] == nil, dictionary.entries["Encrypt"] == nil,
              case .integer? = dictionary.entries["Size"] else { return nil }
        return Trailer(dictionary: dictionary, range: trailerStart..<scanner.position)
    }

    private func findCrossReferenceOffset() -> Int? {
        let keyword = Array("startxref".utf8)
        let searchStart = max(0, bytes.count - Self.trailerSearchDistance)
        var candidate = bytes.count - keyword.count
        while candidate >= searchStart {
            if (0..<keyword.count).allSatisfy({ index in bytes[candidate + index] == keyword[index] }) {
                var scanner = PDFSyntaxScanner(bytes: bytes)
                scanner.position = candidate + keyword.count
                return scanner.readUnsignedInteger()
            }
            candidate -= 1
        }
        return nil
    }

    // MARK: Writing

    /// The original trailer, byte for byte, with `/Prev` added before its end.
    private func trailerText(_ trailer: Trailer, previousCrossReference: Int) -> Data? {
        var text = Data(UnsafeRawBufferPointer(rebasing: bytes[trailer.range]))
        guard text.count >= 2, text.suffix(2) == Data(">>".utf8) else { return nil }
        text.removeLast(2)
        text.append(Data(" /Prev \(previousCrossReference) >>".utf8))
        return text
    }

    private func update(_ replacements: [Replacement], trailerText: Data) -> Data {
        var update = Data("\n".utf8)
        var entries: [(number: Int, offset: Int, generation: Int)] = []
        for replacement in replacements {
            entries.append((replacement.number, bytes.count + update.count, replacement.generation))
            update.append(Data("\(replacement.number) \(replacement.generation) obj\n".utf8))
            update.append(replacement.bytes)
            update.append(Data("\nendobj\n".utf8))
        }
        let crossReferenceOffset = bytes.count + update.count
        update.append(Data("xref\n".utf8))
        for entry in entries.sorted(by: { left, right in left.number < right.number }) {
            update.append(Data("\(entry.number) 1\n".utf8))
            update.append(Data(Self.entry(entry.offset, entry.generation).utf8))
        }
        update.append(Data("trailer\n".utf8))
        update.append(trailerText)
        update.append(Data("\nstartxref\n\(crossReferenceOffset)\n%%EOF\n".utf8))
        return update
    }

    private static func entry(_ offset: Int, _ generation: Int) -> String {
        let offsetText = String(offset), generationText = String(generation)
        return String(repeating: "0", count: max(0, 10 - offsetText.count)) + offsetText + " "
            + String(repeating: "0", count: max(0, 5 - generationText.count)) + generationText + " n\r\n"
    }

    /// An element of `/Annots` as it is written again: a reference, or an annotation written in the array itself, its
    /// entries byte for byte. Anything else is no annotation, and becomes a null, which readers skip.
    private func text(of element: PDFSyntaxValue) -> Data {
        switch element {
        case .reference(let number):
            return Data("\(number) \(offsets[number]?.generation ?? 0) R".utf8)
        case .dictionary(let annotation):
            var text = Data("<<".utf8)
            for entryRange in annotation.entryRanges.values.sorted(by: { first, second in first.lowerBound < second.lowerBound }) {
                text.append(UInt8(ascii: " "))
                text.append(Data(UnsafeRawBufferPointer(rebasing: bytes[entryRange])))
            }
            text.append(Data(" >>".utf8))
            return text
        case .integer, .otherNumber, .boolean, .null, .name, .string, .array:
            return Data("null".utf8)
        }
    }

    /// A PDF text string: UTF-16 after its byte order mark, otherwise PDFDocEncoding, read as Latin-1.
    static func text(_ value: PDFSyntaxValue?) -> String? {
        guard case .string(let data)? = value else { return nil }
        if data.count >= 2, data.prefix(2) == Data([0xFE, 0xFF]) { return String(data: data.dropFirst(2), encoding: .utf16BigEndian) }
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        return String(data: data, encoding: .isoLatin1)
    }
}
