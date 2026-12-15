/**
 * File: PhoneWelcomeAndHomeTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The iPhone's own welcome tour, what the phone says about where vaults live, and the words of the phone's
 *              file list when it lists nothing, the room the vault's name takes in the file list's bar, and where the
 *              vault switcher is on each device.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 15/12/2026
 */

import SwiftUI
import XCTest
@testable import GraphiteUI

@MainActor
final class PhoneWelcomeAndHomeTests: XCTestCase {
    private var phonePages: [WelcomeTourPage] { WelcomeTourPage.pages(for: .phone) }

    func testThePhoneTourIsFourShortPagesForABeginnerEndingInTheChoiceOfAVault() {
        XCTAssertEqual(phonePages, [.phoneWelcome, .phoneWriting, .phoneFinding, .phoneGettingStarted])
        XCTAssertTrue(phonePages.allSatisfy(\.isPhonePage))
        // What the iPad's tour shows, in the phone's words (reported 2026-12-02: the tour showed only the new buttons).
        let words = phonePages.map { page in
            let content = page.content
            return ([content.title, content.summary] + content.points.flatMap { point in [point.title.text, point.detail] }).joined(separator: " ")
        }.joined(separator: " ")
        for feature in ["Obsidian", "Live Preview", "Attach", "Aa", "Find Note", "> ", "Search", "folders", "tags", "[[", "iCloud Drive", "Guide Vault"] {
            XCTAssertTrue(words.contains(feature), "The phone's tour names “\(feature)”.")
        }
        // Bases and Plugins are the Guide's now, and a beginner meets no Properties or Graph before the first note.
        for feature in ["Bases", "base", "Plugins", "plugins", "Properties", "graph", "Markdown"] {
            XCTAssertFalse(words.contains(feature), "The phone's tour no longer names “\(feature)”.")
        }
    }

    /// The beta notice said "Things will break" (the iPhone review of 2026-12-03); it now says calmly what a test version is.
    func testTheTestVersionNoticeIsCalmAndSaysTheNotesArePlainFiles() {
        let notice = WelcomeTourCopy.phoneGettingStarted.points.first { point in point.title.text == "A test version" }
        XCTAssertNotNil(notice?.destination, "It still links to where problems are reported.")
        XCTAssertTrue(notice?.detail.contains("plain files") ?? false)
        XCTAssertFalse(notice?.detail.contains("break") ?? true)
    }

    /// The tour's last page is the one place to choose how to start, and the welcome screen of a later launch does not repeat
    /// the tour's words about plain files and Obsidian.
    func testTheWelcomeScreenOfALaterLaunchDoesNotRepeatTheToursWords() {
        let tourWords = WelcomeTourCopy.phoneWelcome.points.map(\.detail).joined(separator: " ")
        let summary = VaultLocationWords.welcomeSummary(deviceName: "iPhone")
        XCTAssertFalse(summary.contains("Obsidian"))
        XCTAssertFalse(summary.contains("ordinary files"))
        XCTAssertTrue(tourWords.contains("ordinary file"))
    }

    /// The first page leads with Graphite's own strengths, as the iPad's does: plain files, no account, open source. Obsidian
    /// is named once, among the apps that open the files, and never as a point's title.
    func testThePhoneTourFirstPageNamesObsidianOnlyAmongTheAppsThatOpenTheFiles() {
        let points = WelcomeTourCopy.phoneWelcome.points
        XCTAssertEqual(points.map(\.title.text), ["Plain files", "No account", "Open source"])
        XCTAssertFalse(points.contains { point in point.title.text.contains("Obsidian") })
        XCTAssertEqual(points.filter { point in point.detail.contains("Obsidian") }.count, 1)
        XCTAssertNotNil(points.last?.destination, "Open source links to the code.")
    }

    func testThePhoneTourHasNoPencilRecordingSidebarOrKeyboardShortcutWords() {
        for page in phonePages {
            let content = page.content
            let words = ([content.title, content.summary] + content.points.flatMap { point in [point.title.text, point.detail] }).joined(separator: " ")
            for phrase in ["Pencil", "record", "Record", "sidebar", "⌘", "lecture", "handwriting"] {
                XCTAssertFalse(words.contains(phrase), "\(page) mentions “\(phrase)”: \(words)")
            }
            XCTAssertFalse(page.needsApplePencilFeatures, "\(page)")
        }
    }

    func testThePhoneTourDrawsItsOwnPicturesAndFetchesNoScreenshots() {
        XCTAssertTrue(phonePages.allSatisfy { page in page.content.screenshots.isEmpty })
        XCTAssertFalse(WelcomeTour.showsScreenshots(phonePages))
        let pictures = phonePages.dropLast().compactMap { page in page.content.phonePage?.picture }
        XCTAssertEqual(pictures.count, phonePages.count - 1, "Every page but the last has a picture of the phone.")
        XCTAssertNil(phonePages.last?.content.phonePage?.picture, "The last page ends with its buttons.")
        XCTAssertEqual(Set(pictures.map(String.init(describing:))).count, pictures.count, "Each page draws a screen of its own.")
        XCTAssertEqual(pictures.count, WelcomeTourPhonePicture.allCases.count)
        for picture in WelcomeTourPhonePicture.allCases {
            XCTAssertFalse(picture.accessibilityDescription.isEmpty)
        }
    }

    func testThePhonePagesAreShortEnoughForOneScreen() {
        for page in phonePages {
            XCTAssertLessThanOrEqual(page.content.points.count, 3, "\(page): few facts to a page")
            XCTAssertLessThanOrEqual(page.content.summary.count, 170, "\(page)")
            for point in page.content.points { XCTAssertLessThanOrEqual(point.detail.count, 110, "\(page): \(point.title.text)") }
        }
    }

    func testTheIPadAndTheMacKeepTheirToursWithoutThePhonesPages() {
        let iPadPages = WelcomeTourPage.pages(for: .pad)
        XCTAssertEqual(iPadPages.count, 11)
        XCTAssertEqual(iPadPages.first, .welcome)
        XCTAssertEqual(iPadPages.last, .gettingStarted)
        XCTAssertFalse(iPadPages.contains(where: \.isPhonePage))
        XCTAssertTrue(WelcomeTour.showsScreenshots(iPadPages))
        XCTAssertEqual(WelcomeTourPage.pages(for: .mac), iPadPages.filter { page in !page.needsApplePencilFeatures })
    }

    func testANewVaultSaysInOneLineWhereItLivesAndWhetherItSyncs() {
        let onThisPhone = VaultLocationWords.newVaultLine(place: .applicationDocuments, deviceName: "iPhone")
        XCTAssertTrue(onThisPhone.contains("this iPhone only"))
        XCTAssertTrue(onThisPhone.contains("iCloud Drive"))

        let iCloudFolder = URL(fileURLWithPath: "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/Notes")
        XCTAssertEqual(VaultLocationWords.newVaultLine(place: .pickedFolder(iCloudFolder), deviceName: "iPhone"),
                       "In iCloud Drive, which keeps it on your other devices too.")
        XCTAssertEqual(VaultLocationWords.newVaultLine(place: .applicationICloudDocuments, deviceName: "iPhone"),
                       "In iCloud Drive, which keeps it on your other devices too.")
        let obsidianFolder = URL(fileURLWithPath: "/private/var/mobile/Library/Mobile Documents/iCloud~md~obsidian/Documents")
        XCTAssertTrue(VaultLocationWords.isInICloudDrive(obsidianFolder))

        let localFolder = URL(fileURLWithPath: "/private/var/mobile/Containers/Data/Application/Documents/Writing")
        XCTAssertFalse(VaultLocationWords.isInICloudDrive(localFolder))
        XCTAssertEqual(VaultLocationWords.newVaultLine(place: .pickedFolder(localFolder), deviceName: "iPhone"), "In “Writing”.")
        for line in [onThisPhone, VaultLocationWords.newVaultLine(place: .pickedFolder(iCloudFolder), deviceName: "iPhone")] {
            XCTAssertFalse(line.contains("\n"))
            XCTAssertLessThanOrEqual(line.count, 110, "One short line: \(line)")
        }
    }

    func testTheWelcomeScreenSaysWhereVaultsLive() {
        let summary = VaultLocationWords.welcomeSummary(deviceName: "iPhone")
        XCTAssertTrue(summary.contains("on this iPhone"))
        XCTAssertTrue(summary.contains("iCloud Drive"))
    }

    func testAFilterThatMatchesNoNameNamesTheWordsAndPointsToSearch() {
        XCTAssertEqual(FileListEmptyWords.noNameMatchesTitle(filterText: " soup "), "No Names Contain “soup”")
        XCTAssertTrue(FileListEmptyWords.noNameMatchesDetail.contains("Search looks inside the notes"))
        XCTAssertFalse(FileListEmptyWords.emptyVaultDetail.contains("Markdown"))
    }

    func testASecondQuickTapOnBackDoesNotOpenSettingsButALaterTapDoes() {
        let returned = Duration.seconds(1_000)
        XCTAssertTrue(BackButtonFollowUpTap.isOwnTap(at: returned, listReturnedAt: nil), "The list was never left: Settings opens.")
        XCTAssertFalse(BackButtonFollowUpTap.isOwnTap(at: returned + .milliseconds(250), listReturnedAt: returned), "A double tap's second tap.")
        XCTAssertFalse(BackButtonFollowUpTap.isOwnTap(at: returned + .milliseconds(500), listReturnedAt: returned))
        XCTAssertTrue(BackButtonFollowUpTap.isOwnTap(at: returned + .milliseconds(800), listReturnedAt: returned))
    }

    // Reported 2026-12-03 from an iPhone: a long vault name, centred in the list's bar, ran under Settings and the graph's
    // and •••'s capsule, cut at both ends.
    func testTheVaultNameKeepsToTheRoomBetweenSettingsAndTheBarsTrailingButtons() {
        typealias TitleButton = PhoneVaultTitleButton<EmptyView>
        let iPhone17Pro = TitleButton.maximumNameWidth(barWidth: 402, trailingButtonCount: 2)
        XCTAssertGreaterThan(iPhone17Pro, 120, "A name of about fifteen letters fits on a 402-point iPhone.")
        // Measured in the simulator: Settings 44, the name's capsule 50 around the name, Graph View and ••• 106, margins 16.
        XCTAssertGreaterThanOrEqual(402 - (16 + 44 + 11 + iPhone17Pro + 50 + 106 + 16), 18,
                                    "At least 18 points are left between the name's capsule and the trailing one, where 6 lost Graph View.")
        XCTAssertEqual(TitleButton.maximumNameWidth(barWidth: 402, trailingButtonCount: 1) - iPhone17Pro, 44,
                       "Without Graph View the name takes its room.")
        XCTAssertEqual(TitleButton.maximumNameWidth(barWidth: 200, trailingButtonCount: 2), TitleButton.minimumNameWidth,
                       "However narrow the bar, a few letters show.")
    }

    // HUNT-421, reported 2026-12-14 from an iPad in portrait: the narrow sidebar's bar dropped the vault's name, which was
    // the only vault switcher there, so no other vault could be opened. Only a phone's list names the vault in its bar.
    func testAnIPadSidebarKeepsTheVaultSwitcherAtItsBottomAtEveryWidth() {
        XCTAssertEqual(VaultSwitcherPlace.of(isCompactWidth: true, isPhone: false), .bottomOfTheSidebar, "A narrow iPad sidebar.")
        XCTAssertEqual(VaultSwitcherPlace.of(isCompactWidth: false, isPhone: false), .bottomOfTheSidebar, "A wide iPad sidebar, and the Mac.")
        XCTAssertEqual(VaultSwitcherPlace.of(isCompactWidth: true, isPhone: true), .titleOfTheBar, "A phone's file list.")
        XCTAssertEqual(VaultSwitcherPlace.of(isCompactWidth: false, isPhone: true), .bottomOfTheSidebar, "A phone as wide as a sidebar.")
    }

    // Reported 2026-12-15 from an iPad in portrait: Settings stood alone at the top of the sidebar, a bar's width from •••.
    // The iPad has it beside the vault's name at the bottom of the sidebar; a phone's list keeps it in its bar.
    func testSettingsIsBesideTheVaultsNameWhereTheVaultsBarIsAtTheBottomOfTheSidebar() {
        XCTAssertTrue(VaultSwitcherPlace.of(isCompactWidth: true, isPhone: false).holdsSettings, "A narrow iPad sidebar.")
        XCTAssertTrue(VaultSwitcherPlace.of(isCompactWidth: false, isPhone: false).holdsSettings, "A wide iPad sidebar.")
        XCTAssertFalse(VaultSwitcherPlace.of(isCompactWidth: true, isPhone: true).holdsSettings, "A phone's list has Settings in its bar.")
    }

    func testSettingsBesideTheVaultsNameAddsNoHeightToTheVaultsBar() {
        let workspace = WorkspaceModel()
        func height(openSettings: (() -> Void)?) -> CGFloat {
            let renderer = ImageRenderer(content: VaultSwitcherBar(workspace: workspace, openSettings: openSettings, manageVaults: {})
                .frame(width: 320))
            renderer.proposedSize = .unspecified
            return renderer.cgImage.map { image in CGFloat(image.height) / renderer.scale } ?? 0
        }
        let withoutSettings = height(openSettings: nil)
        XCTAssertGreaterThan(withoutSettings, 20, "The bar draws the vault's name.")
        XCTAssertEqual(height(openSettings: {}), withoutSettings, accuracy: 0.5, "The gear's 44-point target does not make the bar taller.")
    }

    func testALongNameIsShortenedToTheRoomItIsGivenAndAShortOneKeepsItsWidth() {
        func renderedWidth(_ name: String, maximumWidth: CGFloat) -> CGFloat {
            let renderer = ImageRenderer(content: WidthCappedLayout(maximumWidth: maximumWidth) {
                Text(name).font(.headline).lineLimit(1).truncationMode(.middle)
            })
            renderer.proposedSize = .unspecified
            return renderer.cgImage.map { image in CGFloat(image.width) / renderer.scale } ?? 0
        }
        let longName = "Fall_2026_Digital_Systems_Laboratory_Notes"
        XCTAssertLessThanOrEqual(renderedWidth(longName, maximumWidth: 150), 150, "Unbounded, as in a bar's item, the name keeps to 150 points.")
        XCTAssertGreaterThan(renderedWidth(longName, maximumWidth: 150), 120)
        XCTAssertLessThan(renderedWidth("Notes", maximumWidth: 150), 80, "A short name is not stretched.")
    }
}
