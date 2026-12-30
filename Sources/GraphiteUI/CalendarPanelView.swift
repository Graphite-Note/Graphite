/**
 * File: CalendarPanelView.swift
 * -----------------------------
 * Layer: UI
 * Description: The sidebar's calendar panel, as Obsidian's Calendar plugin shows it: a month whose days open their
 *              daily notes and are marked when they have one, and under it the chosen day's events from Calendar.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The sidebar's calendar panel: rows of the sidebar's list, so it scrolls and looks as the other panels do. Choosing a
/// day opens its daily note; a dot marks the days that have one. The chosen day's events follow once the person lets
/// Graphite read their calendars, which is asked only when they choose to show events.
struct CalendarPanel: View {
    @Bindable var model: CalendarPanelModel
    let actions: CalendarPanelActions
    /// Changes when files of the vault are added, moved or removed, so the marks are read again.
    let filesVersion: String
    @Environment(\.accent) private var accent
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var captureFieldIsFocused: Bool

    private var calendar: Calendar { .vaultDays }
    private var today: CalendarDay { model.today }

    var body: some View {
        Section {
            // The loads hang on one row: inside a list, a section's modifiers apply to each of its rows.
            monthHeader
                .task(id: filesVersion) { await model.loadDaysWithNotes(actions: actions) }
                .task { await model.loadEvents(actions: actions) }
                .task(id: model.readsEvents) { await model.followCalendar(actions: actions) }
                .task { await model.followToday(actions: actions) { CalendarDay(.now, in: calendar) } }
                .task { await model.followTimeZones(actions: actions) }
            if model.isCapturing { captureRow }
            SlidingPeriods(position: monthPosition, step: { offset in model.showMonth(offsetBy: offset) }) { position in
                CalendarMonthGrid(month: model.shownMonth.adding(months: position - monthPosition), calendar: calendar, today: today,
                                  selectedDay: model.selectedDay, daysWithNotes: model.daysWithNotes, accent: accent) { day in
                    Task { await model.choose(day, actions: actions) }
                }
            }
            .listRowSeparator(.hidden)
            if !actions.opensDailyNotes {
                Text("Turn on Daily Notes in \(SettingsDevice.corePluginsPath) to open a note for each day.")
                    .font(.footnote).foregroundStyle(GraphiteChrome.explanatoryText).wrappingInList()
            }
        }
        Section(dayTitle) {
            eventRows
        }
    }

    /// The shown month as a count of months, which the sliding grid follows.
    private var monthPosition: Int { model.shownMonth.year * 12 + model.shownMonth.month - 1 }

    /// The month's name, then its buttons. At the accessibility text sizes the name takes a row of its own above them:
    /// beside Capture, Today and the two arrows it had about a third of a phone's width and broke mid-word ("De-cem-ber").
    @ViewBuilder private var monthHeader: some View {
        #if os(macOS)
        monthHeaderThatFits
        #else
        // A phone's list is wide enough at the usual text sizes; the iPad's sidebar cut "December 2026" at its edge.
        if PencilToolbarStyle.isPhone || CalendarMonthHeaderLayout.stacksTitleAboveButtons(at: dynamicTypeSize) {
            monthHeader(stacked: CalendarMonthHeaderLayout.stacksTitleAboveButtons(at: dynamicTypeSize))
        } else {
            monthHeaderThatFits
        }
        #endif
    }

    /// A sidebar can be too narrow for the month and the four buttons on one line: the buttons then go under the month
    /// rather than breaking their words ("Cap ture").
    private var monthHeaderThatFits: some View {
        ViewThatFits(in: .horizontal) {
            monthHeader(stacked: false)
            monthHeader(stacked: true)
        }
    }

    private func monthHeader(stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            Text(model.shownMonth.title(in: calendar))
                .font(.headline)
                .lineLimit(1).minimumScaleFactor(CalendarMonthHeaderLayout.titleMinimumScaleFactor)
                .allowsTightening(true)
                .accessibilityAddTraits(.isHeader)
            // The words' buttons were set edge to edge ("CaptureToday") once the largest sizes filled their 44 points.
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                monthButtons
            }
        }
        .tint(accent)
        .listRowSeparator(.hidden)
    }

    // Each takes a finger's 44 points, drawn small: two icons side by side, about 22 points each, were hard to hit one
    // by one (iPhone review, 2026-12-03). A list row's buttons act on the whole row unless they are borderless. Their words
    // stay on one line, shrinking a little at the largest sizes rather than breaking ("Cap-ture").
    @ViewBuilder private var monthButtons: some View {
        if actions.opensDailyNotes {
            Button(model.isCapturing ? "Done" : "Capture") { toggleCapture() }
                .buttonStyle(.borderless)
                .lineLimit(1).minimumScaleFactor(CalendarMonthHeaderLayout.titleMinimumScaleFactor)
                .macWordsKeptWhole()
                .frame(minWidth: CalendarMonthGrid.touchTargetSide, minHeight: CalendarMonthGrid.touchTargetSide)
                .contentShape(Rectangle())
                .accessibilityIdentifier("calendarCapture")
        }
        Button("Today") { Task { await model.showToday(today, actions: actions) } }
            .buttonStyle(.borderless)
            .lineLimit(1).minimumScaleFactor(CalendarMonthHeaderLayout.titleMinimumScaleFactor)
            .macWordsKeptWhole()
            .frame(minWidth: CalendarMonthGrid.touchTargetSide, minHeight: CalendarMonthGrid.touchTargetSide)
            .contentShape(Rectangle())
            .disabled(model.shownMonth == CalendarMonth(containing: today) && model.selectedDay == today)
        Button("Previous Month", systemImage: "chevron.backward") { model.showMonth(offsetBy: -1) }
            .help("Previous Month")
            .labelStyle(.iconOnly).buttonStyle(.borderless)
            .frame(width: CalendarMonthGrid.touchTargetSide, height: CalendarMonthGrid.touchTargetSide)
            .contentShape(Rectangle())
        Button("Next Month", systemImage: "chevron.forward") { model.showMonth(offsetBy: 1) }
            .help("Next Month")
            .labelStyle(.iconOnly).buttonStyle(.borderless)
            .frame(width: CalendarMonthGrid.touchTargetSide, height: CalendarMonthGrid.touchTargetSide)
            .contentShape(Rectangle())
    }

    /// The field that adds a line to today's daily note without opening it, and the line it last added.
    private var captureRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                TextField("Add to today's note", text: $model.captureText)
                    .focused($captureFieldIsFocused)
                    .submitLabel(.done)
                    .onSubmit(addCapture)
                    .accessibilityIdentifier("calendarCaptureField")
                Button("Add to Today's Note", systemImage: "arrow.up.circle.fill", action: addCapture)
                    .help("Add to Today's Note")
                    .labelStyle(.iconOnly).font(.title2).buttonStyle(.borderless)
                    .disabled(model.captureText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("calendarCaptureAdd")
            }
            if let captureConfirmation = model.captureConfirmation {
                Text(captureConfirmation).font(.footnote).foregroundStyle(GraphiteChrome.explanatoryText)
                    .contentTransition(.numericText())
                    .transition(.opacity)
            }
        }
        .animation(GraphiteMotion.spring(for: .control), value: model.capturedLineCount)
        // A line written into a note that is not on screen is felt.
        .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: model.capturedLineCount) { _, lineCount in lineCount > 0 }
        .tint(accent)
    }

    private func toggleCapture() {
        withAnimation(GraphiteMotion.commandAnimation(for: .surface)) { model.toggleCapture() }
        captureFieldIsFocused = model.isCapturing
    }

    /// Writes the typed text as a line of today's note and keeps the field for the next line.
    private func addCapture() {
        Task {
            if await model.addCapture(actions: actions) { captureFieldIsFocused = true }
        }
    }

    /// "Thursday, 12 November", in the person's language.
    private var dayTitle: String {
        guard let date = model.selectedDay.startDate(in: calendar) else { return model.selectedDay.isoText }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide), in: calendar)
    }

    @ViewBuilder private var eventRows: some View {
        switch model.events {
        case .notAsked:
            Button("Show Events from Calendar", systemImage: "calendar.badge.clock") { Task { await model.allowEvents(actions: actions) } }
                .tint(accent)
                // iOS 26 drew the row's symbol in black at times.
                .listItemTint(.fixed(accent))
            Text("Graphite asks once to read your calendars. Events stay on this device, and go into a note only when you ask.")
                .font(.footnote).foregroundStyle(GraphiteChrome.explanatoryText).wrappingInList()
        case .unavailable(let access):
            Text(access == .restricted
                 ? "Calendars cannot be read on this device."
                 : "Graphite cannot read your calendars. Allow it in Settings › Privacy & Security › Calendars.")
                .font(.footnote).foregroundStyle(GraphiteChrome.explanatoryText).wrappingInList()
        case .loading:
            ProgressView().frame(maxWidth: .infinity).appearsAfterDelay()
        case .loaded(let events) where events.isEmpty:
            Text("No events").foregroundStyle(GraphiteChrome.explanatoryText)
        case .loaded(let events):
            ForEach(events) { event in
                CalendarEventRow(event: event, day: model.selectedDay, calendar: calendar) { Task { await actions.openEventNote(event) } }
            }
        case .failed(let reason):
            Text(reason).font(.footnote).foregroundStyle(GraphiteChrome.explanatoryText).wrappingInList()
        }
    }
}

/// The month's days in rows of weeks, under the weekdays' names.
struct CalendarMonthGrid: View {
    let month: CalendarMonth
    let calendar: Calendar
    let today: CalendarDay
    let selectedDay: CalendarDay
    let daysWithNotes: Set<CalendarDay>
    let accent: Color
    let choose: (CalendarDay) -> Void
    /// The day's circle grows with the text, up to what seven columns leave on a phone (`maximumDayDiameter`).
    @ScaledMetric(relativeTo: .callout) private var scaledDayDiameter = CalendarMonthGrid.dayDiameter

    private var dayDiameter: CGFloat { min(scaledDayDiameter, Self.maximumDayDiameter) }

    var body: some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(month.weekdaySymbols(in: calendar).enumerated()), id: \.offset) { _, symbol in
                    Text(symbol).font(.caption2).foregroundStyle(GraphiteChrome.explanatoryText).frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
            }
            ForEach(month.weeks(in: calendar), id: \.first) { week in
                GridRow {
                    ForEach(week, id: \.self) { day in dayButton(day) }
                }
            }
        }
        .padding(.vertical, 2)
        // Seven columns share a phone's width: past the second accessibility size a day's number no longer fits its
        // column, so the grid stops there (the month's name above it keeps growing).
        .dynamicTypeSize(...Self.largestTextSize)
    }

    private func dayButton(_ day: CalendarDay) -> some View {
        let isSelected = day == selectedDay
        let isToday = day == today
        let hasNote = daysWithNotes.contains(day)
        return Button { choose(day) } label: {
            VStack(spacing: 1) {
                Text("\(day.day)")
                    .font(.callout.monospacedDigit().weight(isToday ? .semibold : .regular))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    // Another month's days are a calm grey that still reads: the secondary label was 3.4:1 on white.
                    .foregroundStyle(isSelected ? Color.white : (isToday ? accent : (month.contains(day) ? Color.primary : GraphiteChrome.explanatoryText)))
                    .frame(width: dayDiameter, height: dayDiameter)
                    .background { if isSelected { Circle().fill(accent).transition(.opacity) } }
                Circle().fill(hasNote ? accent : Color.clear).frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity, minHeight: max(CalendarMonthGrid.dayRowHeight, dayDiameter + 7))
            .contentShape(Rectangle())
            .animation(GraphiteMotion.spring(for: .control), value: isSelected)
        }
        .buttonStyle(.pressedFeedback)
        .accessibilityLabel(accessibilityLabel(of: day, isToday: isToday, hasNote: hasNote))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func accessibilityLabel(of day: CalendarDay, isToday: Bool, hasNote: Bool) -> String {
        let name = day.startDate(in: calendar).map { date in date.formatted(.dateTime.weekday(.wide).day().month(.wide), in: calendar) } ?? day.isoText
        return [isToday ? "Today" : nil, name, hasNote ? "daily note" : nil].compactMap { part in part }.joined(separator: ", ")
    }

    /// A finger's width for each day, which keeps seven columns within a phone's or a narrow sidebar's width.
    static let dayDiameter: CGFloat = 28
    /// Apple's smallest comfortable touch target, the Mac's control size on the Mac: the month's buttons are this tall.
    static let touchTargetSide: CGFloat = GraphiteChrome.minimumTarget
    /// A day's row: the touch target, and on the Mac, where that is the circle's own size, room between the circles.
    static let dayRowHeight: CGFloat = max(touchTargetSide, dayDiameter + 4)
    /// The widest circle that keeps seven columns apart on the narrowest phone: 320 points less the list's margins, about
    /// 36 a column.
    static let maximumDayDiameter: CGFloat = 36
    /// The text size the grid stops at; see `body`.
    static let largestTextSize = DynamicTypeSize.accessibility2
}

/// How the calendar's month header is laid out at a text size.
enum CalendarMonthHeaderLayout {
    /// How far the month's name and the buttons' words shrink before they are shortened.
    static let titleMinimumScaleFactor: CGFloat = 0.6

    /// Whether the month's name takes a row of its own above the buttons: at the accessibility sizes.
    static func stacksTitleAboveButtons(at dynamicTypeSize: DynamicTypeSize) -> Bool {
        dynamicTypeSize.isAccessibilitySize
    }
}

/// One event of the chosen day: its time, title and place. Choosing it opens its note, made the first time.
struct CalendarEventRow: View {
    let event: CalendarEvent
    let day: CalendarDay
    let calendar: Calendar
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 2) {
                Text(event.displayTitle).lineLimit(2)
                Text(detail).font(.caption).foregroundStyle(GraphiteChrome.explanatoryText).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressedRowFeedback)
        .accessibilityHint("Opens the event's note, made the first time")
        .contextMenu {
            Button("Open Event Note", systemImage: "doc.text") { open() }
        }
    }

    private var detail: String {
        var parts: [String] = []
        parts.append(CalendarEventList.timeText(of: event, on: day, calendar: calendar) { date in date.formatted(date: .omitted, time: .shortened) })
        if let location = event.location?.trimmingCharacters(in: .whitespacesAndNewlines), !location.isEmpty {
            parts.append(location.components(separatedBy: .newlines).joined(separator: ", "))
        }
        if !event.calendarTitle.isEmpty { parts.append(event.calendarTitle) }
        return parts.joined(separator: " · ")
    }
}

private extension View {
    /// On the Mac a word button keeps its whole word, the header going to two lines instead (`monthHeader`).
    @ViewBuilder func macWordsKeptWhole() -> some View {
        #if os(macOS)
        fixedSize()
        #else
        self
        #endif
    }
}
