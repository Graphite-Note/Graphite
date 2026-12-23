/**
 * File: CommunityPluginHostCommands.swift
 * ---------------------------------------
 * Layer: UI
 * Description: What a person runs in community plugins from Graphite: their commands, ribbon buttons, views
 *              and settings pages, each starting plugins that wait for their first use.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.4
 * Date: 22/12/2026
 */

import Foundation

extension CommunityPluginHost {
    /// Runs a plugin's command for the focused document, as Obsidian's palette does.
    func run(_ command: CommunityPluginCommand) async {
        let startNotice = showStartNotice(for: command.pluginIdentifier)
        defer { hideStartNotice(startNotice) }
        if let pluginIdentifier = command.pluginIdentifier { await startForFirstUse(of: [pluginIdentifier]) }
        guard isRuntimeRunning else { return }
        await waitForQueuedInsertions()
        await saveFocusedNote()
        await tellProblem(running: command.name, of: command.pluginIdentifier) {
            let answer = try await send(["operation": "command.run", "commandIdentifier": command.id,
                                         "activeDocument": activeDocumentDescription(includingEditor: true)])
            return (answer["outcome"] as? String, answer["message"] as? String)
        }
    }

    /// Runs what the person chose in a plugin, and says so when it is not available or the plugin failed at it.
    private func tellProblem(running name: String, of pluginIdentifier: String?,
                             _ run: () async throws -> (outcome: String?, message: String?)) async {
        do {
            let answer = try await run()
            switch answer.outcome {
            case "unavailable": showNotice("“\(name)” is not available here.", pluginIdentifier: pluginIdentifier)
            case "failed": showNotice("“\(name)” failed: \(answer.message ?? "")", pluginIdentifier: pluginIdentifier)
            default: break
            }
        } catch {
            showNotice(error.localizedDescription, pluginIdentifier: pluginIdentifier)
        }
    }

    func run(_ ribbonAction: CommunityPluginRibbonAction) async {
        let startNotice = showStartNotice(for: ribbonAction.pluginIdentifier)
        defer { hideStartNotice(startNotice) }
        await startForFirstUse(of: [ribbonAction.pluginIdentifier])
        guard isRuntimeRunning, let ribbonAction = loadedContributions.ownRibbonAction(for: ribbonAction) else { return }
        await waitForQueuedInsertions()
        await saveFocusedNote()
        _ = try? await send(["operation": "workspace.activeDocument", "activeDocument": activeDocumentDescription(includingEditor: true)])
        await tellProblem(running: ribbonAction.title, of: ribbonAction.pluginIdentifier) {
            let answer = try await send(["operation": "ribbon.run", "ribbonIdentifier": ribbonAction.id])
            return (answer["outcome"] as? String, answer["message"] as? String)
        }
    }

    func show(_ pluginView: CommunityPluginView) async {
        _ = try? await send(["operation": "view.show", "leafIdentifier": pluginView.id])
    }

    /// Draws a plugin's settings tab on the plugin panel. False when it has none.
    func showSettings(of pluginIdentifier: String) async -> Bool {
        await startForFirstUse(of: [pluginIdentifier])
        guard !Task.isCancelled else { return false } // Its page went, or another plugin's opened, while the plugin started.
        guard isRuntimeRunning, let answer = try? await send(["operation": "settings.show", "pluginIdentifier": pluginIdentifier]) else { return false }
        return answer["hasSettingTab"] as? Bool == true
    }

    /// Writes what was just typed in the focused note before a plugin acts on it: a plugin that changes the note's file
    /// (its properties, a line at its end) reads that text too, and the change is no conflict with it.
    func saveFocusedNote() async {
        guard let session = workspace?.markdownSession, session.hasUnsavedChanges else { return }
        try? await session.save() // Refused: the note itself says why, and its text stays in it.
    }

    /// Waits a moment for insertions the note's editor has not applied yet (a paste, a
    /// recording's link), so a plugin's editor starts from the note as the person sees it.
    /// Otherwise the plugin's change would be refused for a note that changed meanwhile.
    func waitForQueuedInsertions() async {
        guard let session = workspace?.markdownSession else { return }
        for _ in 0..<50 where session.pendingInsertion != nil { try? await Task.sleep(for: .milliseconds(10)) }
    }
}
