/**
 * File: EditorAttachmentWaits.swift
 * ---------------------------------
 * Layer: UI
 * Description: The waits for an editor to show a note, each ended by the editor or by its time limit.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import GraphiteCore

/// Those waiting for an editor to show one note (`MarkdownSession.waitForEditor`).
@MainActor
final class EditorAttachmentWaits {
    private var waits: [AsyncStream<Void>.Continuation] = []

    /// Returns once `end` is called, or after `limit`.
    func wait(atMost limit: Duration, clock: any ApplicationClock) async {
        let (attachment, attached) = AsyncStream.makeStream(of: Void.self)
        waits.append(attached)
        let timeLimit = Task {
            try? await clock.sleep(for: limit) // Cancelled: the editor came first.
            attached.finish()
        }
        for await _ in attachment {}
        timeLimit.cancel()
    }

    /// An editor shows the note: every wait ends.
    func end() {
        for wait in waits { wait.finish() }
        waits = []
    }
}

extension MarkdownSession {
    /// Returns once an editor shows this note, or after `limit` without one.
    func waitForEditor(atMost limit: Duration, clock: any ApplicationClock) async {
        if !isEditorAttached { await editorWaits.wait(atMost: limit, clock: clock) }
    }
}
