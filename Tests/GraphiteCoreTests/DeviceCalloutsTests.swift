/**
 * File: DeviceCalloutsTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Callouts written for one device start open on that device and folded on the others, in the reading
 *              view's start and in what Read Aloud skips.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

import XCTest
@testable import GraphiteCore

final class DeviceCalloutsTests: XCTestCase {
    func testADeviceCalloutStartsOpenOnItsDeviceAndFoldedOnTheOthers() {
        for device in CalloutDevice.allCases {
            for type in ["iphone", "ipad", "mac"] {
                let expected: CalloutFolding = type == device.rawValue ? .expanded : .collapsed
                for written in [CalloutFolding.collapsed, .expanded, .notFoldable] {
                    XCTAssertEqual(CalloutFolding.starting(type: type, written: written, on: device), expected, "\(type) on \(device), written \(written)")
                }
            }
        }
    }

    func testAnyOtherCalloutStartsAsItsMarkerSays() {
        for written in [CalloutFolding.collapsed, .expanded, .notFoldable] {
            XCTAssertEqual(CalloutFolding.starting(type: "tip", written: written, on: .iphone), written)
            XCTAssertEqual(CalloutFolding.starting(type: "iphones", written: written, on: .iphone), written)
        }
    }

    func testTheTypeIsReadWhateverItsCase() throws {
        let header = try XCTUnwrap(MarkdownQuoteSyntax.calloutHeader(in: "> [!iPhone]- iPhone"))
        XCTAssertEqual(CalloutDevice(calloutType: header.type), .iphone)
        XCTAssertEqual(header.title, "iPhone")
    }

    func testReadAloudReadsTheStepsOfTheDeviceInHandOnly() {
        let text = "Make a note:\n\n> [!iphone]- iPhone\n> Tap New Note.\n\n> [!ipad]- iPad\n> Tap New.\n\n> [!mac]- Mac\n> Press ⌘N.\n"
        let source = text as NSString
        let hidden = ReadAloudFolding.hiddenRanges(in: text, foldedKeys: [], calloutExpansion: [:], device: .iphone)
        XCTAssertEqual(hidden, [source.range(of: "> Tap New.\n"), source.range(of: "> Press ⌘N.\n")])
        let opened = ReadAloudFolding.hiddenRanges(in: text, foldedKeys: [], calloutExpansion: ["mac|Mac": true], device: .iphone)
        XCTAssertEqual(opened, [source.range(of: "> Tap New.\n")], "The Mac's steps, opened by the reader, are read too.")
    }

    func testAPictureInAnotherDevicesStepsNamesThatCalloutToOpen() {
        let text = "> [!iphone]- iPhone\n> ![[phone.png]]\n\n> [!mac]- Mac\n> ![[mac.png]]\n"
        let location = (text as NSString).range(of: "![[mac.png]]").location
        XCTAssertEqual(ReadAloudFolding.collapsedCalloutKeys(hiding: location, in: text, calloutExpansion: [:], device: .iphone), ["mac|Mac"])
        XCTAssertEqual(ReadAloudFolding.collapsedCalloutKeys(hiding: location, in: text, calloutExpansion: [:], device: .mac), [])
    }
}
