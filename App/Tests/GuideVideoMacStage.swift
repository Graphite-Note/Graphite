/**
 * File: GuideVideoMacStage.swift
 * ------------------------------
 * Layer: Tests
 * Description: Graphite's own window on the Mac on a copy of the guide vault for the Guide's videos, and the hand that
 *              plays a scene's steps in it: finds a button, a row or a word, clicks it, types and presses shortcuts.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import Vision
import GraphiteCore
@testable import GraphiteUI

/// The app's own window, so the menu bar's shortcuts act in it. Places are in points of the clip's picture, from its top
/// left, which has a little ground around the window (`GuideVideoMacPicture`).
@MainActor
final class GuideVideoMacStage {
    let workspace: WorkspaceModel
    let window: NSWindow
    let picture: GuideVideoMacPicture
    private var times: GuideVideoTimes?
    private var pointer: CGPoint
    private var playedMomentCount = 0

    /// As the iPad's: a hand's rhythm, a pause after each step, and time to read new words before their step.
    private static let keySeconds: [Double] = [0.09, 0.12, 0.08, 0.14, 0.1]
    private static let afterStepSeconds = 0.35
    private static let viewModeNames = ["Reading", "Live Preview", "Source"]
    private static let windowSize = NSSize(width: 1_240, height: 850)

    private static func readingSeconds(of words: String) -> Double { max(0.9, 0.5 + Double(words.count) * 0.03) }

    var stageSize: CGSize { GuideVideoMacPicture.stageSize(of: window) }

    private init(workspace: WorkspaceModel, window: NSWindow) throws {
        self.workspace = workspace
        self.window = window
        picture = try GuideVideoMacPicture(window: window, workspace: workspace)
        pointer = CGPoint(x: GuideVideoMacPicture.stageSize(of: window).width * 0.62, y: GuideVideoMacPicture.stageSize(of: window).height * 0.72)
    }

    /// The guide vault copied, indexed and shown as `performance` starts.
    static func open(_ performance: GuideVideoScene.Performance, for testCase: XCTestCase) async throws -> GuideVideoMacStage {
        let window = try XCTUnwrap(AppSceneWindow.workspaceWindow(), "the app's own window")
        let workspace = try XCTUnwrap(AppSceneWindow.workspace(of: window), "the workspace of the app's own window")
        XCTAssertEqual(window.alphaValue, 0, "Without scripts/unseen-windows-for-one-app.m the scene would play over other people's work.")
        let root = try folderOfVaults(for: testCase).appendingPathComponent(GuideVaultCopy.folderName, isDirectory: true)
        try FileManager.default.copyItem(at: FixtureFolders.guideVault(ofDevice: GuideDevice.mac.name), to: root)
        for (path, text) in performance.notes ?? [:] { try Data(text.utf8).write(to: root.appendingPathComponent(path)) }
        workspace.preferences.appearanceMode = .light
        window.appearance = NSAppearance(named: .aqua)
        window.setFrame(NSRect(origin: window.frame.origin, size: windowSize), display: true)
        // SwiftUI and the menu bar answer as in the application in front, which this process reads itself as.
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        window.showInvisibly()
        window.makeKey()
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification] { NotificationCenter.default.post(name: name, object: window) }
        try await workspace.openFolderAsVault(root)
        try await waitUntil("the guide is indexed", timeoutSeconds: 240) { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        for path in performance.folders ?? [] { workspace.expandedFolders.insert(try VaultPath(path)) }
        if let path = performance.opens { await open(path, in: workspace, view: performance.view) }
        let stage = try GuideVideoMacStage(workspace: workspace, window: window)
        try await expectThroughout(seconds: 2.5)
        for step in performance.preparation ?? [] { try await stage.perform(step) }
        return stage
    }

    /// The Documents folder of the home folder the copy was given, as the list of vaults says where each one is; else, and for
    /// the second scene of a rehearsal, a temporary folder, so that the person's own Documents stay as they are.
    private static func folderOfVaults(for testCase: XCTestCase) throws -> URL {
        let documents = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"].map { home in
            URL(fileURLWithPath: home, isDirectory: true).appendingPathComponent("Documents", isDirectory: true)
        }
        guard let documents else { return try TemporaryVault.make(prefix: "GuideVideos", for: testCase).root }
        let guide = documents.appendingPathComponent(GuideVaultCopy.folderName, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: guide.path) else { return try TemporaryVault.make(prefix: "GuideVideos", for: testCase).root }
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        testCase.addTeardownBlock { try? FileManager.default.removeItem(at: guide) } // Gone already, or removed with the home folder.
        return documents
    }

    private static func open(_ path: String, in workspace: WorkspaceModel, view: String?) async {
        guard let vaultPath = try? VaultPath(path) else { return XCTFail("Not a path: \(path)") } // The scene file's own text.
        _ = await workspace.open(vaultPath, placement: .currentTab)
        guard let session = workspace.markdownSession else { return }
        switch view {
        case "reading": session.viewMode = .reading
        case "source": session.viewMode = .source
        default: session.viewMode = .livePreview
        }
    }

    // MARK: Steps

    func play(_ steps: [GuideVideoStep], times: GuideVideoTimes) async throws {
        self.times = times
        defer { self.times = nil }
        times.pointerIs(at: pointer)
        for (index, step) in steps.enumerated() {
            times.stepStarts(index)
            if let words = step.say, step.wait == nil { try await expectThroughout(seconds: Self.readingSeconds(of: words)) }
            try await perform(step)
        }
    }

    /// Plays one step; what a `list` step found is returned.
    @discardableResult
    func perform(_ step: GuideVideoStep) async throws -> [String] {
        if let target = step.tap {
            try await click(at: try await place(of: target), count: 1)
        } else if let target = step.doubleTap {
            try await click(at: try await place(of: target), count: 2)
        } else if let targets = step.drag {
            var points: [CGPoint] = []
            for target in targets { points.append(try await place(of: target)) }
            try await drag(through: points, seconds: step.seconds ?? 0.8)
        } else if let target = step.scroll {
            try await scroll(at: try await place(of: target), by: step.points ?? 0, seconds: step.seconds ?? 0.8)
        } else if let text = step.type {
            for (index, character) in text.enumerated() {
                try post(key: GuideVideoMacKey(typing: character))
                try await expectThroughout(seconds: Self.keySeconds[index % Self.keySeconds.count])
            }
        } else if let name = step.key {
            try post(key: try GuideVideoMacKey(named: name))
        } else if let seconds = step.wait {
            try await expectThroughout(seconds: seconds)
            return []
        } else if let target = step.waitFor {
            _ = try await place(of: target)
        } else if let path = step.open {
            await Self.open(path, in: workspace, view: nil)
        } else if let path = step.copy {
            try copyPicture(at: path)
        } else if let text = step.list {
            return try await listing(of: text)
        } else if let path = step.picture {
            picture.draw()
            if let image = picture.image() { GuideVideoMacPicture.write(image, to: URL(fileURLWithPath: path)) }
            return []
        } else {
            throw GuideVideoError.stepWithoutAction
        }
        try await expectThroughout(seconds: Self.afterStepSeconds)
        return []
    }

    /// The pasteboard is the copy's own (scripts/unseen-windows-for-one-app.m), not the person's.
    private func copyPicture(at path: String) throws {
        let root = try XCTUnwrap(workspace.store?.root, "the open vault's folder")
        let data = try Data(contentsOf: root.appendingPathComponent(path))
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: .png)
    }

    // MARK: The hand

    /// One moment of the hand: where the pointer is, and the event it sends.
    private struct HandMoment: @unchecked Sendable { // Its event is made and posted on the main thread.
        /// Since the moment before.
        let seconds: Double
        let event: NSEvent?
        let place: CGPoint
        /// Whether a press begins here.
        var lands = false
    }

    /// Timers in the common modes post the moments, as a press on a list or a text keeps the main thread in a loop of its own
    /// until the button is let go, when no task of the main actor runs.
    private func post(_ moments: [HandMoment]) async throws {
        guard !moments.isEmpty else { return }
        playedMomentCount = 0
        var delay = 0.0
        for moment in moments {
            delay += moment.seconds
            let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.play(moment) }
            }
            RunLoop.main.add(timer, forMode: .common)
        }
        try await waitUntil("the hand is done", timeoutSeconds: delay + 20) { self.playedMomentCount == moments.count }
    }

    private func play(_ moment: HandMoment) {
        playedMomentCount += 1
        pointer = moment.place
        times?.pointerIs(at: moment.place)
        if moment.lands { times?.fingerLands(at: moment.place) }
        if let event = moment.event { NSApp.postEvent(event, atStart: false) }
    }

    /// The pointer's way to `point`, slow at both ends, faster the farther it is.
    private func approach(_ point: CGPoint) -> [HandMoment] {
        let distance = hypot(point.x - pointer.x, point.y - pointer.y)
        let count = max(Int(min(0.35 + distance / 1_400, 0.9) * 60), 2)
        return Self.places(from: pointer, to: point, count: count).map { place in
            HandMoment(seconds: 1.0 / 60, event: mouseEvent(.mouseMoved, at: place), place: place)
        }
    }

    private static func places(from start: CGPoint, to end: CGPoint, count: Int) -> [CGPoint] {
        (1...count).map { step in
            let share = Double(step) / Double(count), eased = share * share * (3 - 2 * share)
            return CGPoint(x: start.x + (end.x - start.x) * eased, y: start.y + (end.y - start.y) * eased)
        }
    }

    private func click(at point: CGPoint, count: Int) async throws {
        var moments = approach(point)
        for press in 1...count {
            moments.append(HandMoment(seconds: press == 1 ? 0.12 : 0.09, event: mouseEvent(.leftMouseDown, at: point, clickCount: press), place: point, lands: press == 1))
            moments.append(HandMoment(seconds: 0.08, event: mouseEvent(.leftMouseUp, at: point, clickCount: press), place: point))
        }
        try await post(moments)
    }

    private func drag(through points: [CGPoint], seconds: Double) async throws {
        guard let first = points.first, let last = points.last else { return }
        var moments = approach(first)
        moments.append(HandMoment(seconds: 0.12, event: mouseEvent(.leftMouseDown, at: first), place: first, lands: true))
        let count = max(Int(seconds * 60 / Double(max(points.count - 1, 1))), 2)
        for (start, end) in zip(points, points.dropFirst()) {
            moments += Self.places(from: start, to: end, count: count).map { place in
                HandMoment(seconds: 1.0 / 60, event: mouseEvent(.leftMouseDragged, at: place), place: place)
            }
        }
        moments.append(HandMoment(seconds: 0.15, event: mouseEvent(.leftMouseUp, at: last), place: last))
        try await post(moments)
    }

    private func scroll(at point: CGPoint, by points: Double, seconds: Double) async throws {
        try await post(approach(point))
        guard let target = panelAndPoint(at: point), let content = target.window.contentView?.superview,
              let scrollView = Self.scrollView(under: target.point, in: content) else { throw GuideVideoError.nothingAtPoint(point) }
        let clipView = scrollView.contentView
        let start = clipView.bounds.origin.y
        let lowest = -scrollView.contentInsets.top, highest = max((scrollView.documentView?.frame.height ?? 0) - clipView.bounds.height + scrollView.contentInsets.bottom, lowest)
        let end = min(max(start + points, lowest), highest)
        let count = max(Int(seconds * 60), 2)
        for place in Self.places(from: CGPoint(x: 0, y: start), to: CGPoint(x: 0, y: end), count: count) {
            clipView.scroll(to: NSPoint(x: clipView.bounds.origin.x, y: place.y))
            scrollView.reflectScrolledClipView(clipView)
            try await expectThroughout(seconds: 1.0 / 60)
        }
    }

    private static func scrollView(under windowPoint: CGPoint, in root: NSView) -> NSScrollView? {
        ReleaseVaultViews.descendants(of: root, ofType: NSScrollView.self).filter(ReleaseVaultViews.isShown)
            .filter { scrollView in scrollView.convert(scrollView.bounds, to: nil).contains(windowPoint) }
            .min { first, second in first.bounds.height * first.bounds.width < second.bounds.height * second.bounds.width }
    }

    private func mouseEvent(_ type: NSEvent.EventType, at point: CGPoint, clickCount: Int = 1) -> NSEvent? {
        guard let target = panelAndPoint(at: point) else { return nil }
        return NSEvent.mouseEvent(with: type, location: target.point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                  windowNumber: target.window.windowNumber, context: nil, eventNumber: 0,
                                  clickCount: type == .mouseMoved ? 0 : clickCount, pressure: type == .mouseMoved || type == .leftMouseUp ? 0 : 1)
    }

    /// The frontmost of the window and its panels under a place of the clip, and the place in it.
    private func panelAndPoint(at point: CGPoint) -> (window: NSWindow, point: CGPoint)? {
        let onScreen = CGPoint(x: window.frame.minX - GuideVideoMacPicture.ground + point.x, y: window.frame.maxY + GuideVideoMacPicture.ground - point.y)
        let shown = picture.panels().reversed().first { panel in panel.frame.contains(onScreen) } ?? window
        return (shown, shown.convertPoint(fromScreen: onScreen))
    }

    /// A shortcut takes the menu bar's own item, as macOS's matching of an event made by a test took ⇧⌘E's item for ⌘E.
    private func post(key: GuideVideoMacKey) throws {
        if key.modifiers.contains(.command), let menu = NSApp.mainMenu { MacMenuBarItems.fill(menu) } // As the app does at the first shortcut.
        if key.modifiers.contains(.command), let menu = NSApp.mainMenu, let item = Self.item(answering: key, in: menu), let itemMenu = item.menu {
            itemMenu.performActionForItem(at: itemMenu.index(of: item))
            return
        }
        let keyWindow = NSApp.keyWindow ?? window
        // Edit › Paste stays dimmed for a picture alone while the pasteboard is the copy's own.
        if key.modifiers == .command, key.letter == "v" {
            NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
            return
        }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: key.modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: keyWindow.windowNumber, context: nil, characters: key.characters,
                                         charactersIgnoringModifiers: key.charactersIgnoringModifiers, isARepeat: false, keyCode: key.code)
            NSApp.postEvent(try XCTUnwrap(event), atStart: false)
        }
    }

    private static func item(answering key: GuideVideoMacKey, in menu: NSMenu) -> NSMenuItem? {
        menu.update()
        for item in menu.items {
            if let submenu = item.submenu {
                if let found = Self.item(answering: key, in: submenu) { return found }
                continue
            }
            let letter = item.keyEquivalent
            guard !letter.isEmpty, item.isEnabled else { continue }
            let mask = item.keyEquivalentModifierMask.union(letter != letter.lowercased() ? .shift : [])
            if letter.lowercased() == key.letter, mask.intersection([.command, .shift, .option, .control]) == key.modifiers { return item }
        }
        return nil
    }

    // MARK: Finding

    private func place(of target: GuideVideoTarget) async throws -> CGPoint {
        let deadline = ContinuousClock.now + .seconds(8)
        var previous: CGPoint?
        while ContinuousClock.now < deadline {
            let found = try await currentPlace(of: target)
            // What the picture says is read from a picture of its own, slow enough that it has come to rest.
            if let found, target.reads != nil || target.point != nil { return found }
            if let found, let previous, hypot(found.x - previous.x, found.y - previous.y) < 0.5 { return found }
            previous = found
            try await expectThroughout(seconds: 0.12)
        }
        throw GuideVideoError.targetNotFound("\(target)\n" + (try await listing(of: "")).joined(separator: "\n"))
    }

    private func currentPlace(of target: GuideVideoTarget) async throws -> CGPoint? {
        guard let area = try await area(of: target) else { return nil }
        let x = switch target.edge {
        case "leading": area.minX + 1
        case "trailing", "end": area.maxX - 1
        default: area.midX
        }
        return CGPoint(x: x + (target.offset?.first ?? 0), y: area.midY + (target.offset?.last ?? 0))
    }

    private func area(of target: GuideVideoTarget) async throws -> CGRect? {
        if let point = target.point, point.count == 2 {
            return CGRect(x: stageSize.width * point[0], y: stageSize.height * point[1], width: 0, height: 0)
        }
        if let text = target.text { return area(ofNoteText: text, occurrence: target.occurrence ?? 0) }
        let areas = if let words = target.reads {
            try await wordsInPicture(within: target.within).compactMap { line in line.area(of: words, stageSize: stageSize) }
        } else {
            namedElements().filter { element in
                if let label = target.label { return element.label == label }
                return target.labelStart.map(element.label.hasPrefix) ?? false
            }.map(\.area)
        }
        if target.occurrence == -1 { return areas.last }
        return areas.indices.contains(target.occurrence ?? 0) ? areas[target.occurrence ?? 0] : nil
    }

    private struct NamedElement {
        let label: String
        let area: CGRect
    }

    /// The toolbar's items and the rows of the file list, which AppKit knows by name.
    private func namedElements() -> [NamedElement] {
        var elements: [NamedElement] = (window.toolbar?.items ?? []).flatMap { item -> [NamedElement] in
            guard let view = item.view, view.window != nil else { return [] }
            let area = stageArea(of: view.bounds, in: view)
            // The three ways to see a note are one item without a name.
            guard item.label.isEmpty, (80...130).contains(area.width) else { return [NamedElement(label: item.label, area: area)] }
            let width = area.width / CGFloat(Self.viewModeNames.count)
            return Self.viewModeNames.enumerated().map { index, name in
                NamedElement(label: name, area: CGRect(x: area.minX + CGFloat(index) * width, y: area.minY, width: width, height: area.height))
            }
        }
        guard let frameView = window.contentView?.superview else { return elements }
        for outlineView in ReleaseVaultViews.descendants(of: frameView, ofType: FileTreeOutlineView.self) where ReleaseVaultViews.isShown(outlineView) {
            let rows = outlineView.rows(in: outlineView.visibleRect)
            for row in rows.lowerBound..<rows.upperBound {
                guard let node = outlineView.item(atRow: row) as? FileTreeNode else { continue }
                let name = node.path.name.hasSuffix(".md") ? String(node.path.name.dropLast(3)) : node.path.name
                elements.append(NamedElement(label: name, area: stageArea(of: outlineView.frameOfCell(atColumn: 0, row: row), in: outlineView)))
            }
        }
        for button in ReleaseVaultViews.descendants(of: frameView, ofType: NSControl.self) where ReleaseVaultViews.isShown(button) {
            if let label = button.accessibilityLabel(), !label.isEmpty { elements.append(NamedElement(label: label, area: stageArea(of: button.bounds, in: button))) }
        }
        return elements
    }

    private func stageArea(of area: CGRect, in view: NSView) -> CGRect {
        guard let shown = view.window else { return .null }
        return stageArea(onScreen: shown.convertToScreen(view.convert(area, to: nil)))
    }

    private func stageArea(onScreen area: CGRect) -> CGRect {
        CGRect(x: area.minX - window.frame.minX + GuideVideoMacPicture.ground, y: window.frame.maxY + GuideVideoMacPicture.ground - area.maxY,
               width: area.width, height: area.height)
    }

    private func area(ofNoteText text: String, occurrence: Int) -> CGRect? {
        guard let content = window.contentView, let editor = ReleaseVaultViews.noteTextView(in: content) else { return nil }
        let source = editor.string as NSString
        var range = source.range(of: text)
        for _ in 0..<max(occurrence, 0) where range.location != NSNotFound {
            range = source.range(of: text, range: NSRange(location: NSMaxRange(range), length: source.length - NSMaxRange(range)))
        }
        guard range.location != NSNotFound else { return nil }
        let area = editor.firstRect(forCharacterRange: range, actualRange: nil)
        return area.isEmpty || area.isNull || area.isInfinite ? nil : stageArea(onScreen: area)
    }

    // MARK: Reading the picture

    private struct ReadLine: @unchecked Sendable { // `recognizedText` is only read, by one thread at a time.
        let recognizedText: VNRecognizedText
        /// In shares of the clip, from its upper left corner.
        let area: CGRect
        /// The part of the clip that was read, in the same shares.
        let part: CGRect

        /// Where `words` stand in the line, in points of the clip.
        func area(of words: String, stageSize: CGSize) -> CGRect? {
            guard let range = recognizedText.string.range(of: words), let found = try? recognizedText.boundingBox(for: range) else { return nil } // No box: not found.
            let share = Self.share(of: found.boundingBox, in: part)
            return CGRect(x: share.minX * stageSize.width, y: share.minY * stageSize.height, width: share.width * stageSize.width, height: share.height * stageSize.height)
        }

        /// Vision counts from the lower left corner of the picture it was given.
        static func share(of box: CGRect, in part: CGRect) -> CGRect {
            CGRect(x: part.minX + box.minX * part.width, y: part.minY + (1 - box.maxY) * part.height, width: box.width * part.width, height: box.height * part.height)
        }
    }

    /// Every line of words in the window's picture, from the top; with `within`, in that part of it alone, which takes less time.
    /// SwiftUI gives a test in its own process no elements.
    private func wordsInPicture(within: [Double]? = nil) async throws -> [ReadLine] {
        picture.draw()
        guard let whole = picture.image() else { return [] }
        let part = within.flatMap { corners in
            corners.count == 4 ? CGRect(x: corners[0], y: corners[1], width: corners[2] - corners[0], height: corners[3] - corners[1]) : nil
        } ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let (width, height) = (Double(whole.width), Double(whole.height))
        guard let image = whole.cropping(to: CGRect(x: part.minX * width, y: part.minY * height, width: part.width * width, height: part.height * height)) else { return [] }
        return try await Task.detached {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: image).perform([request])
            return (request.results ?? []).compactMap { observation in
                observation.topCandidates(1).first.map { text in ReadLine(recognizedText: text, area: ReadLine.share(of: observation.boundingBox, in: part), part: part) }
            }.sorted { first, second in first.area.minY < second.area.minY }
        }.value
    }

    private func listing(of text: String) async throws -> [String] {
        if text.hasPrefix("views ") { return viewLines(naming: String(text.dropFirst(6))) }
        if text.hasPrefix("menu ") { return menuLines(of: String(text.dropFirst(5))) }
        if text == "toolbar" { return (window.toolbar?.items ?? []).map { item in "\(item.itemIdentifier.rawValue) | \(item.label) | \(item.view.map { view in "\(type(of: view)) \(ObjectIdentifier(view))" } ?? "")" } }
        let named = namedElements().map { element in "\(element.label) | \(element.area.integral)" }
        let read = try await wordsInPicture().map { line in "reads \(line.recognizedText.string) | \(line.area)" }
        let windows = NSApp.windows.filter(\.isVisible).map { shown in "window \(type(of: shown)) \(shown.title) \(shown.frame) key \(shown.isKeyWindow)" }
        let responder = ["responder \(String(describing: NSApp.keyWindow?.firstResponder.map { responder in type(of: responder) }))"]
        return (named + read + windows + responder).filter { line in text.isEmpty || line.localizedCaseInsensitiveContains(text) }
    }
}

extension GuideVideoMacStage {
    /// For a rehearsal: the views whose class has `name` in it, with what is above them.
    private func viewLines(naming name: String) -> [String] {
        func lines(of view: NSView, above: String) -> [String] {
            let kind = "\(type(of: view))"
            let path = above + "/" + kind.prefix(40)
            let isNamed = name.isEmpty || kind.contains(name)
            let effect = (view as? NSVisualEffectView).map { effect in " material \(effect.material.rawValue) blending \(effect.blendingMode.rawValue) emphasized \(effect.isEmphasized)" } ?? ""
            let line = isNamed ? ["\(path.suffix(200)) \(view.convert(view.bounds, to: nil).integral) hidden \(view.isHidden) alpha \(view.alphaValue)\(effect)"] : []
            return line + view.subviews.flatMap { child in lines(of: child, above: path) }
        }
        return ([window] + picture.panels()).flatMap { shown in shown.contentView?.superview.map { view in lines(of: view, above: "") } ?? [] }
    }

    /// For a rehearsal: a menu's items as macOS holds them.
    private func menuLines(of title: String) -> [String] {
        guard let menu = NSApp.mainMenu?.items.first(where: { item in item.title == title })?.submenu else { return ["no menu \(title)"] }
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
        return menu.items.map { item in "\(item.title) | \(item.keyEquivalent) | \(item.keyEquivalentModifierMask.rawValue >> 16) | enabled \(item.isEnabled)" }
    }
}

/// A key as an event needs it.
struct GuideVideoMacKey {
    let characters: String
    let charactersIgnoringModifiers: String
    let code: UInt16
    let modifiers: NSEvent.ModifierFlags
    /// The key without what is held with it, as a menu item names it.
    var letter: String { charactersIgnoringModifiers.lowercased() }

    private static let namedKeys: [String: (characters: String, code: UInt16)] = [
        "return": ("\r", 36), "tab": ("\t", 48), "space": (" ", 49), "delete": ("\u{7F}", 51), "escape": ("\u{1B}", 53),
        "left": ("\u{F702}", 123), "right": ("\u{F703}", 124), "down": ("\u{F701}", 125), "up": ("\u{F700}", 126),
    ]
    /// The keys of the scenes' shortcuts on the U.S. layout.
    private static let letterCodes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
    ]

    init(typing character: Character) {
        characters = String(character)
        charactersIgnoringModifiers = String(character)
        code = character == " " ? 49 : Self.letterCodes[Character(character.lowercased())] ?? 0
        modifiers = character.isUppercase ? .shift : []
    }

    /// `return`, `command+b` or `control+command+s`.
    init(named name: String) throws {
        var parts = name.split(separator: "+").map(String.init)
        guard let key = parts.popLast() else { throw GuideVideoError.stepWithoutAction }
        var held: NSEvent.ModifierFlags = []
        for part in parts {
            switch part {
            case "command": held.insert(.command)
            case "shift": held.insert(.shift)
            case "option": held.insert(.option)
            case "control": held.insert(.control)
            default: throw GuideVideoError.targetNotFound(name)
            }
        }
        if let named = Self.namedKeys[key] {
            characters = named.characters
            charactersIgnoringModifiers = named.characters
            code = named.code
            if (123...126).contains(named.code) { held.formUnion([.numericPad, .function]) }
        } else {
            guard let letter = key.first, key.count == 1, let letterCode = Self.letterCodes[letter] else { throw GuideVideoError.targetNotFound(name) }
            let shifted = held.contains(.shift) ? key.uppercased() : key
            // As a keyboard sends them: ⌃ and a letter types a control character, and with ⌘ the letter stays small under ⇧.
            characters = held.contains(.control) ? letter.asciiValue.map { value in String(UnicodeScalar(value & 0x1F)) } ?? key
                : held.contains(.command) ? key : shifted
            charactersIgnoringModifiers = shifted
            code = letterCode
        }
        modifiers = held
    }
}
#endif
