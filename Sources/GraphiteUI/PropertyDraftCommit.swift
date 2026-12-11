/**
 * File: PropertyDraftCommit.swift
 * -------------------------------
 * Layer: UI
 * Description: What leaving a property value's field does with the text typed in it (the value written, if any, and the
 *              text the field shows afterwards), and the value a date picker writes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import Foundation
import GraphiteCore

/// What leaving a value's field does: the value to write (nil keeps the note's), and the text the field shows then (nil
/// leaves it as typed).
struct PropertyDraftOutcome: Equatable {
    var newValue: PropertyValue?
    var shownText: String?
}

@MainActor
enum PropertyDraftCommit {
    /// The outcome of leaving the field with `draft` typed over `value`. `linkBeforeChanging` is the link a Change Link
    /// started from, kept while the new link is unfinished.
    static func outcome(of draft: String, for value: PropertyValue, linkBeforeChanging: String?) -> PropertyDraftOutcome {
        let trimmedText = draft.trimmingCharacters(in: .whitespaces)
        switch value {
        case .number:
            // An empty field clears the value. Text that is not a finite number is not
            // saved, so the field shows the stored number again rather than unsaved text.
            if trimmedText.isEmpty { return PropertyDraftOutcome(newValue: .empty) }
            guard let number = PropertyNumberText.number(from: trimmedText) else { return PropertyDraftOutcome(shownText: value.displayText) }
            return .number(number) != value ? PropertyDraftOutcome(newValue: .number(number)) : PropertyDraftOutcome(shownText: value.displayText)
        case .text, .empty:
            // A link being changed and left unfinished keeps the link it had.
            let typed = linkBeforeChanging.map { before in PropertyLinkTyping.textAfterChanging(before, draft: draft) } ?? draft
            // A link started (`[[`) and left without a note writes nothing.
            let writtenText = PropertyLinkTyping.writtenText(ofDraft: typed)
            let newValue: PropertyValue = writtenText.isEmpty ? .empty : .text(writtenText)
            return PropertyDraftOutcome(newValue: newValue != value ? newValue : nil, shownText: typed == draft ? nil : typed)
        case .date, .dateTime:
            // Only a date the picker cannot show, such as `2026-02-30`, is edited as text.
            guard trimmedText != value.displayText else { return PropertyDraftOutcome() }
            if trimmedText.isEmpty { return PropertyDraftOutcome(newValue: .empty) }
            if let parsedDate = PropertyDateText.parse(trimmedText) {
                return PropertyDraftOutcome(newValue: parsedDate.hasTime ? .dateTime(trimmedText) : .date(trimmedText))
            }
            return PropertyDraftOutcome(newValue: .text(trimmedText))
        default:
            return PropertyDraftOutcome()
        }
    }

    /// The value a date picker writes when `pickedDate` is picked over the written date `original`: it keeps its written
    /// form (a space or `T`, seconds) and the part of the time the picker does not show.
    static func value(picking pickedDate: Date, over original: PropertyDateText.ParsedDate, includesTime: Bool) -> PropertyValue {
        let committedDate = PropertyDateText.combining(pickedDate: pickedDate, original: original.date, pickerShowsTime: includesTime)
        let committedText = PropertyDateText.text(for: committedDate, pattern: original.pattern)
        return includesTime ? .dateTime(committedText) : .date(committedText)
    }
}
