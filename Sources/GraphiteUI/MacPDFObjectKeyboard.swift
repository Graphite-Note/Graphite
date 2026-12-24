/**
 * File: MacPDFObjectKeyboard.swift
 * --------------------------------
 * Layer: UI
 * Description: The keys that work on the objects of a PDF page alike for every page tool of the Mac: Tab chooses the next
 *              one, the arrow keys move it, Return opens it or places a new one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore
import PDFKit

/// Chooses, moves, opens and places the objects of a PDF's pages without the pointer, for the keyboard and for VoiceOver.
/// Delete, Escape and ⌘D stay with each tool (`MacPDFPageTools.handleKeyDown`).
@MainActor
final class MacPDFObjectKeyboard {
    private weak var tools: MacPDFPageTools?
    private weak var session: PDFSession?
    private weak var view: PDFView?
    private let reader: MacPDFPageObjectReader
    /// The arrow keys' moves under way, which are one step of the history, and the PDF's edit after the last of them: with
    /// any other edit since, the next move begins a step of its own.
    private var moves: (run: PDFHistoryStepRun, changeVersion: Int)?

    /// How much of the page is shown around an object that was scrolled to, in points of the page.
    private static let scrollMarginPoints: CGFloat = 20
    private static let tabCharacter = 0x09
    /// What Shift-Tab types.
    private static let backTabCharacter = 0x19

    init(tools: MacPDFPageTools, session: PDFSession, view: PDFView, reader: MacPDFPageObjectReader) {
        self.tools = tools
        self.session = session
        self.view = view
        self.reader = reader
    }

    /// Takes Tab, Return and the arrow keys while a tool that chooses objects is in hand. False leaves the key to the tool,
    /// and then to the PDF view: Tab goes on to the window's next control past the last object, and the arrow keys scroll
    /// while none is chosen.
    func handleKeyDown(_ event: NSEvent) -> Bool {
        guard let tool = tools?.objectTool, tools?.textObjectTool?.isTyping != true,
              let key = event.charactersIgnoringModifiers?.unicodeScalars.first.map({ scalar in Int(scalar.value) }) else { return false }
        let modifiers = event.heldModifierKeys
        // With ⌘, ⌥ or ⌃ these keys are other commands of the window or of PDFKit.
        guard modifiers.subtracting(.shift).isEmpty else { return false }
        if let arrow = Self.arrow(of: key) { return move(arrow, isLargeStep: modifiers.contains(.shift)) }
        endMoves()
        switch key {
        case Self.tabCharacter, Self.backTabCharacter:
            return chooseNextObject(isBackward: key == Self.backTabCharacter || modifiers.contains(.shift))
        case NSCarriageReturnCharacter, NSEnterCharacter:
            // A shape, a picture or a signature has nothing to open; Return on it is taken all the same, as it would
            // otherwise only beep.
            if tool.chosenObject == nil { tool.placeObjectInMiddleOfPage() } else { tools?.textObjectTool?.openChosenObject() }
            tools?.selectionDidChange()
            return true
        default: return false
        }
    }

    private static func arrow(of key: Int) -> PDFObjectArrow? {
        switch key {
        case NSLeftArrowFunctionKey: .left
        case NSRightArrowFunctionKey: .right
        case NSUpArrowFunctionKey: .up
        case NSDownArrowFunctionKey: .down
        default: nil
        }
    }

    /// The next move of an object begins a step of its own, as after a press of the mouse.
    func endMoves() { moves = nil }

    // MARK: Choosing

    /// Chooses the object after the chosen one on its page, or before it; false past the last one, which is let go of.
    private func chooseNextObject(isBackward: Bool) -> Bool {
        guard let tools, let view else { return false }
        let chosen = tools.objectTool?.chosenObject.flatMap { object in view.visiblePages.contains(object.page) ? object : nil }
        guard let page = chosen?.page ?? view.currentPage else { return false }
        let objects = reader.objects(on: page)
        let chosenPosition = chosen.flatMap { chosen in objects.firstIndex { object in object.isSame(as: chosen) } }
        guard let next = PDFObjectReadingOrder.position(after: chosenPosition, isBackward: isBackward, count: objects.count) else {
            tools.objectTool?.letGoOfChosenObject()
            tools.selectionDidChange()
            return false
        }
        choose(objects[next])
        return true
    }

    /// Chooses an object of a page with the tool of its kind, and scrolls to it when it is out of view.
    func choose(_ object: MacPDFPageObject) {
        guard let tools else { return }
        endMoves()
        tools.takeUp(object.kind.tool)
        tools.objectTool?.choose(object)
        tools.selectionDidChange()
        scrollToChosenObject()
        tools.accessibility?.announceChoice(of: object)
    }

    private func scrollToChosenObject() {
        guard let view, let chosen = tools?.objectTool?.chosenObject else { return }
        // What hangs over the page's edge is not drawn: it is never in view.
        let shownPart = chosen.bounds.intersection(chosen.page.bounds(for: view.displayBox))
        guard !shownPart.isNull, PDFObjectReadingOrder.isOutOfView(view.convert(shownPart, from: chosen.page), visibleArea: view.bounds) else { return }
        view.go(to: shownPart.insetBy(dx: -Self.scrollMarginPoints, dy: -Self.scrollMarginPoints), on: chosen.page)
    }

    // MARK: Moving

    /// Moves the chosen object the way the arrow points on screen; false with none chosen.
    @discardableResult
    func move(_ arrow: PDFObjectArrow, isLargeStep: Bool) -> Bool {
        guard let tools, let session, let tool = tools.objectTool, let chosen = tool.chosenObject else { return false }
        let run = moves.flatMap { moves in moves.changeVersion == session.changeVersion ? moves.run : nil } ?? PDFHistoryStepRun()
        tool.moveChosenObject(by: arrow.pageMove(isLargeStep: isLargeStep, quarterTurnsClockwise: chosen.page.rotation / 90), joining: run)
        moves = (run, session.changeVersion)
        tools.selectionDidChange()
        scrollToChosenObject()
        return true
    }
}
#endif
