/**
 * File: FileTreeFileRowLabelTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: A note with an icon of its own lines up with the notes around it in the file list: on a phone its icon
 *              takes the file icon's slot and its name begins where theirs do; beside a document the names line up too.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI

/// Reported 2026-12-11: a note with an icon was "not aligned with other notes above it with the default icon".
@MainActor
final class FileTreeFileRowLabelTests: XCTestCase {
    private let rowSize = CGSize(width: 320, height: 44)
    private let scale: CGFloat = 4

    func testOnAPhoneANotesIconTakesTheFileIconsSlotAndItsNameLinesUpWithTheOthers() throws {
        let defaultNameStart = try nameStart(noteIcon: nil, isCompactList: true)
        for icon in [NoteIcon.emoji("🧲"), .symbol(systemName: "star")] {
            XCTAssertEqual(try nameStart(noteIcon: icon, isCompactList: true), defaultNameStart, accuracy: 0.5,
                           "The name of a note with the icon \(icon) begins where a note's with the file icon does")
            let (start, end) = try iconSpan(noteIcon: icon, isCompactList: true)
            XCTAssertGreaterThanOrEqual(start, FileTreeRowLabel<EmptyView, EmptyView>.markerWidth,
                                        "The icon \(icon) is drawn in the file icon's slot, not in the chevron's")
            XCTAssertLessThan(end, defaultNameStart)
        }
    }

    func testBesideADocumentANotesIconStaysInTheChevronsSlotAndNamesLineUp() throws {
        let defaultNameStart = try nameStart(noteIcon: nil, isCompactList: false)
        XCTAssertLessThan(defaultNameStart, 24, "No file icon before the name beside a document")
        let icon = NoteIcon.emoji("🧲")
        XCTAssertEqual(try nameStart(noteIcon: icon, isCompactList: false), defaultNameStart, accuracy: 0.5)
        let (_, end) = try iconSpan(noteIcon: icon, isCompactList: false)
        XCTAssertLessThanOrEqual(end, FileTreeRowLabel<EmptyView, EmptyView>.markerWidth + 0.5)
    }

    // MARK: Helpers

    /// Where the name's ink begins, in points: the first column that differs between the row with and without its name.
    private func nameStart(noteIcon: NoteIcon?, isCompactList: Bool) throws -> CGFloat {
        let named = try pixels(of: row(noteIcon: noteIcon, isCompactList: isCompactList, name: "Name"))
        let unnamed = try pixels(of: row(noteIcon: noteIcon, isCompactList: isCompactList, name: ""))
        return try XCTUnwrap(differingColumns(named, unnamed).first) / scale
    }

    /// The columns, in points, the icon's ink takes: those that differ between the row with and without an icon of its
    /// own, both without a name, left of the file icon's slot's end.
    private func iconSpan(noteIcon: NoteIcon, isCompactList: Bool) throws -> (CGFloat, CGFloat) {
        let withIcon = try pixels(of: row(noteIcon: noteIcon, isCompactList: isCompactList, name: ""))
        let withoutIcon = try pixels(of: row(noteIcon: nil, isCompactList: isCompactList, name: ""))
        let columns = differingColumns(withIcon, withoutIcon)
        return (try XCTUnwrap(columns.first) / scale, try XCTUnwrap(columns.last) / scale)
    }

    private func row(noteIcon: NoteIcon?, isCompactList: Bool, name: String) -> some View {
        FileTreeFileRowLabel(depth: 0, listSymbol: "doc.text", noteIcon: noteIcon, isCompactList: isCompactList) {
            Text(verbatim: name)
        } trailing: {
            EmptyView()
        }
        .frame(width: rowSize.width, height: rowSize.height)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private struct Picture {
        let width: Int
        let height: Int
        let bytes: [UInt8]
    }

    private func pixels(of view: some View) throws -> Picture {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        let image = try XCTUnwrap(renderer.cgImage)
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return Picture(width: width, height: height, bytes: bytes)
    }

    /// The pixel columns in which the two pictures differ, left to right.
    private func differingColumns(_ first: Picture, _ second: Picture) -> [CGFloat] {
        guard first.width == second.width, first.height == second.height else { return [] }
        return (0..<first.width).filter { column in
            (0..<first.height).contains { row in
                let offset = (row * first.width + column) * 4
                return (0..<3).contains { channel in abs(Int(first.bytes[offset + channel]) - Int(second.bytes[offset + channel])) > 24 }
            }
        }.map { CGFloat($0) }
    }
}
