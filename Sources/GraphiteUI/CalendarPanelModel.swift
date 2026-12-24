/**
 * File: CalendarPanelModel.swift
 * ------------------------------
 * Layer: UI
 * Description: What the sidebar's calendar panel shows: the month, the chosen day, the days that have a daily note,
 *              and the chosen day's events once the person lets Graphite read their calendars.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import Foundation
import Observation
import GraphiteCore
import GraphiteApple

/// What the calendar panel asks of the open vault and of Calendar.
struct CalendarPanelActions {
    let dailyNoteDays: @MainActor () async -> Set<CalendarDay>
    /// Calendar access, asking the person when they never answered and the argument is true.
    let eventAccess: @MainActor (_ asking: Bool) async -> CalendarAccess
    let events: @MainActor (CalendarDay) async throws -> [CalendarEvent]
    let openDailyNote: @MainActor (CalendarDay) async -> Void
    let openEventNote: @MainActor (CalendarEvent) async -> Void
    /// Whether choosing a day opens its daily note: the Daily notes core plugin is on.
    let opensDailyNotes: Bool
    /// Adds text as a line to today's daily note without opening it; true when the line was written.
    var captureIntoTodaysNote: @MainActor (String) async -> Bool = { _ in false }
    /// Calls the closure after each change in Calendar, until `stopFollowingCalendar` is given the same follower.
    var followCalendar: @MainActor (_ follower: AnyObject, _ changed: @escaping @MainActor () async -> Void) -> Void = { _, _ in }
    var stopFollowingCalendar: @MainActor (_ follower: AnyObject) -> Void = { _ in }
}

/// The chosen day's events, as far as Graphite may read them.
enum CalendarPanelEvents: Equatable {
    /// The person was never asked; the panel offers to show events, which asks.
    case notAsked
    /// Graphite may not read the calendars; the panel says where to allow it.
    case unavailable(CalendarAccess)
    case loading
    case loaded([CalendarEvent])
    case failed(String)
}

/// What the sidebar's calendar panel shows. It lives as long as the sidebar, so the month and the chosen day stay as
/// they were when the person comes back to the panel.
@MainActor @Observable
final class CalendarPanelModel {
    /// The day the grid marks as today and the Today button goes to.
    private(set) var today: CalendarDay
    private(set) var shownMonth: CalendarMonth
    private(set) var selectedDay: CalendarDay
    private(set) var daysWithNotes: Set<CalendarDay> = []
    private(set) var events = CalendarPanelEvents.notAsked
    /// Whether the Capture field is shown under the month's header. Kept here, not in the view, with what is typed in it:
    /// the panel's view is built again whenever the list changes, and the person's words must stay.
    var isCapturing = false
    var captureText = ""
    /// How many lines were added since the field was opened: each is felt, and the words under the field count them.
    private(set) var capturedLineCount = 0
    /// Said under the field once a line is added. The count tells a second line from the first: the same words again read
    /// as nothing having happened.
    var captureConfirmation: String? {
        switch capturedLineCount {
        case 0: nil
        case 1: "Added to today's note."
        default: "Added \(capturedLineCount.formatted()) lines to today's note."
        }
    }
    /// A line is being written: the field keeps it until then, and Return pressed again would write it twice.
    @ObservationIgnored private var isWritingCapture = false

    init(today: CalendarDay) {
        self.today = today
        shownMonth = CalendarMonth(containing: today)
        selectedDay = today
    }

    /// Keeps `today` right while the panel shows, past midnight too: nothing else draws a window left open overnight again.
    func followToday(actions: CalendarPanelActions, reading currentDay: @MainActor () -> CalendarDay) async {
        await moveToday(to: currentDay(), actions: actions)
        for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged) { await moveToday(to: currentDay(), actions: actions) }
    }

    /// Today became `day`. While today was the chosen day, the new today is chosen: yesterday's events stayed under
    /// yesterday's name in the morning (HUNT-1234). A day the person chose stays, and so does a month they turned to.
    private func moveToday(to day: CalendarDay, actions: CalendarPanelActions) async {
        guard day != today else { return }
        let previousDay = today
        today = day
        guard selectedDay == previousDay else { return }
        selectedDay = day
        if shownMonth == CalendarMonth(containing: previousDay) { shownMonth = CalendarMonth(containing: day) }
        await loadEvents(actions: actions)
    }

    /// Reads the chosen day's events again after the Mac or the iPad came to another time zone, for as long as the panel
    /// shows: the day begins and ends elsewhere, and its events' hours, drawn with the old zone's, are drawn anew.
    func followTimeZones(actions: CalendarPanelActions) async {
        for await _ in NotificationCenter.default.notifications(named: .NSSystemTimeZoneDidChange) where readsEvents {
            events = .loading // The same events read again would leave their rows, and the old hours in them, as they are.
            await loadEvents(actions: actions)
        }
    }

    func showMonth(offsetBy offset: Int) {
        shownMonth = shownMonth.adding(months: offset)
    }

    /// Shows today's month and chooses today, then reads today's events.
    func showToday(_ today: CalendarDay, actions: CalendarPanelActions) async {
        shownMonth = CalendarMonth(containing: today)
        selectedDay = today
        await loadEvents(actions: actions)
    }

    /// Chooses `day`, reads its events and opens its daily note (made from the template when missing). A day of the
    /// month before or after shows that month. The events come first, so the day before's never show under the new day's
    /// name while its note is made; making the note may ask for calendar access, so events not read yet are read after it.
    func choose(_ day: CalendarDay, actions: CalendarPanelActions) async {
        selectedDay = day
        if !shownMonth.contains(day) { shownMonth = CalendarMonth(containing: day) }
        await loadEvents(actions: actions)
        guard actions.opensDailyNotes else { return }
        await actions.openDailyNote(day)
        if case .loaded = events { return }
        await loadEvents(actions: actions)
    }

    func toggleCapture() {
        isCapturing.toggle()
        capturedLineCount = 0
    }

    /// Writes the typed text as a line of today's note, then empties the field for the next line. True when it was written.
    func addCapture(actions: CalendarPanelActions) async -> Bool {
        let text = captureText
        guard !isWritingCapture, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        isWritingCapture = true
        defer { isWritingCapture = false }
        guard await actions.captureIntoTodaysNote(text) else { return false } // The workspace says why.
        if captureText == text { captureText = "" }
        capturedLineCount += 1
        return true
    }

    func loadDaysWithNotes(actions: CalendarPanelActions) async {
        daysWithNotes = await actions.dailyNoteDays()
    }

    /// Whether the panel reads the chosen day's events, which it does once the person allowed it.
    var readsEvents: Bool {
        switch events {
        case .loading, .loaded, .failed: true
        case .notAsked, .unavailable: false
        }
    }

    /// Reads the chosen day's events again after each change in Calendar, for as long as the panel shows: an event added
    /// on another device or in Calendar appears by itself. Nothing is listened to until the person allowed the events.
    func followCalendar(actions: CalendarPanelActions) async {
        guard readsEvents else { return }
        // One change of a calendar can be told several times: those told while the events are read count as one.
        let (changes, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        // A follower of this showing of the panel, so an earlier one that ends late does not take it away.
        let follower = NSObject()
        actions.followCalendar(follower) { _ = continuation.yield() }
        for await _ in changes { await loadEvents(actions: actions) }
        actions.stopFollowingCalendar(follower)
    }

    /// Reads the chosen day's events when Graphite may; never asks.
    func loadEvents(actions: CalendarPanelActions) async {
        await loadEvents(access: await actions.eventAccess(false), actions: actions)
    }

    /// Asks for calendar access, as the person chose to show events, then reads the chosen day's.
    func allowEvents(actions: CalendarPanelActions) async {
        await loadEvents(access: await actions.eventAccess(true), actions: actions)
    }

    private func loadEvents(access: CalendarAccess, actions: CalendarPanelActions) async {
        switch access {
        case .notAsked: events = .notAsked
        case .writeOnly, .refused, .restricted: events = .unavailable(access)
        case .granted:
            let day = selectedDay
            if case .loaded = events {} else { events = .loading }
            do {
                let dayEvents = try await actions.events(day)
                // A later choice of day replaced this one meanwhile.
                guard day == selectedDay else { return }
                events = .loaded(dayEvents)
            } catch is CancellationError {
            } catch {
                guard day == selectedDay else { return }
                events = .failed(CalendarFailureWording.words(for: error, doing: .readingEvents))
            }
        }
    }
}
