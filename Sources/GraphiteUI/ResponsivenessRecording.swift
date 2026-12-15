/**
 * File: ResponsivenessRecording.swift
 * -----------------------------------
 * Layer: UI
 * Description: Turns the freeze recorder on and off with a link, and Help › Mark a Freeze while it
 *              records.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */

import SwiftUI
import GraphiteApple

/// `graphite://responsiveness?record=on` turns the freeze recorder (`ResponsivenessRecorder`)
/// on at once and for the launches after, `?record=off` turns it off, and `?mark` marks a slow
/// moment. Opened from the Mac with `open`, or for the iPad with `xcrun devicectl device
/// process launch --payload-url`, so nothing in Settings shows a developer's switch.
enum ResponsivenessLink {
    static let host = "responsiveness"

    enum Request: Equatable {
        case turnOn, turnOff, mark
    }

    static func request(in url: URL) -> Request? {
        guard url.scheme?.lowercased() == "graphite", url.host()?.lowercased() == host else { return nil }
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if queryItems.contains(where: { queryItem in queryItem.name == "mark" }) { return .mark }
        switch queryItems.first(where: { queryItem in queryItem.name == "record" })?.value?.lowercased() {
        case "on": return .turnOn
        case "off": return .turnOff
        default: return nil
        }
    }

    /// Acts on a recorder link; false for any other link, and for a recorder link it does not
    /// understand, which then reaches the workspace and says it cannot be opened.
    @MainActor
    static func handle(_ url: URL, recorder: ResponsivenessRecorder = .shared, defaults: UserDefaults = .standard,
                       folder: URL? = ResponsivenessLog.defaultFolder) -> Bool {
        guard let request = request(in: url) else { return false }
        switch request {
        case .turnOn:
            defaults.set(true, forKey: ResponsivenessRecorder.preferenceKey)
            recorder.start(folder: folder)
            DiagnosticContext.note("The freeze recorder was turned on")
        case .turnOff:
            defaults.set(false, forKey: ResponsivenessRecorder.preferenceKey)
            recorder.stop()
        case .mark:
            recorder.mark(note: "Marked by a link")
        }
        return true
    }
}

/// Help › Mark a Freeze (⌃⌥⌘M), only while the freeze recorder is turned on: notes the moment,
/// with the main thread's passes of the 30 seconds before it, for slowness the recorder cannot
/// see by itself.
public struct ResponsivenessCommands: Commands {
    @AppStorage(ResponsivenessRecorder.preferenceKey, store: .standard) private var isRecorderTurnedOn = false

    public init() {}

    public var body: some Commands {
        CommandGroup(after: .help) {
            if isRecorderTurnedOn {
                Button("Mark a Freeze") { ResponsivenessRecorder.shared.mark(note: "Marked from the menu") }
                    .keyboardShortcut("m", modifiers: [.control, .option, .command])
            }
        }
    }
}
