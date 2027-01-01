/**
 * File: PDFPageObjectLayersHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: The objects over a page's ink keep what is drawn of them while others change, are hidden for a while or are put
 *              in another order, and are drawn anew when they change themselves.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/01/2027
 */
#if os(iOS)
import XCTest
import PDFKit
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class PDFPageObjectLayersHostedTests: XCTestCase {
    private let cropBox = CGRect(x: 0, y: 0, width: 400, height: 600)

    private func box(_ name: String, text: String = "Words", x: Double = 20) -> PDFTextBox {
        PDFTextBox(name: name, runs: [PDFTextRun(text: text, attributes: .plain)], origin: CGPoint(x: x, y: 300), width: 120, height: 30,
                   rotationRadians: 0, style: PDFTextBoxDefaults.original.boxStyle)
    }

    private func shape(_ name: String, y: Double) -> PDFOverInkObject {
        let annotation = PDFAnnotation(bounds: CGRect(x: 40, y: y, width: 60, height: 40), forType: .square, withProperties: nil)
        return .annotation(annotation, name: name, bounds: annotation.bounds, isUncoveredTape: false)
    }

    private func layers(of view: PDFPageObjectsOverInkView) throws -> [CALayer] {
        try XCTUnwrap(view.layer.sublayers?.first).sublayers ?? []
    }

    func testAChangeOfOneObjectDrawsThatOneAlone() throws {
        let view = PDFPageObjectsOverInkView(frame: cropBox)
        let strip = shape("strip", y: 100), square = shape("square", y: 200)
        view.show([.textBox(box("first")), strip, .textBox(box("second")), square], cropBox: cropBox, hiding: nil)
        let drawn = try layers(of: view)
        XCTAssertEqual(drawn.count, 4)

        view.show([.textBox(box("first")), strip, .textBox(box("second", text: "Other words")), square], cropBox: cropBox, hiding: nil)
        let changed = try layers(of: view)
        XCTAssertEqual(changed.count, 4)
        XCTAssertTrue(changed[0] === drawn[0] && changed[1] === drawn[1] && changed[3] === drawn[3], "What did not change is not drawn again.")
        XCTAssertFalse(changed[2] === drawn[2])

        view.show([square, .textBox(box("first")), strip], cropBox: cropBox, hiding: nil)
        let arranged = try layers(of: view)
        XCTAssertEqual(arranged.count, 3)
        XCTAssertTrue(arranged[0] === drawn[3] && arranged[1] === drawn[0] && arranged[2] === drawn[1], "They are in their new order.")

        view.show([square], cropBox: CGRect(x: 0, y: 0, width: 300, height: 600), hiding: nil)
        XCTAssertFalse(try layers(of: view).first === drawn[3], "Cropped, the page has its objects elsewhere.")
    }

    func testWhatTheLassoCarriesAndTheBoxTypedInComeBackAsTheyWereDrawn() throws {
        let view = PDFPageObjectsOverInkView(frame: cropBox)
        let strip = shape("strip", y: 100)
        let objects: [PDFOverInkObject] = [.textBox(box("first")), strip, .textBox(box("second"))]
        view.show(objects, cropBox: cropBox, hiding: nil)
        let drawn = try layers(of: view)

        view.setCarriedObjectNames(["first", "strip"])
        XCTAssertTrue(try layers(of: view).elementsEqual([drawn[2]], by: ===))
        // Zoomed in meanwhile, they come back as sharp as the others.
        view.screenPixelsPerPagePoint = 7
        view.setCarriedObjectNames([])
        XCTAssertTrue(try layers(of: view).elementsEqual(drawn, by: ===))
        XCTAssertEqual(drawn[1].contentsScale, 7)

        view.show(objects, cropBox: cropBox, hiding: "second")
        XCTAssertTrue(try layers(of: view).elementsEqual([drawn[0], drawn[1]], by: ===))
        view.show([.textBox(box("first")), strip, .textBox(box("second", text: "Typed"))], cropBox: cropBox, hiding: nil)
        let typed = try layers(of: view)
        XCTAssertEqual(typed.count, 3)
        XCTAssertFalse(typed[2] === drawn[2], "The box shows what was typed.")
    }

    func testTwoBoxesOfOneNameAreBothShown() throws {
        let view = PDFPageObjectsOverInkView(frame: cropBox)
        view.show([.textBox(box("same")), .textBox(box("same"))], cropBox: cropBox, hiding: nil)
        XCTAssertEqual(try layers(of: view).count, 2)
        view.show([.textBox(box("same")), .textBox(box("same")), .textBox(box("third"))], cropBox: cropBox, hiding: nil)
        let shown = try layers(of: view)
        XCTAssertEqual(Set(shown.map(ObjectIdentifier.init)).count, 3)
    }
}
#endif
