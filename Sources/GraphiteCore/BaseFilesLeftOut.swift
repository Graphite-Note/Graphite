/**
 * File: BaseFilesLeftOut.swift
 * ----------------------------
 * Layer: Core
 * Description: The files a base's filters left out, and what must stay the same for them to be left out again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// What a base's filters decide by, besides the file in question.
public struct BaseFilterConditions: Equatable, Sendable {
    private let filters: [BaseFilter]
    private let formulas: [BaseFormula]
    private let declaredTypes: [String: PropertyType]
    private let startOfDay: Date
    private let timeZone: TimeZone
    /// The note `this` names; nil when the filters did not read it.
    private var thisRecord: BaseFileRecord?

    /// The conditions a run of this view works under.
    public init(filters: [BaseFilter], engine: BaseQueryEngine) {
        self.filters = filters
        formulas = engine.definition.formulas
        declaredTypes = engine.environment.declaredTypes
        startOfDay = engine.environment.calendar.startOfDay(for: engine.environment.now)
        timeZone = engine.environment.calendar.timeZone
        thisRecord = engine.thisRecord
    }

    func withoutThisNote() -> BaseFilterConditions {
        var conditions = self
        conditions.thisRecord = nil
        return conditions
    }

    /// The conditions under which what was decided under these and under `others` both holds: theirs, with the note `this`
    /// names when either read it; nil when they are of two different runs.
    public func joined(with others: BaseFilterConditions) -> BaseFilterConditions? {
        guard withoutThisNote() == others.withoutThisNote(),
              thisRecord == nil || others.thisRecord == nil || thisRecord == others.thisRecord else { return nil }
        return thisRecord == nil ? others : self
    }

    /// Whether what was decided under these conditions holds in a run under `others`.
    public func stillHold(under others: BaseFilterConditions) -> Bool {
        self == (thisRecord == nil ? others.withoutThisNote() : others)
    }
}

/// Files whose own properties, tags, links and path made a base's filters leave them out.
/// While a file and the conditions stay as they were, no later run needs its record.
public struct BaseFilesLeftOut: Sendable {
    public let paths: [VaultPath]
    public let conditions: BaseFilterConditions

    /// - Returns: nil when the filters read other files or the time of day, which change without the file.
    init?(paths: [VaultPath], filters: [BaseFilter], engine: BaseQueryEngine, outsideReads: BaseOutsideReads) {
        guard outsideReads.isDisjoint(with: [.otherFiles, .clock]) else { return nil }
        self.paths = paths
        let conditions = BaseFilterConditions(filters: filters, engine: engine)
        self.conditions = outsideReads.contains(.thisNote) ? conditions : conditions.withoutThisNote()
    }
}
