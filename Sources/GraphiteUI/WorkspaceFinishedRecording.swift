/**
 * File: WorkspaceFinishedRecording.swift
 * --------------------------------------
 * Layer: UI
 * Description: A recording that has become a file of the vault: its name, its place in the lists, its transcript and
 *              its embed in the note it was started from.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Shows a finished recording in the lists and embeds it in the note it was started from.
    func takeIn(finishedRecordingAt location: URL, of notePath: VaultPath?) async {
        await listings.listAgain()
        guard let path = vaultPath(for: location) else {
            // Saved again after another vault was opened: the file is in the vault it was
            // recorded for, and a note of that vault cannot take its embed now.
            errorMessage = "The recording was saved as “\(location.lastPathComponent)” in the vault it was started in. "
                + "That vault is no longer open, so no embed was inserted."
            return
        }
        refreshIndex(for: [path])
        transcribeFinishedRecording(path)
        guard preferences.embedsRecordingsInNote, let notePath, let session = openMarkdownSession(at: notePath) else { return }
        guard let settings = try? await store?.settings() else { return } // Unreadable: the recording is in the vault, without its embed.
        session.insertBlock(await embed(for: path, in: session.path, settings: settings))
        await saveInsertion(in: session) // A lecture's note is often behind another tab when the recording ends.
    }

    /// The time in a recording's file name: "2026-09-23 22-15". A fixed 24-hour form, so
    /// morning and evening recordings differ in every region, and no language adds
    /// invisible direction marks or other digits to the name.
    static func recordingTimestamp(at date: Date = .now) -> String {
        let components = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "%04ld-%02ld-%02ld %02ld-%02ld", components.year ?? 0, components.month ?? 0, components.day ?? 0,
                      components.hour ?? 0, components.minute ?? 0)
    }
}
