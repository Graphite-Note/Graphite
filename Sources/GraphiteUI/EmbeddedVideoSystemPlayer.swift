/**
 * File: EmbeddedVideoSystemPlayer.swift
 * -------------------------------------
 * Layer: UI
 * Description: The system's player for a video embed that plays, for a video's page of the picture viewer, and the same
 *              video full screen. On the Mac AVKit's player view is sized by its frame inside a plain host view, as
 *              SwiftUI's VideoPlayer bridged it to Auto Layout and a note that changed around a playing video looped
 *              through constraint passes (#359).
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 18/12/2026
 */

import AVFoundation
import AVKit
import SwiftUI

#if os(macOS)
import AppKit

/// AVKit's player view of a playing video embed. SwiftUI's `VideoPlayer` put AVKit's view under SwiftUI's Auto Layout
/// bridge: once a video played, a note that changed around it (a callout unfolded, a row laid out again) made the window
/// ask for another constraint pass after each one, the window spun (the spinning wait cursor) until AppKit gave up with
/// "more Update Constraints in Window passes than there are views in the window", and the debug app quit. Here AVKit's
/// view is a frame-sized subview of a host view that has no constraints of its own and no intrinsic size, so what AVKit
/// does inside its view stays there; the embed's `aspectRatio` gives the host its size.
struct SystemVideoPlayer: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> SystemVideoPlayerHostView {
        SystemVideoPlayerHostView(player: player)
    }

    func updateNSView(_ hostView: SystemVideoPlayerHostView, context: Context) {
        if hostView.playerView.player !== player { hostView.playerView.player = player }
    }

    /// The size offered: the embed decides its shape.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SystemVideoPlayerHostView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 180))
    }
}

/// Holds AVKit's player view at its own size, by frame.
final class SystemVideoPlayerHostView: NSView {
    let playerView = AVPlayerView()

    init(player: AVPlayer) {
        super.init(frame: .zero)
        playerView.player = player
        playerView.controlsStyle = .floating
        playerView.showsFullScreenToggleButton = true
        playerView.translatesAutoresizingMaskIntoConstraints = true
        playerView.autoresizingMask = [.width, .height]
        addSubview(playerView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }

    override func layout() {
        super.layout()
        if playerView.frame != bounds { playerView.frame = bounds }
    }

    /// The event being handled, which says whether a point is hit for a secondary click; tests give their own.
    var currentEvent: () -> NSEvent? = { NSApp.currentEvent }

    /// A secondary click goes past AVKit to the video's menu (its commands, or a Live Preview block's), as it does while
    /// the video plays: over a paused or finished frame AVKit answered with its own menu (Copy Image, Copy Subject), so a
    /// video played once could not be offloaded or kept from its menu. The host has no menu, so the click goes on up the
    /// responder chain. AVKit's own window full screen keeps its menu.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hitView = super.hitTest(point) else { return nil }
        return Self.isSecondaryClick(currentEvent()) ? self : hitView
    }

    static func isSecondaryClick(_ event: NSEvent?) -> Bool {
        guard let event else { return false }
        return event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
    }
}

/// A video full screen in a window of its own, which closes once full screen is left; the embed's player plays on in the
/// note. The playback keeps the window while it shows.
final class VideoFullScreenWindow: NSWindow, NSWindowDelegate {
    private weak var playback: EmbeddedMediaPlayback?

    init(playback: EmbeddedMediaPlayback) {
        let screenFrame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        super.init(contentRect: screenFrame, styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        self.playback = playback
        isReleasedWhenClosed = false
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        title = playback.location.lastPathComponent
        backgroundColor = .black
        collectionBehavior = [.fullScreenPrimary]
        delegate = self
        let playerView = AVPlayerView()
        playerView.player = playback.player
        playerView.controlsStyle = .floating
        playerView.showsFullScreenToggleButton = true
        contentView = playerView
    }

    func windowDidExitFullScreen(_ notification: Notification) { close() }

    /// ⌘W closes the video, as in any window: the menu bar's is Close Tab, which leaves the tab behind the video alone.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // The character typed with ⌘, which is "w" also on a keyboard of another script.
        guard event.type == .keyDown, event.heldModifierKeys == .command, event.characters?.lowercased() == "w" else {
            return super.performKeyEquivalent(with: event)
        }
        close()
        return true
    }

    func windowWillClose(_ notification: Notification) {
        (contentView as? AVPlayerView)?.player = nil
        // Closed with ⌘W it is told again once full screen has been left, when the video may be in another window.
        if playback?.fullScreenWindow === self { playback?.fullScreenWindow = nil }
    }
}

enum VideoFullScreen {
    /// Shows the playback's video full screen, playing.
    @MainActor static func present(_ playback: EmbeddedMediaPlayback) {
        let window = VideoFullScreenWindow(playback: playback)
        playback.fullScreenWindow = window
        window.makeKeyAndOrderFront(nil)
        window.toggleFullScreen(nil)
        playback.play()
    }
}

#else
import UIKit

/// The system's player of a playing video embed, with its own full-screen button.
struct SystemVideoPlayer: View {
    let player: AVPlayer

    var body: some View { VideoPlayer(player: player) }
}

/// The system's player, with its controls, as a view controller of its own, for a page of the picture viewer
/// (`GalleryVideoPage`), which adds it as a child of the viewer's view controller.
enum SystemVideoPlayerController {
    @MainActor static func make(playing player: AVPlayer) -> UIViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.view.backgroundColor = .clear
        return controller
    }
}

enum VideoFullScreen {
    /// Shows the playback's video full screen, playing, over the window the person last touched; Done returns to the note,
    /// where the embed's player plays on.
    @MainActor static func present(_ playback: EmbeddedMediaPlayback) {
        let windows = UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.flatMap(\.windows)
        guard var presenter = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController else { return }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed { presenter = presented }
        let controller = AVPlayerViewController()
        controller.player = playback.player
        // Over the note, not in its place: `.fullScreen` takes the note's views out of the window, and the embed's own
        // system player, leaving it, pauses the player both show.
        controller.modalPresentationStyle = .overFullScreen
        presenter.present(controller, animated: true) { playback.play() }
    }
}
#endif
