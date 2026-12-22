/**
 * File: CommunityPluginNotices.swift
 * ----------------------------------
 * Layer: UI
 * Description: The notices community plugins show, Graphite's own about them, and taps on them.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation

/// A plugin's `Notice`, shown by Graphite.
struct CommunityPluginNotice: Identifiable, Equatable {
    let id: String
    var message: String
    let pluginName: String?
    /// The titles of the links and buttons the plugin put in its notice, shown as buttons.
    var actions: [String] = []
}

/// Plugins' notices (Obsidian's `Notice`) and Graphite's own about plugins, over the workspace.
extension CommunityPluginHost {
    func showNotice(_ message: String, pluginIdentifier: String?) {
        let pluginName = pluginIdentifier.flatMap(pluginName(of:))
        // A plugin that keeps failing the same way (retried writes) shows its problem once.
        guard !notices.contains(where: { notice in notice.message == message && notice.pluginName == pluginName }) else { return }
        let noticeIdentifier = "graphite-" + UUID().uuidString
        notices.append(CommunityPluginNotice(id: noticeIdentifier, message: message, pluginName: pluginName))
        if notices.count > 4 { notices.removeFirst() }
        scheduleNoticeRemoval(noticeIdentifier, afterMilliseconds: 6000)
    }

    /// Says that a plugin is starting, for something the person chose that shows nothing until it has: a command, a
    /// ribbon button. Nil when the plugin has loaded, or has no part in it.
    func showStartNotice(for pluginIdentifier: String?) -> String? {
        guard let pluginIdentifier, waitingPlugins[pluginIdentifier] != nil || startingPlugins[pluginIdentifier] != nil else { return nil }
        let message = "Starting \(pluginName(of: pluginIdentifier) ?? pluginIdentifier)…"
        let notice = CommunityPluginNotice(id: "graphite-starting-" + UUID().uuidString, message: message, pluginName: nil)
        notices.append(notice)
        return notice.id
    }

    func hideStartNotice(_ noticeIdentifier: String?) {
        guard let noticeIdentifier else { return }
        notices.removeAll { notice in notice.id == noticeIdentifier }
    }

    /// A tap on a plugin's notice, or on one of its buttons: the runtime clicks the notice or
    /// the button, as a click does in Obsidian, and the notice goes.
    func tapNotice(_ noticeIdentifier: String, actionIndex: Int?) {
        notices.removeAll { notice in notice.id == noticeIdentifier }
        guard isRuntimeRunning, !noticeIdentifier.hasPrefix("graphite-") else { return }
        var message: [String: Any] = ["operation": "notice.tap", "noticeIdentifier": noticeIdentifier]
        if let actionIndex { message["actionIndex"] = actionIndex }
        Task { _ = try? await send(message, timeout: .seconds(5)) }
    }

    func scheduleNoticeRemoval(_ noticeIdentifier: String, afterMilliseconds milliseconds: Int) {
        Task {
            try? await Task.sleep(for: .milliseconds(milliseconds))
            notices.removeAll { notice in notice.id == noticeIdentifier }
        }
    }
}
