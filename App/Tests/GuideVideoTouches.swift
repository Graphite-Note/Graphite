/**
 * File: GuideVideoTouches.swift
 * -----------------------------
 * Layer: Tests
 * Description: Finger touches put into the app's own queue of screen events, so buttons, menus, lists and PencilKit answer
 *              them as they answer a hand, each shown by a dot for the Guide's videos.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if os(iOS)
import UIKit
import Darwin

/// One finger for the Guide's videos. `SynthesizedTouches` makes `UITouch` objects itself, which gesture recognizers
/// answer but SwiftUI's buttons and menus do not. Here the finger is an IOKit event put into the app's queue
/// (`_enqueueHIDEvent:`), as WebKit's own test runner does it: UIKit makes the touch from it, with everything a touch of
/// the screen has. The private calls are the test bundle's only, never the app's.
@MainActor
final class GuideVideoTouches {
    /// Why touches cannot be made, or nil when they can.
    static let unavailableReason: String? = ScreenEvents.shared == nil ? "The system's screen event functions were not found" : nil

    /// How often a moving finger is reported, in seconds, as a 60 Hz screen does.
    private static let reportSeconds = 1.0 / 60
    /// How long the dot shows where the finger will land before it does, so the eye gets there first.
    private static let approachSeconds = 0.45

    private let scene: UIWindowScene
    private let dot: GuideVideoTouchDot
    /// The windows a finger can land in, back to front in each level.
    private let windows: @MainActor () -> [UIWindow]
    /// The panel shown in the keyboard's place, such as the iPhone's Format panel.
    private let keyboardPanel: @MainActor () -> UIView?

    /// Told where a finger lands, when it does.
    var onLanding: (@MainActor (CGPoint) -> Void)?

    init(scene: UIWindowScene, windows: @escaping @MainActor () -> [UIWindow], keyboardPanel: @escaping @MainActor () -> UIView?) {
        self.scene = scene
        self.windows = windows
        self.keyboardPanel = keyboardPanel
        dot = GuideVideoTouchDot(scene: scene)
    }

    func tap(at point: CGPoint) async throws { try await press(at: point, seconds: 0.1) }

    func doubleTap(at point: CGPoint) async throws {
        try await approach(point)
        for _ in 0..<2 {
            let finger = try begin(at: point)
            try await wait(seconds: 0.07)
            end(finger, at: point)
            try await wait(seconds: 0.09)
        }
    }

    /// A finger held at `point` for `seconds`: a tap when short, a touch and hold when long.
    func press(at point: CGPoint, seconds: Double) async throws {
        try await approach(point)
        let finger = try begin(at: point)
        try await wait(seconds: seconds)
        end(finger, at: point)
    }

    /// A finger from the first of `points` through the others in `seconds`, held still for `holdBeforeSeconds` first and
    /// `holdAfterSeconds` last. A finger that starts and ends slowly looks like a hand's.
    func drag(through points: [CGPoint], seconds: Double, holdBeforeSeconds: Double = 0.1, holdAfterSeconds: Double = 0.15,
              movesEvenly: Bool = false) async throws {
        guard let first = points.first, let last = points.last else { return }
        try await approach(first)
        let finger = try begin(at: first)
        try await wait(seconds: holdBeforeSeconds)
        let start = ContinuousClock.now
        var fraction = 0.0
        while fraction < 1 {
            try await wait(seconds: Self.reportSeconds)
            let elapsed = (ContinuousClock.now - start) / .seconds(1)
            fraction = min(elapsed / max(seconds, Self.reportSeconds), 1)
            move(finger, to: Self.point(along: points, fraction: movesEvenly ? fraction : fraction * fraction * (3 - 2 * fraction)))
        }
        try await wait(seconds: holdAfterSeconds)
        end(finger, at: last)
    }

    /// The point `fraction` of the way along the line through `points`, by its length.
    static func point(along points: [CGPoint], fraction: Double) -> CGPoint {
        guard let first = points.first, let last = points.last else { return .zero }
        let segments = zip(points, points.dropFirst()).map { start, end in (start: start, end: end, length: hypot(end.x - start.x, end.y - start.y)) }
        var remaining = segments.reduce(0) { total, segment in total + segment.length } * fraction
        for segment in segments {
            if remaining <= segment.length, segment.length > 0 {
                let part = remaining / segment.length
                return CGPoint(x: segment.start.x + (segment.end.x - segment.start.x) * part, y: segment.start.y + (segment.end.y - segment.start.y) * part)
            }
            remaining -= segment.length
        }
        return segments.isEmpty ? first : last
    }

    // MARK: The finger

    private struct Finger {
        let window: UIWindow
        /// The key pressed, in a panel shown in the keyboard's place: the screen's events do not reach the window the system
        /// gives such a panel, so the key's action is sent when the finger lifts.
        let panelKey: UIControl?
    }

    private func approach(_ point: CGPoint) async throws {
        dot.approach(point, over: panelKey(at: point)?.window)
        try await wait(seconds: Self.approachSeconds)
    }

    private func begin(at point: CGPoint) throws -> Finger {
        guard let window = window(at: point) else { throw GuideVideoError.nothingAtPoint(point) }
        dot.press(at: point)
        onLanding?(point)
        let finger = Finger(window: window, panelKey: panelKey(at: point))
        finger.panelKey?.isHighlighted = true
        if finger.panelKey == nil { send(.lands, at: point, to: window) }
        return finger
    }

    private func move(_ finger: Finger, to point: CGPoint) {
        dot.move(to: point)
        if finger.panelKey == nil { send(.moves, at: point, to: finger.window) }
    }

    private func end(_ finger: Finger, at point: CGPoint) {
        dot.lift()
        guard let panelKey = finger.panelKey else { return send(.lifts, at: point, to: finger.window) }
        panelKey.isHighlighted = false
        panelKey.sendActions(for: .primaryActionTriggered)
    }

    private func panelKey(at point: CGPoint) -> UIControl? {
        keyboardPanel().flatMap { panel in shownControls(in: panel).first { control in control.accessibilityFrame.contains(point) } }
    }

    private func shownControls(in view: UIView) -> [UIControl] {
        guard !view.isHidden, view.window != nil else { return [] }
        if let control = view as? UIControl { return control.isEnabled ? [control] : [] }
        return view.subviews.flatMap(shownControls)
    }

    /// The frontmost window that takes a touch at `point`: a menu, a sheet or the keyboard's window before the app's own.
    private func window(at point: CGPoint) -> UIWindow? {
        windows().enumerated().filter { _, window in window !== dot.window }
            .sorted { first, second in (first.element.windowLevel.rawValue, first.offset) > (second.element.windowLevel.rawValue, second.offset) }
            .first { _, window in window.hitTest(window.convert(point, from: scene.effectiveGeometry.coordinateSpace), with: nil) != nil }?.element
    }

    private func send(_ phase: ScreenEvents.Phase, at point: CGPoint, to window: UIWindow) {
        ScreenEvents.shared?.send(phase, at: window.convert(point, from: scene.effectiveGeometry.coordinateSpace), to: window)
    }

    private func wait(seconds: Double) async throws { try await expectThroughout(seconds: seconds) }
}

/// The dot that shows a finger in a video: a pale ring where it is about to land, a full dot while it is down, gone when
/// it lifts. It has a window of its own over everything, which takes no touch.
@MainActor
private final class GuideVideoTouchDot {
    let window: UIWindow
    /// Over the keyboard's own window too, whose level is 10,000,000.
    private static let level: CGFloat = 10_000_100
    private let circle = UIView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))

    init(scene: UIWindowScene) {
        window = UIWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level(rawValue: Self.level)
        window.isUserInteractionEnabled = false
        window.backgroundColor = .clear
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        circle.layer.cornerRadius = circle.bounds.width / 2
        circle.backgroundColor = UIColor(red: 0.16, green: 0.4, blue: 0.95, alpha: 0.42)
        circle.layer.borderColor = UIColor.white.withAlphaComponent(0.95).cgColor
        circle.layer.borderWidth = 2.5
        circle.layer.shadowOpacity = 0.35
        circle.layer.shadowRadius = 4
        circle.layer.shadowOffset = .zero
        circle.alpha = 0
        window.addSubview(circle)
        window.isHidden = false
    }

    /// `panelWindow` is the window of a panel in the keyboard's place, which the system draws over this dot's own.
    func approach(_ point: CGPoint, over panelWindow: UIWindow?) {
        (panelWindow ?? window).addSubview(circle)
        let wasShown = circle.alpha > 0.01
        if !wasShown {
            circle.center = point
            circle.transform = CGAffineTransform(scaleX: 1.7, y: 1.7)
        }
        UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) { [circle] in
            circle.center = point
            circle.alpha = 0.6
            circle.transform = CGAffineTransform(scaleX: 1.25, y: 1.25)
        }
    }

    func press(at point: CGPoint) {
        circle.center = point
        UIView.animate(withDuration: 0.08, delay: 0, options: [.beginFromCurrentState]) { [circle] in
            circle.alpha = 1
            circle.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        }
    }

    func move(to point: CGPoint) { circle.center = point }

    func lift() {
        UIView.animate(withDuration: 0.35, delay: 0.12, options: [.beginFromCurrentState, .curveEaseOut]) { [circle] in
            circle.alpha = 0
            circle.transform = CGAffineTransform(scaleX: 1.5, y: 1.5)
        }
    }
}

/// The IOKit and BackBoardServices functions that make a screen's event and address it to a window.
private final class ScreenEvents: @unchecked Sendable {
    enum Phase { case lands, moves, lifts }

    // The functions are looked up once and only read afterwards.
    static let shared = ScreenEvents()

    private typealias CreateDigitizerEvent = @convention(c) (CFAllocator?, UInt64, UInt32, UInt32, UInt32, UInt32, UInt32,
                                                             Double, Double, Double, Double, Double, Bool, Bool, UInt32) -> Unmanaged<CFTypeRef>?
    private typealias CreateFingerEvent = @convention(c) (CFAllocator?, UInt64, UInt32, UInt32, UInt32, Double, Double, Double, Double, Double,
                                                          Bool, Bool, UInt32) -> Unmanaged<CFTypeRef>?
    private typealias AppendEvent = @convention(c) (CFTypeRef, CFTypeRef, UInt32) -> Void
    private typealias SetIntegerValue = @convention(c) (CFTypeRef, UInt32, Int) -> Void
    private typealias SetSender = @convention(c) (CFTypeRef, UInt64) -> Void
    private typealias SetDigitizerInformation = @convention(c) (CFTypeRef, UInt32, Bool, Bool, CFString?, Double, Float) -> Void

    private let createDigitizerEvent: CreateDigitizerEvent
    private let createFingerEvent: CreateFingerEvent
    private let appendEvent: AppendEvent
    private let setIntegerValue: SetIntegerValue
    private let setSender: SetSender
    private let setDigitizerInformation: SetDigitizerInformation

    private static let handTransducer: UInt32 = 3
    private static let rangeMask: UInt32 = 0b001
    private static let touchMask: UInt32 = 0b010
    private static let positionMask: UInt32 = 0b100
    /// The digitizer's "is display integrated" field: event type 11, field 25.
    private static let displayIntegratedField: UInt32 = (11 << 16) | 25
    /// Any number that is no real screen's.
    private static let sender: UInt64 = 0x0000_4752_4150_4849

    private init?() {
        _ = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
        _ = dlopen("/System/Library/PrivateFrameworks/BackBoardServices.framework/BackBoardServices", RTLD_NOW)
        let handle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let createDigitizer = dlsym(handle, "IOHIDEventCreateDigitizerEvent"), let createFinger = dlsym(handle, "IOHIDEventCreateDigitizerFingerEvent"),
              let append = dlsym(handle, "IOHIDEventAppendEvent"), let setInteger = dlsym(handle, "IOHIDEventSetIntegerValue"),
              let setSenderFunction = dlsym(handle, "IOHIDEventSetSenderID"), let setInformation = dlsym(handle, "BKSHIDEventSetDigitizerInfo") else { return nil }
        createDigitizerEvent = unsafeBitCast(createDigitizer, to: CreateDigitizerEvent.self)
        createFingerEvent = unsafeBitCast(createFinger, to: CreateFingerEvent.self)
        appendEvent = unsafeBitCast(append, to: AppendEvent.self)
        setIntegerValue = unsafeBitCast(setInteger, to: SetIntegerValue.self)
        setSender = unsafeBitCast(setSenderFunction, to: SetSender.self)
        setDigitizerInformation = unsafeBitCast(setInformation, to: SetDigitizerInformation.self)
    }

    /// One finger's event at `point` of `window`, put into the app's queue as the screen's events are.
    @MainActor
    func send(_ phase: Phase, at point: CGPoint, to window: UIWindow) {
        let isDown = phase != .lifts
        let mask = phase == .moves ? Self.positionMask : Self.rangeMask | Self.touchMask
        let time = mach_absolute_time()
        guard let hand = createDigitizerEvent(kCFAllocatorDefault, time, Self.handTransducer, 0, 0, mask, 0, 0, 0, 0, 0, 0, isDown, isDown, 0)?.takeRetainedValue(),
              let finger = createFingerEvent(kCFAllocatorDefault, time, 1, 2, mask, Double(point.x), Double(point.y), 0, isDown ? 0.3 : 0, 0,
                                             isDown, isDown, 0)?.takeRetainedValue() else { return }
        setIntegerValue(hand, Self.displayIntegratedField, 1)
        setIntegerValue(finger, Self.displayIntegratedField, 1)
        appendEvent(hand, finger, 0)
        setSender(hand, Self.sender)
        guard let contextIdentifier = Self.contextIdentifier(of: window) else { return }
        setDigitizerInformation(hand, contextIdentifier, false, false, nil, 0, 0)
        UIApplication.shared.perform(NSSelectorFromString("_enqueueHIDEvent:"), with: hand as AnyObject)
    }

    /// The render server's number for the window, by which an event names the window it is for.
    @MainActor
    private static func contextIdentifier(of window: UIWindow) -> UInt32? {
        let selector = NSSelectorFromString("_contextId")
        guard window.responds(to: selector) else { return nil }
        typealias Function = @convention(c) (NSObject, Selector) -> UInt32
        return unsafeBitCast(window.method(for: selector), to: Function.self)(window, selector)
    }
}
#endif
