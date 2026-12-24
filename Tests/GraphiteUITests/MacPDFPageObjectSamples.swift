/**
 * File: MacPDFPageObjectSamples.swift
 * -----------------------------------
 * Layer: Tests
 * Description: A PDF page with an object of each kind, and the keys that choose and move them, for the tests of the
 *              keyboard and of VoiceOver on a PDF's objects.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteApple
import GraphiteCore
import PDFKit
import PencilKit
import XCTest
@testable import GraphiteUI

extension MacPDFPageToolHarness {
    /// The kinds of the objects `addOneOfEachKind` places, from the top of the page down.
    static let kindsFromTheTop: [MacPDFPageObject.Kind] = [.textBox, .note, .shape, .signature, .picture]

    /// A text box, a note, a rectangle, a signature in the middle of the page and a picture, each below the one before, and
    /// added in another order. None is chosen, and `tool` is in hand.
    func addOneOfEachKind(endingWith tool: PDFMarkupTool) async throws {
        try step { try session.addShape(Self.rectangle, on: page) }
        session.undoManager.beginUndoGrouping()
        try await session.addPicture(imageData: try MacPDFPictureDropTests.pngData(), placement: (0, CGPoint(x: 200, y: 150)), preferredWidth: 100)
        session.undoManager.endUndoGrouping()
        session.selectedPicture = nil
        choose(.sign)
        try step { tools?.signatures?.place(PDFSavedSignature(id: "made-up", drawing: try Self.signature(strokeCount: 2))) }
        try step { try session.addNote(PDFNote(contents: "Buy milk", iconBounds: CGRect(x: 200, y: 470, width: 24, height: 24)), on: page) }
        try addTextBox("Title", at: CGPoint(x: 40, y: 580))
        choose(tool)
        tools?.objectTool?.letGoOfChosenObject()
    }

    static let rectangle = PDFShape(kind: .rectangle, start: CGPoint(x: 40, y: 360), end: CGPoint(x: 140, y: 420), borderColor: .black, fillColor: nil,
                                    lineWidth: 2)

    func addTextBox(_ text: String, at topLeft: CGPoint) throws {
        var box = session.newTextBox(at: topLeft, on: page, style: .original)
        box.runs = [PDFTextRun(text: text, attributes: PDFTextBoxDefaults.original.attributes)]
        try step { try session.changeTextBox(from: nil, to: PDFTextBoxLayout.fitted(box), on: session.historyPage(for: page), actionName: "Add Text Box") }
    }

    /// A made-up signature of zigzags, each longer than the one before, as wide as four times its height.
    static func signature(strokeCount: Int) throws -> PKDrawing {
        var signature = MacSignatureDrawing()
        signature.strokes = (0..<strokeCount).map { stroke in
            (0...(10 + stroke * 10)).map { index in
                PDFPointerInkSample(pagePoint: CGPoint(x: 40 + Double(index) * 10, y: 40 + Double(stroke) * 5 + Double(index % 2) * 40),
                                    timeSeconds: Double(index) / 60)
            }
        }
        return try XCTUnwrap(signature.drawing(inCanvasOf: MacPDFSignatureSheet.canvasSize, creationDate: Date(timeIntervalSince1970: 5)))
    }

    var chosenObject: MacPDFPageObject? { tools?.objectTool?.chosenObject }

    // MARK: Keys

    func pressTab(backward: Bool = false) throws -> Bool {
        interaction.handleKeyDown(try key(backward ? "\u{19}" : "\t", keyCode: 48, modifiers: backward ? [.shift] : []))
    }

    func pressReturn() throws -> Bool { interaction.handleKeyDown(try key("\r", keyCode: 36)) }
    func pressEscape() throws -> Bool { interaction.handleKeyDown(try key("\u{1B}", keyCode: 53)) }

    func press(_ arrow: PDFObjectArrow, modifiers: NSEvent.ModifierFlags = []) throws -> Bool {
        let (functionKey, keyCode): (Int, UInt16) = switch arrow {
        case .left: (NSLeftArrowFunctionKey, 123)
        case .right: (NSRightArrowFunctionKey, 124)
        case .down: (NSDownArrowFunctionKey, 125)
        case .up: (NSUpArrowFunctionKey, 126)
        }
        let characters = String(try XCTUnwrap(UnicodeScalar(UInt32(functionKey))))
        // A keyboard's arrow keys count as keys of the number pad and as function keys.
        return interaction.handleKeyDown(try key(characters, keyCode: keyCode, modifiers: modifiers.union([.numericPad, .function])))
    }
}
#endif
