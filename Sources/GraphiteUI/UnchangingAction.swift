/**
 * File: UnchangingAction.swift
 * ---------------------------
 * Layer: UI
 * Description: An action handed to a view that does not make the view update.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

/// An action a view is handed that does the same in every update of its window. SwiftUI compares what a view is made with to
/// see whether the view must update, and two closures never compare equal, so any two values of this do. The
/// view may keep the action of an earlier update, so an action reads what it acts on (the file in front, the tabs) from its
/// model or from `@State` when it runs. A plain value it captured, or one of the environment, is handed to the view as well.
@propertyWrapper
struct UnchangingAction<Action>: Equatable {
    let wrappedValue: Action
    static func == (leftAction: UnchangingAction, rightAction: UnchangingAction) -> Bool { true }
}
