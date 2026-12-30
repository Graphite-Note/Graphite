/**
 * File: BaseRowMotion.swift
 * -------------------------
 * Layer: UI
 * Description: Rows and cards of a base travel to their new places when they are sorted, filtered, edited or moved,
 *              up to a number of rows above which they change at once.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// A group keyed by its grouping value rather than its position, so a group that stays is the same view after the groups
/// before it come or go.
struct BaseGroupIdentity: Hashable {
    let key: BaseCellValue?
    /// Tells apart equal values that are different groups, such as `[[Ann]]` linking two files from two folders.
    let repetition: Int
}

struct BaseIdentifiedGroup: Identifiable {
    let id: BaseGroupIdentity
    let visibleGroup: BaseVisibleGroup
}

enum BaseRowMotion {
    /// Above this many rows the change is drawn at once, which keeps large views fast.
    static let maximumAnimatedRows = 200

    /// Which rows are shown, in which order and group; nil where there are too many to animate.
    static func arrangement(of groups: [BaseVisibleGroup]) -> [[VaultPath]]? {
        guard groups.reduce(0, { count, group in count + group.rows.count }) <= maximumAnimatedRows else { return nil }
        return groups.map { group in group.rows.map(\.path) }
    }

    static func identified(_ groups: [BaseVisibleGroup]) -> [BaseIdentifiedGroup] {
        var repetitions: [BaseCellValue?: Int] = [:]
        return groups.map { visibleGroup in
            let key = visibleGroup.group.key
            let repetition = repetitions[key, default: 0]
            repetitions[key] = repetition + 1
            return BaseIdentifiedGroup(id: BaseGroupIdentity(key: key, repetition: repetition), visibleGroup: visibleGroup)
        }
    }
}

extension View {
    /// Animates a change of `arrangement`; none, too large to animate, is there at once, in either direction from a
    /// small one.
    func animation<Arrangement: Equatable>(_ animation: Animation?, forArrangement arrangement: Arrangement?) -> some View {
        self.animation(arrangement == nil ? nil : animation, value: arrangement)
    }
}
