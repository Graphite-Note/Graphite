/**
 * File: LivePreviewPictureShapesTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: The room Live Preview keeps for a picture before its view shows, by its file's header; the pictures decoded
 *              ahead of a scroll; and one decode for all who ask for a picture at once.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 31/12/2026
 */

import XCTest
import ImageIO
import Synchronization
import UniformTypeIdentifiers
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class LivePreviewPictureShapesTests: XCTestCase {
    private func image(width: Int, height: Int) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(context.makeImage())
    }

    private func writePicture(width: Int, height: Int, to location: URL) throws {
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(location as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try image(width: width, height: height), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    private func entries(of source: String) -> [LivePreviewBlockEntry] {
        let blocks = LivePreviewBlockScanner.blocks(in: source as NSString)
        return zip(blocks, LivePreviewBlockKey.keys(for: blocks)).map { block, key in LivePreviewBlockEntry(block: block, range: block.range, key: key) }
    }

    private func environment(root: URL) -> LivePreviewEnvironment {
        LivePreviewEnvironment(root: root, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
                               resolve: { target, _ in try? VaultPath(target) }, open: { _ in }, follow: { _, _ in }, updateProperties: nil)
    }

    // MARK: The room kept

    func testAPictureKeepsTheRoomOfItsShape() throws {
        func height(_ source: String, aspectRatio: CGFloat?) throws -> CGFloat {
            LivePreviewBlockHeightEstimate.height(of: try XCTUnwrap(entries(of: source).first).block, columnWidth: 720, pictureAspectRatio: { _ in aspectRatio })
        }
        XCTAssertEqual(try height("![[Upright.jpg]]\n", aspectRatio: 0.75), 720 / 0.75 + 8, "As wide as the column, and as high as that makes it.")
        XCTAssertEqual(try height("![[Upright.jpg|300]]\n", aspectRatio: 0.75), 300 / 0.75 + 8, "As wide as the note says.")
        XCTAssertEqual(try height("![[Upright.jpg|2000]]\n", aspectRatio: 0.75), 720 / 0.75 + 8, "Never wider than the column.")
        XCTAssertEqual(try height("![[Upright.jpg]]\n", aspectRatio: nil), 280, "A shape not read yet is guessed.")
    }

    func testALineOfPicturesKeepsTheRoomOfTheirShapes() throws {
        let block = try XCTUnwrap(entries(of: "![[a.jpg|300]] ![[b.jpg|300]]\n").first).block
        let guessed = LivePreviewBlockHeightEstimate.height(of: block, columnWidth: 720)
        let known = LivePreviewBlockHeightEstimate.height(of: block, columnWidth: 720, pictureAspectRatio: { _ in 0.75 })
        XCTAssertEqual(guessed, 225 + 8, "Four by three.")
        XCTAssertEqual(known, 400 + 8)
    }

    func testThePicturesOfANoteAreReadFromTheScreenOnAndTheirBlocksToldOf() async throws {
        let vault = try TemporaryVault.make(prefix: "LivePreviewPictureShapes", for: self)
        try writePicture(width: 30, height: 40, to: vault.root.appendingPathComponent("Upright.png"))
        try writePicture(width: 40, height: 10, to: vault.root.appendingPathComponent("Wide.png"))
        let source = "![[Upright.png]]\n\nText\n\n![[Wide.png]]\n\n![[Missing.png]]\n"
        let noteEntries = entries(of: source)
        let shapes = LivePreviewPictureShapes()
        let allRead = expectation(description: "Every picture was looked for")
        var toldKeys: Set<LivePreviewBlockKey> = []
        shapes.read(in: noteEntries, from: 0, textRevision: 1, environment: environment(root: vault.root)) { keys in
            toldKeys.formUnion(keys)
            if toldKeys.count == noteEntries.count { allRead.fulfill() }
        }
        await fulfillment(of: [allRead], timeout: 10)
        let embeds = noteEntries.flatMap { entry in LivePreviewPictureShapes.pictureEmbeds(of: entry.block) }
        XCTAssertEqual(try XCTUnwrap(shapes.aspectRatio(of: embeds[0])), 0.75, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(shapes.aspectRatio(of: embeds[1])), 4, accuracy: 0.01)
        XCTAssertNil(shapes.aspectRatio(of: embeds[2]))
        XCTAssertNil(shapes.picture(of: embeds[2]))
    }

    /// An edit starts the reading again, and the blocks of the pictures already found must still be told of: their lines
    /// would keep the guessed room.
    func testAReadingStartedAgainStillTellsOfThePicturesFoundBefore() async throws {
        let vault = try TemporaryVault.make(prefix: "LivePreviewPictureShapes", for: self)
        try writePicture(width: 30, height: 40, to: vault.root.appendingPathComponent("First.png"))
        try writePicture(width: 30, height: 40, to: vault.root.appendingPathComponent("Second.png"))
        let noteEntries = entries(of: "![[First.png]]\n\n![[Second.png]]\n")
        let shapes = LivePreviewPictureShapes()
        let secondIsAskedFor = expectation(description: "The first picture was found")
        let heldEnvironment = LivePreviewEnvironment(root: vault.root, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
                                                 resolve: { target, _ in
            if target == "Second.png" {
                secondIsAskedFor.fulfill()
                for await _ in AsyncStream<Void>.makeStream().stream {} // Until this reading is given up.
            }
            return try? VaultPath(target)
        }, open: { _ in }, follow: { _, _ in }, updateProperties: nil)
        shapes.read(in: noteEntries, from: 0, textRevision: 1, environment: heldEnvironment) { _ in XCTFail("This reading was given up.") }
        await fulfillment(of: [secondIsAskedFor], timeout: 10)

        let allRead = expectation(description: "Both blocks were told of")
        shapes.read(in: noteEntries, from: 0, textRevision: 2, environment: environment(root: vault.root)) { keys in
            XCTAssertEqual(keys, Set(noteEntries.map(\.key)))
            allRead.fulfill()
        }
        await fulfillment(of: [allRead], timeout: 10)
    }

    func testAPictureWithoutAFileIsLookedForAgainOnlyOnceTheIndexChanges() async throws {
        let vault = try TemporaryVault.make(prefix: "LivePreviewPictureShapes", for: self)
        try writePicture(width: 30, height: 40, to: vault.root.appendingPathComponent("Later.png"))
        let shapes = LivePreviewPictureShapes()
        var lookups = 0
        /// Reads the note as it is after an edit, and waits until its new picture has been looked for.
        func read(_ source: String, textRevision: Int, indexVersion: Int, isFound: Bool) async throws {
            let noteEntries = entries(of: source)
            var environment = LivePreviewEnvironment(root: vault.root, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
                                                     resolve: { target, _ in
                if target == "Later.png" { lookups += 1 }
                return target == "Later.png" && isFound ? try? VaultPath(target) : nil
            }, open: { _ in }, follow: { _, _ in }, updateProperties: nil)
            environment.indexVersion = indexVersion
            var isRead = false
            shapes.read(in: noteEntries, from: 0, textRevision: textRevision, environment: environment) { keys in
                if keys.contains(noteEntries[noteEntries.count - 1].key) { isRead = true }
            }
            try await waitUntil("the last picture was looked for") { isRead }
        }
        try await read("![[Later.png]]\n", textRevision: 1, indexVersion: 1, isFound: false)
        try await read("![[Later.png]]\n\n![[Other.png]]\n", textRevision: 2, indexVersion: 1, isFound: false)
        XCTAssertEqual(lookups, 1, "An edit alone brings no file.")
        try await read("![[Later.png]]\n\n![[Other.png]]\n", textRevision: 2, indexVersion: 2, isFound: true)
        XCTAssertEqual(lookups, 2)
        let embed = LivePreviewPictureShapes.pictureEmbeds(of: entries(of: "![[Later.png]]\n")[0].block)[0]
        XCTAssertEqual(try XCTUnwrap(shapes.aspectRatio(of: embed)), 0.75, accuracy: 0.01, "The file came, and the index with it.")
    }

    // MARK: Ahead of the scroll

    func testThePicturesDecodedAheadAreTheNextOnesInTheDirectionOfTheScroll() {
        let source = (1...8).map { number in "![[\(number).png]]\n\nText\n\n---\n" }.joined(separator: "\n")
        let noteEntries = entries(of: source)
        func targets(_ viewport: NSRange, movingUp: Bool) -> [String] {
            LivePreviewPictureLookahead.blocksAhead(of: viewport, movingUp: movingUp, in: noteEntries)
                .flatMap { entry in LivePreviewPictureShapes.pictureEmbeds(of: entry.block) }.map(\.target)
        }
        let text = source as NSString
        let fourthAndFifth = NSUnionRange(text.range(of: "![[4.png]]"), text.range(of: "![[5.png]]"))
        XCTAssertEqual(targets(fourthAndFifth, movingUp: false), ["6.png", "7.png", "8.png"])
        XCTAssertEqual(targets(fourthAndFifth, movingUp: true), ["3.png", "2.png", "1.png"])
        XCTAssertEqual(targets(NSRange(location: 0, length: 4), movingUp: true), [])
        XCTAssertEqual(targets(NSRange(location: text.length - 1, length: 1), movingUp: false), [])
    }

    /// Its view was made in the frame the photo came in, which then took too long.
    func testTheViewOfTheNextPictureIsAskedForOnceItIsDecodedAndOnlyWhileScrolling() async throws {
        let vault = try TemporaryVault.make(prefix: "LivePreviewPictureShapes", for: self)
        for number in 1...4 { try writePicture(width: 30, height: 40, to: vault.root.appendingPathComponent("\(number).png")) }
        let source = (1...4).map { number in "![[\(number).png]]\n\nText\n" }.joined(separator: "\n")
        let noteEntries = entries(of: source), text = source as NSString
        let shapes = LivePreviewPictureShapes(), environment = environment(root: vault.root)
        var toldKeys: Set<LivePreviewBlockKey> = []
        shapes.read(in: noteEntries, from: 0, textRevision: 1, environment: environment) { keys in toldKeys.formUnion(keys) }
        try await waitUntil("the shapes are read") { toldKeys.count == noteEntries.count }

        let lookahead = LivePreviewPictureLookahead()
        var asked: [LivePreviewBlockKey] = []
        func show(_ name: String) {
            lookahead.viewportMoved(to: text.range(of: "![[\(name).png]]"), in: noteEntries, shapes: shapes, environment: environment,
                                    place: .init(displayScale: 1, device: .mac)) { key in
                let embed = LivePreviewPictureShapes.pictureEmbeds(of: noteEntries[noteEntries.firstIndex { entry in entry.key == key } ?? 0].block)[0]
                XCTAssertNotNil(LivePreviewInlinePictures.lastDecodedThumbnail(of: embed, in: vault.root, from: nil), "Its picture is decoded.")
                asked.append(key)
            }
        }
        show("1")
        try await waitUntil("the pictures after the first are decoded") {
            (1...3).allSatisfy { index in
                let embed = LivePreviewPictureShapes.pictureEmbeds(of: noteEntries[index].block)[0]
                return LivePreviewInlinePictures.lastDecodedThumbnail(of: embed, in: vault.root, from: nil) != nil
            }
        }
        XCTAssertEqual(asked, [], "A note just opened has not scrolled.")
        show("2")
        try await waitUntil("the view after the second is asked for") { asked == [noteEntries[2].key] }
        show("1")
        show("3")
        try await waitUntil("the view after the third is asked for") { asked.last == noteEntries[3].key }
        XCTAssertEqual(asked, [noteEntries[2].key, noteEntries[3].key], "What the scroll turned away from is not.")
    }

    /// Two photos on a line are squares on the phone: decoded as wide as the column, they were decoded again as they came.
    func testThePhonesGridIsDecodedAheadAsTiles() async throws {
        let vault = try TemporaryVault.make(prefix: "LivePreviewPictureShapes", for: self)
        for number in 1...3 { try writePicture(width: 400, height: 300, to: vault.root.appendingPathComponent("\(number).png")) }
        let noteEntries = entries(of: "![[1.png]]\n\n![[2.png]] ![[3.png]]\n")
        let shapes = LivePreviewPictureShapes(), environment = environment(root: vault.root)
        var toldKeys: Set<LivePreviewBlockKey> = []
        shapes.read(in: noteEntries, from: 0, textRevision: 1, environment: environment) { keys in toldKeys.formUnion(keys) }
        try await waitUntil("the shapes are read") { toldKeys.count == noteEntries.count }

        let lookahead = LivePreviewPictureLookahead()
        func decodedTile(_ name: String) -> ReadingThumbnail? {
            ReadingImageCache.shared.lastThumbnail(for: vault.root.appendingPathComponent(name), kind: .tile, displayPixelWidth: 200)
        }
        lookahead.viewportMoved(to: NSRange(location: 0, length: 3), in: noteEntries, shapes: shapes, environment: environment,
                                place: .init(displayScale: 1, blockWidth: 204, device: .phone))
        try await waitUntil("both squares of 100 points are decoded") { decodedTile("2.png") != nil && decodedTile("3.png") != nil }
        let embed = LivePreviewPictureShapes.pictureEmbeds(of: noteEntries[1].block)[0]
        XCTAssertEqual(PictureGridFindings.picture(for: LivePreviewImageLineView.gridSource(for: embed, in: environment))?.path, try VaultPath("2.png"),
                       "The tile starts with its picture.")
        XCTAssertNil(LivePreviewInlinePictures.lastDecodedThumbnail(of: embed, in: vault.root, from: nil), "Not decoded a second time as a block.")
    }

    // MARK: One decode

    /// Holds a decode until it is opened, or given up.
    private struct Gate: Sendable {
        private let passage = AsyncStream<Void>.makeStream()
        func open() { passage.continuation.finish() }
        func pass() async throws {
            for await _ in passage.stream {}
            try Task.checkCancellation()
        }
    }

    private func waitForWaiters(_ count: Int, of key: String, in decodes: PictureDecodesUnderWay) async throws {
        try await waitUntil("\(count) wait for the picture") { decodes.waiterCount(for: key) == count }
    }

    func testAPictureAskedForTwiceAtOnceIsDecodedOnce() async throws {
        let decodes = PictureDecodesUnderWay()
        let decodeCount = Mutex(0)
        let gate = Gate()
        let thumbnail = ReadingThumbnail(image: try image(width: 4, height: 4), aspectRatio: 1, isEditableDrawing: false)
        let decode: @Sendable () async throws -> ReadingThumbnail = {
            decodeCount.withLock { count in count += 1 }
            try await gate.pass()
            return thumbnail
        }
        async let first = decodes.thumbnail(for: "photo", decode: decode)
        async let second = decodes.thumbnail(for: "photo", decode: decode)
        try await waitForWaiters(2, of: "photo", in: decodes)
        gate.open()
        let images = try await [first.image, second.image]
        XCTAssertTrue(images[0] === images[1])
        XCTAssertEqual(decodeCount.withLock { count in count }, 1)
        _ = try await decodes.thumbnail(for: "photo", decode: decode)
        XCTAssertEqual(decodeCount.withLock { count in count }, 2, "A decode that ended is not kept here.")
    }

    /// The decode ahead is given up as the picture's own view starts to wait for it: the view must get its picture.
    func testADecodeGoesOnForTheOneStillWaiting() async throws {
        let decodes = PictureDecodesUnderWay()
        let gate = Gate()
        let thumbnail = ReadingThumbnail(image: try image(width: 4, height: 4), aspectRatio: 1, isEditableDrawing: false)
        let ahead = Task { try await decodes.thumbnail(for: "photo") { try await gate.pass(); return thumbnail } }
        try await waitForWaiters(1, of: "photo", in: decodes)
        let view = Task { try await decodes.thumbnail(for: "photo") { throw CocoaError(.fileReadUnknown) } }
        try await waitForWaiters(2, of: "photo", in: decodes)
        ahead.cancel()
        try await waitForWaiters(1, of: "photo", in: decodes)
        gate.open()
        let shown = try await view.value
        XCTAssertTrue(shown.image === thumbnail.image)
    }

    func testADecodeNobodyWaitsForIsGivenUp() async throws {
        let decodes = PictureDecodesUnderWay()
        let gate = Gate()
        let wasGivenUp = expectation(description: "The abandoned decode was given up")
        let thumbnail = ReadingThumbnail(image: try image(width: 4, height: 4), aspectRatio: 1, isEditableDrawing: false)
        let abandoned = Task {
            try await decodes.thumbnail(for: "photo") {
                do { try await gate.pass() } catch { wasGivenUp.fulfill(); throw error }
                return thumbnail
            }
        }
        try await waitForWaiters(1, of: "photo", in: decodes)
        abandoned.cancel()
        await fulfillment(of: [wasGivenUp], timeout: 10)
        XCTAssertEqual(decodes.waiterCount(for: "photo"), 0)
    }
}
