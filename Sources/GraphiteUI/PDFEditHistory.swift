/**
 * File: PDFEditHistory.swift
 * --------------------------
 * Layer: UI
 * Description: A page named by steps of the undo history.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 01/01/2027
 */
import Foundation
import OSLog
import PDFKit
import GraphiteCore
import GraphiteApple
import PencilKit

// A PDF's undo history belongs to its session (`PDFSession.undoManager`). Before, PencilKit
// kept stroke steps in the window's shared history, aimed at page canvases: releasing a
// canvas far from the page shown dropped its steps, rebuilding the view (switching tabs)
// dropped them all, and two PDFs side by side shared one history.
//
// Every step here changes the document through ordinary edits (`PDFSession.apply`), which
// saving replays on the file, so the file and the open document never disagree about what
// an undo did. Steps name pages through `PDFHistoryPage` boxes, which follow a page when
// undo or redo puts a new copy of it in the document (a deletion undone, an insertion redone).

/// A PDF's undo history. Every way into it, the toolbar, a shortcut or Apple Pencil's double tap, first lets the views
/// record ink their canvases show that the history does not know yet as a step of its own (`PDFSession.recordUnrecordedInk`):
/// Undo then takes back the stroke the person sees last, and each step meets the drawing it recorded. Without it a
/// step met a canvas holding a stroke it had not been told of, and Undo said "The ink on this page changed in a way
/// this step does not know" (HUNT-005, seen on 2026-11-04).
final class PDFUndoManager: UndoManager {
    var beforeHistoryStep: (() -> Void)?
    /// Runs the step it is given, with what has to begin before it and end after it.
    var duringHistoryStep: ((_ step: () -> Void) -> Void)?

    override func undo() {
        beforeHistoryStep?()
        guard let duringHistoryStep else { return super.undo() }
        duringHistoryStep { super.undo() }
    }

    override func redo() {
        beforeHistoryStep?()
        guard let duringHistoryStep else { return super.redo() }
        duringHistoryStep { super.redo() }
    }
}

/// A page named by steps of the undo history. Holding it weakly lets a deleted page go;
/// undoing the deletion inserts a copy and points the box at it.
@MainActor
final class PDFHistoryPage {
    weak var page: PDFPage?
    init(_ page: PDFPage) { self.page = page }
}

/// Pages kept by a step to put them back, as a PDF of those pages exactly as saving writes
/// them. Up to a megabyte stays in memory; more waits in a private temporary file, named
/// like the session's baseline copies, so a file left by an ended process is removed at
/// the next launch.
final class PDFHistoryPageContent: Sendable {
    private static let maximumBytesInMemory = 1_048_576

    private enum Storage: Sendable {
        case memory(Data)
        case temporaryFile(PDFBaselineSnapshot)
    }

    private let storage: Storage
    /// The pages without their bytes, which are in `storage`, with where their links lead when that was read already.
    private let pagesWithoutBytes: PDFPagesToInsert

    convenience init(data: Data) throws { try self.init(pages: PDFPagesToInsert(data: data)) }

    init(pages: PDFPagesToInsert) throws {
        let data = pages.data
        pagesWithoutBytes = pages.with(data: Data())
        if data.count <= Self.maximumBytesInMemory {
            storage = .memory(data)
        } else {
            let temporaryCopy = PDFBaselineSnapshot(location: PDFBaselineSnapshot.makeLocation())
            try data.write(to: temporaryCopy.location, options: .atomic)
            storage = .temporaryFile(temporaryCopy)
        }
    }

    func read() throws -> Data {
        switch storage {
        case .memory(let data): data
        case .temporaryFile(let temporaryCopy): try Data(contentsOf: temporaryCopy.location)
        }
    }

    func readPages() throws -> PDFPagesToInsert { pagesWithoutBytes.with(data: try read()) }

    /// The private file holding the pages, when they are too large to stay in memory.
    var temporaryFileLocation: URL? {
        guard case .temporaryFile(let temporaryCopy) = storage else { return nil }
        return temporaryCopy.location
    }
}

/// Consecutive pages taken out of a PDF, with what the history needs to put them back.
@MainActor
struct PDFRemovedPageRun {
    /// Where the first page was, counting the pages before it once earlier runs are back.
    let startIndex: Int
    let pages: [PDFHistoryPage]
    let content: PDFHistoryPageContent
}

/// The outline entries that went with pages the history took out, for the step that puts the pages back. Adding a
/// bookmark is no step of the history, so they are read each time the pages go.
@MainActor
private final class PDFEntriesOfRemovedPages {
    var destinations: PDFRemovedPageDestinations?
}

#if canImport(UIKit)
/// The view whose canvases edit a PDF's pages, which applies undone and redone ink to a
/// page's canvas, so the canvas and the page's annotations stay one drawing.
@MainActor
protocol PDFInkCanvasProvider: AnyObject {
    /// The canvas editing the page's ink, once its stored ink is restored; nil when the
    /// page has none, as when its canvas was released far from the page shown.
    func editingCanvas(for page: PDFPage) -> PDFPageCanvasView?
    func isDisplaying(_ page: PDFPage) -> Bool
}
#endif

extension PDFSession {
    private static let pageNoLongerExists = GraphiteError.invalidFile("This page no longer exists, so the change cannot be undone.")
    private static let inkChangedOutsideHistory = GraphiteError.invalidFile("The ink on this page changed in a way this step does not know, so it was not undone.")
    /// Says what a step of ink met when it could not be applied, for the next report of HUNT-005.
    private static let historyLog = Logger(subsystem: "com.graphite.study", category: "PDFHistory")
    /// Deleting copies the pages first, for Undo; edits made meanwhile make it copy again.
    private static let maximumDeletionCopyAttempts = 3

    // MARK: Steps

    /// Registers a step whose undo and redo register each other, so it can be undone and
    /// redone repeatedly. A step that fails reports why and leaves the history.
    /// - Parameter run: Changes made in a row that are one step: the run's first registers it, the later ones join it.
    func registerStep(named actionName: String, joining run: PDFHistoryStepRun? = nil, undo: @escaping (PDFSession) throws -> Void,
                      redo: @escaping (PDFSession) throws -> Void) {
        if let run {
            guard run.add(undo: undo, redo: redo) else { return }
            return registerStep(named: actionName, undo: run.undo(in:), redo: run.redo(in:))
        }
        undoManager.registerUndo(withTarget: self) { session in
            do {
                try undo(session)
                session.registerStep(named: actionName, undo: redo, redo: undo)
            } catch {
                session.errorMessage.report(error)
            }
        }
        undoManager.setActionName(actionName)
    }

    // MARK: Pages the history names

    func historyPage(for page: PDFPage) -> PDFHistoryPage {
        if let existing = historyPages.object(forKey: page) { return existing }
        let created = PDFHistoryPage(page)
        historyPages.setObject(created, forKey: page)
        return created
    }

    private func historyPage(atIndex pageIndex: Int) throws -> PDFHistoryPage {
        historyPage(for: try page(atIndex: pageIndex))
    }

    private func page(atIndex pageIndex: Int) throws -> PDFPage {
        guard pageIndex >= 0, pageIndex < document.pageCount, let page = document.page(at: pageIndex) else { throw Self.pageNoLongerExists }
        return page
    }

    /// Where the page is now; it throws when the page is not in the document.
    func currentIndex(of historyPage: PDFHistoryPage) throws -> Int {
        guard let page = historyPage.page, page.document === document else { throw Self.pageNoLongerExists }
        let pageIndex = document.index(for: page)
        guard pageIndex != NSNotFound else { throw Self.pageNoLongerExists }
        return pageIndex
    }

    /// Points a box at the copy of its page that undo or redo just inserted, or that another version of the file holds.
    func rebind(_ historyPage: PDFHistoryPage, to page: PDFPage) {
        historyPage.page = page
        historyPages.setObject(historyPage, forKey: page)
    }

    // MARK: Page changes

    func rotatePages(_ pageIndices: [Int], clockwise: Bool) throws {
        let rotatedPages = try pageIndices.map { pageIndex in try historyPage(atIndex: pageIndex) }
        for pageIndex in pageIndices { try apply(.rotate(page: pageIndex, clockwise: clockwise)) }
        registerStep(named: rotatedPages.count == 1 ? "Rotate Page" : "Rotate Pages") { session in
            try session.rotate(rotatedPages, clockwise: !clockwise)
        } redo: { session in
            try session.rotate(rotatedPages, clockwise: clockwise)
        }
    }

    private func rotate(_ rotatedPages: [PDFHistoryPage], clockwise: Bool) throws {
        for rotatedPage in rotatedPages { try apply(.rotate(page: currentIndex(of: rotatedPage), clockwise: clockwise)) }
        if let firstPage = rotatedPages.first { go(to: try currentIndex(of: firstPage)) }
    }

    func duplicatePages(_ pageIndices: [Int]) throws {
        // From the last page back, so earlier duplicates do not shift later indices.
        var duplications: [(source: PDFHistoryPage, duplicate: PDFHistoryPage)] = []
        for pageIndex in Set(pageIndices).sorted(by: >) {
            let source = try historyPage(atIndex: pageIndex)
            try apply(.duplicate(page: pageIndex))
            duplications.append((source, try historyPage(atIndex: pageIndex + 1)))
        }
        guard !duplications.isEmpty else { return }
        let removedEntries = PDFEntriesOfRemovedPages()
        registerStep(named: duplications.count == 1 ? "Duplicate Page" : "Duplicate Pages") { session in
            removedEntries.destinations = try session.removePages(duplications.map(\.duplicate))
        } redo: { session in
            // The document is as it was before the duplication, so each source duplicates
            // to the same content again.
            for (source, duplicate) in duplications {
                let sourceIndex = try session.currentIndex(of: source)
                try session.apply(.duplicate(page: sourceIndex))
                session.rebind(duplicate, to: try session.page(atIndex: sourceIndex + 1))
            }
            try session.restore(removedEntries.destinations)
            if let firstDuplicate = duplications.last?.duplicate { session.go(to: try session.currentIndex(of: firstDuplicate)) }
        }
    }

    /// Inserts the page of a PDF, such as new paper.
    func insertPages(_ pagesData: Data, at insertionIndex: Int, actionName: String) throws {
        try insertPages(PDFPagesToInsert(data: pagesData), at: insertionIndex, actionName: actionName)
    }

    /// Inserts pages, prepared off the main actor when they can be many (`PDFPagesToInsert.prepared()`).
    func insertPages(_ pages: PDFPagesToInsert, at insertionIndex: Int, actionName: String) throws {
        let pageCountBefore = document.pageCount
        try apply(.insert(pages: pages, at: insertionIndex))
        let insertedPages = try (insertionIndex..<(insertionIndex + document.pageCount - pageCountBefore)).map { pageIndex in
            try historyPage(atIndex: pageIndex)
        }
        let content = try PDFHistoryPageContent(pages: pages)
        let removedEntries = PDFEntriesOfRemovedPages()
        registerStep(named: actionName) { session in
            removedEntries.destinations = try session.removePages(insertedPages)
        } redo: { session in
            try session.putBack([PDFRemovedPageRun(startIndex: insertionIndex, pages: insertedPages, content: content)])
            try session.restore(removedEntries.destinations)
        }
    }

    /// Changes the paper of the pages at `pageIndices`: `makeChangedPage` gets each page as saving writes it (ink, markup
    /// and Graphite's records included) and returns it on the new paper, off the main actor. The pages are replaced by the
    /// results as one step, which Undo turns back to the copies. When the PDF changes meanwhile, nothing is replaced.
    /// Returns the indices of the pages made larger than asked to hold their writing.
    @discardableResult
    func changePaper(ofPages pageIndices: [Int], actionName: String,
                     makeChangedPage: @escaping @Sendable (Data) throws -> PDFPaperChangeResult) async throws -> [Int] {
        let sortedIndices = Array(Set(pageIndices)).sorted()
        guard !sortedIndices.isEmpty else { return [] }
        writePendingInkRecords()
        let replacedPages = try sortedIndices.map { pageIndex in try historyPage(atIndex: pageIndex) }
        let versionBeforeCopy = changeVersion
        let pagesData = try await export(pageRuns: sortedIndices.map { pageIndex in [pageIndex] })
        let (results, replacedContents, changedContents) = try await Task.detached(priority: .userInitiated) {
            let results = try pagesData.map { pageData in try makeChangedPage(pageData) }
            return (results, try pagesData.map(PDFHistoryPageContent.init(data:)),
                    try results.map { result in try PDFHistoryPageContent(data: result.pageData) })
        }.value
        guard changeVersion == versionBeforeCopy,
              try replacedPages.map({ replacedPage in try currentIndex(of: replacedPage) }) == sortedIndices else {
            throw PDFPaperChangeError.pageChangedMeanwhile
        }
        try apply(.replacePages(data: Dictionary(uniqueKeysWithValues: zip(sortedIndices, results.map(\.pageData)))))
        let changedPages = try sortedIndices.map { pageIndex in try historyPage(atIndex: pageIndex) }
        if let firstIndex = sortedIndices.first { go(to: firstIndex) }
        registerStep(named: actionName) { session in
            try session.swapPages(changedPages, for: replacedPages, contents: replacedContents)
        } redo: { session in
            try session.swapPages(replacedPages, for: changedPages, contents: changedContents)
        }
        return zip(sortedIndices, results).compactMap { pageIndex, result in result.grewToFitWriting ? pageIndex : nil }
    }

    /// Puts a copy of each page of `incoming`, from `contents`, where the page of `outgoing` in the same place of the list is.
    private func swapPages(_ outgoing: [PDFHistoryPage], for incoming: [PDFHistoryPage], contents: [PDFHistoryPageContent]) throws {
        let pageIndices = try outgoing.map { page in try currentIndex(of: page) }
        let pagesData = try zip(pageIndices, contents).map { pageIndex, content in (pageIndex, try content.read()) }
        try apply(.replacePages(data: Dictionary(uniqueKeysWithValues: pagesData)))
        for (pageIndex, incomingPage) in zip(pageIndices, incoming) { rebind(incomingPage, to: try page(atIndex: pageIndex)) }
        if let firstIndex = pageIndices.min() { go(to: firstIndex) }
    }

    /// Moves one page so that it ends up at `destinationIndex`.
    func movePage(from sourceIndex: Int, to destinationIndex: Int) throws {
        guard sourceIndex != destinationIndex else { return }
        let movedPage = try historyPage(atIndex: sourceIndex)
        try apply(.move(from: sourceIndex, to: destinationIndex))
        registerStep(named: "Move Page") { session in
            try session.move(movedPage, to: sourceIndex)
        } redo: { session in
            try session.move(movedPage, to: destinationIndex)
        }
    }

    private func move(_ movedPage: PDFHistoryPage, to destinationIndex: Int) throws {
        let pageIndex = try currentIndex(of: movedPage)
        if pageIndex != destinationIndex { try apply(.move(from: pageIndex, to: destinationIndex)) }
        go(to: destinationIndex)
    }

    /// Deletes pages so that Undo can put them back: first each run of consecutive pages
    /// is copied as saving would write it (content, ink, markup, and Graphite's re-editing
    /// records), which takes time proportional to the PDF. When the PDF keeps changing
    /// during the copy, the pages are deleted without an Undo step.
    func deletePages(at pageIndices: [Int]) async throws {
        let sortedIndices = Array(Set(pageIndices)).sorted()
        guard !sortedIndices.isEmpty else { return }
        guard sortedIndices.count < pageCount else { throw GraphiteError.invalidFile("A PDF must keep at least one page.") }
        // Boxes, not indices: pages can move while the copy is made.
        let deletedPages = try sortedIndices.map { pageIndex in try historyPage(atIndex: pageIndex) }
        var undoCopy: (runs: [PDFRemovedPageRun], destinations: PDFRemovedPageDestinations)?
        // Ink a canvas has not recorded yet is recorded now: the copy would record it, and
        // the change of version made every first attempt after writing fail.
        writePendingInkRecords()
        for _ in 0..<Self.maximumDeletionCopyAttempts {
            let versionBeforeCopy = changeVersion
            let currentIndices = try deletedPages.map { deletedPage in try currentIndex(of: deletedPage) }
            let runs = Self.consecutiveRuns(of: currentIndices)
            let (runData, destinations) = try await copyForUndo(pageRuns: runs)
            let contents = try await Task.detached(priority: .userInitiated) {
                try runData.map { data in try PDFHistoryPageContent(pages: PDFPagesToInsert(data: data).prepared()) }
            }.value
            guard changeVersion == versionBeforeCopy else { continue }
            var pagesByIndex: [Int: PDFHistoryPage] = [:]
            for (pageIndex, deletedPage) in zip(currentIndices, deletedPages) { pagesByIndex[pageIndex] = deletedPage }
            let copiedRuns = zip(runs, contents).map { run, content in
                PDFRemovedPageRun(startIndex: run[0], pages: run.compactMap { pageIndex in pagesByIndex[pageIndex] },
                                  content: content)
            }
            undoCopy = (copiedRuns, destinations)
            break
        }
        // Pages are never deleted without the copy Undo puts back.
        guard let undoCopy else {
            throw GraphiteError.unavailable("The pages kept changing while they were copied for Undo, so they were not deleted. Try again.")
        }
        let indicesToDelete = try deletedPages.map { deletedPage in try currentIndex(of: deletedPage) }
        try apply(.delete(pages: indicesToDelete))
        let removedEntries = PDFEntriesOfRemovedPages()
        removedEntries.destinations = undoCopy.destinations
        registerStep(named: deletedPages.count == 1 ? "Delete Page" : "Delete Pages") { session in
            try session.putBack(undoCopy.runs)
            try session.restore(removedEntries.destinations)
        } redo: { session in
            let deletedAgain = try session.removePages(undoCopy.runs.flatMap(\.pages))
            removedEntries.destinations = undoCopy.destinations.takingOutlineEntries(from: deletedAgain)
        }
    }

    /// Returns the outline entries that opened the pages, which go with them.
    private func removePages(_ removedPages: [PDFHistoryPage]) throws -> PDFRemovedPageDestinations {
        let pageIndices = try removedPages.map { removedPage in try currentIndex(of: removedPage) }
        let destinations = PDFRemovedPageDestinations(outlineEntriesOpeningPagesAt: Set(pageIndices), in: document)
        try apply(.delete(pages: pageIndices))
        if let firstIndex = pageIndices.min() { go(to: min(firstIndex, max(document.pageCount - 1, 0))) }
        return destinations
    }

    private func restore(_ destinations: PDFRemovedPageDestinations?) throws {
        if let destinations, !destinations.isEmpty { try apply(.restoreDestinations(destinations)) }
    }

    /// Inserts copies of pages at the places they had, in ascending order, so each place
    /// counts the pages before it once those are back.
    private func putBack(_ runs: [PDFRemovedPageRun]) throws {
        for run in runs.sorted(by: { leftRun, rightRun in leftRun.startIndex < rightRun.startIndex }) {
            try apply(.insert(pages: run.content.readPages(), at: run.startIndex))
            for (offset, restoredPage) in run.pages.enumerated() { rebind(restoredPage, to: try page(atIndex: run.startIndex + offset)) }
        }
        if let firstIndex = runs.map(\.startIndex).min() { go(to: firstIndex) }
    }

    /// Sorted page indices grouped into runs of consecutive pages.
    static func consecutiveRuns(of sortedIndices: [Int]) -> [[Int]] {
        var runs: [[Int]] = []
        for pageIndex in sortedIndices {
            if let lastIndex = runs.last?.last, lastIndex + 1 == pageIndex {
                runs[runs.count - 1].append(pageIndex)
            } else {
                runs.append([pageIndex])
            }
        }
        return runs
    }

    // MARK: Ink

    /// Records a drawing change already applied to the page's ink: by a page's canvas on the
    /// iPad, by the Mac's Draw tool and eraser (`PDFSessionPointerInk.swift`).
    /// - Parameter actionName: "Drawing" for strokes, as on the iPad; the Mac's signatures name their own steps.
    func registerInkChange(_ change: PencilDrawingChange, on page: PDFPage, overlaySize: CGSize, actionName: String = "Drawing",
                           joining run: PDFHistoryStepRun? = nil) {
        let drawnPage = historyPage(for: page)
        registerStep(named: actionName, joining: run) { session in
            try session.applyInkFromHistory(on: drawnPage, overlaySize: overlaySize, changedBounds: change.changedBounds)
                { drawing in change.reverting(drawing) }
        } redo: { session in
            try session.applyInkFromHistory(on: drawnPage, overlaySize: overlaySize, changedBounds: change.changedBounds)
                { drawing in change.reapplying(to: drawing) }
        }
    }

    /// Gives a page the drawing `transform` makes of its current one: through its canvas
    /// when one edits the page, otherwise straight into its annotations, rebuilding the
    /// ink tracker from the page's stored drawing. The ink it changed is shown if it is not.
    private func applyInkFromHistory(on drawnPage: PDFHistoryPage, overlaySize: CGSize, changedBounds: CGRect, transform: (PKDrawing) -> PKDrawing?) throws {
        let pageIndex = try currentIndex(of: drawnPage)
        guard let page = drawnPage.page else { throw Self.pageNoLongerExists }
        #if canImport(UIKit)
        if let canvas = inkCanvasProvider?.editingCanvas(for: page) {
            canvas.endInteractionsBeforeHistory()
            guard let drawing = transform(canvas.drawing) else {
                let strokeCounts = "\(canvas.drawing.strokes.count) strokes shown, \(canvas.recordedDrawing.strokes.count) recorded"
                Self.historyLog.error("A step of ink did not fit page \(pageIndex + 1, privacy: .public)'s canvas: \(strokeCounts, privacy: .public)")
                throw Self.inkChangedOutsideHistory
            }
            canvas.showDrawingFromHistory(drawing)
            showInk(in: changedBounds, on: page, at: pageIndex, overlaySize: overlaySize)
            return
        }
        #endif
        // No canvas edits the page: its stored record is its ink, which a view writes after its strokes, not at each one.
        writePendingInkRecords()
        let currentInk = try Self.editableInk(on: page)
        var tracker = currentInk.tracker
        guard let drawing = transform(currentInk.drawing) else {
            let storedCount = currentInk.drawing.strokes.count
            Self.historyLog.error("A step of ink did not fit page \(pageIndex + 1, privacy: .public)'s stored record of \(storedCount, privacy: .public)")
            throw Self.inkChangedOutsideHistory
        }
        let coordinates = try PageCoordinates(cropBox: page.bounds(for: .cropBox), overlaySize: overlaySize)
        try apply(.updateInk(tracker.update(for: drawing, pageIndex: pageIndex, coordinates: coordinates)))
        showInk(in: changedBounds, on: page, at: pageIndex, overlaySize: overlaySize)
    }

    /// Scrolls to ink a step changed, given in the drawing's coordinates, unless it is in view:
    /// on a zoomed page it can be several screens below the page's top, where Undo would seem
    /// to do nothing.
    private func showInk(in changedBounds: CGRect, on page: PDFPage, at pageIndex: Int, overlaySize: CGSize) {

        guard let pdfView, !changedBounds.isNull,
              let coordinates = try? PageCoordinates(cropBox: page.bounds(for: .cropBox), overlaySize: overlaySize) else { // No size, no place to scroll to.
            if !isDisplayingInk(of: page) { go(to: pageIndex) }
            return
        }
        let firstCorner = coordinates.pdfPoint(fromOverlay: CGPoint(x: changedBounds.minX, y: changedBounds.minY))
        let secondCorner = coordinates.pdfPoint(fromOverlay: CGPoint(x: changedBounds.maxX, y: changedBounds.maxY))
        let pageRectangle = CGRect(x: min(firstCorner.x, secondCorner.x), y: min(firstCorner.y, secondCorner.y),
                                   width: abs(secondCorner.x - firstCorner.x), height: abs(secondCorner.y - firstCorner.y))
        if isDisplayingInk(of: page), pdfView.convert(pdfView.bounds, to: page).intersects(pageRectangle) { return }
        pdfView.go(to: pageRectangle, on: page)
        currentPageIndex = pageIndex
        keptPlace = nil
    }

    /// Whether the page is on screen: a canvas shows it on the iPad, the PDF view on the Mac.
    private func isDisplayingInk(of page: PDFPage) -> Bool {
        #if canImport(UIKit)
        inkCanvasProvider?.isDisplaying(page) == true
        #else
        pdfView?.visiblePages.contains(page) == true
        #endif
    }

    /// The page's editable ink as a canvas would restore it, or a new group when it has none.
    static func editableInk(on page: PDFPage) throws -> (tracker: PDFPageInkTracker, drawing: PKDrawing) {
        guard let editableGroup = PDFInkGroups.editableGroup(on: page) else {
            return (PDFPageInkTracker(group: PDFInkGroups.newGroup(on: page)), PKDrawing())
        }
        guard let restored = PDFPageInkTracker.restoring(editableGroup) else { throw inkChangedOutsideHistory }
        return restored
    }
}

/// Why Change Template left the pages as they were.
enum PDFPaperChangeError: Error, LocalizedError, Equatable {
    /// The page was drawn on or moved while its new paper was made.
    case pageChangedMeanwhile

    var errorDescription: String? {
        switch self {
        case .pageChangedMeanwhile: "The PDF changed while the new paper was made, so no page was changed. Try again."
        }
    }
}
