/**
 * File: BaseControls.swift
 * -----------------------------
 * Layer: UI
 * Description: The state of a base's bar on every device: which piece of it is open, the properties chosen lately,
 *              and the edits waiting their turn, saved one after another so each reads what the previous one saved.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI
import GraphiteCore

/// Whether a base shows the phone's bar: its pieces in small sheets that save at once, and cells edited where they are.
/// The iPad and the Mac show the same pieces in popovers under their buttons, beside their view editor.
enum BasePhoneLayout {
    static func applies(isPhone: Bool, horizontalSizeClass: UserInterfaceSizeClass?) -> Bool {
        isPhone && horizontalSizeClass == .compact
    }
}

/// The pieces of the base bar, and the sheets the bar opens.
enum BaseControlSheet: String, Identifiable {
    case filter, sort, group, columns, viewSettings, text
    var id: String { rawValue }

    /// Filter, Sort, Group and Columns: a button of the bar each, which the iPad and the Mac open in a popover.
    var isPieceOfTheBar: Bool {
        switch self {
        case .filter, .sort, .group, .columns: true
        case .viewSettings, .text: false
        }
    }
}

/// The bar of one shown base. Edits run in order: a base edit reads the file, saves and reloads, and an
/// edit started before the previous one reloaded would find the file changed under it and be refused.
@MainActor @Observable
final class BaseControls {
    static let maximumRecentPropertyCount = 6

    var openSheet: BaseControlSheet?
    /// Set when "Every File" was chosen for a new base: the base then shows its files without asking again.
    var isStarterDismissed = false
    /// The properties chosen lately in a picker, newest first.
    private(set) var recentProperties: [BasePropertyIdentifier] = []
    @ObservationIgnored private var pendingEdit: Task<Void, Never>?
    /// Changes after each edit that saved, for the haptic of a committed change.
    private(set) var committedEditCount = 0

    func noteChosen(_ property: BasePropertyIdentifier) {
        recentProperties.removeAll { recent in recent == property }
        recentProperties.insert(property, at: 0)
        if recentProperties.count > Self.maximumRecentPropertyCount { recentProperties.removeLast() }
    }

    /// Runs `edit` after the edits already waiting. `edit` reads the model when its turn comes, not when it was asked.
    func perform(_ edit: @escaping @MainActor () async -> Bool) {
        let previousEdit = pendingEdit
        pendingEdit = Task { @MainActor in
            await previousEdit?.value
            if await edit() { committedEditCount += 1 }
        }
    }

    /// Waits for every edit asked for so far.
    func finishPendingEdits() async {
        await pendingEdit?.value
    }
}
