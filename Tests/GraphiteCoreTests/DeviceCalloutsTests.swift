/**
 * File: DeviceCalloutsTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Callouts written for one device start open on that device and folded on the others.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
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

    func testAPictureInAnotherDevicesStepsNamesThatCalloutToOpen() {
        let text = "> [!iphone]- iPhone\n> ![[phone.png]]\n\n> [!mac]- Mac\n> ![[mac.png]]\n"
        let location = (text as NSString).range(of: "![[mac.png]]").location
        XCTAssertEqual(CalloutFoldKeys.collapsedCalloutKeys(hiding: location, in: text, calloutExpansion: [:], device: .iphone), ["mac|Mac"])
        XCTAssertEqual(CalloutFoldKeys.collapsedCalloutKeys(hiding: location, in: text, calloutExpansion: [:], device: .mac), [])
    }
}
