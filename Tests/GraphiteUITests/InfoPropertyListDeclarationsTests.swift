/**
 * File: InfoPropertyListDeclarationsTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: The identifiers, platform declarations and launch environment in App/Info.plist that the code and the
 *              system rely on.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import XCTest
import UniformTypeIdentifiers
@testable import GraphiteUI

/// The identifiers and platform declarations in `App/Info.plist` that the code and the
/// system rely on: renaming one breaks drags, links, background downloads or file sharing
/// without any compile error.
final class InfoPropertyListDeclarationsTests: XCTestCase {
    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func infoPropertyList() throws -> [String: Any] {
        let data = try Data(contentsOf: repositoryRoot.appendingPathComponent("App/Info.plist"))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    // MARK: Identifiers

    func testTheBundleIdentifierIsTakenFromTheProjectsProductIdentifier() throws {
        XCTAssertEqual(try infoPropertyList()["CFBundleIdentifier"] as? String, "$(PRODUCT_BUNDLE_IDENTIFIER)")
        let project = try String(contentsOf: repositoryRoot.appendingPathComponent("Graphite.xcodeproj/project.pbxproj"), encoding: .utf8)
        XCTAssertTrue(project.contains("PRODUCT_BUNDLE_IDENTIFIER = com.graphite.study;"))
    }

    func testTheLinkSchemeIsGraphiteUnderTheLinksName() throws {
        let urlTypes = try XCTUnwrap(try infoPropertyList()["CFBundleURLTypes"] as? [[String: Any]])
        XCTAssertEqual(urlTypes.count, 1)
        XCTAssertEqual(urlTypes[0]["CFBundleURLName"] as? String, "com.graphite.study.links")
        XCTAssertEqual(urlTypes[0]["CFBundleURLSchemes"] as? [String], ["graphite"])
    }

    func testTheDragTypesAreDeclaredAsDataTypesAndMatchTheCode() throws {
        let declarations = try XCTUnwrap(try infoPropertyList()["UTExportedTypeDeclarations"] as? [[String: Any]])
        XCTAssertEqual(declarations.compactMap { $0["UTTypeIdentifier"] as? String },
                       ["com.graphite.study.vault-item", "com.graphite.study.tab", "com.graphite.study.pdf-page", "com.graphite.study.section-link",
                        "com.graphite.study.property-row", "com.graphite.study.note-picture"])
        for declaration in declarations {
            XCTAssertEqual(declaration["UTTypeConformsTo"] as? [String], ["public.data"], declaration["UTTypeIdentifier"] as? String ?? "")
        }
        XCTAssertEqual(UTType.graphiteVaultItem.identifier, "com.graphite.study.vault-item")
        XCTAssertEqual(UTType.graphiteTab.identifier, "com.graphite.study.tab")
        XCTAssertEqual(UTType.graphitePDFPage.identifier, "com.graphite.study.pdf-page")
        XCTAssertEqual(UTType.graphiteSectionLink.identifier, "com.graphite.study.section-link")
        XCTAssertEqual(UTType.graphitePropertyRow.identifier, "com.graphite.study.property-row")
        XCTAssertEqual(UTType.graphiteNotePicture.identifier, "com.graphite.study.note-picture")
        // A drag type declared here is a file to no drop, except the vault's item, which each takes by its path.
        XCTAssertEqual(Set(declarations.compactMap { $0["UTTypeIdentifier"] as? String }).subtracting(["com.graphite.study.vault-item"]),
                       Set(UTType.ofGraphitesOwnDrags.map(\.identifier)))
    }

    // MARK: Platform declarations

    func testThePlatformDeclarationsAreTheseValues() throws {
        let propertyList = try infoPropertyList()
        // Several windows on the iPad, one on the iPhone (requested 2026-10-21).
        let sceneManifest = try XCTUnwrap(propertyList["UIApplicationSceneManifest"] as? [String: Any])
        XCTAssertEqual(sceneManifest["UIApplicationSupportsMultipleScenes"] as? Bool, false)
        let iPadSceneManifest = try XCTUnwrap(propertyList["UIApplicationSceneManifest~ipad"] as? [String: Any])
        XCTAssertEqual(iPadSceneManifest["UIApplicationSupportsMultipleScenes"] as? Bool, true)
        // A file or tab dragged to the edge of the screen opens a window through this activity.
        XCTAssertEqual(propertyList["NSUserActivityTypes"] as? [String], [GraphiteWindowContent.activityType])
        XCTAssertEqual(propertyList["UIBackgroundModes"] as? [String], ["audio"])
        XCTAssertEqual(propertyList["UIFileSharingEnabled"] as? Bool, true)
        XCTAssertEqual(propertyList["LSSupportsOpeningDocumentsInPlace"] as? Bool, true)
        XCTAssertEqual(propertyList["UISupportsDocumentBrowser"] as? Bool, true)
    }

    func testTheInfoPropertyListHasExactlyTheseTopLevelKeys() throws {
        XCTAssertEqual(Set(try infoPropertyList().keys), [
            "CFBundleDisplayName", "CFBundleDocumentTypes", "CFBundleExecutable", "CFBundleIdentifier", "CFBundleName", "CFBundlePackageType",
            "CFBundleShortVersionString", "CFBundleVersion", "CFBundleURLTypes",
            "ITSAppUsesNonExemptEncryption", "LSApplicationCategoryType", "LSSupportsOpeningDocumentsInPlace",
            // The Mac app's malloc gives freed memory back (Docs/Memory-and-speed-Mac-todo.md section 2).
            "LSEnvironment",
            "NSCameraUsageDescription", "NSLocalNetworkUsageDescription", "NSMicrophoneUsageDescription", "NSPhotoLibraryAddUsageDescription",
            // The maps' location control (Docs/Map-view-todo.md section 1): iOS reads the first, the Mac the second.
            "NSLocationWhenInUseUsageDescription", "NSLocationUsageDescription",
            // The Calendar core plugin's events and reminders (Docs/Calendar-and-reminders-todo.md).
            "NSCalendarsFullAccessUsageDescription", "NSRemindersFullAccessUsageDescription",
            // Graphite's own folder in iCloud Drive (Docs/iCloud-Drive-folder-todo.md; GraphiteEntitlementsTests).
            "NSUbiquitousContainers",
            "NSUserActivityTypes",
            "UIApplicationSceneManifest", "UIApplicationSceneManifest~ipad", "UIBackgroundModes", "UIFileSharingEnabled", "UILaunchScreen",
            "UISupportedInterfaceOrientations", "UISupportsDocumentBrowser", "UTExportedTypeDeclarations",
            // Open in Graphite from any app (Docs/Goodnotes-Notability-import-todo.md, Phase 4; InfoPlistDocumentTypesTests).
            "UTImportedTypeDeclarations",
        ])
    }

    // MARK: App Store Connect

    /// Each TestFlight upload needs a higher build number, which `scripts/archive-for-testflight.sh` passes as
    /// `CURRENT_PROJECT_VERSION`; a number written into `Info.plist` would ignore it.
    func testTheVersionAndBuildNumberComeFromTheProjectsBuildSettings() throws {
        let propertyList = try infoPropertyList()
        XCTAssertEqual(propertyList["CFBundleShortVersionString"] as? String, "$(MARKETING_VERSION)")
        XCTAssertEqual(propertyList["CFBundleVersion"] as? String, "$(CURRENT_PROJECT_VERSION)")
        let project = try String(contentsOf: repositoryRoot.appendingPathComponent("Graphite.xcodeproj/project.pbxproj"), encoding: .utf8)
        XCTAssertEqual(project.components(separatedBy: "MARKETING_VERSION = ").count - 1, 2)
        XCTAssertEqual(project.components(separatedBy: "CURRENT_PROJECT_VERSION = ").count - 1, 2)
    }

    /// App Store Connect refuses an iOS upload whose action descriptions contain these words anywhere, whatever their case
    /// (error 90626, "Invalid Siri Support", 2026-12-23), and only says so after the upload. Titles may name them.
    func testNoActionDescriptionHasAWordAppStoreConnectRefuses() throws {
        let appFolder = repositoryRoot.appendingPathComponent("App")
        let sourceFiles = try FileManager.default.contentsOfDirectory(at: appFolder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        var descriptionCount = 0
        for sourceFile in sourceFiles {
            let source = try String(contentsOf: sourceFile, encoding: .utf8)
            for partAfterDescription in source.components(separatedBy: "IntentDescription(").dropFirst() {
                // The text ends where the category or the next declaration begins.
                let textEnd = [partAfterDescription.range(of: "categoryName:"), partAfterDescription.range(of: "static ")].compactMap { $0?.lowerBound }.min()
                let text = String(partAfterDescription[..<(textEnd ?? partAfterDescription.endIndex)])
                descriptionCount += 1
                for refusedWord in ["siri", "apple"] {
                    XCTAssertFalse(text.lowercased().contains(refusedWord), "\(sourceFile.lastPathComponent) names \(refusedWord): \(text)")
                }
            }
        }
        XCTAssertGreaterThan(descriptionCount, 0, "The app's actions are in the App folder.")
    }

    /// App Store Connect refuses a Mac upload without a category; iOS ignores the key.
    func testTheMacAppHasAnAppStoreCategory() throws {
        XCTAssertEqual(try infoPropertyList()["LSApplicationCategoryType"] as? String, "public.app-category.productivity")
    }

    /// The Mac app's allocator returns the memory it frees instead of keeping freed blocks for reuse in the app's footprint
    /// (Docs/Memory-and-speed-Mac-todo.md section 2): 207–219 MB → 132–134 MB with a PDF open, 153–155 → 112–113 MB with
    /// a long note. Launch Services sets it when the app is opened from the Finder, the Dock or `open`; iOS ignores the key.
    func testTheMacAppGivesFreedMemoryBack() throws {
        let environment = try XCTUnwrap(try infoPropertyList()["LSEnvironment"] as? [String: String])
        XCTAssertEqual(environment, ["MallocLargeCache": "0"])
    }

    /// Without this answer every uploaded build waits in App Store Connect for the export compliance question.
    func testTheAppDeclaresItUsesNoNonExemptEncryption() throws {
        XCTAssertEqual(try infoPropertyList()["ITSAppUsesNonExemptEncryption"] as? Bool, false)
    }

    func testThePrivacyManifestDeclaresNoTrackingAndIsCopiedIntoTheApp() throws {
        let data = try Data(contentsOf: repositoryRoot.appendingPathComponent("App/PrivacyInfo.xcprivacy"))
        let manifest = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((manifest["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0)
        let accessedTypes = try XCTUnwrap(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        XCTAssertEqual(Set(accessedTypes.compactMap { $0["NSPrivacyAccessedAPIType"] as? String }), [
            "NSPrivacyAccessedAPICategoryUserDefaults", "NSPrivacyAccessedAPICategoryFileTimestamp",
            "NSPrivacyAccessedAPICategorySystemBootTime", "NSPrivacyAccessedAPICategoryDiskSpace",
        ])
        let project = try String(contentsOf: repositoryRoot.appendingPathComponent("Graphite.xcodeproj/project.pbxproj"), encoding: .utf8)
        XCTAssertTrue(project.contains("/* PrivacyInfo.xcprivacy in Resources */,"))
    }
}
