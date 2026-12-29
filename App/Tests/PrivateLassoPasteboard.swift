/**
 * File: PrivateLassoPasteboard.swift
 * ----------------------------------
 * Layer: Tests
 * Description: A pasteboard of a hosted test's own for what the lasso and Copy Live View copy, in place of the system's.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */
#if os(iOS)
import UIKit
import XCTest
@testable import GraphiteUI

extension XCTestCase {
    /// Copies and pastes through an empty pasteboard of the test's own until the test ends. The simulator replaces the
    /// system's with the Mac's at any moment and keeps a copy between runs, which a tap on a PDF's page then offers to paste.
    @MainActor
    func usePrivateLassoPasteboard() throws {
        let pasteboard = try XCTUnwrap(UIPasteboard(name: UIPasteboard.Name("GraphiteHostedTests-\(UUID().uuidString)"), create: true))
        LassoPasteboard.pasteboard = pasteboard
        addTeardownBlock { @MainActor in
            LassoPasteboard.pasteboard = .general
            UIPasteboard.remove(withName: pasteboard.name)
        }
    }
}
#endif
