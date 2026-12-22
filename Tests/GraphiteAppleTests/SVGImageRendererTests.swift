/**
 * File: SVGImageRendererTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: SVG files Graphite did not write are shown (HUNT-375): a schematic of text, lines and circles, a small
 *              icon drawn at the width it is shown, a Graphite drawing another app changed, a file that is not SVG, and
 *              files that would end the app when drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
import XCTest
import CoreGraphics
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteApple

final class SVGImageRendererTests: XCTestCase {
    private let standardColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Shaped like the schematic embedded on 2026-11-23: a white frame, wires as
    /// polylines, an inverter's triangle and bubble, labels in a serif font with empty `style`
    /// attributes, and a content-credentials manifest in its metadata.
    private let schematic = """
    <svg xmlns="http://www.w3.org/2000/svg" width="980" height="470" viewBox="0 0 980 470" xmlns:c2pa="http://c2pa.org/manifest">\
    <rect x="10" y="10" width="960" height="450" rx="14" fill="white" stroke="black" stroke-width="1.4"/>\
    <path d="M10,48 L970,48" stroke="black" stroke-width="1.4"/>\
    <text x="490.0" y="30" font-family="Latin Modern Roman, CMU Serif, serif" font-size="17" text-anchor="middle" dominant-baseline="central" style="">ADDF_X1_A8TR</text>\
    <polyline points="46,110 80,110" fill="none" stroke="black" stroke-width="1.4"/>\
    <polygon points="80,96 80,124 114,110" fill="white" stroke="black" stroke-width="1.4"/>\
    <circle cx="119" cy="110" r="5" fill="white" stroke="black" stroke-width="1.4"/>\
    <polyline points="124,300 900,300" fill="none" stroke="black" stroke-width="8"/>\
    <metadata><c2pa:manifest>AAAAAAAAAAAAAAAA</c2pa:manifest></metadata></svg>
    """

    func testAnSVGFromAnotherAppIsDrawnAtTheWidthItIsShown() async throws {
        let location = try write(Data(schematic.utf8), named: "Derived schematic.svg")
        let image = try await ImageFileService().displayImage(at: location, limit: PreviewPixelLimit(maximumPixelDimension: 2_000, displayPixelWidth: 490))
        XCTAssertEqual(image.width, 490)
        XCTAssertEqual(image.height, 235)
        let pixelBytes = try pixels(of: image)
        // The thick wire at y = 300 is at row 150 at half scale; above it is the frame's white inside.
        XCTAssertLessThan(pixel(pixelBytes, width: image.width, column: 250, row: 150)[0], 60, "The wire is drawn.")
        XCTAssertEqual(pixel(pixelBytes, width: image.width, column: 250, row: 130), [255, 255, 255, 255], "The frame is filled white.")
        // Outside the frame's rounded corner the SVG draws nothing, so the image is transparent there.
        XCTAssertEqual(pixel(pixelBytes, width: image.width, column: 1, row: 1)[3], 0)
        let titleRows = 8..<22, titleColumns = 200..<290
        let darkTitlePixels = titleRows.flatMap { row in titleColumns.map { column in pixel(pixelBytes, width: image.width, column: column, row: row)[0] } }
            .filter { red in red < 128 }
        XCTAssertGreaterThan(darkTitlePixels.count, 30, "The title's text is drawn.")
    }

    func testASmallIconIsDrawnSharpAtTheWidthItIsShown() async throws {
        let icon = ##"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="12"><rect x="0" y="0" width="12" height="12" fill="#ff0000"/></svg>"##
        let location = try write(Data(icon.utf8), named: "Icon.svg")
        let image = try await ImageFileService().displayImage(at: location, limit: PreviewPixelLimit(maximumPixelDimension: 2_000, displayPixelWidth: 600))
        XCTAssertEqual(image.width, 600)
        XCTAssertEqual(image.height, 300)
        let pixelBytes = try pixels(of: image)
        XCTAssertEqual(pixel(pixelBytes, width: image.width, column: 299, row: 150), [255, 0, 0, 255])
        XCTAssertEqual(pixel(pixelBytes, width: image.width, column: 301, row: 150)[3], 0)
    }

    func testTheWidthAnSVGGivesItselfIsRead() async throws {
        let widthsByAttributes: [(String, CGFloat?)] = [
            (#"width="24" height="24""#, 24), (#"width="801px""#, 801), (#"width="1in""#, 96), (#"width="1.5em""#, 24),
            (#"width="100%""#, nil), (#"viewBox="0 0 24 24""#, nil), (#"width="auto""#, nil),
        ]
        for (attributes, expectedWidth) in widthsByAttributes {
            let content = "<?xml version=\"1.0\"?><!-- An icon --><svg xmlns=\"http://www.w3.org/2000/svg\" \(attributes)><rect width=\"5\" height=\"5\"/></svg>"
            let statedWidth = await ImageFileService().statedWidth(ofVectorPictureAt: try write(Data(content.utf8), named: "Icon.svg"))
            XCTAssertEqual(statedWidth, expectedWidth, attributes)
        }
        let notSVG = await ImageFileService().statedWidth(ofVectorPictureAt: try write(Data("not an SVG".utf8), named: "Broken.svg"))
        XCTAssertNil(notSVG)
    }

    func testAGraphiteDrawingChangedInAnotherAppIsStillShown() async throws {
        let drawing = VectorDrawing(size: CGSize(width: 400, height: 200), background: .white, shapes: [])
        let payload = DrawingPayload(width: 400, height: 200, background: .white, strokes: Data("pencil strokes".utf8))
        let written = try XCTUnwrap(String(data: SVGDrawingFile.encode(drawing, payload: payload), encoding: .utf8))
        let changed = written.replacingOccurrences(of: "</svg>", with: ##"<circle cx="200" cy="100" r="40" fill="#0000ff"/></svg>"##)
        XCTAssertNil(SVGDrawingFile.readMetadata(Data(changed.utf8)).payload, "Another app's change voids the drawing's record.")
        let location = try write(Data(changed.utf8), named: "Drawing.svg")
        let image = try await ImageFileService().displayImage(at: location, maximumPixelDimension: 400)
        XCTAssertEqual(image.width, 400)
        XCTAssertEqual(image.height, 200)
        XCTAssertEqual(pixel(try pixels(of: image), width: image.width, column: 200, row: 100), [0, 0, 255, 255], "The other app's circle is drawn.")
    }

    func testAFileThatIsNotSVGStillCannotBeShown() async throws {
        let location = try write(Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\"".utf8), named: "Broken.svg")
        do {
            _ = try await ImageFileService().displayImage(at: location, maximumPixelDimension: 400)
            XCTFail("A file that is not SVG has no image.")
        } catch {
            XCTAssertEqual(error as? SVGImageRenderingError, .unreadable)
        }
    }

    /// A part that names itself filled the stack, and a size no whole number holds is a trap: both ended the app, and the
    /// library draws every SVG file of the folder it shows.
    func testAnSVGThatWouldEndTheAppIsRefused() async throws {
        let filesByError: [(SVGImageRenderingError, [String])] = [
            (.refersToItself, [
                "<g id='a'><use xlink:href='#a'/></g>",
                "<defs><g id='a'><use xlink:href='#b'/></g><g id='b'><use xlink:href='#a'/></g></defs><use xlink:href='#a'/>",
                "<mask id='m'><rect width='5' height='5' mask='url(#m)'/></mask><rect width='9' height='9' mask='url(#m)'/>",
                "<pattern id='p' width='5' height='5'><rect width='5' height='5' style='fill: url(#p)'/></pattern><path fill='url(#p)'/>",
                "<style>/* dots */ .a, .b { fill: url('#p') }</style><pattern id='p' width='5' height='5'><path class='a'/></pattern><path class='b'/>",
            ]),
            (.tooLarge, [
                "<svg width='1e30' height='10'/>",
                String(repeating: "<g>", count: 5_000) + String(repeating: "</g>", count: 5_000),
                "<g id='c0'><path/></g>" + (1...8).map { level in
                    "<g id='c\(level)'>" + String(repeating: "<use xlink:href='#c\(level - 1)'/>", count: 10) + "</g>"
                }.joined(),
            ]),
        ]
        for (expectedError, contents) in filesByError {
            for content in contents {
                let location = try write(Data(document(content).utf8), named: "Picture.svg")
                do {
                    _ = try await ImageFileService().displayImage(at: location, maximumPixelDimension: 200)
                    XCTFail("Drawn: \(content.prefix(120))")
                } catch {
                    XCTAssertEqual(error as? SVGImageRenderingError, expectedError, String(content.prefix(120)))
                }
            }
        }
    }

    /// Copies, masks and patterns as drawing apps write them are still drawn, also when a part nothing shows names itself.
    func testAnSVGWithCopiesMasksAndPatternsIsDrawn() async throws {
        let content = """
        <style>.dotted { fill: url(#dots) }</style>\
        <defs><g id="tile"><rect width="50" height="100" fill="#ff0000"/></g><g id="unused"><use xlink:href="#unused"/></g>\
        <pattern id="dots" width="5" height="5"><circle r="2" fill="#0000ff"/></pattern>\
        <mask id="edge"><rect width="100" height="100" fill="white"/></mask></defs>\
        <use xlink:href="#tile"/><use xlink:href="#tile" x="50"/><rect class="dotted" width="10" height="10" mask="url(#edge)"/>
        """
        let location = try write(Data(document(content).utf8), named: "Copies.svg")
        let image = try await ImageFileService().displayImage(at: location, maximumPixelDimension: 100)
        XCTAssertEqual(pixel(try pixels(of: image), width: image.width, column: 75, row: 50), [255, 0, 0, 255], "The second copy is drawn.")
    }

    /// An SVG of many thousand elements was drawn in one of the two slots all pictures share, for seconds.
    func testALargeSVGWaitsForItsOwnSlotWhileOtherPicturesAreShown() async throws {
        let elementCount = SVGImageRenderer.maximumElementsInSharedSlot + 1
        let large = try write(Data(document(String(repeating: "<rect width='100' height='100' fill='#ff0000'/>", count: elementCount)).utf8), named: "Large.svg")
        let small = try write(Data(document("<rect width='100' height='100' fill='#0000ff'/>").utf8), named: "Small.svg")
        // Another large SVG is being drawn.
        await ImageDecodingLimiter.largeSVGs.acquire()
        let drawnNames = DrawnNames()
        let largeDecodes = (0..<3).map { _ in
            Task {
                let image = try await ImageFileService().displayImage(at: large, maximumPixelDimension: 100)
                await drawnNames.append("Large")
                return image
            }
        }
        for _ in 0..<4 {
            _ = try await ImageFileService().displayImage(at: small, maximumPixelDimension: 100)
            await drawnNames.append("Small")
        }
        let namesBeforeRelease = await drawnNames.names
        XCTAssertEqual(namesBeforeRelease, ["Small", "Small", "Small", "Small"], "The large ones wait, and hold no shared slot.")
        largeDecodes[1].cancel()
        await ImageDecodingLimiter.largeSVGs.release()

        let image = try await largeDecodes[0].value
        XCTAssertEqual(pixel(try pixels(of: image), width: image.width, column: 50, row: 50), [255, 0, 0, 255])
        _ = try await largeDecodes[2].value
        do {
            _ = try await largeDecodes[1].value
            XCTFail("A picture that scrolled away while it waited is not drawn.")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    /// Copies count: a file of a few kilobytes can take as long to draw as one of several megabytes.
    func testCopiesMakeASmallFileALargeSVG() throws {
        let copies = "<defs><g id='row'>" + String(repeating: "<rect width='1' height='1'/>", count: 100) + "</g></defs>"
            + String(repeating: "<use xlink:href='#row'/>", count: 60)
        XCTAssertGreaterThan(try SVGDocumentCheck.check(Data(document(copies).utf8)), SVGImageRenderer.maximumElementsInSharedSlot)
        XCTAssertThrowsError(try SVGImageRenderer.image(fromFileData: Data(document(copies).utf8), limit: PreviewPixelLimit(maximumPixelDimension: 100),
                                                        maximumElements: SVGImageRenderer.maximumElementsInSharedSlot)) { error in
            XCTAssertTrue(error is LargeSVGFound)
        }
    }

    // MARK: Helpers

    /// The pictures drawn, in the order they were ready.
    private actor DrawnNames {
        private(set) var names: [String] = []
        func append(_ name: String) { names.append(name) }
    }

    private func document(_ content: String) -> String {
        "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" width=\"100\" height=\"100\">\(content)</svg>"
    }

    private func write(_ fileData: Data, named name: String) throws -> URL {
        let directory = try TemporaryVault.make(prefix: "SVGImageRendererTests", for: self).root
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let location = directory.appendingPathComponent(name)
        try fileData.write(to: location)
        return location
    }

    /// Premultiplied sRGB RGBA bytes of an image, top row first.
    private func pixels(of image: CGImage) throws -> [UInt8] {
        var pixelBytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try pixelBytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                                  space: standardColorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return pixelBytes
    }

    private func pixel(_ pixelBytes: [UInt8], width: Int, column: Int, row: Int) -> [Int] {
        let offset = (row * width + column) * 4
        return (0..<4).map { component in Int(pixelBytes[offset + component]) }
    }
}
