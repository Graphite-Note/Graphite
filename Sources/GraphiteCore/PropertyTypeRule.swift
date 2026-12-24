/**
 * File: PropertyTypeRule.swift
 * ----------------------------
 * Layer: Core
 * Description: Which written values fit a property of a type, as Obsidian decides it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// Which written values Obsidian accepts for a property of a type (`validate` of its property types, 1.15.1). It shows any other
/// value with a warning and leaves it as written.
enum PropertyTypeRule {
    static func accepts(_ node: BaseFrontmatterNode, as type: PropertyType) -> Bool {
        switch node {
        case .mapping: return false
        case .sequence(let items): return holdsList(type) && items.allSatisfy { item in isText(item) || isNull(item) }
        case .scalar(let text, _):
            if isNull(node) { return true }
            switch type {
            case .text, .multitext, .tags, .aliases: return isText(node)
            case .number: if case .number = plainValue(of: node) { return true } else { return false }
            case .checkbox: if case .checkbox = plainValue(of: node) { return true } else { return false }
            case .date: return readsAsDate(text, maximumPartCount: 3)
            case .datetime: return readsAsDate(text, maximumPartCount: 6)
            }
        }
    }

    private static func holdsList(_ type: PropertyType) -> Bool {
        switch type {
        case .multitext, .tags, .aliases: true
        case .text, .number, .checkbox, .date, .datetime: false
        }
    }

    private static func plainValue(of node: BaseFrontmatterNode) -> PropertyValue? {
        guard case .scalar(let text, let isPlain) = node else { return nil }
        return NoteProperties.value(ofScalarText: text, isPlain: isPlain, declaredType: nil)
    }

    private static func isNull(_ node: BaseFrontmatterNode) -> Bool { plainValue(of: node) == .empty }

    /// A date is text to Obsidian's YAML reader too.
    private static func isText(_ node: BaseFrontmatterNode) -> Bool {
        switch plainValue(of: node) {
        case .text, .date, .dateTime: true
        case .empty, .list, .checkbox, .number, .unsupported, nil: false
        }
    }

    /// Obsidian reads dates leniently: the numbers of the text in turn are the year, month, day, hour, minute and second, whatever
    /// is written between them, and those missing at the end do not matter.
    private static func readsAsDate(_ text: String, maximumPartCount: Int) -> Bool {
        let digitCounts = [4, 2, 2, 2, 2, 2]
        func isDigit(_ character: Character) -> Bool { ("0"..."9").contains(character) }
        var numbers: [Int] = []
        var remainder = Substring(text)
        while numbers.count < maximumPartCount {
            remainder = remainder.drop { character in !isDigit(character) }
            let digits = remainder.prefix(digitCounts[numbers.count]).prefix(while: isDigit)
            guard let number = Int(digits) else { break }
            numbers.append(number)
            remainder = remainder.dropFirst(digits.count)
        }
        guard let year = numbers.first else { return false }
        if numbers.count > 1, !(1...12).contains(numbers[1]) { return false }
        if numbers.count > 2, !(1...dayCount(ofMonth: numbers[1], year: year)).contains(numbers[2]) { return false }
        return zip(numbers.dropFirst(3), [23, 59, 59]).allSatisfy { number, maximum in number <= maximum }
    }

    private static func dayCount(ofMonth month: Int, year: Int) -> Int {
        switch month {
        case 2: year.isMultiple(of: 4) && (!year.isMultiple(of: 100) || year.isMultiple(of: 400)) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }
}
