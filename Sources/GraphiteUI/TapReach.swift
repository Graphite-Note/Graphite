/**
 * File: TapReach.swift
 * --------------------
 * Layer: UI
 * Description: Which touch gets the larger tap areas of `PhoneTapTargets` in a note: every touch on a phone, a finger
 *              on an iPad, never a Pencil or a pointer, which keep the exact target.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import CoreGraphics

/// What touched the screen, as far as the reach of a tap goes.
enum TapInput: Equatable, Sendable {
    case finger
    case pencil
    /// A mouse, a trackpad or any other indirect input.
    case pointer
}

/// Whether a tap reaches past what is drawn. A fingertip is as large on an iPad as on an iPhone, so it gets the same
/// areas (`PhoneTapTargets`); the Apple Pencil and a pointer name a point exactly and keep the exact target, as a tap
/// beside a link must place the cursor there.
enum TapReach {
    /// Whether a tap of `input` reaches the larger areas.
    /// - Parameters:
    ///   - input: What made the tap; nil when no touch is known, as for a tap made by a keyboard or by VoiceOver.
    ///   - isPhone: Whether the device is a phone, where every tap gets the larger areas, as it always has.
    static func usesFingertipAreas(for input: TapInput?, isPhone: Bool) -> Bool {
        isPhone || input == .finger
    }

    /// Whether reading view's task checkboxes take the larger area. SwiftUI's button does not say what touched it, so
    /// every device with a touch screen gets it, a Pencil included; the Mac keeps the exact one.
    static func readingViewUsesFingertipAreas(hasTouchScreen: Bool) -> Bool { hasTouchScreen }
}

#if canImport(UIKit)
import UIKit

extension TapInput {
    init(_ touchType: UITouch.TouchType) {
        switch touchType {
        case .direct: self = .finger
        case .pencil: self = .pencil
        case .indirect, .indirectPointer: self = .pointer
        @unknown default: self = .finger
        }
    }
}

extension TapReach {
    /// Whether this device has a touch screen: every device UIKit runs on, which the Mac's note view does not.
    static let deviceHasTouchScreen = true
}

/// Remembers what touched a note last, so the tap that follows is judged by it. The touch reaches the recognizer's delegate
/// before the recognizer decides to begin (`gestureRecognizer(_:shouldReceive:)`).
@MainActor
final class TapInputTracker {
    private let isPhone: Bool
    private(set) var lastInput: TapInput?

    init(isPhone: Bool) {
        self.isPhone = isPhone
    }

    func record(_ touch: UITouch) {
        record(TapInput(touch.type))
    }

    func record(_ input: TapInput) {
        lastInput = input
    }

    /// Whether the tap being decided reaches the larger areas.
    var usesFingertipAreas: Bool { TapReach.usesFingertipAreas(for: lastInput, isPhone: isPhone) }
}
#else
extension TapReach {
    static let deviceHasTouchScreen = false
}
#endif
