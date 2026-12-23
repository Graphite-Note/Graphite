/**
 * File: WorkspaceScenePhase.swift
 * -------------------------------
 * Layer: UI
 * Description: What the workspace does when the scene's phase changes, and what it saves before Close Window
 *              closes its window.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 23/12/2026
 */

import SwiftUI

extension WorkspaceModel {
    /// What the workspace does when the scene's phase changes: places are remembered as the
    /// scene stops being active, then the documents are saved; becoming active again checks
    /// what other apps changed, and the videos the device's delay makes due are offloaded every 15 minutes while in front.
    /// - Parameter saveBeforeLeaving: Saves the open documents; the window owns it, since the
    ///   save needs the window's background-task assertion.
    func scenePhaseDidChange(from previousPhase: ScenePhase, to phase: ScenePhase, saveBeforeLeaving: () -> Void) {
        // Taken at once as Graphite stops being active, not in the save that follows: by
        // the time that task runs, iPadOS can have resized the window for its app switcher
        // snapshots, and an editor laid out again then reports a line further down.
        if previousPhase == .active {
            rememberPlacesOfOpenDocuments()
            noteLeftFront()
            stopVideoOffloadPasses()
        }
        if phase == .active {
            windowCameToFront()
            Task { await refreshAfterComingToFront() }
            if store != nil { startVideoOffloadPasses() }
        } else {
            // A file the phone's Home left for the file list, not closed yet, is not opened again at the next launch (HUNT-401).
            Task { await closeDocumentLeftForFileList() }
            // Reading goes on in the background and on the lock screen, like an audiobook.
            saveBeforeLeaving()
        }
        // Tasks ticked in Reminders meanwhile, or in Graphite before leaving for Reminders (only once Reminders is allowed).
        if phase == .active || previousPhase == .active { Task { await updateLinkedTasksAndReminders() } }
    }

    /// Close Window (`WindowClosing`): what the window holds is saved as when it leaves the screen, its places, then the
    /// text kept in drafts, its documents and plugins' views of files. False, with the error shown, when a document
    /// could not be saved: the window then stays open, so its edits do not go with it.
    func saveBeforeClosingWindow() async -> Bool {
        rememberPlacesOfOpenDocuments()
        endNamingOnCanvases()
        _ = await keepUnsavedTextInDrafts()
        do {
            try await saveOpenDocuments()
        } catch {
            errorMessage.report(error)
            return false
        }
        // The window goes with what a PDF shown in a note could not save, and that note may be closed: a copy keeps it.
        for pdf in embeddedPDFSessions.sessionsWithUnsavedChanges() {
            do { _ = try await pdf.copyWithEveryChange() } catch {
                errorMessage.report(error)
                return false
            }
        }
        await saveVaultAppearanceNow()
        await communityPlugins.saveOpenFileViews()
        return true
    }
}
