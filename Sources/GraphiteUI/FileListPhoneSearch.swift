/**
 * File: FileListPhoneSearch.swift
 * -------------------------------
 * Layer: UI
 * Description: The phone's file list has one search field, at its bottom: as the words are typed it lists the files and
 *              folders whose names match ("Names"), then the notes whose text does ("In Notes"). The name filter that
 *              stood above the list reads the field's words. On iPhone Duo a list chosen before the field is up waits for it,
 *              and a field the system leaves on the screen after the search is put away.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 01/01/2027
 */

import SwiftUI
import GraphiteCore

/// What the search field asks of names, on every platform (iPhone review, 2026-12-02: on a phone two fields, Filter by Name
/// above the list and Search Inside Notes below it, became one, and the Mac and the iPad list the same names since
/// 2026-12-10).
enum SearchNames {
    /// Names listed before "Show All".
    static let shownCount = 5
    /// Names listed at most, once all are asked for.
    static let maximumCount = 200

    /// The words names are matched against: the query as typed, or nothing when it uses an operator (`tag:`, `path:`,
    /// `[status:draft]`, a `-` before a word), which asks the text search alone. A `-` on its own, as in "2024 - Budget",
    /// leaves nothing out there either (`SearchQuery`), so it is a word of the name.
    static func nameText(for query: String) -> String {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let terms = trimmed.split(separator: " ").map(String.init)
        let usesOperator = terms.contains { term in
            (term.hasPrefix("-") && term != "-") || SearchNoResultsAdvice.isOperatorTerm(term) || term == "OR"
        }
        return usesOperator ? "" : trimmed
    }
}

/// Gives the search's own name filter (`FileTreeContents.searchNameFilter`) the search field's words.
struct SearchNamesFollowing: ViewModifier {
    let query: String
    let filter: FileTreeFilter

    func body(content: Content) -> some View {
        content.onChange(of: query, initial: true) { _, query in
            let nameText = SearchNames.nameText(for: query)
            if filter.text != nameText { filter.text = nameText }
        }
    }
}

/// The files and folders whose names match the search's words, above the notes whose text does. A file opens as a result
/// does (the list's selection); a folder shows in the file tree.
struct SearchNameMatchesSection: View {
    let filter: FileTreeFilter
    /// A file's name as the list shows it (a note without `.md`).
    let displayName: @MainActor (VaultPath) -> String
    let revealFolder: @MainActor (VaultPath) -> Void
    @State private var showsAll = false
    @Environment(\.accent) private var accent
    @Environment(\.noteIcons) private var noteIcons

    var body: some View {
        if let result = filter.result, result.matchCount > 0 {
            let entries = result.matchedEntries(limit: showsAll ? SearchNames.maximumCount : SearchNames.shownCount)
            Section {
                ForEach(entries, id: \.path) { entry in row(entry, matching: result.text) }
                if !showsAll && result.matchCount > SearchNames.shownCount {
                    Button("Show All \(min(result.matchCount, SearchNames.maximumCount)) Names") {
                        withAnimation(GraphiteMotion.animation(for: .control)) { showsAll = true }
                    }
                    #if canImport(UIKit)
                    .frame(minHeight: 44)
                    #endif
                    .selectionDisabled()
                }
            } header: {
                Text("Names")
            }
            .onChange(of: result.text) { showsAll = false }
        }
    }

    @ViewBuilder private func row(_ entry: VaultEntry, matching text: String) -> some View {
        if entry.isDirectory {
            FolderSearchResultRow(folder: entry.path) { revealFolder(entry.path) } menu: { EmptyView() }
        } else {
            HStack(spacing: 8) {
                FileTreeRowIcon(symbol: entry.listSymbol, isFolder: false, noteIcon: noteIcons?.icon(of: entry.path))
                VStack(alignment: .leading, spacing: 2) {
                    Text(FileTreeFilterHighlight.highlighted(displayName(entry.path), matching: text, accent: accent))
                        .lineLimit(1).interfaceFont(.body)
                    if !entry.path.parent.rawValue.isEmpty {
                        Text(entry.path.parent.rawValue).interfaceFont(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .tag(entry.path)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Tells a tap on the search field's × from the person emptying the field: UIKit's field takes the keyboard when its ×
/// is tapped while it rests, so clearing a search left on screen raised the keyboard and the operators (iPhone review,
/// 2026-12-02). A query emptied while the field rests, or within `interval` of the field taking the keyboard, is the ×:
/// the keyboard goes down again.
struct SearchClearButtonTap {
    /// Longer than UIKit takes between the × and the keyboard, shorter than any typing that empties the field.
    static let interval = Duration.milliseconds(400)
    private(set) var isFocused = false
    private var focusGainedTime: Duration?
    private var clearedWhileRestingTime: Duration?

    /// The field took or let go of the keyboard at `time`. True when the keyboard should go down: the field took it
    /// just after its × emptied it.
    mutating func focusChanged(to isFocused: Bool, at time: Duration) -> Bool {
        self.isFocused = isFocused
        defer { clearedWhileRestingTime = nil }
        guard isFocused else { return false }
        focusGainedTime = time
        return clearedWhileRestingTime.map { clearedTime in time - clearedTime <= Self.interval } ?? false
    }

    /// The query changed at `time`. True when the keyboard should go down: the × emptied it just as the field took it.
    mutating func queryChanged(from oldQuery: String, to newQuery: String, at time: Duration) -> Bool {
        guard !oldQuery.isEmpty, newQuery.isEmpty else { return false }
        guard isFocused else {
            clearedWhileRestingTime = time
            return false
        }
        return focusGainedTime.map { gainedTime in time - gainedTime <= Self.interval } ?? false
    }
}

/// On a phone, × empties the search without raising the keyboard, and the search operators are folded each time the field
/// lets go of the keyboard, so the next search starts with them behind their "Search Operators…" row.
struct PhoneSearchClearing: ViewModifier {
    let isEnabled: Bool
    let query: String
    let isSearchFocused: FocusState<Bool>.Binding
    @Binding var isOperatorListOpen: Bool
    let clock: any ApplicationClock
    @State private var clearTap = SearchClearButtonTap()

    func body(content: Content) -> some View {
        content
            .onChange(of: isSearchFocused.wrappedValue) { _, isFocused in
                if !isFocused { isOperatorListOpen = false }
                if clearTap.focusChanged(to: isFocused, at: clock.now), isEnabled { isSearchFocused.wrappedValue = false }
            }
            .onChange(of: query) { oldQuery, newQuery in
                if clearTap.queryChanged(from: oldQuery, to: newQuery, at: clock.now), isEnabled { isSearchFocused.wrappedValue = false }
            }
    }
}

/// Holds a list chosen from a phone's search until the search field has come up, where the system's buttons stand in a column
/// beside the list: iPhone Duo's closed display. Chosen sooner, the field stayed half off the screen with the keyboard, the
/// list beside it 88 points narrower, and nothing closed it later (18 rounds in the iPhone Duo simulator, iOS 27.2, 2026-12-25:
/// left open in the 12 chosen up to 0.45 seconds after the field took the keyboard, closed in the 6 from 0.54 seconds on). The
/// field is up once the search leaves and returns by itself, a millisecond apart, some 0.6 seconds after it began, and up to
/// 1.6 seconds after it on a busy device. Asked for just as the list appears, the search may also end by itself instead of
/// returning, and the list is shown then.
///
/// The system may also take the small field out of the bar before the one that is coming up has the keyboard, which ends the
/// search: nearly always when it is asked for as the list appears, now and then later. Such a search is opened again, once.
/// Where it is not, as a list was chosen from it, the system sometimes left the search field on the screen with its ×, in the
/// place of Settings and with no search behind it (HUNT-2162). That field is put away.
@MainActor
final class PhoneSearchOpening {
    /// A search that neither returned nor ended counts as up after this: twice as long as the field took at the most. At 1.2
    /// seconds a list was shown before the field was up on a busy device, and the field stayed open (HUNT-1196).
    static let longestOpening = Duration.milliseconds(3200)
    /// The system's keyboard takes this long to go down.
    static let keyboardLeaveDuration = Duration.milliseconds(300)
    /// Far longer than the search is away when the field comes up, and shorter than anyone takes to search again.
    static let longestAbsence = Duration.milliseconds(100)
    /// The field is let be for this long after the search's return. 20 milliseconds were enough in the simulator.
    static let restAfterReturn = Duration.milliseconds(50)
    /// A field still on the screen this long after the search ended and the bar last changed was left there. Put away while the
    /// bar was changing, it came back.
    static let restBeforeFieldCheck = Duration.milliseconds(1500)
    /// How often a field that comes back is put away.
    static let fieldCheckCount = 3
    /// A search that ended by itself is opened again this long after, once the system has put its field away.
    static let restBeforeReopening = Duration.milliseconds(700)

    /// Whether the system's buttons stand beside the list; elsewhere nothing waits.
    var hasButtonsBesideList = false
    /// When the field counts as up; nil before the first search.
    private var upTime: Duration?
    private var leftTime: Duration?
    private var waitingChoice: (() -> Void)?
    private var wait: Task<Void, Never>?
    /// Whether the search that began is opened again should it end before its field is up. Once only.
    private var reopensSearch = false
    private var isReopening = false
    private var reopening: Task<Void, Never>?
    /// Puts away a field the system left on the screen after its search ended, and says whether there was one.
    var putAwayLeftField: (() -> Bool)?
    private var fieldCheck: Task<Void, Never>?
    private var checkClock: (any ApplicationClock)?

    /// The search began or ended, as SwiftUI's `isSearching` tells. `reopen` begins it again when the system ended it.
    func searchingChanged(to isSearching: Bool, clock: any ApplicationClock, reopen: @escaping () -> Void) {
        reopening?.cancel()
        letFieldCheckEnd()
        if isSearching {
            let hasReturned = leftTime.map { leftTime in clock.now - leftTime <= Self.longestAbsence } ?? false
            upTime = clock.now + (hasReturned ? Self.restAfterReturn : Self.longestOpening)
            reopensSearch = !hasReturned && !isReopening
            isReopening = false
        } else {
            leftTime = clock.now
            // Where the search never returned, the field counts as up all the same, and closing it closes it.
            if let upTime, clock.now >= upTime { reopensSearch = false }
            // Away for longer than this, the search is over, and no field is left to wait for.
            upTime = clock.now + Self.longestAbsence
        }
        if waitingChoice != nil {
            waitForField(clock: clock)
        } else if !isSearching, reopensSearch, hasButtonsBesideList {
            reopening = Task {
                do { try await clock.sleep(for: Self.restBeforeReopening) } catch { return }
                isReopening = true
                reopen()
            }
        }
        if !isSearching, hasButtonsBesideList { checkForLeftField(clock: clock) }
    }

    private func checkForLeftField(clock: any ApplicationClock) {
        fieldCheck?.cancel()
        guard let putAwayLeftField else { return }
        checkClock = clock
        fieldCheck = Task {
            for _ in 1...Self.fieldCheckCount {
                do { try await clock.sleep(for: Self.restBeforeFieldCheck) } catch { return }
                guard putAwayLeftField() else { break }
            }
            letFieldCheckEnd()
        }
    }

    private func letFieldCheckEnd() {
        fieldCheck?.cancel()
        checkClock = nil
    }

    /// The search is over, or something else was asked for: it is not opened again.
    func letSearchEnd() {
        reopensSearch = false
        reopening?.cancel()
        // The bar changes with what was asked for, and a field is put away once the bar rests.
        if let checkClock { checkForLeftField(clock: checkClock) }
    }

    /// Runs `choice` now, or once the field is up. Of several choices made meanwhile the last one counts.
    func choose(clock: any ApplicationClock, _ choice: @escaping () -> Void) {
        letSearchEnd()
        guard hasButtonsBesideList, let upTime, clock.now < upTime else {
            waitingChoice = nil
            return choice()
        }
        waitingChoice = choice
        waitForField(clock: clock)
    }

    private func waitForField(clock: any ApplicationClock) {
        wait?.cancel()
        wait = Task {
            guard let upTime else { return }
            do { try await clock.sleep(for: upTime - clock.now) } catch { return }
            let choice = waitingChoice
            waitingChoice = nil
            choice?()
        }
    }
}

extension WorkspaceModel {
    /// A list chosen in the search: the keyboard leaves first, the field riding down with it, and the list then takes the
    /// search's place. Changed in one step, the field stayed at the keyboard's height over the new list (film audit, F3).
    /// The caller gives up the field's focus right after asking.
    func showSidebarPanel(_ panel: SidebarPanel, onceKeyboardLeaves hasKeyboard: Bool) {
        guard hasKeyboard else { return showSidebarPanel(panel) }
        let panelAtChoice = sidePanels.sidebarPanel, fileAtChoice = selection
        Task {
            do { try await clock.sleep(for: PhoneSearchOpening.keyboardLeaveDuration) } catch { return }
            // A file opened or another list chosen meanwhile stands.
            guard sidePanels.sidebarPanel == panelAtChoice, selection == fileAtChoice else { return }
            showSidebarPanel(panel)
        }
    }
}
