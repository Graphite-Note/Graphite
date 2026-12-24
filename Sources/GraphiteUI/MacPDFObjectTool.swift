/**
 * File: MacPDFObjectTool.swift
 * ----------------------------
 * Layer: UI
 * Description: What a page tool of the Mac's markup row does for the keyboard and VoiceOver with the objects of its kind:
 *              choose one, move, remove and open it, and place a new one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(macOS)
import CoreGraphics

/// A page tool whose objects are chosen on the page: text boxes, notes, shapes, pictures or signatures.
@MainActor
protocol MacPDFObjectTool: AnyObject {
    /// The chosen object where its page has it now; nil with none chosen.
    var chosenObject: MacPDFPageObject? { get }
    /// Chooses an object of the tool's own kind, as a click on it does.
    func choose(_ object: MacPDFPageObject)
    func letGoOfChosenObject()
    /// Moves the chosen object by a distance on the page, as a drag of it does, as part of the one step of `run`.
    func moveChosenObject(by delta: CGVector, joining run: PDFHistoryStepRun)
    func deleteChosenObject()
    /// Places a new object in the middle of what is shown of the page in view and chooses it.
    func placeObjectInMiddleOfPage()
}

/// A page tool whose objects hold text, which is typed in an editor of its own.
@MainActor
protocol MacPDFTextObjectTool: MacPDFObjectTool {
    /// Whether text is being typed, whose keys are the text's alone.
    var isTyping: Bool { get }
    /// Opens the chosen object to type in, as a double click on it does.
    func openChosenObject()
}
#endif
