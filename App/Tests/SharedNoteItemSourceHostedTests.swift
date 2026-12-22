/**
 * File: SharedNoteItemSourceHostedTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: What the iPhone's and iPad's share sheet hands on of a shared note: its file to what takes files, its
 *              Markdown as text to an app that takes text.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
@testable import GraphiteUI

@MainActor
final class SharedNoteItemSourceHostedTests: XCTestCase {
    private let location = URL(fileURLWithPath: "/Vault/Trip.md")
    private let saveToFiles = UIActivity.ActivityType("com.apple.DocumentManagerUICore.SaveToFiles")
    private let reminders = UIActivity.ActivityType("com.apple.reminders.sharingextension")

    private func item(for activityType: UIActivity.ActivityType?, text: String?) -> Any? {
        let source = SharedNoteItemSource(parcel: SharedNoteParcel(form: .markdownFile, location: location, text: text, temporaryFolder: nil))
        let controller = UIActivityViewController(activityItems: [source], applicationActivities: nil)
        return source.activityViewController(controller, itemForActivityType: activityType)
    }

    func testWhatTakesFilesGetsTheFile() {
        for activityType in [nil, .airDrop, .mail, .message, .print, saveToFiles] {
            XCTAssertEqual(item(for: activityType, text: "Trip") as? URL, location, activityType?.rawValue ?? "the sheet's own preview")
        }
    }

    /// Reminders made an empty reminder of an item whose first type was the file, and a link to the file of the file alone.
    func testAnAppThatTakesTextGetsTheMarkdownFirstAndTheFileWithIt() async throws {
        for activityType in [reminders, .copyToPasteboard] {
            let provider = try XCTUnwrap(item(for: activityType, text: "Three **days**") as? NSItemProvider)
            XCTAssertEqual(provider.registeredTypeIdentifiers, ["public.utf8-plain-text", SharedNoteParcel.markdownType.identifier])
            let text = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: String.self) { text, _ in continuation.resume(returning: text) }
            }
            XCTAssertEqual(text, "Three **days**")
        }
    }

    func testAZIPOrAPDFIsAlwaysAFile() {
        XCTAssertEqual(item(for: reminders, text: nil) as? URL, location)
    }
}
#endif
