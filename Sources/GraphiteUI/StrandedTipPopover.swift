/**
 * File: StrandedTipPopover.swift
 * ------------------------------
 * Layer: UI
 * Description: Closes a getting-started popover whose control has left the screen. TipKit leaves it open there, and an open
 *              popover takes every touch of the window, so the app looked frozen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

#if canImport(UIKit)
import TipKit
import UIKit

/// A tip's popover that points at a view no longer in a window. The note's view buttons leave the window's bar as soon as
/// a PDF or a canvas is in front, such as by a tap on the PDF's pen on the other side of a split. SwiftUI closes its own
/// popovers then, but TipKit's stayed, and neither its buttons nor a tap beside it closed it (2026-12-24).
@MainActor
enum StrandedTipPopover {
    /// How often, and for how long, a control that disappeared is looked for: SwiftUI takes its view out of the window a
    /// moment after it says so.
    private static let checkInterval: Duration = .milliseconds(100)
    private static let checkCount = 20

    /// Closes the popover of a control that disappeared, once the control's view is out of its window.
    static func closeAfterItsControlLeft(clock: any ApplicationClock = LiveApplicationClock()) async {
        for _ in 0..<checkCount {
            if close() { return }
            do { try await clock.sleep(for: checkInterval) } catch { return }
        }
    }

    /// Closes every stranded tip popover on screen.
    /// - Returns: Whether there was one.
    @discardableResult static func close() -> Bool {
        let windows = UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.flatMap(\.windows)
        let strandedPopovers = windows.flatMap(tipPopovers(in:)).filter(isStranded)
        for popover in strandedPopovers { popover.dismiss(animated: false) }
        return !strandedPopovers.isEmpty
    }

    private static func tipPopovers(in window: UIWindow) -> [TipUIPopoverViewController] {
        let presentedControllers = sequence(first: window.rootViewController) { controller in controller?.presentedViewController }
        return presentedControllers.compactMap { controller in controller as? TipUIPopoverViewController }
    }

    private static func isStranded(_ popover: TipUIPopoverViewController) -> Bool {
        guard !popover.isBeingDismissed, let presentation = popover.popoverPresentationController else { return false }
        if let sourceItem = presentation.sourceItem as? UIView { return sourceItem.window == nil }
        return presentation.sourceItem == nil && presentation.sourceView?.window == nil
    }
}
#endif

extension View {
    /// Closes the tip popover pointing at this control when the control leaves the screen (`StrandedTipPopover`).
    func closesItsTipWhenItLeaves() -> some View {
        #if canImport(UIKit)
        onDisappear { Task { await StrandedTipPopover.closeAfterItsControlLeft() } }
        #else
        self
        #endif
    }
}
