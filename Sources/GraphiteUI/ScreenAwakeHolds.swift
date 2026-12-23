/**
 * File: ScreenAwakeHolds.swift
 * ----------------------------
 * Layer: UI
 * Description: Keeps the iPad's and the iPhone's screen on while at least one presentation shows, and gives the app's
 *              one idle timer setting back as it was once none does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Counts what keeps the screen on. The app has one switch for all its windows, so a window must not turn it back while
/// another still presents, nor turn off what was on before.
@MainActor
final class ScreenAwakeHolds {
    private let isAwake: () -> Bool
    private let setAwake: (Bool) -> Void
    private var holders: Set<ObjectIdentifier> = []
    private var wasAwakeBefore = false

    init(isAwake: @escaping () -> Bool, setAwake: @escaping (Bool) -> Void) {
        self.isAwake = isAwake
        self.setAwake = setAwake
    }

    /// Keeps the screen on for `holder`, or no longer does. Asked again for the same it does nothing. A holder lets go before
    /// it is freed.
    func setHeld(_ isHeld: Bool, by holder: AnyObject) {
        let hadHolders = !holders.isEmpty
        if isHeld { holders.insert(ObjectIdentifier(holder)) } else { holders.remove(ObjectIdentifier(holder)) }
        guard holders.isEmpty == hadHolders else { return }
        if hadHolders {
            setAwake(wasAwakeBefore)
        } else {
            wasAwakeBefore = isAwake()
            setAwake(true)
        }
    }
}

#if os(iOS)
extension ScreenAwakeHolds {
    static let device = ScreenAwakeHolds(isAwake: { UIApplication.shared.isIdleTimerDisabled },
                                         setAwake: { isAwake in UIApplication.shared.isIdleTimerDisabled = isAwake })
}

/// Keeps the screen on while the view it is behind is in a window on screen: nobody touches the screen while a slide is
/// talked about, and it went dark and locked.
struct ScreenAwakeWhileShown: UIViewRepresentable {
    func makeUIView(context: Context) -> ScreenAwakeView { ScreenAwakeView(holds: .device) }
    func updateUIView(_ view: ScreenAwakeView, context: Context) {}
}

/// Holds the screen from inside the window that needs it, so the hold goes with the window however it goes: the
/// presentation ended, the window closed in the app switcher, or its scene in the background, from where it may come back.
final class ScreenAwakeView: UIView {
    private let holds: ScreenAwakeHolds
    private weak var watchedScene: UIScene?

    init(holds: ScreenAwakeHolds) {
        self.holds = holds
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("ScreenAwakeView is created in code.") }

    isolated deinit { holds.setHeld(false, by: self) }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        let scene = window?.windowScene
        watch(scene)
        // A scene still connecting says when it comes to the foreground.
        holds.setHeld(scene.map { scene in [.foregroundActive, .foregroundInactive].contains(scene.activationState) } ?? false, by: self)
    }

    private func watch(_ scene: UIScene?) {
        guard scene !== watchedScene else { return }
        let center = NotificationCenter.default
        let changes: [(name: Notification.Name, action: Selector)] = [
            (UIScene.willEnterForegroundNotification, #selector(sceneShows)),
            (UIScene.didEnterBackgroundNotification, #selector(sceneNoLongerShows)),
            (UIScene.didDisconnectNotification, #selector(sceneNoLongerShows)),
        ]
        for change in changes {
            center.removeObserver(self, name: change.name, object: nil)
            if let scene { center.addObserver(self, selector: change.action, name: change.name, object: scene) }
        }
        watchedScene = scene
    }

    @objc func sceneShows() { holds.setHeld(true, by: self) }
    @objc func sceneNoLongerShows() { holds.setHeld(false, by: self) }
}
#endif
