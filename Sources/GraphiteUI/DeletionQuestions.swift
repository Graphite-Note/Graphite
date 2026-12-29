/**
 * File: DeletionQuestions.swift
 * -----------------------------
 * Layer: UI
 * Description: What a window asks about before it deletes it: one item, several chosen together, or a note's picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Observation
import GraphiteCore

/// The deletions that wait for the person's answer. Whoever deletes decides whether to ask, the file list by
/// `FileDeletionPolicy`, and `FileManagementPresentation` shows the questions.
@MainActor @Observable
final class DeletionQuestions {
    /// A file or folder waiting for confirmation ("Confirm file deletion").
    var item: VaultPath?
    /// Several items chosen together, waiting for one confirmation (`requestDeletion(of:undoIsVisible:)` with several paths).
    var chosenItems: [VaultPath]?
    /// A picture of a note whose file is to be deleted (`askToDeletePicture`).
    var picture: PictureDeletionQuestion?

    /// Drops the questions about the vault being left: the same paths can name other files in the next.
    func forgetVault() {
        item = nil
        chosenItems = nil
        picture = nil
    }
}
