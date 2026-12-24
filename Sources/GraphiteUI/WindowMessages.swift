/**
 * File: WindowMessages.swift
 * --------------------------
 * Layer: UI
 * Description: The messages a window's alert shows one after another: one that comes while another is shown waits until
 *              that one is dismissed.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

/// What a window has to tell the person, the message shown first.
struct WindowMessages: Equatable {
    private struct Message: Equatable {
        let text: String
        /// Whether it says where something the person wrote is, or that it is lost: they are told in the next vault too, and
        /// it is named however many there are.
        let tellsOfWrittenWork: Bool
    }

    /// The messages one alert names; a big selection can fail for many more.
    private static let maximumJoinedMessages = 10

    /// What each alert says: one message, or several joined.
    private var alerts: [[Message]] = []

    /// The message the alert shows.
    var shown: String? { alerts.first.map(Self.text) }

    /// All of them in one text; nil when there is none.
    var joined: String? { alerts.isEmpty ? nil : Self.text(of: Self.writtenWorkFirst(alerts.flatMap(\.self))) }

    /// Shows a message, once the ones before it were dismissed. The same message twice is shown once, also when it is one of
    /// several joined.
    mutating func tell(_ text: String, ofWrittenWork tellsOfWrittenWork: Bool = false) {
        guard !alerts.contains(where: { messages in messages.contains { message in message.text == text } }) else { return }
        alerts.append([Message(text: text, tellsOfWrittenWork: tellsOfWrittenWork)])
    }

    /// The person has read the message shown: those that waited follow in one, as a disk pulled out can fail for every open
    /// folder and file.
    mutating func dismissShown() {
        guard !alerts.isEmpty else { return }
        alerts.removeFirst()
        joinMessages(from: 0)
    }

    /// Another vault opens: what waits was about files of the one that closed. The message shown stays until it is read.
    mutating func leaveVault() {
        let waitingMessages = alerts.dropFirst().map { messages in messages.filter(\.tellsOfWrittenWork) }
        alerts = Array(alerts.prefix(1)) + waitingMessages.filter { messages in !messages.isEmpty }
    }

    /// Joins the messages told since `earlier` into one, for work on several items that each may fail.
    mutating func joinMessages(toldSince earlier: WindowMessages) {
        joinMessages(from: alerts.firstIndex { messages in !earlier.alerts.contains(messages) } ?? alerts.endIndex)
    }

    private mutating func joinMessages(from firstIndex: Int) {
        guard alerts.count - firstIndex > 1 else { return }
        alerts.replaceSubrange(firstIndex..., with: [Self.writtenWorkFirst(alerts[firstIndex...].flatMap(\.self))])
    }

    private static func writtenWorkFirst(_ messages: [Message]) -> [Message] {
        messages.filter(\.tellsOfWrittenWork) + messages.filter { message in !message.tellsOfWrittenWork }
    }

    /// The last of many are only counted, but none that tells of written work.
    private static func text(of messages: [Message]) -> String {
        let namedCount = max(maximumJoinedMessages, messages.count(where: \.tellsOfWrittenWork))
        let leftOutCount = messages.count - namedCount
        return messages.prefix(namedCount).map(\.text).joined(separator: "\n\n") + (leftOutCount > 0 ? "\n\nAnd \(leftOutCount) more." : "")
    }
}
