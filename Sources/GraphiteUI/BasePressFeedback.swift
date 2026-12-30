/**
 * File: BasePressFeedback.swift
 * -----------------------------
 * Layer: UI
 * Description: How a base's rows, cards and calendar entries answer a finger or the pointer: a recognizer that only
 *              watches the press, so the tap, the drag, the context menu and the controls inside keep working, and what
 *              a pressed or hovered one looks like.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// What a press does to the look of the thing pressed.
enum BasePressLook {
    /// Dims and sinks a little, as a card or a chip does.
    case card
    /// Dims, as a row as wide as its list does.
    case row
    /// Darkens under a tint laid over it, for a table's row, whose pinned first column would show the cells beneath it
    /// through a dimmed row.
    case tint
}

/// Follows one press from touch-down to the moment it is let go, taken over by a scroll, or held long enough to become a
/// menu or a drag.
@MainActor
final class BasePressTracker {
    /// A touch that starts a scroll shows nothing, as in a scroll view's own controls.
    static let showDelay = Duration.milliseconds(80)
    /// How long a press released before it showed is shown for, so a quick tap is seen.
    static let tapFlashDuration = Duration.milliseconds(100)
    /// A press held this long becomes a menu or a drag, which lifts the thing undimmed.
    static let liftDelay = Duration.milliseconds(400)
    /// How far the finger or pointer may move before the press is a scroll or a drag, in points.
    static let movementLimit: CGFloat = 8

    var setPressed: (Bool) -> Void = { _ in }
    /// Where the press in progress began; nil when none is.
    private var startPoint: CGPoint?
    private var pendingChange: Task<Void, Never>?
    private let clock: any ApplicationClock

    init(clock: any ApplicationClock) {
        self.clock = clock
    }

    static func isStillPress(from start: CGPoint, to point: CGPoint) -> Bool {
        hypot(point.x - start.x, point.y - start.y) <= movementLimit
    }

    func begin(at point: CGPoint) {
        pendingChange?.cancel()
        startPoint = point
        pendingChange = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.showDelay) } catch { return } // Released or cancelled first.
            self?.setPressed(true)
            do { try await clock.sleep(for: Self.liftDelay) } catch { return }
            self?.cancel()
        }
    }

    func move(to point: CGPoint) {
        if let startPoint, !Self.isStillPress(from: startPoint, to: point) { cancel() }
    }

    /// The finger or button came up where it was: the press shows, even one too quick to have shown yet.
    func end() {
        guard startPoint != nil else { return }
        startPoint = nil
        pendingChange?.cancel()
        setPressed(true)
        pendingChange = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.tapFlashDuration) } catch { return } // Pressed again meanwhile.
            self?.setPressed(false)
        }
    }

    /// Something else took the press. Nothing changes when no press is in progress, so a release's flash stays.
    func cancel() {
        guard startPoint != nil else { return }
        startPoint = nil
        pendingChange?.cancel()
        setPressed(false)
    }
}

#if canImport(UIKit)
/// Watches touches and never recognizes, so it takes nothing from any other gesture.
private final class BasePressRecognizer: UIGestureRecognizer {
    /// Lazy, so it is made on the main actor, where the recognizer's events arrive.
    private(set) lazy var tracker = BasePressTracker(clock: LiveApplicationClock())

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        // A second finger is a pinch or a two-finger scroll, not a press.
        guard touches.count == 1, let touch = touches.first else { return finish() }
        tracker.begin(at: touch.location(in: nil))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { tracker.move(to: touch.location(in: nil)) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        tracker.end()
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish() }

    private func finish() {
        tracker.cancel()
        state = .failed
    }

    /// Also how a scroll, a lift or a drag that takes the touch ends the press.
    override func reset() {
        super.reset()
        tracker.cancel()
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

private struct BasePressObserver: UIGestureRecognizerRepresentable {
    let isPressed: Binding<Bool>

    func makeUIGestureRecognizer(context: Context) -> BasePressRecognizer {
        let recognizer = BasePressRecognizer(target: nil, action: nil)
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.tracker.setPressed = { [isPressed] pressed in isPressed.wrappedValue = pressed }
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: BasePressRecognizer, context: Context) {
        recognizer.tracker.setPressed = { [isPressed] pressed in isPressed.wrappedValue = pressed }
    }
}
#else
/// Watches the primary button and never recognizes, so it takes nothing from any other gesture.
private final class BasePressRecognizer: NSGestureRecognizer {
    /// Lazy, so it is made on the main actor, where the recognizer's events arrive.
    private(set) lazy var tracker = BasePressTracker(clock: LiveApplicationClock())

    override func mouseDown(with event: NSEvent) {
        // A Control-click opens the menu rather than presses.
        guard !event.modifierFlags.contains(.control) else { return }
        tracker.begin(at: event.locationInWindow)
    }

    override func mouseDragged(with event: NSEvent) { tracker.move(to: event.locationInWindow) }

    override func mouseUp(with event: NSEvent) {
        tracker.end()
        state = .failed
    }

    override func reset() {
        super.reset()
        tracker.cancel()
    }

    override func canPrevent(_ preventedGestureRecognizer: NSGestureRecognizer) -> Bool { false }
}

private struct BasePressObserver: NSGestureRecognizerRepresentable {
    let isPressed: Binding<Bool>

    func makeNSGestureRecognizer(context: Context) -> BasePressRecognizer {
        let recognizer = BasePressRecognizer(target: nil, action: nil)
        recognizer.delaysPrimaryMouseButtonEvents = false
        recognizer.tracker.setPressed = { [isPressed] pressed in isPressed.wrappedValue = pressed }
        return recognizer
    }

    func updateNSGestureRecognizer(_ recognizer: BasePressRecognizer, context: Context) {
        recognizer.tracker.setPressed = { [isPressed] pressed in isPressed.wrappedValue = pressed }
    }
}
#endif

/// The look of a pressed row or card.
private struct BasePressAppearance<PressShape: Shape>: ViewModifier {
    static var tintOpacity: Double { 0.1 }

    let isPressed: Bool
    let look: BasePressLook
    let shape: PressShape

    func body(content: Content) -> some View {
        content
            .opacity(isPressed && look != .tint ? PressedFeedbackButtonStyle.pressedOpacity : 1)
            .overlay {
                if look == .tint { shape.fill(Color.primary.opacity(isPressed ? Self.tintOpacity : 0)).allowsHitTesting(false) }
            }
            .scaleEffect(isPressed && look == .card && !GraphiteMotion.isReduced ? PressedFeedbackButtonStyle.pressedScale : 1)
            // At once at touch-down; only the release eases back.
            .animation(isPressed ? nil : GraphiteMotion.spring(for: .control), value: isPressed)
    }
}

/// The pointer's answer on a card or row that draws its own background, which a fill behind it would not show through.
private struct BasePointerHover<HoverShape: Shape>: ViewModifier {
    let shape: HoverShape
    #if os(macOS)
    @State private var isPointerOver = false
    #endif

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .overlay {
                if isPointerOver { shape.fill(GraphiteChrome.hoverFill).allowsHitTesting(false) }
            }
            .onHover { isOver in isPointerOver = isOver }
        #else
        content.pointerHoverHighlight(in: shape)
        #endif
    }
}

private struct BaseAnsweringPress<PressShape: Shape>: ViewModifier {
    let look: BasePressLook
    let shape: PressShape
    @State private var isPressed = false
    /// Paper is neither pressed nor pointed at. It never changes while the view is shown.
    @Environment(\.readingIsPrinted) private var isPrinted

    func body(content: Content) -> some View {
        if isPrinted {
            content
        } else if look == .tint {
            // A table's row tints under the pointer already.
            content.modifier(BasePressAppearance(isPressed: isPressed, look: look, shape: shape)).observesPress($isPressed)
        } else {
            content
                .modifier(BasePressAppearance(isPressed: isPressed, look: look, shape: shape))
                .modifier(BasePointerHover(shape: shape))
                .observesPress($isPressed)
        }
    }
}

/// Holds the press of something drawn in several parts, such as a calendar's bar over its days, which looks pressed whole.
struct BasePressedGroup<Content: View>: View {
    @ViewBuilder let content: (Binding<Bool>) -> Content
    @State private var isPressed = false

    var body: some View {
        content($isPressed)
            .modifier(BasePressAppearance(isPressed: isPressed, look: .card, shape: Rectangle()))
    }
}

extension View {
    /// Answers a press and the pointer on a row or card that opens with a tap. The tap stays the view's own.
    func answersPress(_ look: BasePressLook, in shape: some Shape) -> some View {
        modifier(BaseAnsweringPress(look: look, shape: shape))
    }

    /// Reports the press without drawing it.
    func observesPress(_ isPressed: Binding<Bool>) -> some View {
        gesture(BasePressObserver(isPressed: isPressed))
    }
}
