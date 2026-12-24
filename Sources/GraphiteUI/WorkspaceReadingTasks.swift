import Foundation
import GraphiteCore

/// Ticking a task from reading view, as Obsidian does: in the note itself, or, for a task
/// of an embedded note, in that note.
extension WorkspaceModel {
    /// Ticks or unticks the task at `location` of `note`, which `session`'s reading view
    /// shows. False when the note no longer has the task there.
    func toggleReadingTask(at location: ReadingTasks.Location, in note: VaultPath, shownBy session: MarkdownSession) async -> Bool {
        if note == session.path { return session.toggleTask(at: location) }
        if let embeddedSession = openNoteTakingChanges(at: note) {
            // The embed shows the note as it was last saved; what is typed in it since can have moved the task.
            let savedText = embeddedSession.savedText, currentText = embeddedSession.text
            guard let currentLocation = savedText.isExactly(currentText) ? location : ReadingTasks.location(location, movedFrom: savedText, to: currentText),
                  embeddedSession.toggleTask(at: currentLocation) else { return false }
            // Reading view draws an embedded note from its file, so the change is saved
            // before the note that embeds it is drawn again.
            do { try await embeddedSession.save() } catch { errorMessage.report(error) }
            return true
        }
        guard let store else { return false }
        do {
            let snapshot = try await store.read(note, maximumBytes: MarkdownSession.maximumEditableBytes)
            guard let decoded = NoteTextEncoding.decode(snapshot.data),
                  let edit = ReadingTasks.togglingEdit(at: location, in: decoded.text, selection: NSRange(location: 0, length: 0))?
                      .addingNextOccurrences(in: decoded.text as NSString) else { return false }
            let tickedText = (decoded.text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
            _ = try await store.save(NoteTextEncoding.encode(tickedText, hasByteOrderMark: decoded.hasByteOrderMark), at: note, expecting: .revision(snapshot.revision))
            await filesSavedOutsideEditors([note]).value
            return true
        } catch {
            errorMessage.report(error)
            return false
        }
    }
}
