/**
 * File: BaseDocumentModelCalendar.swift
 * -------------------------------------
 * Layer: UI
 * Description: Moving a note to another day of a base's calendar view: which notes can move, and the one checked
 *              save that shifts their start and end dates.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/11/2026
 */

import Foundation
import GraphiteCore

extension BaseDocumentModel {
    /// The calendar view of `result`, moving its entries through this model, offering `editView` only when `canEditView`.
    func calendarView(of result: BaseQueryResult, actions: BaseViewActions, canEditView: Bool, editView: @escaping () -> Void) -> BaseCalendarView {
        let moves = BaseCalendarMoves(canMove: { [weak self] path in self?.canReschedule(path) ?? false },
                                      move: { [weak self] path, dayOffset, origin in
                                          Task { await self?.reschedule(path, byDays: dayOffset, from: origin) }
                                      })
        return BaseCalendarView(result: result, actions: actions, layoutMemoryKey: calendarLayoutMemoryKey(viewName: result.view.name), moves: moves,
                                editView: canEditView ? editView : nil)
    }

    /// Where a calendar view's Month or Week choice is remembered in the window: the base file and the view's name, or
    /// the note holding a base code block.
    func calendarLayoutMemoryKey(viewName: String) -> String {
        switch source {
        case .file(let path): path.rawValue + "#" + viewName
        case .inline: contextPath.rawValue + "#" + viewName
        }
    }

    /// Whether a calendar entry can be moved to another day: the view's dates are note properties the base may write,
    /// as Calendar Bases requires, and the entry's row is a note other than the one embedding the base.
    func canReschedule(_ path: VaultPath) -> Bool {
        guard let view = selectedView, view.type == .calendar, view.calendar.writesNoteProperties,
              let startProperty = view.calendar.startDateProperty, canEdit(startProperty, of: path) else { return false }
        return view.calendar.endDateProperty.map { endProperty in canEdit(endProperty, of: path) } ?? true
    }

    /// Moves a calendar entry by `dayOffset` days: its start, and its end when it has one, shift together in one
    /// revision-checked save, each keeping the form the note writes (`BaseCalendarRescheduling`). The days are counted
    /// from those the view shows, which the base reads again after every change of the vault; a move by the menu made
    /// before the view shows the last one goes on from where that one goes.
    /// - Returns: Whether the note was saved (or the offset was zero).
    @discardableResult
    func reschedule(_ path: VaultPath, byDays dayOffset: Int, from origin: BaseCalendarMoveOrigin = .latestMove) async -> Bool {
        guard dayOffset != 0 else { return true }
        guard canReschedule(path), let view = selectedView, let startProperty = view.calendar.startDateProperty,
              let row = result?.rows.first(where: { row in row.path == path }), let shownStart = row.presentation.calendarStart else { return false }
        let options = view.calendar
        var move = BaseCalendarMoveUnderWay(options: options, start: shownStart, end: row.presentation.calendarEnd, dayOffset: dayOffset)
        if origin == .latestMove, let latest = calendarMoves[path], latest.options == options {
            move = BaseCalendarMoveUnderWay(options: options, start: latest.start, end: latest.end, dayOffset: latest.dayOffset + dayOffset)
        }
        calendarMoves[path] = move
        var movedDates = [(property: startProperty, date: move.start)]
        if let endProperty = options.endDateProperty, let end = move.end { movedDates.append((endProperty, end)) }
        let dates = movedDates, wholeOffset = move.dayOffset
        let isSaved = await setProperties(dates.map(\.property), of: path) { noteText in
            let calendar = BaseCalendarLayout.calendar(weekStartDay: options.weekStartDay)
            return dates.map { property, date in
                var writtenText: String?
                if case .scalar(let text, _)? = Self.writtenNode(of: property, in: noteText) { writtenText = text }
                return BasePropertyWrite(property: property, value: BaseCalendarRescheduling.movedValue(
                    of: date, onNoteWriting: writtenText, byDays: wholeOffset, calendar: calendar))
            }
        }
        // A newer move of the entry took this one in; it looks after the rest.
        guard calendarMoves[path]?.identifier == move.identifier else { return isSaved }
        let startNow = result?.rows.first { row in row.path == path }?.presentation.calendarStart
        // A view reading its rows again shows the move when it is done, and lets go of it then.
        if isSaved, startNow == shownStart { calendarMoves[path]?.isSaved = true } else { calendarMoves[path] = nil }
        return isSaved
    }
}

/// What a calendar move counts its days from.
enum BaseCalendarMoveOrigin {
    /// The day the view shows the entry on, as an entry dragged from there to another day.
    case shownDay
    /// Where the entry's last move brings it, as Move to Next Day chosen twice.
    case latestMove
}

/// A move of a calendar's entry that the shown rows do not have yet.
struct BaseCalendarMoveUnderWay {
    let identifier = UUID()
    /// The view's dates the move writes.
    let options: BaseCalendarOptions
    /// The entry's dates before it moved, and the days from them to where it goes.
    let start: BaseDate
    let end: BaseDate?
    let dayOffset: Int
    /// The note has it; the rows are being read again.
    var isSaved = false
}
