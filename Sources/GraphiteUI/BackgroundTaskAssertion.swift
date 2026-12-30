/**
 * File: BackgroundTaskAssertion.swift
 * -----------------------------------
 * Layer: UI
 * Description: Keeps the app running in the background while unsaved work, such as a drawing's draft, is written.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import UIKit

/// Keeps the app running in the background until `end()`, or until the system's time runs out.
@MainActor
final class BackgroundTaskAssertion {
    private var identifier = UIBackgroundTaskIdentifier.invalid

    init(name: String) {
        identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
#endif
