import XCTest
@testable import GraphiteUI

/// The welcome tour's pages: what each one needs to show, and which pages the Mac leaves out.
/// The hosted `WelcomeTourScreenshotTests` load each page's pictures from the app.
final class WelcomeTourContentTests: XCTestCase {
    func testEveryPageHasATitleASummaryAndPointsWithDistinctIdentifiers() {
        for page in WelcomeTourPage.allCases {
            let content = page.content
            XCTAssertFalse(content.title.isEmpty, "\(page)")
            XCTAssertFalse(content.summary.isEmpty, "\(page)")
            XCTAssertFalse(content.points.isEmpty, "\(page)")
            let identifiers = content.points.map(\.id)
            XCTAssertEqual(Set(identifiers).count, identifiers.count, "\(page): a point's identifier is its title, which the list draws by.")
        }
    }

    func testAPageWithSeveralScreenshotsGivesEachAnOwnLabel() {
        for page in WelcomeTourPage.allCases where page.content.screenshots.count > 1 {
            let labels = page.content.screenshots.map(\.label)
            XCTAssertEqual(Set(labels).count, labels.count, "\(page)")
        }
    }

    func testTheTourStartsWithTheWelcomeAndEndsWithGettingStarted() {
        XCTAssertEqual(WelcomeTourPage.pagesOnThisPlatform.first, .welcome)
        XCTAssertEqual(WelcomeTourPage.pagesOnThisPlatform.last, .gettingStarted)
    }

    func testTheMacLeavesOutOnlyThePencilPages() {
        // The iPhone's own pages are its tour only (`PhoneWelcomeAndHomeTests`).
        let largeScreenPages = WelcomeTourPage.allCases.filter { page in !page.isPhonePage }
        #if os(macOS)
        XCTAssertEqual(WelcomeTourPage.pagesOnThisPlatform, largeScreenPages.filter { page in !page.needsApplePencilFeatures })
        XCTAssertEqual(Set(WelcomeTourPage.allCases.filter(\.needsApplePencilFeatures)), [.handwriting, .pdfs, .pencilTools])
        #else
        XCTAssertEqual(WelcomeTourPage.pagesOnThisPlatform, largeScreenPages)
        #endif
    }

    func testTheSourceCodeLinkGoesToTheRepository() {
        XCTAssertEqual(WelcomeTourCopy.sourceCodeAddress?.absoluteString, "https://github.com/Graphite-Note/Graphite")
        XCTAssertTrue(WelcomeTourPage.welcome.content.points.contains { point in point.destination == WelcomeTourCopy.sourceCodeAddress })
    }

    func testTheBetaPointLinksToTheRepositorysIssues() {
        XCTAssertEqual(ProjectAddresses.issues?.absoluteString, "https://github.com/Graphite-Note/Graphite/issues")
        XCTAssertTrue(WelcomeTourPage.gettingStarted.content.points.contains { point in point.destination == ProjectAddresses.issues })
    }

    #if os(macOS)
    /// The Mac arranges canvases, makes no notebook, chooses no app icon and has no microphone in its toolbar.
    func testTheMacsTourTellsOnlyWhatTheMacDoes() {
        let words = WelcomeTourPage.pagesOnThisPlatform.flatMap { page in page.content.points.map(\.detail) }.joined(separator: "\n")
        XCTAssertFalse(words.contains("arrange them on iPad"))
        XCTAssertFalse(words.contains("a notebook"))
        XCTAssertFalse(words.contains("app icon"))
        XCTAssertFalse(words.contains("microphone button"))
        XCTAssertFalse(words.contains("from the sidebar."), "The search field is in the window's toolbar.")
    }
    #endif
}
