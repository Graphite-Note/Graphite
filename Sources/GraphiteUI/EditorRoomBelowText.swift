/**
 * File: EditorRoomBelowText.swift
 * -------------------------------
 * Layer: UI
 * Description: How much room the note editor leaves below a note's last line, on the iPad, the iPhone and the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The room below a note's last line, as Obsidian leaves it: scrolled to its end, a note's last
/// line stops at the middle of the editor instead of at its bottom edge, so the end of a note
/// being written can be brought up to the eye.
enum EditorRoomBelowText {
    /// The share of the editor's height left below the last line.
    static let shareOfVisibleHeight: CGFloat = 0.5

    /// The room below the last line of an editor this tall.
    static func height(forVisibleHeight visibleHeight: CGFloat) -> CGFloat {
        (max(visibleHeight, 0) * shareOfVisibleHeight).rounded()
    }

    /// The height of the rendered block `text` ends with, such as photos or a table with no line after them; 0 for any other
    /// text. The block stands in the spacing after its concealed last line, which TextKit leaves out of the text's height when
    /// no line follows: a note of eight rows of photos could not be scrolled to the last three.
    static func heightOfBlock(atEndOf text: NSTextStorage) -> CGFloat {
        guard text.length > 0, !CharacterSet.newlines.contains(Unicode.Scalar(text.mutableString.character(at: text.length - 1)) ?? " "),
              let paragraphStyle = text.attribute(.paragraphStyle, at: text.length - 1, effectiveRange: nil) as? NSParagraphStyle,
              paragraphStyle.maximumLineHeight > 0, paragraphStyle.maximumLineHeight < 1 else { return 0 }
        return paragraphStyle.paragraphSpacing
    }
}
