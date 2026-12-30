/**
 * File: BaseCalendarView.swift
 * ----------------------------
 * Layer: UI
 * Description: The calendar view of a base: its row of month or week, arrows, Today and the Month and Week switch,
 *              and what every entry does when tapped, dragged, held or read by VoiceOver.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// Moving a calendar's entries to other days, provided by the base's container.
struct BaseCalendarMoves {
    /// Whether the entry of this file can move: its dates are note properties the base may write.
    let canMove: (VaultPath) -> Bool
    /// Shifts the entry's start and end by a number of days, counted from the day shown or from its latest move.
    let move: (VaultPath, Int, BaseCalendarMoveOrigin) -> Void
}

/// Whether the calendar shows a month or a week.
enum BaseCalendarScope: String, CaseIterable {
    case month, week

    var title: String { self == .month ? "Month" : "Week" }
}

/// Where a calendar view is: the month or week it shows, and the day whose entries the compact month lists.
struct BaseCalendarPlace: Equatable {
    /// A day of the shown month or week; nil is today, and stays today past midnight.
    var shownDay: CalendarDay?
    /// The compact month's day the person chose; nil is the month's own (`listedDay(today:)`).
    var chosenDay: CalendarDay?

    /// The day whose entries the compact month lists: the chosen one while its month is shown, else today or the month's first.
    func listedDay(today: CalendarDay) -> CalendarDay {
        let day = shownDay ?? today
        let month = CalendarMonth(containing: day)
        if let chosenDay, month.contains(chosenDay) { return chosenDay }
        return month.contains(today) ? today : CalendarDay(year: day.year, month: day.month, day: 1)
    }

    /// Back to today, the chosen day included: in the month shown already, the list under it is what Today changes.
    mutating func showToday() {
        self = BaseCalendarPlace()
    }

    mutating func move(by step: Int, scope: BaseCalendarScope, today: CalendarDay, calendar: Calendar) {
        let day = shownDay ?? today
        switch scope {
        case .month:
            let month = CalendarMonth(containing: day).adding(months: step)
            shownDay = CalendarDay(year: month.year, month: month.month, day: 1)
        case .week:
            shownDay = day.adding(days: 7 * step, in: calendar)
        }
        chosenDay = nil
    }
}

/// The text a dragged entry carries: the day of the entry under the finger or pointer and the note's path, so a drop
/// moves the entry by the days between them, from whichever day of a long entry it was picked up. The day the entry
/// started on goes along: one that moved while it was under the finger is still dropped where the finger is.
enum BaseCalendarDragPayload {
    private static let prefix = "graphite-calendar-entry:"

    static func text(path: VaultPath, grabbedDay: CalendarDay, startDay: CalendarDay? = nil) -> String {
        prefix + grabbedDay.isoText + (startDay.map { day in "/" + day.isoText } ?? "") + ":" + path.rawValue
    }

    /// Nil for any other text, such as text dragged in from another app.
    static func entry(from text: String) -> (path: VaultPath, grabbedDay: CalendarDay, startDay: CalendarDay?)? {
        guard text.hasPrefix(prefix) else { return nil }
        let parts = text.dropFirst(prefix.count).split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let days = parts[0].split(separator: "/", omittingEmptySubsequences: false).map { dayText in CalendarDay(isoText: String(dayText)) }
        guard parts.count == 2, days.count <= 2, let grabbedDay = days[0], !days.contains(nil),
              let path = try? VaultPath(String(parts[1])) else { return nil } // A path no vault can hold: not an entry.
        return (path, grabbedDay, days.count == 2 ? days[1] : nil)
    }
}

/// The calendar view of a base, with Calendar Bases' keys: each note placed from its `startDate` to its `endDate` on
/// a month or a week, opened by a tap, moved by dragging it to another day.
struct BaseCalendarView: View {
    /// Narrower views (a phone, a base inside a narrow note) draw the compact month and the week as a list.
    static let compactWidthThreshold: CGFloat = 600

    let result: BaseQueryResult
    let actions: BaseViewActions
    /// Where the Month or Week choice of this view is remembered.
    let layoutMemoryKey: String
    let moves: BaseCalendarMoves
    /// Opens the view editor; nil where the base cannot be edited from here.
    let editView: (() -> Void)?
    /// What the view shows until the person chooses Month or Week.
    var defaultScope = BaseCalendarScope.month
    @Environment(\.basesScrollVertically) private var scrollsVertically
    /// The Month or Week choice of each calendar view shown in this window, as JSON (`BaseCalendarScopeMemory`).
    @SceneStorage("GraphiteBaseCalendarScopes") private var storedScopes = ""
    /// The month or week shown, and the compact month's chosen day.
    @State private var place = BaseCalendarPlace()
    @State private var targetedDay: CalendarDay?
    @State private var availableWidth: CGFloat?
    /// How many times the day changed while the view was shown.
    @State private var midnightCount = 0
    /// An entry moved to another day of a week travels there.
    @Namespace private var entryMotion

    private var options: BaseCalendarOptions { result.view.calendar }
    private var calendar: Calendar { BaseCalendarLayout.calendar(weekStartDay: options.weekStartDay) }
    /// Reads `midnightCount`, so a view left open overnight is drawn again with the new day.
    private var today: CalendarDay {
        _ = midnightCount
        return CalendarDay(.now, in: calendar)
    }
    private var isCompact: Bool { (availableWidth ?? .infinity) < Self.compactWidthThreshold }
    private var scope: BaseCalendarScope { BaseCalendarScopeMemory.scope(for: layoutMemoryKey, in: storedScopes) ?? defaultScope }

    var body: some View {
        Group {
            if options.startDateProperty == nil {
                ContentUnavailableView {
                    Label("Choose the Calendar's Dates", systemImage: BaseViewType.calendar.systemImage)
                } description: {
                    Text("A calendar places each note on the day of a date property. Choose it as the Start Date in Edit View.")
                } actions: {
                    if let editView { Button("Edit View…", action: editView) }
                }
            } else {
                calendarContent
            }
        }
        .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in availableWidth = width }
        .task {
            for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged) { midnightCount += 1 }
        }
    }

    @ViewBuilder private var calendarContent: some View {
        let calendar = calendar
        let entries = BaseCalendarEntry.entries(of: result, calendar: calendar)
        let context = BaseCalendarContext(calendar: calendar, today: today, titles: Self.titles(of: result), actions: actions, moves: moves,
                                          targetedDay: targetedDay, setTargetedDay: { day in targetedDay = day },
                                          drop: { [moves] payloads, day in
                                              BaseCalendarDrop.move(payloads, onto: day, entries: entries, moves: moves, calendar: calendar)
                                          })
        let day = place.shownDay ?? today
        VStack(spacing: 0) {
            header(shownDay: day)
            Divider()
            if scrollsVertically {
                ScrollView(.vertical) { periods(entries: entries, context: context) }
            } else {
                periods(entries: entries, context: context)
            }
        }
    }

    /// The shown month or week, which a swipe or an arrow slides to the next.
    private func periods(entries: [BaseCalendarEntry], context: BaseCalendarContext) -> some View {
        let currentPosition = Self.periodPosition(of: place.shownDay ?? context.today, scope: scope, calendar: context.calendar)
        return SlidingPeriods(position: currentPosition, step: { offset in
            place.move(by: offset, scope: scope, today: today, calendar: calendar)
        }, page: { position in periodPage(offset: position - currentPosition, entries: entries, context: context) })
        // Month and Week count differently.
        .id(scope)
    }

    /// The month or week `offset` periods from the shown one.
    private func periodPage(offset: Int, entries: [BaseCalendarEntry], context: BaseCalendarContext) -> some View {
        var pagePlace = place
        if offset != 0 { pagePlace.move(by: offset, scope: scope, today: context.today, calendar: context.calendar) }
        // A neighbouring page takes no part in an entry's travel between days, which needs one view for each entry.
        return movingGrid(place: pagePlace, entries: entries, context: context)
            .environment(\.baseCalendarEntryMotion, offset == 0 ? entryMotion : nil)
    }

    /// The month or week of `day` as a count, one more for each later one.
    static func periodPosition(of day: CalendarDay, scope: BaseCalendarScope, calendar: Calendar) -> Int {
        switch scope {
        case .month:
            return day.year * 12 + day.month - 1
        case .week:
            let firstDay = BaseCalendarLayout.days(ofWeekContaining: day, calendar: calendar).first ?? day
            let dayCount = BaseCalendarRescheduling.dayOffset(from: CalendarDay(year: 2000, month: 1, day: 1), to: firstDay, calendar: calendar)
            return Int((Double(dayCount) / 7).rounded(.down))
        }
    }

    /// The grid, whose entries settle into their days and make room. Entries are moved by dragging, so on the Mac too;
    /// another month or week is no change of the entries and is there at once.
    private func movingGrid(place: BaseCalendarPlace, entries: [BaseCalendarEntry], context: BaseCalendarContext) -> some View {
        grid(place: place, entries: entries, context: context)
            .animation(GraphiteMotion.animation(for: .control), forArrangement: entries.count <= BaseRowMotion.maximumAnimatedRows ? entries : nil)
    }

    @ViewBuilder private func grid(place: BaseCalendarPlace, entries: [BaseCalendarEntry], context: BaseCalendarContext) -> some View {
        let day = place.shownDay ?? context.today
        switch (scope, isCompact) {
        case (.month, false):
            BaseCalendarMonthGrid(month: CalendarMonth(containing: day), entries: entries, context: context) { moreDay in
                setScope(.week)
                self.place.shownDay = moreDay
            }
        case (.month, true):
            BaseCalendarCompactMonth(month: CalendarMonth(containing: day), entries: entries, chosenDay: place.listedDay(today: context.today),
                                     context: context) { tappedDay in
                self.place.chosenDay = tappedDay
            }
        case (.week, false):
            BaseCalendarWeekColumns(week: BaseCalendarLayout.week(containing: day, entries: entries, calendar: context.calendar), context: context)
        case (.week, true):
            BaseCalendarWeekList(week: BaseCalendarLayout.week(containing: day, entries: entries, calendar: context.calendar), context: context)
        }
    }

    // MARK: The row above the grid

    private func header(shownDay day: CalendarDay) -> some View {
        HStack(spacing: isCompact ? 8 : 12) {
            Text(title(of: day))
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Picker("Show", selection: Binding(get: { scope }, set: { newScope in setScope(newScope) })) {
                ForEach(BaseCalendarScope.allCases, id: \.self) { scope in Text(scope.title).tag(scope) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            ControlGroup {
                Button("Previous", systemImage: "chevron.backward") { place.move(by: -1, scope: scope, today: today, calendar: calendar) }
                    .help(scope == .month ? "Previous month" : "Previous week")
                Button("Today") { place.showToday() }
                    .help("Show today")
                Button("Next", systemImage: "chevron.forward") { place.move(by: 1, scope: scope, today: today, calendar: calendar) }
                    .help(scope == .month ? "Next month" : "Next week")
            }
            .fixedSize()
        }
        // A phone's row holds the month's short name beside smaller controls.
        .controlSize(isCompact ? .small : .regular)
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.vertical, 8)
    }

    private func title(of day: CalendarDay) -> String {
        switch scope {
        case .month:
            guard isCompact, let first = CalendarDay(year: day.year, month: day.month, day: 1).startDate(in: calendar) else {
                return CalendarMonth(containing: day).title(in: calendar)
            }
            // A phone's row has room for "Nov 2026" beside the switch and the arrows, not for "November 2026".
            return first.formatted(.dateTime.month(.abbreviated).year(), in: calendar)
        case .week:
            let days = BaseCalendarLayout.days(ofWeekContaining: day, calendar: calendar)
            guard let first = days.first?.startDate(in: calendar), let last = days.last?.startDate(in: calendar) else { return "" }
            let formatter = DateIntervalFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateTemplate = isCompact ? "MMMd" : "MMMdyyyy"
            return formatter.string(from: first, to: last)
        }
    }

    private func setScope(_ newScope: BaseCalendarScope) {
        storedScopes = BaseCalendarScopeMemory.remembering(newScope, for: layoutMemoryKey, in: storedScopes)
    }

    // MARK: Entries

    static func titles(of result: BaseQueryResult) -> [VaultPath: String] {
        Dictionary(result.rows.map { row in (row.path, BaseCalendarEntry.title(of: row, columns: result.columns)) }, uniquingKeysWith: { first, _ in first })
    }

}

/// What a drop on a day of the calendar does.
enum BaseCalendarDrop {
    /// Moves the entries dropped on `day` by the days between the day each was picked up on and this one. Anything else
    /// dropped there, an entry of another calendar or one that cannot move, moves nothing.
    /// - Returns: Whether an entry moved.
    static func move(_ payloads: [String], onto day: CalendarDay, entries: [BaseCalendarEntry], moves: BaseCalendarMoves, calendar: Calendar) -> Bool {
        var isMoved = false
        for payload in payloads {
            guard let dragged = BaseCalendarDragPayload.entry(from: payload), let entry = entries.first(where: { entry in entry.path == dragged.path }),
                  moves.canMove(dragged.path) else { continue }
            // An entry that moved since it was picked up, as an earlier move came to be shown, has fewer or more days to go.
            let movedSincePickUp = dragged.startDay.map { startDay in
                BaseCalendarRescheduling.dayOffset(from: startDay, to: entry.firstDay, calendar: calendar)
            } ?? 0
            let dayOffset = BaseCalendarRescheduling.dayOffset(from: dragged.grabbedDay, to: day, calendar: calendar) - movedSincePickUp
            guard dayOffset != 0 else { continue }
            moves.move(dragged.path, dayOffset, .shownDay)
            isMoved = true
        }
        return isMoved
    }
}

/// What every part of the grid needs: the calendar, the entries' titles and what an entry does.
struct BaseCalendarContext {
    let calendar: Calendar
    let today: CalendarDay
    let titles: [VaultPath: String]
    let actions: BaseViewActions
    let moves: BaseCalendarMoves
    let targetedDay: CalendarDay?
    let setTargetedDay: (CalendarDay?) -> Void
    let drop: ([String], CalendarDay) -> Bool

    func title(of entry: BaseCalendarEntry) -> String { titles[entry.path] ?? BaseValue.file(entry.path).displayText }

    /// "Dec 3", "Dec 3 – 5", or "Dec 3, 14:00", for VoiceOver and the lists.
    func dateText(of entry: BaseCalendarEntry) -> String {
        guard let first = entry.firstDay.startDate(in: calendar) else { return entry.firstDay.isoText }
        if entry.lastDay != entry.firstDay, let last = entry.lastDay.startDate(in: calendar) {
            let formatter = DateIntervalFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateTemplate = "MMMd"
            return formatter.string(from: first, to: last)
        }
        let dayText = first.formatted(.dateTime.month(.abbreviated).day(), in: calendar)
        guard let time = entry.startTime else { return dayText }
        return dayText + ", " + time.formatted(.dateTime.hour().minute())
    }
}

/// Remembers each calendar view's Month or Week choice in the window's scene storage, as a small JSON object.
enum BaseCalendarScopeMemory {
    /// The most views remembered; the oldest choices go first.
    static let maximumRememberedViews = 100

    /// The scope chosen for the view, nil when none was.
    static func scope(for key: String, in storedText: String) -> BaseCalendarScope? {
        entries(in: storedText).last { entry in entry.key == key }.flatMap { entry in BaseCalendarScope(rawValue: entry.scope) }
    }

    static func remembering(_ scope: BaseCalendarScope, for key: String, in storedText: String) -> String {
        var kept = entries(in: storedText).filter { entry in entry.key != key }
        kept.append(StoredEntry(key: key, scope: scope.rawValue))
        let bounded = Array(kept.suffix(maximumRememberedViews))
        guard let data = try? JSONEncoder().encode(bounded) else { return storedText } // Strings always encode.
        return String(decoding: data, as: UTF8.self)
    }

    private struct StoredEntry: Codable {
        let key: String
        let scope: String
    }

    private static func entries(in storedText: String) -> [StoredEntry] {
        (try? JSONDecoder().decode([StoredEntry].self, from: Data(storedText.utf8))) ?? [] // Empty or unreadable: nothing remembered.
    }
}

/// What an entry does wherever it is drawn: a tap opens its note, a drag carries it to another day, a hold offers Open
/// and the moves by a day or a week, and VoiceOver reads its title and dates with the same actions.
struct BaseCalendarEntryInteraction: ViewModifier {
    let entry: BaseCalendarEntry
    /// The day of the entry this part of it stands for.
    let day: CalendarDay
    let context: BaseCalendarContext
    /// False for the parts of a bar after its first in a week, so VoiceOver reads the bar once.
    var isAccessibilityElement = true
    /// Set for a part of a bar, which looks pressed with all its days; nil draws the press here.
    var barPress: Binding<Bool>?

    func body(content: Content) -> some View {
        let isMovable = context.moves.canMove(entry.path)
        let title = context.title(of: entry)
        content
            .contentShape(Rectangle())
            .onTapGesture { context.actions.openPath(entry.path) }
            .modifier(BaseCalendarEntryPress(barPress: barPress))
            // A bar's later parts are the same entry: Tab stops at it once, as VoiceOver does.
            .opensFromKeyboard(isOffered: isAccessibilityElement) { context.actions.openPath(entry.path) }
            .modifier(BaseCalendarDraggable(item: BaseNoteDragItem(path: entry.path, vaultRoot: context.actions.vaultRoot,
                                                                  text: BaseCalendarDragPayload.text(path: entry.path, grabbedDay: day,
                                                                                                     startDay: entry.firstDay)),
                                            title: title, isDraggable: isMovable))
            .contextMenu {
                Button("Open", systemImage: "arrow.up.forward.square") { context.actions.openPath(entry.path) }
                if isMovable {
                    Section {
                        ForEach(Self.moveChoices, id: \.title) { choice in
                            Button(choice.title, systemImage: choice.systemImage) { context.moves.move(entry.path, choice.dayOffset, .latestMove) }
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityHidden(!isAccessibilityElement)
            .accessibilityLabel("\(title), \(context.dateText(of: entry))")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { context.actions.openPath(entry.path) }
            .accessibilityActions {
                if isMovable {
                    ForEach(Self.moveChoices, id: \.title) { choice in
                        Button(choice.title) { context.moves.move(entry.path, choice.dayOffset, .latestMove) }
                    }
                }
            }
    }

    static let moveChoices: [(title: String, systemImage: String, dayOffset: Int)] = [
        ("Move to Previous Day", "chevron.left", -1), ("Move to Next Day", "chevron.right", 1),
        ("Move to Previous Week", "chevron.left.2", -7), ("Move to Next Week", "chevron.right.2", 7),
    ]
}

/// The press of an entry's card, or of one day's part of a bar.
private struct BaseCalendarEntryPress: ViewModifier {
    let barPress: Binding<Bool>?

    func body(content: Content) -> some View {
        if let barPress {
            content.observesPress(barPress)
        } else {
            content.answersPress(.card, in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

/// Lets an entry be dragged when it can move.
private struct BaseCalendarDraggable: ViewModifier {
    let item: BaseNoteDragItem
    let title: String
    let isDraggable: Bool

    func body(content: Content) -> some View {
        if isDraggable {
            content.draggable(item) {
                Label(title, systemImage: "calendar")
                    .padding(8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
        } else {
            content
        }
    }
}

/// A day that takes dropped entries, and shows that it will while one is over it. A bar drawn over the day takes
/// them for the day too, without an outline of its own: the day's outline shows.
struct BaseCalendarDropTarget: ViewModifier {
    let day: CalendarDay
    let context: BaseCalendarContext
    var drawsOutline = true

    func body(content: Content) -> some View {
        content
            .overlay {
                if drawsOutline, context.targetedDay == day { RoundedRectangle(cornerRadius: 6).strokeBorder(.tint, lineWidth: 2) }
            }
            .dropDestination(for: String.self) { payloads, _ in
                context.drop(payloads, day)
            } isTargeted: { isTargeted in
                if isTargeted { context.setTargetedDay(day) } else if context.targetedDay == day { context.setTargetedDay(nil) }
            }
    }
}
