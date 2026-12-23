/**
 * File: MarkdownPaneNoteState.swift
 * ---------------------------------
 * Layer: UI
 * Description: What a note's pane holds for the note it shows: its open pickers and sheets, and the drawing or image at the
 *              cursor.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// What a note's pane holds for the note it shows: its open pickers and confirmation, and the
/// drawing or image at the cursor. The pane stays when its tab shows another note, and then replaces this whole value,
/// so nothing of one note carries over to the next.
struct MarkdownPaneNoteState {
    var showsAttachmentPicker = false
    var showsPhotoPicker = false
    var showsCamera = false
    var showsDocumentScanner = false
    var showsLinkPicker = false
    /// The list Insert › Base… opens over the note (`BaseEmbedPicker`).
    var showsBaseEmbedPicker = false
    /// The Icon… sheet, with the note's icon when it opened.
    var iconPickerRequest: NoteIconPickerRequest?
    /// The picker a cover is being chosen in: Photos, Files or the vault.
    var coverSource: NoteCoverSource?
    /// Whether the picture chosen there becomes the cover or the icon.
    var picturePurpose = NotePicturePurpose.cover
    var showsReloadConfirmation = false
    /// An editable drawing embedded where the cursor is, if any.
    var drawingAtCursor: VaultPath?
    /// An image embedded where the cursor is that can be drawn on, if any.
    var imageAtCursor: VaultPath?
}
