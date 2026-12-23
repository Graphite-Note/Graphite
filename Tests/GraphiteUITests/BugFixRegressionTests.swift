import XCTest
import PDFKit
import SwiftUI
import GraphiteApple
@testable import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Edge cases found in a review of the whole app, each of which went wrong before.
@MainActor
final class BugFixRegressionTests: XCTestCase {
    // MARK: Font sizes

    /// A plugin's `baseFontSize` of 1e20, or a pinch's scale near 1e18, stopped the app:
    /// a number past `Int`'s range was made whole before it was clamped.
    func testHugeFontSizesAreClampedInsteadOfStoppingTheApp() {
        XCTAssertEqual(NoteFontSize.clamped(1e20), NoteFontSize.adjustableRange.upperBound)
        XCTAssertEqual(NoteFontSize.clamped(-1e20), NoteFontSize.adjustableRange.lowerBound)
        XCTAssertEqual(NoteFontSize.clamped(Double.nan), NoteFontSize.defaultSize)
        XCTAssertEqual(NoteFontSize.size(afterPinchingBy: 1e18, from: 16), NoteFontSize.adjustableRange.upperBound)
    }

    // MARK: Properties

    /// Obsidian takes `Tags` and `tags` for one property; adding the second made two keys.
    func testAPropertyNameDifferingOnlyInCaseIsTaken() {
        var editing = PropertyListEditing()
        let parsed = [NoteProperty(key: "tags", value: .list(["a"]))]
        XCTAssertNil(editing.adding("Tags", parsedProperties: parsed))
        XCTAssertNotNil(editing.adding("Status", parsedProperties: parsed))
    }

    // MARK: The Mac's PDF view

    /// Switching tabs made the Mac's PDF view again at the top of the current page at best;
    /// it now comes back to the same place on the page, as the iPad does.
    func testTheMacPDFViewComesBackToItsPlaceOnThePage() async throws {
        let directory = try TemporaryVault.make(prefix: "MacPlace", for: self).root
        let location = try PerformanceBenchmarkTests.makeLecturePDF(at: directory.appendingPathComponent("Lecture.pdf"), pageCount: 20)
        let session = try await PDFSession.open(location)
        session.keptPlace = PDFPagePlace(pageIndex: 7, fractionFromTop: 0.5)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        window.contentView = NSHostingView(rootView: GraphitePDFView(session: session, input: PDFAnnotationInput(isEnabled: false, drawsWithFinger: false, showsToolPicker: false)))
        var place: PDFPagePlace?
        for _ in 0..<200 {
            window.contentView?.layoutSubtreeIfNeeded()
            place = session.livePlace?()
            if place != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let shownPlace = try XCTUnwrap(place, "The view tells where it is once laid out")
        XCTAssertEqual(shownPlace.pageIndex, 7)
        XCTAssertEqual(shownPlace.fractionFromTop, 0.5, accuracy: 0.1)
    }
}
