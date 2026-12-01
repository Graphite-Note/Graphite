/**
 * File: BaseFilterConditionReading.swift
 * --------------------------------------
 * Layer: Core
 * Description: Reads a filter expression back as a condition built from pickers, when it has one of the forms the
 *              pickers write; any other expression stays typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation

extension BaseFilterCondition {
    /// The condition an expression states, or nil when the pickers cannot show it exactly (a formula, `||` inside one
    /// expression, a comparison with another property). Such an expression is kept and edited as text.
    public init?(expressionText: String) {
        guard let expression = try? BaseExpression.parse(expressionText) else { return nil } // Unreadable text stays a typed line.
        guard let condition = Self.condition(in: expression) else { return nil }
        self = condition
    }

    private static func condition(in expression: BaseExpression) -> BaseFilterCondition? {
        switch expression {
        case .unary(.not, let operand):
            guard var condition = positiveCondition(in: operand), let negated = condition.filterOperator.negated else { return nil }
            condition.filterOperator = negated
            return condition
        case .binary(let binaryOperator, let leftOperand, let rightOperand):
            return comparison(binaryOperator, leftOperand, rightOperand)
        case .methodCall:
            return positiveCondition(in: expression)
        case .literal, .identifier, .member, .subscripted, .functionCall, .unary, .listLiteral:
            return nil
        }
    }

    /// A method call the pickers write without `!`: `file.inFolder("A")`, `status.contains("x")`, `due.isEmpty()`.
    private static func positiveCondition(in expression: BaseExpression) -> BaseFilterCondition? {
        guard case .methodCall(let receiver, let methodName, let arguments) = expression else { return nil }
        if case .identifier("file") = receiver {
            guard arguments.count == 1, case .literal(.string(let text)) = arguments[0] else { return nil }
            switch methodName {
            case "inFolder": return BaseFilterCondition(property: .file("folder"), filterOperator: .isInFolder, value: .text(text))
            case "hasTag": return BaseFilterCondition(property: .file("tags"), filterOperator: .hasTag, value: .text(text))
            case "hasProperty": return BaseFilterCondition(property: .note(text), filterOperator: .hasProperty)
            default: return nil
            }
        }
        guard let property = property(named: receiver) else { return nil }
        if methodName == "isEmpty" {
            return arguments.isEmpty ? BaseFilterCondition(property: property, filterOperator: .isEmpty) : nil
        }
        let textOperators: [String: BaseFilterOperator] = ["contains": .contains, "startsWith": .startsWith, "endsWith": .endsWith]
        guard let filterOperator = textOperators[methodName], arguments.count == 1, let value = value(of: arguments[0]), case .text = value else { return nil }
        return BaseFilterCondition(property: property, filterOperator: filterOperator, value: value)
    }

    private static func comparison(_ binaryOperator: BaseBinaryOperator, _ leftOperand: BaseExpression,
                                   _ rightOperand: BaseExpression) -> BaseFilterCondition? {
        guard let property = property(named: leftOperand) else { return nil }
        if case .literal(.boolean(true)) = rightOperand {
            switch binaryOperator {
            case .equal: return BaseFilterCondition(property: property, filterOperator: .isChecked)
            case .notEqual: return BaseFilterCondition(property: property, filterOperator: .isNotChecked)
            case .or, .and, .less, .lessOrEqual, .greater, .greaterOrEqual, .add, .subtract, .multiply, .divide, .remainder: return nil
            }
        }
        guard let value = value(of: rightOperand) else { return nil }
        let filterOperator: BaseFilterOperator
        switch binaryOperator {
        case .equal: filterOperator = .isEqual
        case .notEqual: filterOperator = .isNotEqual
        case .greater: filterOperator = .isGreater
        case .less: filterOperator = .isLess
        case .greaterOrEqual: filterOperator = .isGreaterOrEqual
        case .lessOrEqual: filterOperator = .isLessOrEqual
        case .or, .and, .add, .subtract, .multiply, .divide, .remainder: return nil
        }
        return BaseFilterCondition(property: property, filterOperator: filterOperator, value: value)
    }

    /// The property an expression names: `status`, `note.status`, `note["due date"]`, `file.name`, `formula.total`.
    private static func property(named expression: BaseExpression) -> BasePropertyIdentifier? {
        switch expression {
        case .identifier(let name):
            return ["file", "note", "formula", "this"].contains(name) ? nil : .note(name)
        case .member(.identifier(let group), let name), .subscripted(.identifier(let group), .literal(.string(let name))):
            let groups: [String: (String) -> BasePropertyIdentifier] = ["note": BasePropertyIdentifier.note, "file": BasePropertyIdentifier.file,
                                                                         "formula": BasePropertyIdentifier.formula]
            return groups[group].map { makeProperty in makeProperty(name) }
        case .literal, .member, .subscripted, .functionCall, .methodCall, .unary, .binary, .listLiteral:
            return nil
        }
    }

    /// A literal the pickers write: text, a number, or `date("2026-12-01")`.
    private static func value(of expression: BaseExpression) -> BaseFilterValue? {
        switch expression {
        case .literal(.string(let text)): return .text(text)
        case .literal(.number(let number)): return .number(number)
        case .unary(.negate, .literal(.number(let number))): return .number(-number)
        case .functionCall(let name, let arguments):
            guard name == "date", arguments.count == 1, case .literal(.string(let day)) = arguments[0], BaseFilterDay.isDay(day) else { return nil }
            return .date(day)
        case .literal, .identifier, .member, .subscripted, .methodCall, .unary, .binary, .listLiteral:
            return nil
        }
    }
}

/// The days a date condition compares with, written as `yyyy-MM-dd` in the vault's calendar.
public enum BaseFilterDay {
    /// Whether text is a day as `yyyy-MM-dd`.
    public static func isDay(_ text: String) -> Bool {
        text.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
    }

    /// The day of a date, as a date condition writes it.
    public static func text(for date: Date, calendar: Calendar = BaseDateFormatting.displayCalendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 1970, components.month ?? 1, components.day ?? 1)
    }

    /// The date a day's text names, at the start of that day.
    public static func date(from text: String, calendar: Calendar = BaseDateFormatting.displayCalendar) -> Date? {
        guard isDay(text) else { return nil }
        let parts = text.split(separator: "-").compactMap { part in Int(part) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
