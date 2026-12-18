/**
 * File: VideoFullScreenHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Hosted tests of a video shown full screen on the phone and the iPad where the picture viewer is not used
 *              (Docs/Video-embeds-todo.md section 3): the system's player is presented over the note, plays the embed's
 *              own player, and dismissing it returns to the note with the note still on screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

#if os(iOS)
import AVKit
import XCTest
import UIKit
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class VideoFullScreenHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testTheSystemsPlayerIsPresentedOverTheNoteWithTheEmbedsPlayerAndDismissingReturnsToIt() async throws {
        let location = try TemporaryVault.make(prefix: "VideoFullScreen", for: self).root.appendingPathComponent("Clip.mp4")
        let playback = EmbeddedMediaPlayback(location: location)
        let noteController = UIViewController()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let noteWindow = UIWindow(windowScene: scene)
        noteWindow.frame = scene.effectiveGeometry.coordinateSpace.bounds
        noteWindow.rootViewController = noteController
        noteWindow.makeKeyAndVisible()
        window = noteWindow

        VideoFullScreen.present(playback)
        try await waitUntil("the system's player is presented", timeoutSeconds: 10) { noteController.presentedViewController != nil }
        let playerController = try XCTUnwrap(noteController.presentedViewController as? AVPlayerViewController)
        XCTAssertTrue(playerController.player === playback.player, "It shows the embed's own player: the video plays on from where it was")
        XCTAssertEqual(playerController.modalPresentationStyle, .overFullScreen, "Over the note, which stays in the window")
        XCTAssertNotNil(noteController.view.window, "The note's view is still in the window behind the player")

        // A second request while the player shows goes on top of it, not beside it.
        let otherPlayback = EmbeddedMediaPlayback(location: location.deletingLastPathComponent().appendingPathComponent("Other.mp4"))
        VideoFullScreen.present(otherPlayback)
        try await waitUntil("the second video is presented over the first", timeoutSeconds: 10) { playerController.presentedViewController != nil }
        let secondController = try XCTUnwrap(playerController.presentedViewController as? AVPlayerViewController)
        XCTAssertTrue(secondController.player === otherPlayback.player)
        secondController.dismiss(animated: false)
        try await waitUntil("the second player is dismissed") { playerController.presentedViewController == nil }

        playerController.dismiss(animated: false)
        try await waitUntil("closing returns to the note", timeoutSeconds: 10) { noteController.presentedViewController == nil }
        XCTAssertNotNil(noteController.view.window, "The note is on screen again")
        XCTAssertNotNil(playback.player.currentItem, "The embed's player is still there for the note")
    }
}
#endif
