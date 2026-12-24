/**
 * File: PageWritingInput.swift
 * ----------------------------
 * Layer: UI
 * Description: What writes on this device's pages: Apple Pencil, a finger, or neither, and whether a PDF opens ready to
 *              write on.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import GraphiteCore
#if canImport(UIKit)
import UIKit
#endif

/// Apart from `SettingsDevice`, which says what device the settings are worded for: iPhone Duo is worded as an iPhone and
/// written on with Apple Pencil (USB-C), on both its displays.
struct PageWritingInput: Equatable {
    /// Whether Apple Pencil writes on this device, so the Pencil's settings are offered.
    let takesApplePencil: Bool
    /// Whether the Pencil can be double-tapped or squeezed. Apple Pencil (USB-C), the only one the Duo takes, cannot.
    let takesPencilGestures: Bool
    /// Whether a finger draws in drawings and on PDFs before Draw with Finger is switched. On a phone it does: with no
    /// Pencil, a finger's stroke drew nothing and scrolled the page instead (second persona review, 2026-12-11). The iPad
    /// leaves the finger to scroll and the Pencil to draw; a choice made in a menu is kept on every device.
    let drawsWithFingerByDefault: Bool

    /// Whether a PDF opens ready to write on: not where a finger draws, so a PDF opened to write on took the first swipe
    /// as a stroke instead of a scroll (reported 2026-12-14). The pencil in the bar starts writing there.
    var opensPDFsWriting: Bool { !drawsWithFingerByDefault }

    /// - Parameters:
    ///   - device: The Mac, an iPad or a phone.
    ///   - isPhoneWithPencil: Whether the phone is an iPhone Duo.
    ///   - drawsOnlyWithPencil: "Only Draw with Apple Pencil" in the system's settings. The Duo follows it, as its Pencil is
    ///     sold apart: a finger draws until the person has a Pencil and says that only it draws.
    init(device: SettingsDevice, isPhoneWithPencil: Bool, drawsOnlyWithPencil: Bool) {
        switch device {
        case .mac:
            (takesApplePencil, takesPencilGestures, drawsWithFingerByDefault) = (false, false, false)
        case .pad:
            (takesApplePencil, takesPencilGestures, drawsWithFingerByDefault) = (true, true, false)
        case .phone:
            (takesApplePencil, takesPencilGestures, drawsWithFingerByDefault) = (isPhoneWithPencil, false, !(isPhoneWithPencil && drawsOnlyWithPencil))
        }
    }

    /// On the main actor, as `UIDevice` and the Pencil's preference are.
    @MainActor static var current: PageWritingInput {
        #if canImport(UIKit)
        PageWritingInput(device: .current, isPhoneWithPencil: isPhoneWithPencil, drawsOnlyWithPencil: UIPencilInteraction.prefersPencilOnlyDrawing)
        #else
        PageWritingInput(device: .current, isPhoneWithPencil: false, drawsOnlyWithPencil: false)
        #endif
    }

    #if canImport(UIKit)
    /// The hardware does not change while the app runs.
    @MainActor private static let isPhoneWithPencil = GuideDevice.current == .iPhoneDuo
    #endif
}
