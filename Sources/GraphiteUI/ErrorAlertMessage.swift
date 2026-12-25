/**
 * File: ErrorAlertMessage.swift
 * -----------------------------
 * Layer: UI
 * Description: The message an alert shows for an error, and none for a task that was only cancelled (HUNT-332).
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

extension Error {
    /// True for an error that only says the work was stopped: a cancelled task, a cancelled download, a
    /// choice the person cancelled. Nothing went wrong, so nothing is shown for it.
    var isCancellation: Bool {
        if self is CancellationError { return true }
        if let urlError = self as? URLError, urlError.code == .cancelled { return true }
        if let cocoaError = self as? CocoaError, cocoaError.code == .userCancelled { return true }
        return false
    }

    /// The words an alert shows for the error. One of the index's database shows a code and a statement of SQL otherwise.
    var messageForPerson: String { (self as? any DiskRefusalTelling)?.messageOfDiskRefusal ?? localizedDescription }

    /// The words an alert shows for the error, without their full stop, to stand in brackets inside a longer sentence.
    var reasonInsideASentence: String {
        var message: String?
        message.report(self)
        guard let message else { return "the work was stopped" }
        return message.hasSuffix(".") ? String(message.dropLast()) : message
    }
}

extension Optional where Wrapped == String {
    /// Shows `error`'s description in the alert this message drives, unless the error is a
    /// cancellation, which leaves the message as it was. A view's task, a save or a load stopped
    /// because a tab was hidden or replaced showed "The operation couldn't be completed.
    /// (Swift.CancellationError error 1.)" (HUNT-332).
    mutating func report(_ error: any Error) {
        guard !error.isCancellation else { return }
        self = error.messageForPerson
    }
}

/// The message left by a look at an open document's file that failed, as while the file is deleted. Once the file is found
/// again as the document has it (Undo, a branch switched back), nothing else would take the message away: there is
/// nothing to read again and nothing to save. A save that failed leaves one the same way: once what was typed is undone,
/// no save follows that would take it away.
struct FailedFileCheck {
    private var message: String?

    mutating func report(_ error: any Error, in shownMessage: inout String?) {
        guard !error.isCancellation else { return }
        shownMessage.report(error)
        message = shownMessage
    }

    /// A document that words its own message for a failure has shown it.
    mutating func reported(_ shownMessage: String?) { message = shownMessage }

    /// The file was found as the document has it, or the document holds what the file does.
    /// - Returns: Whether `shownMessage` is the check's and goes; one about anything else stays. The caller takes it away:
    ///   handed over to be changed, it would count as changed at every check and draw the document's view again.
    mutating func end(whileShowing shownMessage: String?) -> Bool {
        defer { message = nil }
        return message != nil && shownMessage == message
    }
}
