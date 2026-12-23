/**
 * File: WebFramePageQuestions.swift
 * ---------------------------------
 * Layer: UI
 * Description: What a page in a note's web frame says with `alert()` or asks with `confirm()` and `prompt()`, and on the
 *              Mac the files its upload button asks for: a sheet of the frame's window, an alert on the iPad and the iPhone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
#if canImport(UIKit)
import UIKit

typealias WebFrameWindow = UIWindow
#elseif canImport(AppKit)
import AppKit

typealias WebFrameWindow = NSWindow
#endif

/// What a page says or asks, as the person sees it.
struct WebFramePageQuestion: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case message
        case confirmation
        case text(suggestion: String)
    }

    let kind: Kind
    let message: String
    /// The site that asks, which is not the note's nor always the frame's own; nil for a document without an address.
    let site: String?
    /// Whether the person can keep the page from asking again: from its second question on.
    let offersSilence: Bool

    static let silenceTitle = "Don't let this page ask again"
    /// A longer message would push the buttons off the screen.
    private static let maximumCharacters = 1_000
    private static let maximumLines = 15

    var title: String {
        let name = site.map { site in "The page at \(site)" } ?? "A page in this note"
        return name + (kind == .message ? " says:" : " asks:")
    }

    var shownMessage: String {
        let lines = message.prefix(Self.maximumCharacters).split(separator: "\n", maxSplits: Self.maximumLines, omittingEmptySubsequences: false)
        let shown = lines.prefix(Self.maximumLines).joined(separator: "\n")
        return shown.count < message.count ? shown + "…" : shown
    }
}

/// The person's answer. A question that could not be shown, or that ended with its frame, is answered as if cancelled.
struct WebFramePageAnswer: Equatable, Sendable {
    var isAccepted = false
    var text: String?
    var silencesPage = false

    static let cancelled = WebFramePageAnswer()
}

/// The files a page's upload button asks for.
struct WebFrameFileRequest: Equatable, Sendable {
    let site: String?
    let allowsSeveral: Bool
    let allowsFolders: Bool
}

/// The questions of one frame's page. One is shown at a time, so the frames inside a page cannot pile them up, and from
/// the second on the person can end them until the frame's page is loaded again: no page holds the window. The one shown
/// ends when the frame goes.
@MainActor
final class WebFramePageQuestions {
    /// Shows a question and waits for the answer; ends it when its task is cancelled. A test answers itself.
    var askPerson: @MainActor (WebFramePageQuestion, WebFrameWindow?) async -> WebFramePageAnswer = { question, window in await question.show(over: window) }
    #if os(macOS)
    /// Lets the person choose files, nil for none; ends when its task is cancelled. A test answers itself.
    var chooseFiles: @MainActor (WebFrameFileRequest, WebFrameWindow?) async -> [URL]? = { request, window in await request.show(over: window) }
    private var fileChoice: Task<[URL]?, Never>?
    #endif
    private var shownQuestion: Task<WebFramePageAnswer, Never>?
    private var askedCount = 0
    private var isSilenced = false

    func ask(_ kind: WebFramePageQuestion.Kind, message: String, site: String?, over window: WebFrameWindow?) async -> WebFramePageAnswer {
        guard !isSilenced, shownQuestion == nil else { return .cancelled }
        askedCount += 1
        let question = WebFramePageQuestion(kind: kind, message: message, site: site, offersSilence: askedCount > 1)
        let asking = Task { await askPerson(question, window) }
        shownQuestion = asking
        let answer = await asking.value
        // Another load's question may be shown by now, and this answer is not about its page.
        guard shownQuestion == asking else { return .cancelled }
        shownQuestion = nil
        if answer.silencesPage { isSilenced = true }
        return answer
    }

    #if os(macOS)
    func files(for request: WebFrameFileRequest, over window: WebFrameWindow?) async -> [URL]? {
        guard fileChoice == nil else { return nil }
        let choosing = Task { await chooseFiles(request, window) }
        fileChoice = choosing
        let files = await choosing.value
        guard fileChoice == choosing else { return nil }
        fileChoice = nil
        return files
    }
    #endif

    /// Ends what is shown: the frame's page is gone.
    func end() {
        shownQuestion?.cancel()
        shownQuestion = nil
        #if os(macOS)
        fileChoice?.cancel()
        fileChoice = nil
        #endif
    }

    /// The frame loads its page anew: it may ask again. A page that goes elsewhere or loads itself again does not count.
    func startAnew() {
        end()
        askedCount = 0
        isSilenced = false
    }
}

#if os(macOS)
extension WebFramePageQuestion {
    @MainActor func show(over window: NSWindow?) async -> WebFramePageAnswer {
        guard let window, !Task.isCancelled else { return .cancelled }
        let alert = alert()
        let sheet = alert.window
        let response = await withTaskCancellationHandler {
            await alert.beginSheetModal(for: window)
        } onCancel: {
            Task { @MainActor in window.endSheet(sheet, returnCode: .cancel) }
        }
        return Self.answer(to: alert, response: response)
    }

    @MainActor func alert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = shownMessage
        alert.addButton(withTitle: "OK")
        if kind != .message { alert.addButton(withTitle: "Cancel") }
        if case .text(let suggestion) = kind {
            let field = NSTextField(string: suggestion)
            field.frame = NSRect(x: 0, y: 0, width: 230, height: field.fittingSize.height)
            field.setAccessibilityLabel(shownMessage)
            alert.accessoryView = field
            alert.window.initialFirstResponder = field
        }
        if offersSilence {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = Self.silenceTitle
        }
        return alert
    }

    @MainActor static func answer(to alert: NSAlert, response: NSApplication.ModalResponse) -> WebFramePageAnswer {
        let isAccepted = response == .alertFirstButtonReturn
        return WebFramePageAnswer(isAccepted: isAccepted, text: isAccepted ? (alert.accessoryView as? NSTextField)?.stringValue : nil,
                                  silencesPage: alert.suppressionButton?.state == .on)
    }
}

extension WebFrameFileRequest {
    @MainActor func show(over window: NSWindow?) async -> [URL]? {
        guard let window, !Task.isCancelled else { return nil }
        let panel = panel()
        let response = await withTaskCancellationHandler {
            await panel.beginSheetModal(for: window)
        } onCancel: {
            Task { @MainActor in panel.cancel(nil) }
        }
        return response == .OK ? panel.urls : nil
    }

    @MainActor private func panel() -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = allowsFolders
        panel.allowsMultipleSelection = allowsSeveral
        panel.message = "Choose what to upload to \(site ?? "the page")."
        panel.prompt = "Choose"
        return panel
    }
}
#else
extension WebFramePageQuestion {
    @MainActor func show(over window: UIWindow?) async -> WebFramePageAnswer {
        guard var presenter = window?.rootViewController, !Task.isCancelled else { return .cancelled }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed { presenter = presented }
        let shownAlert = ShownAlert()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let alert = alert(answering: WebFramePageAnswerGivenOnce(continuation))
                shownAlert.alert = alert
                presenter.present(alert, animated: true)
            }
        } onCancel: {
            Task { @MainActor in shownAlert.alert?.presentingViewController?.dismiss(animated: true) }
        }
    }

    /// Holds the alert weakly, for the frame that goes while it is shown.
    @MainActor private final class ShownAlert {
        weak var alert: UIAlertController?
    }

    /// The alert, whose buttons hold the only references to `answer`.
    @MainActor private func alert(answering answer: WebFramePageAnswerGivenOnce) -> UIAlertController {
        let alert = UIAlertController(title: title, message: shownMessage, preferredStyle: .alert)
        if case .text(let suggestion) = kind { alert.addTextField { field in field.text = suggestion } }
        let acceptAction = UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
            answer.give(WebFramePageAnswer(isAccepted: true, text: alert?.textFields?.first?.text))
        }
        alert.addAction(acceptAction)
        if kind != .message { alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in answer.give(.cancelled) }) }
        if offersSilence {
            alert.addAction(UIAlertAction(title: Self.silenceTitle, style: .destructive) { _ in answer.give(WebFramePageAnswer(silencesPage: true)) })
        }
        alert.preferredAction = acceptAction
        return alert
    }
}

/// The answer a page waits for, given once. An alert that never appears, or goes away unanswered, lets go of its buttons
/// and with them of this: the page is then told "Cancel" and does not wait for good.
@MainActor
private final class WebFramePageAnswerGivenOnce {
    private var continuation: CheckedContinuation<WebFramePageAnswer, Never>?

    init(_ continuation: CheckedContinuation<WebFramePageAnswer, Never>) {
        self.continuation = continuation
    }

    func give(_ answer: WebFramePageAnswer) {
        continuation?.resume(returning: answer)
        continuation = nil
    }

    deinit {
        continuation?.resume(returning: .cancelled)
    }
}
#endif
