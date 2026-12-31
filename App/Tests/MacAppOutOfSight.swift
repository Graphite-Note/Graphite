/**
 * File: MacAppOutOfSight.swift
 * ----------------------------
 * Layer: Tests
 * Description: Lets a test use the running Mac app while a person works on the same Mac: every window, popover and menu
 *              of the app is transparent, its general pasteboard is one of the test's own, a drag that begins is kept from
 *              the window server, and an open menu is chosen from with the keyboard.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import XCTest
import AppKit

@MainActor
final class MacAppOutOfSight: NSObject {
    let generalPasteboard = NSPasteboard.withUniqueName()
    let dragPasteboard = NSPasteboard.withUniqueName()

    struct ChosenMenu {
        let titles: [String]
        let way: String
    }

    private var draggedItems: [any NSPasteboardWriting] = []
    private(set) var lastMenu: ChosenMenu?
    /// Set around the call AppKit makes for a drop.
    var isDropPerformed = false
    private(set) var promisesAskedDuringDrop: [Bool] = []
    private var titleToChoose: String?
    private var openMenu: NSMenu?
    private var closingTimer: Timer?
    private var pressCount = 0
    private var lookAtMenu: ((NSWindow?) -> Void)?

    init(for testCase: XCTestCase) throws {
        super.init()
        try keepWindowsTransparent(for: testCase)
        try keepDragsHere(for: testCase)
        let pasteboard = generalPasteboard
        let answersOwn: @convention(block) (AnyObject) -> NSPasteboard = { _ in pasteboard }
        try replace(#selector(getter: NSPasteboard.general), of: object_getClass(NSPasteboard.self), with: answersOwn, for: testCase)
        NotificationCenter.default.addObserver(self, selector: #selector(menuDidOpen), name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuDidClose), name: NSMenu.didEndTrackingNotification, object: nil)
        testCase.addTeardownBlock { @MainActor [generalPasteboard, dragPasteboard] in
            generalPasteboard.releaseGlobally()
            dragPasteboard.releaseGlobally()
        }
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    var shownPopovers: [NSWindow] {
        NSApp.windows.filter { window in window.isVisible && String(describing: type(of: window)).contains("Popover") }
    }

    /// What the last drag that began carries.
    func takeDraggedItems() -> [any NSPasteboardWriting] {
        defer { draggedItems = [] }
        return draggedItems
    }

    func takeLastMenu() -> ChosenMenu? {
        defer { lastMenu = nil }
        return lastMenu
    }

    /// - Parameter look: Given the menu's window while it is open.
    func chooseFromNextMenu(_ title: String, look: @escaping (NSWindow?) -> Void) {
        lastMenu = nil
        titleToChoose = title
        lookAtMenu = look
    }

    /// Keeps the promises of dragged files, as the app they come from does for a drag of the window server's: writes `data`
    /// where the drop asks for it. `promisesAskedDuringDrop` says of each whether it was
    /// asked for during the drop: AppKit raises an exception for one asked for after it.
    func keepPromises(with data: Data, named name: String, for testCase: XCTestCase) throws {
        typealias Reader = @convention(block) (URL, (any Error)?) -> Void
        typealias Asked = @convention(block) (NSFilePromiseReceiver, URL, NSDictionary, OperationQueue, @escaping Reader) -> Void
        let keeps: Asked = { [weak self] _, folder, _, _, reader in
            MainActor.assumeIsolated {
                self?.promisesAskedDuringDrop.append(self?.isDropPerformed == true)
                // SwiftUI leaves its folder in the person's caches.
                testCase.addTeardownBlock { try? FileManager.default.removeItem(at: folder) } // Gone already: nothing is left.
                nonisolated(unsafe) let reader = reader // AppKit calls it away from the main thread as well.
                // As the app does, once the drop is over: SwiftUI waits for good for a file it is given at once.
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { @Sendable in
                    let location = folder.appendingPathComponent(name)
                    do {
                        try data.write(to: location)
                        reader(location, nil)
                    } catch { reader(location, error) }
                }
            }
        }
        let givesName: @convention(block) (NSFilePromiseReceiver) -> NSArray = { _ in [name] }
        try replace(#selector(getter: NSFilePromiseReceiver.fileNames), of: NSFilePromiseReceiver.self, with: givesName, for: testCase)
        try replace(#selector(NSFilePromiseReceiver.receivePromisedFiles(atDestination:options:operationQueue:reader:)),
                    of: NSFilePromiseReceiver.self, with: keeps, for: testCase)
    }

    // MARK: Menus

    @objc private func menuDidOpen(_ notification: Notification) {
        guard let menu = notification.object as? NSMenu, titleToChoose != nil, openMenu == nil else { return }
        openMenu = menu
        // The menu's own loop runs until it closes; only timers of its mode are called meanwhile.
        let choosing = Timer(timeInterval: 0.5, target: self, selector: #selector(chooseFromOpenMenu), userInfo: nil, repeats: false)
        RunLoop.main.add(choosing, forMode: .eventTracking)
        let closing = Timer(timeInterval: 3, target: self, selector: #selector(closeOpenMenu), userInfo: nil, repeats: false)
        RunLoop.main.add(closing, forMode: .eventTracking)
        closingTimer = closing
    }

    @objc private func menuDidClose(_ notification: Notification) {
        guard notification.object as? NSMenu === openMenu else { return }
        closingTimer?.invalidate()
        openMenu = nil
    }

    private func positionToChoose(in menu: NSMenu) -> Int? { menu.items.firstIndex { item in item.title == titleToChoose } }

    @objc private func chooseFromOpenMenu() {
        guard openMenu != nil else { return }
        lookAtMenu?(NSApp.windows.last { window in window.isVisible && String(describing: type(of: window)).contains("Menu") })
        lookAtMenu = nil
        pressCount = 0
        // A click may open the menu with its first command highlighted, so each press waits to see what the last one did.
        RunLoop.main.add(Timer(timeInterval: 0.08, target: self, selector: #selector(pressNextKey), userInfo: nil, repeats: true), forMode: .eventTracking)
    }

    @objc private func pressNextKey(_ timer: Timer) {
        guard let menu = openMenu, pressCount < menu.items.count + 1 else { return timer.invalidate() }
        if let titleToChoose, menu.highlightedItem?.title == titleToChoose {
            lastMenu = ChosenMenu(titles: menu.items.map(\.title), way: "\(pressCount) presses of the down arrow and Return")
            post("\r", keyCode: 36)
            return timer.invalidate()
        }
        pressCount += 1
        post("\u{F701}", keyCode: 125)
    }

    /// A menu that took no key of the queue is closed, and its item chosen as a click on it does.
    @objc private func closeOpenMenu() {
        guard let menu = openMenu else { return }
        menu.cancelTrackingWithoutAnimation()
        lastMenu = ChosenMenu(titles: menu.items.map(\.title), way: "its item's action, as it took no key")
        if let position = positionToChoose(in: menu) { menu.performActionForItem(at: position) }
    }

    private func post(_ characters: String, keyCode: UInt16) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: keyCode == 125 ? [.numericPad, .function] : [],
                                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil, characters: characters,
                                               charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode) else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }

    // MARK: Windows

    /// Before a window is ordered in, and whatever an animation of its opening asks for.
    private func keepWindowsTransparent(for testCase: XCTestCase) throws {
        let setAlpha = #selector(setter: NSWindow.alphaValue)
        let systemsAlpha = unsafeBitCast(method_getImplementation(try XCTUnwrap(class_getInstanceMethod(NSWindow.self, setAlpha))),
                                         to: (@convention(c) (NSWindow, Selector, CGFloat) -> Void).self)
        let staysTransparent: @convention(block) (NSWindow, CGFloat) -> Void = { window, _ in systemsAlpha(window, setAlpha, 0) }
        try replace(setAlpha, of: NSWindow.self, with: staysTransparent, for: testCase)
        let order = #selector(NSWindow.order(_:relativeTo:))
        let systemsOrder = unsafeBitCast(method_getImplementation(try XCTUnwrap(class_getInstanceMethod(NSWindow.self, order))),
                                         to: (@convention(c) (NSWindow, Selector, Int, Int) -> Void).self)
        let ordersTransparent: @convention(block) (NSWindow, Int, Int) -> Void = { window, place, other in
            systemsAlpha(window, setAlpha, 0)
            window.ignoresMouseEvents = true
            systemsOrder(window, order, place, other)
        }
        try replace(order, of: NSWindow.self, with: ordersTransparent, for: testCase)
        for window in NSApp.windows { systemsAlpha(window, setAlpha, 0) }
    }

    // MARK: Drags

    private func keepDragsHere(for testCase: XCTestCase) throws {
        let begins: @MainActor @convention(block) (NSView, NSArray, NSEvent, AnyObject) -> NSDraggingSession = { [weak self] _, items, _, _ in
            self?.draggedItems = items.compactMap { item in (item as? NSDraggingItem)?.item as? any NSPasteboardWriting }
            return NSDraggingSession()
        }
        try replace(#selector(NSView.beginDraggingSession(with:event:source:)), of: NSView.self, with: begins, for: testCase)
        // A table's or an outline's drag begins here: none may reach the window server.
        let manager: AnyClass = try XCTUnwrap(NSClassFromString("NSCoreDragManager"))
        let beginsHere: @convention(block) (AnyObject, NSArray) -> NSDraggingSession = { [weak self] _, items in
            self?.draggedItems = items.compactMap { item in (item as? NSDraggingItem)?.item as? any NSPasteboardWriting }
            return NSDraggingSession()
        }
        let startsNone: @convention(block) (AnyObject) -> Void = { _ in XCTFail("A drag went past the test to the window server.") }
        try replace(NSSelectorFromString("beginDraggingSessionWithItems:fromWindow:withClipRect:event:gesture:source:"),
                    of: manager, with: beginsHere, for: testCase)
        try replace(NSSelectorFromString("dragImage:fromWindow:at:offset:event:pasteboard:source:slideBack:asynchronous:"),
                    of: manager, with: startsNone, for: testCase)
        try replace(NSSelectorFromString("_dragUntilMouseUp:modifiers:"), of: manager, with: startsNone, for: testCase)
    }

    private func replace(_ selector: Selector, of owner: AnyClass?, with implementation: Any, for testCase: XCTestCase) throws {
        let method = try XCTUnwrap(class_getInstanceMethod(owner, selector), "\(selector)")
        let systems = method_setImplementation(method, imp_implementationWithBlock(implementation))
        testCase.addTeardownBlock { @MainActor in method_setImplementation(method, systems) }
    }
}
#endif
