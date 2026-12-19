/**
 * File: WindowSessions.swift
 * --------------------------
 * Layer: UI
 * Description: The Graphite windows of the iPad, counted for Close Window, and closing one of them without quitting.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

#if canImport(UIKit)
import Observation
import UIKit

/// The Graphite windows the iPad has open, connected or kept in the app switcher, for Close Window: a window is closed
/// from inside Graphite only while another one remains. Swiping away, in the app switcher or a window overview, the
/// window that was in front quits the whole app, whatever other windows it has (HUNT-442, iPadOS's rule); a scene
/// destroyed through `requestSceneSessionDestruction` closes that window alone. One per process (`ProcessServices`).
@MainActor
@Observable
final class WindowSessions {
    /// How many of the app's windows are open, presentations on an external display left out.
    private(set) var count = 0
    /// The windows Close Window asked to destroy: UIKit can still list them while their scenes disconnect.
    @ObservationIgnored private var closingSessionIdentifiers: Set<String> = []
    @ObservationIgnored private let openWindowSessionIdentifiers: @MainActor () -> Set<String>
    /// Recount as scenes connect, disconnect, or come to or leave the front; ended with this value.
    @ObservationIgnored private var sceneChangeTasks: [Task<Void, Never>] = []

    /// - Parameter openWindowSessionIdentifiers: The persistent identifiers of the app's window sessions; the
    ///   application's, outside tests.
    init(openWindowSessionIdentifiers: @escaping @MainActor () -> Set<String> = WindowSessions.applicationWindowSessionIdentifiers) {
        self.openWindowSessionIdentifiers = openWindowSessionIdentifiers
        recount()
        // A window connects, disconnects, or comes to or leaves the front: the system opened or closed one.
        let changes = [UIScene.willConnectNotification, UIScene.didDisconnectNotification, UIScene.didActivateNotification,
                       UIScene.didEnterBackgroundNotification]
        sceneChangeTasks = changes.map { name in
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: name) { self?.recount() }
            }
        }
    }

    isolated deinit {
        for task in sceneChangeTasks { task.cancel() }
    }

    /// Whether a window may be closed from inside Graphite: another window remains to show.
    var offersClosing: Bool { Self.offersClosing(windowCount: count) }

    nonisolated static func offersClosing(windowCount: Int) -> Bool { windowCount > 1 }

    /// Closes the window of `windowScene`, which UIKit does without quitting the app; nothing while it is the last window.
    func close(_ windowScene: UIWindowScene) {
        recount()
        guard offersClosing else { return }
        let session = windowScene.session
        let sessionIdentifier = session.persistentIdentifier
        closingSessionIdentifiers.insert(sessionIdentifier)
        recount()
        let options = UIWindowSceneDestructionRequestOptions()
        options.windowDismissalAnimation = .standard
        UIApplication.shared.requestSceneSessionDestruction(session, options: options) { [weak self] _ in
            // Refused: the window stays and counts again.
            Task { @MainActor [weak self] in
                self?.closingSessionIdentifiers.remove(sessionIdentifier)
                self?.recount()
            }
        }
    }

    func recount() {
        let openIdentifiers = openWindowSessionIdentifiers()
        closingSessionIdentifiers.formIntersection(openIdentifiers)
        let windowCount = openIdentifiers.subtracting(closingSessionIdentifiers).count
        if count != windowCount { count = windowCount }
    }

    /// The application's window sessions: a presentation's scene on an external display is not a window to close.
    static func applicationWindowSessionIdentifiers() -> Set<String> {
        Set(UIApplication.shared.openSessions.filter { session in session.role == .windowApplication }.map(\.persistentIdentifier))
    }
}
#endif
