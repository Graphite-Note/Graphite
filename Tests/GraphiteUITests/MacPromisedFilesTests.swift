/**
 * File: MacPromisedFilesTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Files another Mac app promises, as Photos and Mail drag theirs, are asked for while the drop is performed: AppKit
 *              raises an exception for a view that asks after it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteTestSupport
@testable import GraphiteUI

/// Stands in for the apps that keep their promises: only a drag of the window server's makes them do so. Says of each promise
/// whether it was asked for during the drop.
@MainActor
final class PromiseKeeper {
    /// Set by the test around the call AppKit makes for a drop.
    var isDropPerformed = false
    private(set) var askedDuringDrop: [Bool] = []
    /// Nil for a promise that brings no file.
    var fileContents: Data?

    private typealias Reader = @convention(block) (URL, (any Error)?) -> Void

    init(fileContents: Data?, for testCase: XCTestCase) throws {
        self.fileContents = fileContents
        let selector = #selector(NSFilePromiseReceiver.receivePromisedFiles(atDestination:options:operationQueue:reader:))
        let method = try XCTUnwrap(class_getInstanceMethod(NSFilePromiseReceiver.self, selector))
        typealias Asked = @convention(block) (NSFilePromiseReceiver, URL, NSDictionary, OperationQueue, @escaping Reader) -> Void
        let keeps: Asked = { [weak self] _, folder, _, _, reader in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.askedDuringDrop.append(self.isDropPerformed)
                let location = folder.appendingPathComponent("Sunset \(self.askedDuringDrop.count).png")
                guard let fileContents = self.fileContents else { return reader(location, CocoaError(.fileNoSuchFile)) }
                do {
                    try fileContents.write(to: location)
                    reader(location, nil)
                } catch { reader(location, error) }
            }
        }
        let systems = method_setImplementation(method, imp_implementationWithBlock(keeps))
        testCase.addTeardownBlock { @MainActor in method_setImplementation(method, systems) }
    }

    /// Calls what takes the drop as AppKit does.
    func perform<Outcome>(_ drop: () -> Outcome) -> Outcome {
        isDropPerformed = true
        defer { isDropPerformed = false }
        return drop()
    }

    /// A pasteboard with pictures promised by another app.
    static func pasteboard(promising providers: [NSFilePromiseProvider], for testCase: XCTestCase) -> NSPasteboard {
        let pasteboard = NSPasteboard.withUniqueName()
        testCase.addTeardownBlock { @MainActor in pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.writeObjects(providers))
        return pasteboard
    }
}

/// Names the promised file for the pasteboard; `PromiseKeeper` writes it.
final class PromisedPictureName: NSObject, NSFilePromiseProviderDelegate {
    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { "Sunset.png" }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo location: URL, completionHandler: @escaping ((any Error)?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class MacPromisedFilesTests: XCTestCase {
    private let naming = PromisedPictureName()

    private func twoPromisedPictures() -> NSPasteboard {
        PromiseKeeper.pasteboard(promising: (0..<2).map { _ in NSFilePromiseProvider(fileType: "public.png", delegate: naming) }, for: self)
    }

    /// The files were asked for by a task that ran once the drop was over: a photo dragged from Photos onto a note ended the app.
    func testPhotosDroppedOnANoteAreAskedForDuringTheDrop() async throws {
        let keeper = try PromiseKeeper(fileContents: Data("png".utf8), for: self)
        let fixture = try await MacMarkdownEditorFixture(text: "# Note\n\nA line.\n")
        defer { fixture.tearDown() }
        var insertedNames: [String] = []
        fixture.textView.insertAttachment = { _, stem, fileExtension, _ in insertedNames.append(stem + "." + fileExtension) }
        let info = PasteboardDraggingInfo(pasteboard: twoPromisedPictures(), window: fixture.window, location: NSPoint(x: 100, y: 100))

        XCTAssertTrue(keeper.perform { fixture.textView.performDragOperation(info) })

        try await waitUntil("both pictures are in the note") { insertedNames.count == 2 }
        XCTAssertEqual(insertedNames, ["Sunset 1.png", "Sunset 2.png"])
        XCTAssertEqual(keeper.askedDuringDrop, [true, true])
    }

    /// The same for the file list, whose drops go through `takeFiles`.
    func testPhotosDroppedOnTheFileListAreAskedForDuringTheDrop() async throws {
        let keeper = try PromiseKeeper(fileContents: Data("png".utf8), for: self)
        let pasteboard = twoPromisedPictures()
        var importedNames: [String]?

        XCTAssertTrue(keeper.perform {
            MacDroppedFiles.takeFiles(on: pasteboard) { batch in
                importedNames = batch.locations.map(\.lastPathComponent)
                batch.discard()
            }
        })

        try await waitUntil("both pictures are imported") { importedNames != nil }
        XCTAssertEqual(importedNames, ["Sunset 1.png", "Sunset 2.png"])
        XCTAssertEqual(keeper.askedDuringDrop, [true, true])
    }
}
#endif
