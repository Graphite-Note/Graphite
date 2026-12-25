/**
 * File: PropertyDraftCommit.swift
 * -------------------------------
 * Layer: UI
 * Description: What leaving a property value's field does with the text typed in it (the value written, if any, and the
 *              text the field shows afterwards), and the value a date picker writes.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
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
    /// started from, kept while the new link is unfinished. `propertyType` is the type the vault gives the property: a
    /// number typed where there was none is a number, not text in quotes.
    static func outcome(of draft: String, for value: PropertyValue, linkBeforeChanging: String?, propertyType: PropertyType? = nil) -> PropertyDraftOutcome {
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
            // Text the field was only opened on stays as it is written: `version: "10"` in quotes does not become a number.
            if case .text(let presentText) = value, writtenText == presentText { return PropertyDraftOutcome(shownText: typed == draft ? nil : typed) }
            let newValue: PropertyValue = writtenText.isEmpty ? .empty : self.value(ofTypedText: writtenText, propertyType: propertyType)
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

    /// Text typed or chosen where no value of another type was, as the number or the checkbox a property of that type
    /// holds; text in any other property, and where it is neither. Digits a number does not keep stay text: a telephone
    /// number (`0791234567`), or more of them than a number holds.
    static func value(ofTypedText text: String, propertyType: PropertyType?) -> PropertyValue {
        let digits = text.trimmingCharacters(in: .whitespaces).drop { character in character == "-" || character == "+" }.prefix(while: \.isNumber)
        let isIdentifier = digits.count > 15 || (digits.count > 1 && digits.first?.wholeNumberValue == 0)
        return switch propertyType {
        case .number where !isIdentifier: PropertyValueKind.converted(.text(text), to: .number) ?? .text(text)
        case .checkbox: PropertyValueKind.converted(.text(text), to: .checkbox) ?? .text(text)
        case .number, .text, .multitext, .date, .datetime, .tags, .aliases, nil: .text(text)
        }
    }

    /// A list with what was typed in its field, or nil when that changes nothing: an item the list has already is not
    /// added again, as in Obsidian. In a list of tags, `fiction, classic` is two tags: a tag holds no comma.
    static func items(_ items: [String], adding typedItem: String, isTagList: Bool) -> [String]? {
        let typedItems = isTagList
            ? typedItem.split(separator: ",").map { tag in tag.trimmingCharacters(in: .whitespaces) }.filter { tag in !tag.isEmpty } : [typedItem]
        /// `#fiction` and `fiction` are one tag.
        func comparableItem(_ item: String) -> Substring { isTagList && item.hasPrefix("#") ? item.dropFirst() : item[...] }
        var updatedItems = items
        for item in typedItems where !item.isEmpty && !updatedItems.contains(where: { listed in comparableItem(listed) == comparableItem(item) }) {
            updatedItems.append(item)
        }
        return updatedItems.count == items.count ? nil : updatedItems
    }

    /// The value a date picker writes when `pickedDate` is picked over the written date `original`: it keeps its written
    /// form (a space or `T`, seconds) and the part of the time the picker does not show. A date written without a time
    /// gets one once a time is picked.
    static func value(picking pickedDate: Date, over original: PropertyDateText.ParsedDate, includesTime: Bool, personalCalendar: Calendar = .current) -> PropertyValue {
        let committedDate = PropertyDateText.combining(pickedDate: pickedDate, original: original.date, pickerShowsTime: includesTime,
                                                       personalCalendar: personalCalendar)
        let picksFirstTime = includesTime && !original.hasTime && committedDate != personalCalendar.startOfDay(for: committedDate)
        let committedText = PropertyDateText.text(for: committedDate, pattern: picksFirstTime ? PropertyDateText.dateTimePattern : original.pattern)
        return includesTime ? .dateTime(committedText) : .date(committedText)
    }
}
