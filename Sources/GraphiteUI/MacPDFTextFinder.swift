/**
 * File: MacPDFTextFinder.swift
 * ----------------------------
 * Layer: UI
 * Description: One PDF pane's search on the Mac: PDFKit's find over the document, every match highlighted on the
 *              pages, the match shown selected and scrolled to, Find Next and Find Previous, and the find bar
 *              over the pages, whose field it puts the keyboard in.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import PDFKit
import SwiftUI
import GraphiteCore

/// Where one search of a PDF stands.
enum PDFFindProgress: Hashable {
    /// Nothing is searched: the field is empty.
    case idle
    /// PDFKit is still finding matches; more can come.
    case searching
    /// Every match of the text is found.
    case finished
}

/// What the searches of one PDF, one on each side of a split, know of each other (`PDFSession.searchTurns`).
@MainActor
final class PDFSearchTurns {
    /// True while a search ends the find of another side's search to run before it. PDFKit posts the end of a find while it
    /// is ended, so the search interrupted learns here that it has not found everything.
    fileprivate(set) var isMakingRoom = false
}

/// One PDF pane's search on the Mac: the find bar's field searches as
/// it is typed in, every match is highlighted, and the match shown is selected, so Tools ›
/// Annotate can mark it. Finding writes nothing: neither the PDF nor its history changes.
///
/// PDFKit's own asynchronous find does the searching (`PDFDocument.beginFindStrings`, with each of the text's
/// `PDFFindWordings`), and the matches that go on over a line's end are added as each page is done
/// (`PDFFindLineEnds`). It runs on the main thread in short slices and posts each match as it is found, and
/// `cancelFindString` posts the end of the find before it returns, so a cancelled search never
/// delivers a match later (measured, Docs/Mac-PDF-find-todo.md decision 1). Observers exist only
/// while there is text to find.
///
/// A document runs one find at a time, and a PDF on both sides of a split is one document with a search on each side: the
/// search typed last runs first, and the other goes on where it stopped once that one has ended.
@MainActor @Observable
final class MacPDFTextFinder {
    /// The text searched for, as typed; empty while nothing is.
    private(set) var query = ""
    private(set) var progress = PDFFindProgress.idle
    /// How many matches are found so far.
    private(set) var matchCount = 0
    /// The match shown selected, counted from 0 in the order of the pages; nil before one is shown.
    private(set) var currentMatchIndex: Int?

    /// Whether the find bar is over the pages.
    private(set) var isBarShown = false

    /// Case and accents are ignored, as Preview ignores them: "cafe" finds "café".
    static let compareOptions: NSString.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    @ObservationIgnored private let document: PDFDocument
    @ObservationIgnored private let view: () -> PDFView?
    @ObservationIgnored private var matches: [PDFSelection] = []
    @ObservationIgnored private var matchPageIndexes: [Int] = []
    /// The matches of the page being searched, which PDFKit gives wording by wording; taken in the order of the page's
    /// text once the page is done.
    @ObservationIgnored private var matchesOnSearchedPage: [PDFSelection] = []
    /// The page in view when the search began: the first match shown is on it or after it.
    @ObservationIgnored private var startingPageIndex = 0
    /// How many matches the pages show highlighted; doubled each time, so a search of many
    /// thousand matches sets the view's highlights a handful of times, not once a match.
    @ObservationIgnored private var highlightedMatchCount = 0
    /// Listens to PDFKit's find while there is text to find.
    @ObservationIgnored private var findObserver: PDFFindObserver?
    /// Another side's search took this one's turn (`PDFSearchTurns`): it goes on when the document's find has ended.
    @ObservationIgnored private var isWaitingForTurn = false
    /// How many pages, from the first, have all their matches taken: a search that goes on after it was interrupted finds
    /// theirs again.
    @ObservationIgnored private var searchedPageCount = 0
    @ObservationIgnored private let turns: PDFSearchTurns
    /// The find bar's search field, which ⌘F puts the keyboard in.
    @ObservationIgnored private weak var searchField: NSSearchField?
    /// The bar was asked for and its field is not in the window yet: it takes the keyboard as it arrives.
    @ObservationIgnored private var isFieldAwaited = false

    /// `view` is the pane's PDF view at the time of asking: the pane builds it again when it
    /// stops taking input (`PDFSession.viewGeneration`).
    init(document: PDFDocument, turns: PDFSearchTurns, view: @escaping () -> PDFView?) {
        self.document = document
        self.turns = turns
        self.view = view
    }

    /// Text in the status beside the field: which match is shown of how many, or that none was found.
    var statusText: String? {
        guard !query.isEmpty else { return nil }
        if let currentMatchIndex { return "\(currentMatchIndex + 1) of \(matchCount)" }
        switch progress {
        case .idle: return nil
        case .searching: return matchCount == 0 ? nil : "\(matchCount) found"
        case .finished: return matchCount == 0 ? "Not found" : "\(matchCount) found"
        }
    }

    /// The text of the match shown, as the page has it.
    var currentMatchText: String? { currentMatchIndex.flatMap { index in matches[index].string } }

    /// Searches for `text`, replacing the search before; an empty text ends the search. The
    /// same text again leaves the search running as it is.
    func search(for text: String) {
        guard text != query else { return }
        query = text
        restartSearch()
    }

    /// Searches for the same text again, after the pages' text changed (pages added, removed,
    /// moved or turned): the matches found before can point at pages that are gone.
    func documentTextDidChange() {
        guard !query.isEmpty else { return }
        restartSearch()
    }

    /// Shows the find bar with the keyboard in its field; asked again, the field's text is selected to be typed over.
    func showBar() {
        isBarShown = true
        isFieldAwaited = !focusSearchField()
    }

    /// Ends the search and takes the find bar away: the pane closing.
    func endSearch() {
        isBarShown = false
        isFieldAwaited = false
        clear()
    }

    /// Escape and Done: the search ends and the pages have the keyboard again.
    func closeBar() {
        endSearch()
        returnKeyboardToPages()
    }

    /// Empties the search and takes its highlights off the pages.
    func clear() {
        query = ""
        restartSearch()
    }

    /// Shows the next or the previous match, wrapping at both ends.
    func showMatch(_ direction: PDFFindDirection) {
        guard let index = PDFFindNavigation.matchIndex(after: currentMatchIndex, moving: direction, matchCount: matches.count) else { return }
        show(index)
    }

    // MARK: The search field

    func attach(_ field: NSSearchField) { searchField = field }

    /// The bar's field is in the window: it takes the keyboard when the bar was just asked for.
    func fieldDidArrive() {
        guard isFieldAwaited else { return }
        isFieldAwaited = !focusSearchField()
    }

    /// Puts the keyboard in the bar's field with its text selected. False while the field is not in a window.
    @discardableResult
    func focusSearchField() -> Bool {
        guard let searchField, let window = searchField.window, window.makeFirstResponder(searchField) else { return false }
        searchField.selectText(nil)
        return true
    }

    /// Gives the keyboard back to the pages.
    private func returnKeyboardToPages() {
        guard let view = view() else { return }
        view.window?.makeFirstResponder(view)
    }

    // MARK: Searching

    private func restartSearch() {
        // The find ended here posts its end at once, which `searchDidEnd` ignores once the progress is idle.
        let isFindRunningHere = progress == .searching && !isWaitingForTurn
        progress = .idle
        isWaitingForTurn = false
        searchedPageCount = 0
        if document.isFinding, isFindRunningHere { document.cancelFindString() }
        deselectShownMatch()
        matches = []
        matchesOnSearchedPage = []
        matchPageIndexes = []
        matchCount = 0
        currentMatchIndex = nil
        highlightedMatchCount = 0
        view()?.highlightedSelections = nil
        guard !query.isEmpty else {
            findObserver = nil
            return
        }
        startingPageIndex = pageIndexInView()
        observeFind()
        if document.isFinding {
            turns.isMakingRoom = true
            document.cancelFindString()
            turns.isMakingRoom = false
        }
        progress = .searching
        document.beginFindStrings(PDFFindWordings.wordings(of: query), withOptions: Self.compareOptions)
    }

    /// Goes on with a search another side interrupted, unless the document's find runs again: its end asks once more.
    private func takeTurn() {
        guard isWaitingForTurn, !document.isFinding else { return }
        isWaitingForTurn = false
        matchesOnSearchedPage = []
        document.beginFindStrings(PDFFindWordings.wordings(of: query), withOptions: Self.compareOptions)
    }

    /// Takes the selection off the match the search showed, which keeps the find's colour and would
    /// still look found once the search is cleared (seen in the Mac app, 2026-12-01). A selection made
    /// since by hand stays.
    private func deselectShownMatch() {
        guard let currentMatchIndex, let view = view(), let selection = view.currentSelection else { return }
        let shownMatch = matches[currentMatchIndex]
        guard let page = shownMatch.pages.first, selection.pages == shownMatch.pages,
              selection.bounds(for: page) == shownMatch.bounds(for: page) else { return }
        view.clearSelection()
    }

    private func pageIndexInView() -> Int {
        guard let page = view()?.currentPage else { return 0 }
        let index = document.index(for: page)
        return index == NSNotFound ? 0 : index
    }

    private func observeFind() {
        guard findObserver == nil else { return }
        findObserver = PDFFindObserver(document: document, finder: self)
    }

    fileprivate func didFind(_ match: PDFSelection) {
        // A find another part of the app ran on the same document, or the end of this one.
        guard progress == .searching, !isWaitingForTurn, let page = match.pages.first else { return }
        let pageIndex = document.index(for: page)
        guard pageIndex != NSNotFound, pageIndex >= searchedPageCount else { return }
        match.color = .findHighlightColor
        matchesOnSearchedPage.append(match)
    }

    /// Takes the matches of the page just searched, in the order of its text, and shows the first of them when it is the
    /// one to show.
    fileprivate func pageSearchDidEnd(at pageIndex: Int) {
        // The find that is ended for another side's search may have searched only a part of its page.
        guard progress == .searching, !isWaitingForTurn, !turns.isMakingRoom, pageIndex >= searchedPageCount,
              let page = document.page(at: pageIndex) else { return }
        searchedPageCount = pageIndex + 1
        matchesOnSearchedPage += matchesOverLineEnds(on: page)
        guard !matchesOnSearchedPage.isEmpty else { return }
        let firstMatchIndex = matches.count
        matches += matchesOnSearchedPage.sorted { first, second in
            first.range(at: 0, on: page).location < second.range(at: 0, on: page).location
        }
        matchPageIndexes += Array(repeating: pageIndex, count: matchesOnSearchedPage.count)
        matchesOnSearchedPage = []
        matchCount = matches.count
        if matches.count >= max(1, highlightedMatchCount * 2) { updateHighlights() }
        if currentMatchIndex == nil, PDFFindNavigation.showsMatchAsFound(onPageIndex: pageIndex, startingPageIndex: startingPageIndex) {
            show(firstMatchIndex)
        }
    }

    private func matchesOverLineEnds(on page: PDFPage) -> [PDFSelection] {
        PDFFindLineEnds.ranges(of: PDFFindWordings.wordings(of: query), in: page.string ?? "", options: Self.compareOptions).compactMap { range in
            let match = page.selection(for: range)
            match?.color = .findHighlightColor
            return match
        }
    }

    fileprivate func searchDidEnd() {
        guard progress == .searching else { return }
        if turns.isMakingRoom { isWaitingForTurn = true }
        guard !isWaitingForTurn else {
            // A turn later: PDFKit is still ending the find, and the search it ended for may begin next.
            DispatchQueue.main.async { [weak self] in self?.takeTurn() }
            return
        }
        progress = .finished
        updateHighlights()
        if currentMatchIndex == nil,
           let index = PDFFindNavigation.firstMatchIndex(matchPageIndexes: matchPageIndexes, startingPageIndex: startingPageIndex, isSearchComplete: true) {
            show(index)
        }
    }

    private func updateHighlights() {
        guard let view = view() else { return }
        view.highlightedSelections = matches.isEmpty ? nil : matches
        highlightedMatchCount = matches.count
    }

    /// Selects the match and scrolls to it, with the Mac's find indicator around it.
    private func show(_ index: Int) {
        currentMatchIndex = index
        guard let view = view() else { return }
        let match = matches[index]
        view.go(to: match)
        view.setCurrentSelection(match, animate: true)
    }
}

/// The finder's listener to PDFKit's find of one document. PDFKit posts each match, the end of each page and the end
/// of the find on the main thread, where the find runs in slices; the methods are main-actor
/// isolated, which Swift checks when PDFKit calls them. NotificationCenter lets go of the
/// listener when it is released.
@MainActor
private final class PDFFindObserver: NSObject {
    private weak var finder: MacPDFTextFinder?

    /// The key of the match in a `PDFDocumentDidFindMatch` notification, which PDFKit names in its documentation only.
    private static let foundSelectionKey = "PDFDocumentFoundSelection"
    /// The key of the page's index in a `PDFDocumentDidEndPageFind` notification, named there too.
    private static let pageIndexKey = "PDFDocumentPageIndex"

    init(document: PDFDocument, finder: MacPDFTextFinder) {
        self.finder = finder
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(documentDidFindMatch(_:)), name: .PDFDocumentDidFindMatch, object: document)
        NotificationCenter.default.addObserver(self, selector: #selector(documentDidEndPageFind(_:)), name: .PDFDocumentDidEndPageFind, object: document)
        NotificationCenter.default.addObserver(self, selector: #selector(documentDidEndFind(_:)), name: .PDFDocumentDidEndFind, object: document)
    }

    @objc private func documentDidFindMatch(_ notification: Notification) {
        guard let match = notification.userInfo?[Self.foundSelectionKey] as? PDFSelection else { return }
        finder?.didFind(match)
    }

    @objc private func documentDidEndPageFind(_ notification: Notification) {
        guard let pageIndex = notification.userInfo?[Self.pageIndexKey] as? Int else { return }
        finder?.pageSearchDidEnd(at: pageIndex)
    }

    @objc private func documentDidEndFind(_ notification: Notification) {
        finder?.searchDidEnd()
    }
}

extension FocusedValues {
    /// The search of the focused window's PDF in front, for Edit › Find in PDF, Find Next and Find Previous.
    @Entry var pdfTextFinder: MacPDFTextFinder?
}
#endif
