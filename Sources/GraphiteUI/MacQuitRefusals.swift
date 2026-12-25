/**
 * File: MacQuitRefusals.swift
 * ---------------------------
 * Layer: UI
 * Description: What Graphite says when it does not quit: the first time why, and from the second time in a row a question
 *              that names what would be lost and offers quitting all the same.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

#if os(macOS)
import AppKit

/// The refusals to quit in a row. A disk that never answers would otherwise refuse every quit, a logout and a shutdown
/// with it, and leave only Force Quit, which says nothing of what goes.
@MainActor
final class MacQuitRefusals: NSObject {
    private(set) var refusalsInARow = 0
    /// The question is on screen: quitting asked for meanwhile, as by a logout, waits for its answer.
    private(set) var isAsking = false
    /// The person chose Quit Anyway.
    private(set) var quitsAnyway = false

    func quittingWentAhead() { refusalsInARow = 0 }

    /// Graphite stays open for `reason`. Called once the application has been told so: a logout is over then.
    /// - Parameters:
    ///   - window: The window that has what could not be saved.
    ///   - windows: Every window of the process.
    func quittingWasRefused(for reason: QuitBlockingReason, by window: OpenWindow?, among windows: [OpenWindow]) {
        refusalsInARow += 1
        let losses = windows.flatMap { window in window.lossesByQuitting() }
        guard QuitAnywayQuestion.isDue(afterRefusalsInARow: refusalsInARow) else {
            tell(reason.presentedMessage(losing: losses), in: Self.windowToTell(of: window, among: windows))
            return
        }
        let question = QuitAnywayQuestion(reason: reason, losses: losses)
        isAsking = true
        runOutsideOfTasks { [self] in
            let answer = question.alert().runModal()
            isAsking = false
            guard answer == QuitAnywayQuestion.quitAnswer else { return }
            quitsAnyway = true
            NSApplication.shared.terminate(nil)
        }
    }

    /// With no window left to say it in, an alert of its own does.
    private func tell(_ message: String, in window: OpenWindow?) {
        if let window {
            window.bringToFront?()
            window.presentProblem(message)
        } else {
            let parts = MessageAlert.parts(of: message)
            runOutsideOfTasks { _ = Self.alert(title: parts.title, message: parts.detail).runModal() }
        }
    }

    /// The window to say it in: the one concerned, or another that is open when the person has closed it.
    static func windowToTell(of window: OpenWindow?, among windows: [OpenWindow]) -> OpenWindow? {
        if let window, !window.isClosed { return window }
        return windows.first { otherWindow in !otherWindow.isClosed }
    }

    fileprivate static func alert(title: String, message: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        return alert
    }

    private var alertToShow: (() -> Void)?

    /// Runs `show` from the run loop, once quitting has let go of it. An alert run from a task would hold the main queue for
    /// as long as it is up, and no save could end meanwhile.
    private func runOutsideOfTasks(_ show: @escaping () -> Void) {
        alertToShow = show
        perform(#selector(showAlert), with: nil, afterDelay: 0)
    }

    @objc private func showAlert() {
        let show = alertToShow
        alertToShow = nil
        show?()
    }
}

extension QuitAnywayQuestion {
    static let quitAnswer = NSApplication.ModalResponse.alertSecondButtonReturn

    /// Return chooses neither button: one loses work, and the other is Escape's, as in every alert.
    @MainActor func alert() -> NSAlert {
        let alert = MacQuitRefusals.alert(title: title, message: message)
        alert.alertStyle = .critical
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        let quitButton = alert.addButton(withTitle: "Quit Anyway")
        quitButton.hasDestructiveAction = true
        quitButton.keyEquivalent = ""
        return alert
    }
}
#endif
