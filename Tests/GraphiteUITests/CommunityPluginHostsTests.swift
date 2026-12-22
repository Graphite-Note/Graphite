import XCTest
import WebKit
import GraphiteCore
@testable import GraphiteUI
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

/// One plugin runtime per open vault, shared by the vault's windows and acting on the one in
/// front, so a plugin never runs twice on the same files (decided 2026-10-21).
@MainActor
final class CommunityPluginHostsTests: XCTestCase {
    private var processServices: ProcessServices!

    override func setUp() async throws {
        processServices = try IsolatedWorkspaceDevice.make(for: self).makeServices()
    }

    private func window(on vault: URL) async throws -> WorkspaceModel {
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await window.openFolderAsVault(vault)
        return window
    }

    func testWindowsOnOneVaultShareOneHostThatActsOnTheWindowInFront() async throws {
        let vault = try TemporaryVault.make(prefix: "PluginVault", for: self).root.resolvingSymlinksInPath()
        let firstWindow = try await window(on: vault)
        let secondWindow = try await window(on: vault)

        XCTAssertIdentical(firstWindow.communityPlugins, secondWindow.communityPlugins)
        XCTAssertIdentical(secondWindow.communityPlugins.workspace, secondWindow, "The window that opened last is in front.")
        firstWindow.windowCameToFront()
        XCTAssertIdentical(firstWindow.communityPlugins.workspace, firstWindow)

        firstWindow.windowDidClose()
        try await waitUntil { secondWindow.communityPlugins.workspace === secondWindow }
        XCTAssertNotNil(secondWindow.communityPlugins.vaultIdentifier, "The vault's plugins stay with the window left on it.")

        secondWindow.windowDidClose()
        try await waitUntil { secondWindow.communityPlugins.vaultIdentifier == nil }
    }

    /// Two windows side by side on an iPad are both active: plugins acted on the one that came to the front last, not on the
    /// one typed in (HUNT-921).
    func testPluginsActOnTheWindowInUse() async throws {
        let vault = try TemporaryVault.make(prefix: "PluginVault", for: self).root.resolvingSymlinksInPath()
        let firstWindow = try await window(on: vault)
        let secondWindow = try await window(on: vault)
        let host = firstWindow.communityPlugins
        firstWindow.windowCameToFront()

        XCTAssertIdentical(secondWindow.pluginsActingHere(), host)
        XCTAssertIdentical(host.workspace, secondWindow)
        firstWindow.pluginsActingHere()
        XCTAssertIdentical(host.workspace, firstWindow)

        firstWindow.windowDidClose()
        try await waitUntil("the window used before is next") { host.workspace === secondWindow }
        secondWindow.windowDidClose()
        try await waitUntil { host.vaultIdentifier == nil }
    }

    #if canImport(AppKit)
    /// A tap in something a plugin drew was answered in the window typed in before (HUNT-942).
    func testPluginsActOnTheWindowOfTheViewTouched() async throws {
        let vault = try TemporaryVault.make(prefix: "PluginVault", for: self).root.resolvingSymlinksInPath()
        let firstWindow = try await window(on: vault)
        let secondWindow = try await window(on: vault)
        let host = firstWindow.communityPlugins
        // Never shown.
        let platformWindows = (0..<2).map { _ in
            NSWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless], backing: .buffered, defer: true)
        }
        for (platformWindow, window) in zip(platformWindows, [firstWindow, secondWindow]) {
            platformWindow.isReleasedWhenClosed = false
            let parkingView = CommunityPluginPlatformView(), pluginBlock = CommunityPluginPlatformView()
            platformWindow.contentView?.addSubview(parkingView)
            platformWindow.contentView?.addSubview(pluginBlock)
            host.park(in: parkingView, of: ObjectIdentifier(window))
        }
        firstWindow.windowCameToFront()

        host.actOnWindow(holding: platformWindows[1].contentView?.subviews.last)
        XCTAssertIdentical(host.workspace, secondWindow)
        host.actOnWindow(holding: CommunityPluginPlatformView())
        XCTAssertIdentical(host.workspace, secondWindow, "A view in no window changes nothing.")
        host.actOnWindow(holding: platformWindows[0].contentView?.subviews.last)
        XCTAssertIdentical(host.workspace, firstWindow)

        // The iPad's Settings of the first window hold the plugins' page, and a dialog is opened from the second one.
        let settingsPage = try XCTUnwrap(platformWindows[0].contentView?.subviews.last)
        XCTAssertTrue(host.isInWindowActedOn(settingsPage))
        XCTAssertTrue(host.isInWindowActedOn(CommunityPluginPlatformView()), "A view in no window is not in another one.")
        secondWindow.windowCameToFront()
        XCTAssertFalse(host.isInWindowActedOn(settingsPage))

        firstWindow.windowDidClose()
        secondWindow.windowDidClose()
        try await waitUntil { host.vaultIdentifier == nil }
    }
    #endif

    /// A plugin that opened its own settings opened Settings in every window on the vault on an iPad.
    func testSettingsAPluginAsksForOpenInTheWindowItActsOnOnly() async throws {
        let vault = try TemporaryVault.make(prefix: "PluginVault", for: self).root.resolvingSymlinksInPath()
        let firstWindow = try await window(on: vault)
        let secondWindow = try await window(on: vault)
        let host = firstWindow.communityPlugins
        firstWindow.windowCameToFront()

        _ = await host.answer(["operation": "settings.open", "pluginIdentifier": "tasks"])
        XCTAssertEqual(host.requestedSettingsPlugin, "tasks")
        XCTAssertTrue(host.showsRequestedSettings(in: ObjectIdentifier(firstWindow)))
        XCTAssertFalse(host.showsRequestedSettings(in: ObjectIdentifier(secondWindow)))

        let offer = try XCTUnwrap(host.turnOnOfferWhilePluginsAreOff)
        offer.openCommunityPluginSettings()
        XCTAssertEqual(host.requestedSettingsPlugin, "")
        XCTAssertTrue(host.showsRequestedSettings(in: ObjectIdentifier(secondWindow)), "The person may ask in either window.")

        firstWindow.windowDidClose()
        secondWindow.windowDidClose()
        try await waitUntil { host.vaultIdentifier == nil }
    }

    /// A window closed before it opened the settings a plugin asked for: the same plugin could not open them again.
    func testAClosedWindowTakesItsRequestForSettingsAndItsOptionsWithIt() async throws {
        let vault = try TemporaryVault.make(prefix: "PluginVault", for: self).root.resolvingSymlinksInPath()
        let firstWindow = try await window(on: vault)
        let secondWindow = try await window(on: vault)
        let host = firstWindow.communityPlugins
        firstWindow.windowCameToFront()
        _ = await host.answer(["operation": "settings.open", "pluginIdentifier": "tasks"])
        host.optionsDidOpen(at: CommunityPluginOptionsPlace(page: UUID(), window: ObjectIdentifier(firstWindow)))
        host.isPanelShownInline = true

        firstWindow.windowDidClose()
        try await waitUntil("the request goes with its window") { host.requestedSettingsPlugin == nil }
        XCTAssertNil(host.optionsPlace)
        XCTAssertFalse(host.isPanelShownInline, "Left on, the next dialog waited unseen in the Settings that went.")
        _ = await host.answer(["operation": "surface.present", "title": "Dialog"])
        XCTAssertTrue(host.isPanelPresented)
        XCTAssertTrue(host.showsInterface(in: ObjectIdentifier(secondWindow)))

        secondWindow.windowDidClose()
        try await waitUntil { host.vaultIdentifier == nil }
    }

    /// With Settings open in two windows of an iPad, closing one emptied the options the other showed.
    func testOptionsThatCloseLeaveThoseOfAnotherWindowOpen() async throws {
        let vault = try TemporaryVault.make(prefix: "PluginVault", for: self).root.resolvingSymlinksInPath()
        let firstWindow = try await window(on: vault)
        let secondWindow = try await window(on: vault)
        let host = firstWindow.communityPlugins
        let firstOptions = CommunityPluginOptionsPlace(page: UUID(), window: ObjectIdentifier(firstWindow))
        let secondOptions = CommunityPluginOptionsPlace(page: UUID(), window: ObjectIdentifier(secondWindow))
        host.optionsDidOpen(at: firstOptions)
        host.optionsDidOpen(at: secondOptions)
        host.isPanelShownInline = true

        host.optionsDidClose(at: firstOptions)
        XCTAssertEqual(host.optionsPlace, secondOptions)
        XCTAssertTrue(host.isPanelShownInline)
        host.optionsDidClose(at: secondOptions)
        XCTAssertNil(host.optionsPlace)
        XCTAssertFalse(host.isPanelShownInline)

        firstWindow.windowDidClose()
        secondWindow.windowDidClose()
        try await waitUntil { host.vaultIdentifier == nil }
    }

    /// A plugin's options drawn once their page in Settings was left came up over the note as a panel (HUNT-943).
    func testOptionsDrawnAfterTheirSettingsPageWasLeftAreNotShown() async throws {
        let vault = try TemporaryVault.make(prefix: "PluginVault", for: self).root.resolvingSymlinksInPath()
        let window = try await window(on: vault)
        let host = window.communityPlugins

        _ = await host.answer(["operation": "surface.present", "title": "Options", "isDialog": false])
        XCTAssertFalse(host.isPanelPresented)
        _ = await host.answer(["operation": "surface.present", "title": "Dialog", "isDialog": true])
        XCTAssertTrue(host.isPanelPresented)
        XCTAssertEqual(host.panelTitle, "Dialog")

        window.windowDidClose()
        try await waitUntil { host.vaultIdentifier == nil }
    }

    /// A plugin's dialog or menu came up in every window on the vault, though one web view draws it (HUNT-607).
    func testAPluginsDialogShowsInTheWindowInFrontOnly() async throws {
        let vault = try TemporaryVault.make(prefix: "PluginVault", for: self).root.resolvingSymlinksInPath()
        let firstWindow = try await window(on: vault)
        let secondWindow = try await window(on: vault)
        let host = firstWindow.communityPlugins
        firstWindow.windowCameToFront()

        _ = await host.answer(["operation": "surface.present", "title": "Dialog"])

        XCTAssertTrue(host.isPanelPresented)
        XCTAssertTrue(host.showsInterface(in: ObjectIdentifier(firstWindow)))
        XCTAssertFalse(host.showsInterface(in: ObjectIdentifier(secondWindow)))
        secondWindow.windowCameToFront()
        XCTAssertTrue(host.showsInterface(in: ObjectIdentifier(firstWindow)), "The dialog stays where it was asked for.")

        firstWindow.windowDidClose()
        try await waitUntil("the dialog goes to the window left") { host.showsInterface(in: ObjectIdentifier(secondWindow)) }
        secondWindow.windowDidClose()
        try await waitUntil { host.vaultIdentifier == nil }
    }

    /// The plugins' page stayed in a closed window, or in none, where WebKit slows its timers (HUNT-759).
    func testThePageLeavesTheParkingPlaceOfAWindowThatWent() {
        let places = CommunityPluginParkingPlaces()
        let windows = [NSObject(), NSObject()], views = [CommunityPluginPlatformView(), CommunityPluginPlatformView()]
        for (window, view) in zip(windows, views) { places.add(view, of: ObjectIdentifier(window)) }
        let webView = WKWebView()
        CommunityPluginWebViewPlacement.parkIfDetached(webView, in: places.place(preferring: ObjectIdentifier(windows[0])))
        XCTAssertIdentical(webView.superview, views[0])

        places.remove(ObjectIdentifier(windows[1]), holding: webView)
        XCTAssertIdentical(webView.superview, views[0], "Another window leaving changes nothing.")
        places.add(views[1], of: ObjectIdentifier(windows[1]))
        places.remove(ObjectIdentifier(windows[0]), holding: webView)
        XCTAssertNil(webView.superview)
        XCTAssertIdentical(places.place(preferring: ObjectIdentifier(windows[0])), views[1])
    }

    /// A closing window that drew once more took the page back (HUNT-759).
    func testAWindowThatLeftTheVaultGetsNoParkingPlace() async throws {
        let vault = try TemporaryVault.make(prefix: "PluginVault", for: self).root.resolvingSymlinksInPath()
        let firstWindow = try await window(on: vault)
        let secondWindow = try await window(on: vault)
        let host = firstWindow.communityPlugins
        let views = [CommunityPluginPlatformView(), CommunityPluginPlatformView()]
        host.park(in: views[0], of: ObjectIdentifier(firstWindow))
        host.park(in: views[1], of: ObjectIdentifier(secondWindow))
        XCTAssertIdentical(host.parkingPlaces.place(preferring: ObjectIdentifier(secondWindow)), views[1])

        secondWindow.windowDidClose()
        try await waitUntil("the plugins act on the window left") { host.workspace === firstWindow }
        host.park(in: views[1], of: ObjectIdentifier(secondWindow))

        XCTAssertIdentical(host.parkingPlaces.place(preferring: ObjectIdentifier(secondWindow)), views[0])
        firstWindow.windowDidClose()
        try await waitUntil { host.vaultIdentifier == nil }
    }

    func testTwoVaultsInTwoWindowsHaveAHostEach() async throws {
        let firstWindow = try await window(on: try TemporaryVault.make(prefix: "FirstPluginVault", for: self).root.resolvingSymlinksInPath())
        let secondWindow = try await window(on: try TemporaryVault.make(prefix: "SecondPluginVault", for: self).root.resolvingSymlinksInPath())

        XCTAssertNotIdentical(firstWindow.communityPlugins, secondWindow.communityPlugins)
        XCTAssertIdentical(firstWindow.communityPlugins.workspace, firstWindow)
        XCTAssertIdentical(secondWindow.communityPlugins.workspace, secondWindow)
    }
}
