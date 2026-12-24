/**
 * File: PhoneNoteArrival.swift
 * ----------------------------
 * Layer: UI
 * Description: Fades a control in once the phone's note has come to rest in front of the file list, for controls the
 *              list has at the same place.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit

/// Keeps the content laid out but invisible while the note slides in over the file list, and fades it in once the note is
/// at rest: the list's New Note circle stands where the note's bar has its own, and during the slide two of them stood
/// side by side. The room the bar takes is the same throughout, so the note is laid out once.
struct ShownOnceNoteIsAtRest: ViewModifier {
    /// A launch that has not reached its note yet: the bar began to show over the empty page, went, and came again with
    /// the note.
    let isWaitingForFile: Bool
    @State private var isAtRest = false

    func body(content: Content) -> some View {
        let isShown = isAtRest && !isWaitingForFile
        return content
            .opacity(isShown ? 1 : 0)
            // Gone at once: a column out of sight draws the change only as it comes back, at the start of its slide.
            .animation(isShown ? GraphiteMotion.animation(for: .control) : nil, value: isShown)
            .background { ColumnRestReader(restChanged: { isResting in isAtRest = isResting }) }
    }
}

/// Tells when the column it is in has come to the front, after the push's animation, and when it has gone.
struct ColumnRestReader: UIViewControllerRepresentable {
    let restChanged: (Bool) -> Void

    func makeUIViewController(context: Context) -> ReaderController {
        let controller = ReaderController()
        controller.restChanged = restChanged
        return controller
    }

    func updateUIViewController(_ controller: ReaderController, context: Context) {
        controller.restChanged = restChanged
    }

    final class ReaderController: UIViewController {
        var restChanged: (Bool) -> Void = { _ in }

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
            view.isAccessibilityElement = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            restChanged(true)
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            restChanged(false)
        }
    }
}
#endif
