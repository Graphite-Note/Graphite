/**
 * File: CalendarPanelModel.swift
 * ------------------------------
 * Layer: UI
 * Description: What the sidebar's calendar panel shows: the month, the chosen day, the days that have a daily note,
 *              and the chosen day's events once the person lets Graphite read their calendars.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 21/12/2026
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

    init(today: CalendarDay) {
        shownMonth = CalendarMonth(containing: today)
        selectedDay = today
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

    /// Chooses `day`, opens its daily note (made from the template when missing) and reads its events. A day of the
    /// month before or after shows that month.
    func choose(_ day: CalendarDay, actions: CalendarPanelActions) async {
        selectedDay = day
        if !shownMonth.contains(day) { shownMonth = CalendarMonth(containing: day) }
        if actions.opensDailyNotes { await actions.openDailyNote(day) }
        await loadEvents(actions: actions)
    }

    func toggleCapture() {
        isCapturing.toggle()
        capturedLineCount = 0
    }

    /// Writes the typed text as a line of today's note, then empties the field for the next line. True when it was written.
    func addCapture(actions: CalendarPanelActions) async -> Bool {
        let text = captureText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard await actions.captureIntoTodaysNote(text) else { return false } // The workspace says why.
        if captureText == text { captureText = "" }
        capturedLineCount += 1
        return true
    }

    func loadDaysWithNotes(actions: CalendarPanelActions) async {
        daysWithNotes = await actions.dailyNoteDays()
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
                events = .failed(CalendarFailureWording.words(for: error, doing: .readingEvents))
            }
        }
    }
}
