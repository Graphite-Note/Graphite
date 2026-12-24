/**
 * File: UiLivePreviewEmbedContinuityTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: A Live Preview embed made again shows its picture in its first frame, keeps its top in place as it grows, and
 *              follows a changed file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// A Live Preview embed keeps showing its drawing when its view is made again (scrolled
/// back into view, or the cursor leaving its line), and a changed file reaches the rendered
/// blocks in place rather than rebuilding them: rebuilt views blanked every drawing in the
/// note for a few frames after each save.
@MainActor
final class UiLivePreviewEmbedContinuityTests: XCTestCase {
    private var vault: URL!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "EmbedContinuity", for: self).root
    }

    private func writeRedPNG(named name: String) throws -> URL {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: 80, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 80, height: 40))
        let location = vault.appendingPathComponent(name)
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(location as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return location
    }

    /// The red, green and blue bytes of one pixel, counted from the top-left corner.
    private func colorComponents(of image: CGImage, x pixelColumn: Int, y pixelRow: Int) throws -> [UInt8] {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: -pixelColumn, y: pixelRow - image.height + 1, width: image.width, height: image.height))
        let pixelBytes = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: 4)
        return (0..<3).map { componentIndex in pixelBytes[componentIndex] }
    }

    private func embedBlock(_ markdown: String) throws -> (block: LivePreviewBlock, embed: EmbedReference) {
        let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: markdown as NSString).first)
        guard case .embed(let embed) = block.kind else { throw XCTSkip("The scanner did not find an embed in \(markdown).") }
        return (block, embed)
    }

    /// A lookup that never ends, as the index can be slow to answer: what the view draws
    /// in its first frame cannot come from it.
    private func environment(drawingVersion: Int = 0) -> LivePreviewEnvironment {
        LivePreviewEnvironment(root: vault, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: drawingVersion,
                               resolve: { _, _ in
                                   try? await Task.sleep(for: .seconds(3_600))
                                   return nil
                               },
                               open: { _ in }, follow: { _, _ in }, updateProperties: nil)
    }

    /// The first frame of a new view of the block, 300 points wide.
    private func firstFrame(of block: LivePreviewBlock) throws -> CGImage {
        let renderer = ImageRenderer(content: LivePreviewWidgetView(block: block, environment: environment(), revealSource: {}, reportHeight: { _ in })
            .frame(width: 300))
        renderer.scale = 1
        return try XCTUnwrap(renderer.cgImage)
    }

    func testANewViewOfAnEmbedShownBeforeDrawsItsPictureInItsFirstFrame() async throws {
        let location = try writeRedPNG(named: "Diagram.png")
        let (block, embed) = try embedBlock("![[Diagram.png]]")
        // What an earlier view of the embed left behind: the decoded picture and where it was found.
        _ = try await ReadingImageCache.shared.thumbnail(for: location, kind: .block, displayPixelWidth: nil)
        LivePreviewEmbedImageLocations.remember(.init(path: try VaultPath("Diagram.png"), location: location), for: embed, in: vault)

        let rendered = try firstFrame(of: block)
        // The picture fills the column beside the source button, two to one, under 4 points of padding.
        XCTAssertGreaterThan(rendered.height, 100, "The first frame shows a progress indicator rather than the picture.")
        let middle = try colorComponents(of: rendered, x: 100, y: rendered.height / 2)
        XCTAssertGreaterThan(middle[0], 200)
        XCTAssertLessThan(middle[1], 60)
        XCTAssertLessThan(middle[2], 60)
    }

    /// A block that has grown past the room the text made for it keeps its top in place: it was centred over that room, so
    /// the heading of the properties flew across the rows as they opened.
    func testABlockTallerThanItsRoomKeepsItsTopWhereItIs() async throws {
        let location = try writeRedPNG(named: "Grown.png")
        let (block, embed) = try embedBlock("![[Grown.png]]")
        _ = try await ReadingImageCache.shared.thumbnail(for: location, kind: .block, displayPixelWidth: nil)
        LivePreviewEmbedImageLocations.remember(.init(path: try VaultPath("Grown.png"), location: location), for: embed, in: vault)
        // The picture is 150 points tall; its room is 60, drawn in the middle of 200.
        let content = LivePreviewWidgetView(block: block, environment: environment(), revealSource: {}, reportHeight: { _ in })
            .frame(width: 300, height: 60).frame(width: 300, height: 200)
        let renderer = ImageRenderer(content: content.background(.white))
        renderer.scale = 1
        let rendered = try XCTUnwrap(renderer.cgImage)
        let aboveTheRoom = try colorComponents(of: rendered, x: 150, y: 50)
        XCTAssertGreaterThan(aboveTheRoom[1], 200, "Nothing is drawn above the room's top at 70 points.")
        let belowTheRoom = try colorComponents(of: rendered, x: 150, y: 190)
        XCTAssertLessThan(belowTheRoom[1], 60, "What does not fit goes down.")
    }

    /// The counterpart: an embed never shown has nothing to show while it is looked up.
    func testAnEmbedNotShownBeforeWaitsForItsLookup() async throws {
        let location = try writeRedPNG(named: "Unseen.png")
        _ = try await ReadingImageCache.shared.thumbnail(for: location, kind: .block, displayPixelWidth: nil)
        let (block, _) = try embedBlock("![[Unseen.png]]")

        let rendered = try firstFrame(of: block)
        XCTAssertLessThan(rendered.height, 100)
        let middle = try colorComponents(of: rendered, x: 100, y: rendered.height / 2)
        XCTAssertLessThan(middle[0], 200, "An embed never shown drew a picture before its lookup ended.")
    }

    func testAnEmbedThatNoLongerFindsItsImageForgetsIt() throws {
        let (_, embed) = try embedBlock("![[Removed.png]]")
        let foundImage = LivePreviewEmbedImageLocations.FoundImage(path: try VaultPath("Removed.png"), location: vault.appendingPathComponent("Removed.png"))
        LivePreviewEmbedImageLocations.remember(foundImage, for: embed, in: vault)
        XCTAssertEqual(LivePreviewEmbedImageLocations.foundImage(for: embed, in: vault), foundImage)

        let otherVault = vault.appendingPathComponent("Other")
        XCTAssertNil(LivePreviewEmbedImageLocations.foundImage(for: embed, in: otherVault), "Another vault's embed of the same name found this image.")

        LivePreviewEmbedImageLocations.forget(embed, in: vault)
        XCTAssertNil(LivePreviewEmbedImageLocations.foundImage(for: embed, in: vault))
    }

    /// A view's lookup given up (its task cancelled as SwiftUI discards or remakes the view) leaves where the picture was
    /// found for the other views of the same embed; an unreadable file is forgotten, and a read one remembered.
    func testALookupGivenUpLeavesThePictureFoundForTheOtherViewsOfTheEmbed() async throws {
        let location = try writeRedPNG(named: "Shared.png")
        let (_, embed) = try embedBlock("![[Shared.png]]")
        let path = try VaultPath("Shared.png")
        let foundImage = LivePreviewEmbedImageLocations.FoundImage(path: path, location: location)
        LivePreviewEmbedImageLocations.remember(foundImage, for: embed, in: vault)

        // A width never decoded before, so the cache decodes rather than answering from what it kept.
        let givenUpLookup = Task { @MainActor [vault] in
            await LivePreviewEmbedImageLocations.lookUpPicture(for: embed, path: path, location: location, in: try XCTUnwrap(vault), displayPixelWidth: 37)
        }
        givenUpLookup.cancel()
        guard case .givenUp = try await givenUpLookup.value else { return XCTFail("A cancelled lookup decoded the picture or called it unreadable.") }
        XCTAssertEqual(LivePreviewEmbedImageLocations.foundImage(for: embed, in: vault), foundImage, "A lookup given up forgot where the picture is.")

        guard case .found = await LivePreviewEmbedImageLocations.lookUpPicture(for: embed, path: path, location: location, in: vault, displayPixelWidth: 37) else {
            return XCTFail("The picture was not read.")
        }
        let brokenLocation = vault.appendingPathComponent("Broken.png")
        try Data("not a picture".utf8).write(to: brokenLocation)
        let (_, brokenEmbed) = try embedBlock("![[Broken.png]]")
        LivePreviewEmbedImageLocations.remember(.init(path: try VaultPath("Broken.png"), location: brokenLocation), for: brokenEmbed, in: vault)
        guard case .unreadable = await LivePreviewEmbedImageLocations.lookUpPicture(for: brokenEmbed, path: try VaultPath("Broken.png"), location: brokenLocation,
                                                                                    in: vault, displayPixelWidth: 37) else {
            return XCTFail("A file that is not a picture was read.")
        }
        XCTAssertNil(LivePreviewEmbedImageLocations.foundImage(for: brokenEmbed, in: vault), "An unreadable file stayed remembered.")
    }

    /// Two notes in different folders that each write `![](images/plan.png)` mean two pictures. Remembered by the embed alone,
    /// the second note's quotes and tasks showed the first note's picture.
    func testNotesOfDifferentFoldersRememberTheirOwnPicturesOfTheSamePath() throws {
        let (_, embed) = try embedBlock("![](images/plan.png)")
        let kitchen = try VaultPath("Kitchen/Notes.md"), garden = try VaultPath("Garden/Notes.md")
        let kitchenPlan = LivePreviewEmbedImageLocations.FoundImage(path: try VaultPath("Kitchen/images/plan.png"),
                                                                    location: vault.appendingPathComponent("Kitchen/images/plan.png"))
        LivePreviewEmbedImageLocations.remember(kitchenPlan, for: embed, in: vault, from: kitchen)
        XCTAssertEqual(LivePreviewEmbedImageLocations.foundImage(for: embed, in: vault, from: kitchen), kitchenPlan)
        XCTAssertNil(LivePreviewEmbedImageLocations.foundImage(for: embed, in: vault, from: garden), "The garden's note found the kitchen's plan.")

        LivePreviewEmbedImageLocations.forget(embed, in: vault, from: garden)
        XCTAssertEqual(LivePreviewEmbedImageLocations.foundImage(for: embed, in: vault, from: kitchen), kitchenPlan, "The garden's note forgot the kitchen's plan.")
    }

    /// The links and pictures of an embedded note are written for where that note is, as the reading view reads them: they
    /// were looked up from the note around it, so `../images/plan.png` was missing and `[[#Beds]]` scrolled the wrong note.
    func testAnEmbeddedNotesLinksAreFoundAndFollowedFromThatNote() async throws {
        let host = try VaultPath("Home.md"), garden = try VaultPath("Garden/Notes.md")
        var followed: [String] = []
        let hostEnvironment = LivePreviewEnvironment(
            root: vault, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
            resolve: { target, _ in try? host.parent.appending(target) }, open: { _ in },
            follow: { target, isWiki in followed.append("\(host.rawValue)|\(target)|\(isWiki)") }, updateProperties: nil, notePath: host,
            linksOfNote: { note in
                .init(resolve: { target, _ in try? note.parent.appending(target) },
                      follow: { target, isWiki in followed.append("\(note.rawValue)|\(target)|\(isWiki)") })
            })
        let embedded = hostEnvironment.environment(ofNoteEmbeddedAt: garden)
        XCTAssertEqual(embedded.notePath, garden)
        let foundPicture = await embedded.resolve("images/plan.png", false)
        XCTAssertEqual(foundPicture, try VaultPath("Garden/images/plan.png"))
        embedded.follow("Seeds", true)
        embedded.follow("#Beds", true)
        XCTAssertEqual(followed, ["Garden/Notes.md|Seeds|true", "Garden/Notes.md|/Garden/Notes.md#Beds|false"])

        hostEnvironment.follow("Seeds", true)
        XCTAssertEqual(followed.last, "Home.md|Seeds|true", "The note around it keeps its own links.")
    }

    /// The memory of a picture is remembered with its place, for the views kept off screen.
    func testAFoundPictureIsRememberedWithTheMemoryItTakes() async throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 400, height: 500, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let location = vault.appendingPathComponent("Counted.png")
        try ImageEncoding.pngData(from: try XCTUnwrap(context.makeImage())).write(to: location)
        let (_, embed) = try embedBlock("![[Counted.png]]")
        let note = try VaultPath("Note.md")
        _ = await LivePreviewEmbedImageLocations.lookUpPicture(for: embed, path: try VaultPath("Counted.png"), location: location, in: vault, from: note,
                                                               displayPixelWidth: nil)
        let megabytes = try XCTUnwrap(LivePreviewEmbedImageLocations.foundImage(for: embed, in: vault, from: note)?.decodedMegabytes)
        XCTAssertEqual(megabytes, 0.8, accuracy: 0.05)
    }

    #if os(macOS)
    /// A note moved to another folder while it is open means another file by the same `![](images/plan.png)`; the picture
    /// of its old folder stayed until the note was opened again.
    func testAnEmbedIsLookedUpAgainOnceItsNoteIsMoved() async throws {
        let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: "![](images/plan.png)" as NSString).first)
        var lookedUpFrom: [String] = []
        func view(ofNoteAt note: VaultPath) -> some View {
            let environment = LivePreviewEnvironment(root: vault, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
                                                     resolve: { _, _ in
                                                         lookedUpFrom.append(note.rawValue)
                                                         return nil
                                                     },
                                                     open: { _ in }, follow: { _, _ in }, updateProperties: nil, notePath: note)
            return LivePreviewWidgetView(block: block, environment: environment, revealSource: {}, reportHeight: { _ in }).frame(width: 500)
        }
        let hostingView = NSHostingView(rootView: view(ofNoteAt: try VaultPath("Kitchen/Notes.md")))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.showInvisibly()
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        try await waitUntil("the embed is looked up from its note") { lookedUpFrom.contains("Kitchen/Notes.md") }
        hostingView.rootView = view(ofNoteAt: try VaultPath("Garden/Notes.md"))
        try await waitUntil("the embed is looked up from the note's new place") { lookedUpFrom.contains("Garden/Notes.md") }
    }

    /// Counts how often each target was looked up.
    @MainActor
    private final class LookupCounter {
        var countsByTarget: [String: Int] = [:]
    }

    /// An embedded note embeds no further notes, inside its callouts either: a note whose callout embeds the note itself
    /// (or two notes that embed each other so) was read and drawn inside itself again and again, without end.
    func testANoteEmbeddedByItsOwnCalloutIsDrawnOnce() async throws {
        let callout = "> [!note] Related\n> ![[Loop.md]]"
        try Data("Opening line.\n\n\(callout)\n".utf8).write(to: vault.appendingPathComponent("Loop.md"))
        let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: callout as NSString).first)
        let lookups = LookupCounter()
        let environment = LivePreviewEnvironment(root: vault, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
                                                 resolve: { target, _ in
                                                     lookups.countsByTarget[target, default: 0] += 1
                                                     // Ends the loop a failure would be, so the test ends.
                                                     return lookups.countsByTarget[target, default: 0] < 12 ? try? VaultPath(target) : nil
                                                 },
                                                 open: { _ in }, follow: { _, _ in }, updateProperties: nil)
        let hostingView = NSHostingView(rootView: LivePreviewWidgetView(block: block, environment: environment, revealSource: {}, reportHeight: { _ in })
            .frame(width: 500))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.showInvisibly()
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        try await waitUntil("the embed inside the embedded note is looked up") { lookups.countsByTarget["Loop.md", default: 0] >= 2 }
        // Each further level would come within a few frames.
        let framesPassed = expectation(description: "Nothing tells that no level comes: the frames of two seconds pass.")
        framesPassed.isInverted = true
        await fulfillment(of: [framesPassed], timeout: 2)
        XCTAssertLessThan(lookups.countsByTarget["Loop.md", default: 0], 6, "The embedded note was drawn inside itself again.")
    }
    #endif

    func testTheRememberedImagesStartOverPastTheirLimit() throws {
        let (_, firstEmbed) = try embedBlock("![[First.png]]")
        let firstImage = LivePreviewEmbedImageLocations.FoundImage(path: try VaultPath("First.png"), location: vault.appendingPathComponent("First.png"))
        LivePreviewEmbedImageLocations.remember(firstImage, for: firstEmbed, in: vault)
        for embedNumber in 0..<LivePreviewEmbedImageLocations.maximumCount {
            let (_, embed) = try embedBlock("![[Image \(embedNumber).png]]")
            let foundImage = LivePreviewEmbedImageLocations.FoundImage(path: try VaultPath("Image \(embedNumber).png"),
                                                                       location: vault.appendingPathComponent("Image \(embedNumber).png"))
            LivePreviewEmbedImageLocations.remember(foundImage, for: embed, in: vault)
        }
        XCTAssertNil(LivePreviewEmbedImageLocations.foundImage(for: firstEmbed, in: vault), "The remembered images grew past their limit.")
    }

    /// A file changing (a drawing saved, or the note itself, whose own save the system reports
    /// back) changes only the drawing version of the blocks' signature, so the editor gives
    /// every block the new environment in place.
    func testAChangedFileChangesOnlyTheDrawingVersionOfTheSignature() {
        let beforeChange = LivePreviewWidgetSignature(environment: environment(drawingVersion: 4), accentHex: "#2d5da1", notePath: "Note.md")
        let afterChange = LivePreviewWidgetSignature(environment: environment(drawingVersion: 5), accentHex: "#2d5da1", notePath: "Note.md")
        XCTAssertEqual(beforeChange.appearance, afterChange.appearance)
        XCTAssertEqual(beforeChange.index, afterChange.index)
        XCTAssertNotEqual(beforeChange, afterChange)
    }
}
