/**
 * File: GuideVideoStage.swift
 * ---------------------------
 * Layer: Tests
 * Description: Graphite's window on a copy of the guide vault for the Guide's videos, and the hand that plays a scene's
 *              steps in it: finds a button, a row or a word, touches it, types and draws.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// The window the scenes of `GuideVideosHostedTests` are played in: the app's root view over a copy of the guide vault
/// named as a reader's is, with a device state of its own, so a scene starts the same on every run.
@MainActor
final class GuideVideoStage {
    let workspace: WorkspaceModel
    private let window: UIWindow
    private let scene: UIWindowScene
    /// The windows of the scene, back to front in each level.
    private let windows: @MainActor () -> [UIWindow]
    private let responderWithKeyboard: @MainActor () -> UIView?
    private let touches: GuideVideoTouches

    /// How long a key takes, in seconds: slow enough to read along, with a rhythm that does not look like a machine's.
    private static let keySeconds: [Double] = [0.09, 0.12, 0.08, 0.14, 0.1]
    /// The pause after each step, so a viewer sees what it did.
    private static let afterStepSeconds = 0.35

    /// How long new words stand under the picture before the step they belong to: long enough to read them.
    private static func readingSeconds(of words: String) -> Double { max(0.9, 0.5 + Double(words.count) * 0.03) }

    var screenSize: CGSize { window.bounds.size }

    /// Plays the scene's steps, and notes in `times` when each starts and where its finger lands.
    func play(_ steps: [GuideVideoStep], times: GuideVideoTimes) async throws {
        touches.onLanding = { point in times.fingerLands(at: point) }
        defer { touches.onLanding = nil }
        for (index, step) in steps.enumerated() {
            times.stepStarts(index)
            if let words = step.say, step.wait == nil { try await expectThroughout(seconds: Self.readingSeconds(of: words)) }
            try await perform(step)
        }
    }

    /// `windowsBehind` are the app's own windows behind this one, whose buttons are not the scene's.
    private init(workspace: WorkspaceModel, window: UIWindow, windowsBehind: [UIWindow], scene: UIWindowScene) {
        self.workspace = workspace
        self.window = window
        self.scene = scene
        let sceneWindows: @MainActor () -> [UIWindow] = {
            scene.windows.filter { sceneWindow in !sceneWindow.isHidden && !windowsBehind.contains(sceneWindow) }
        }
        // A field above the keyboard, such as the file list's search, can be in the keyboard's window.
        responderWithKeyboard = { sceneWindows().reversed().lazy.compactMap { sceneWindow in Self.firstResponder(in: sceneWindow) }.first }
        windows = { [responderWithKeyboard] in
            // A panel in the keyboard's place has a window of its own that the scene does not name.
            let responder = responderWithKeyboard()
            let keyboardWindows = [responder?.inputAccessoryView?.window, responder?.inputView?.window].compactMap { keyboardWindow in keyboardWindow }
            return sceneWindows() + Set(keyboardWindows).subtracting(sceneWindows()).filter { keyboardWindow in !keyboardWindow.isHidden }
        }
        touches = GuideVideoTouches(scene: scene, windows: windows) { [responderWithKeyboard] in responderWithKeyboard()?.inputView }
    }

    static var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    /// The guide vault copied, indexed and shown as `performance` starts, in landscape on the iPad.
    static func open(_ performance: GuideVideoScene.Performance, for testCase: XCTestCase) async throws -> GuideVideoStage {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let root = try makeGuideCopy(for: testCase)
        for (path, text) in performance.notes ?? [:] { try Data(text.utf8).write(to: root.appendingPathComponent(path)) }

        let device = try IsolatedWorkspaceDevice.make(for: testCase)
        // The one-time hints and What's New would cover the scene.
        device.defaults.set(InteractionHint.allCases.map(\.rawValue), forKey: InteractionHintCoordinator.shownHintsKey)
        // A simulator has no Apple Pencil: the finger draws in its place.
        for key in ["GraphiteDrawingDrawsWithFinger", PDFAnnotationPreferenceKey.drawsWithFinger] { device.defaults.set(true, forKey: key) }
        let workspace = device.makeWorkspace()
        workspace.preferences.appearanceMode = .light
        try await workspace.openFolderAsVault(root)
        try await waitUntil("the guide is indexed", timeoutSeconds: 240) { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        for path in performance.folders ?? [] { workspace.expandedFolders.insert(try VaultPath(path)) }
        if let path = performance.opens { await open(path, in: workspace, view: performance.view) }

        let windowsBehind = scene.windows.filter { window in window.windowLevel == .normal }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: GraphiteRootView(workspace: workspace).defaultAppStorage(device.defaults))
        window.overrideUserInterfaceStyle = .light
        window.makeKeyAndVisible()
        testCase.addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
            // The guide's copy, and the vault a scene made.
            for vault in workspace.vaultLibrary.vaults { try? FileManager.default.removeItem(atPath: vault.lastKnownPath) } // Gone already: nothing to remove.
        }
        if !isPhone { try await turnSideways(scene) }
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        let stage = GuideVideoStage(workspace: workspace, window: window, windowsBehind: windowsBehind, scene: scene)
        try await expectThroughout(seconds: 2.5)
        for step in performance.preparation ?? [] { try await stage.perform(step) }
        return stage
    }

    /// The guide vault in a folder of the scenes' own in the app's Documents, so the list of vaults reads "On My iPad ›
    /// Graphite › Guide Videos" and not a temporary folder's random name.
    private static func makeGuideCopy(for testCase: XCTestCase) throws -> URL {
        let folder = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Guide Videos", isDirectory: true)
        try? FileManager.default.removeItem(at: folder) // Only there after a run that crashed.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        testCase.addTeardownBlock { try? FileManager.default.removeItem(at: folder) } // Gone already: nothing to remove.
        let root = folder.appendingPathComponent(GuideVaultCopy.folderName, isDirectory: true)
        try FileManager.default.copyItem(at: FixtureFolders.guideVault(ofDevice: GuideDevice.current.name), to: root)
        return root
    }

    /// Turns the simulated iPad on its side, as Simulator's Rotate Right does: iPadOS gives a window that can be resized the
    /// way the iPad is held, and takes no request of the app for another.
    private static func turnSideways(_ scene: UIWindowScene) async throws {
        try await waitUntil("the iPad is in landscape", timeoutSeconds: 20, pollingIntervalSeconds: 1) {
            let size = scene.effectiveGeometry.coordinateSpace.bounds.size
            if size.width > size.height { return true }
            SimulatedDeviceOrientation.turn(to: .landscapeLeft)
            return false
        }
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

    func close() {
        window.endEditing(true)
        window.isHidden = true
        window.rootViewController = nil
    }

    // MARK: Steps

    /// Plays one step; what a `list` step found is returned.
    @discardableResult
    func perform(_ step: GuideVideoStep) async throws -> [String] {
        // A simulator counts the Mac's keyboard as attached, which leaves out the bar above the iPad's keyboard.
        noteEditor()?.isHardwareKeyboardAttached = { false }
        if let target = step.tap {
            try await touches.tap(at: try await place(of: target))
        } else if let target = step.doubleTap {
            try await touches.doubleTap(at: try await place(of: target))
        } else if let target = step.hold {
            try await touches.press(at: try await place(of: target), seconds: step.seconds ?? 0.8)
        } else if let targets = step.drag {
            var points: [CGPoint] = []
            for target in targets { points.append(try await place(of: target)) }
            try await touches.drag(through: points, seconds: step.seconds ?? 0.8, holdBeforeSeconds: step.restSeconds ?? 0.1)
        } else if let text = step.type {
            try await waitUntil("a field has the keyboard", timeoutSeconds: 5) { self.responderWithKeyboard() != nil }
            for (index, character) in text.enumerated() {
                try insert(String(character))
                try await expectThroughout(seconds: Self.keySeconds[index % Self.keySeconds.count])
            }
        } else if let key = step.key {
            try press(key: key)
        } else if let seconds = step.wait {
            return try await rest(seconds: seconds)
        } else if let target = step.waitFor {
            _ = try await place(of: target)
        } else if let drawing = step.draw {
            try await draw(drawing)
        } else if let path = step.open {
            await Self.open(path, in: workspace, view: nil)
        } else if let text = step.cursorAfter {
            try placeCursor(after: text)
        } else if let text = step.list {
            return listing(of: text)
        } else {
            throw GuideVideoError.stepWithoutAction
        }
        return try await rest(seconds: Self.afterStepSeconds)
    }

    private func rest(seconds: Double) async throws -> [String] {
        try await expectThroughout(seconds: seconds)
        return []
    }

    private func draw(_ drawing: GuideVideoStep.Drawing) async throws {
        let origin = try await place(of: drawing.origin)
        for stroke in drawing.strokes {
            let points = stroke.compactMap { point in point.count == 2 ? CGPoint(x: origin.x + point[0], y: origin.y + point[1]) : nil }
            let length = zip(points, points.dropFirst()).reduce(0) { total, pair in total + hypot(pair.1.x - pair.0.x, pair.1.y - pair.0.y) }
            try await touches.drag(through: points, seconds: max(length / 100 * (drawing.secondsPerHundredPoints ?? 0.35), 0.12),
                                   holdBeforeSeconds: 0, holdAfterSeconds: 0, movesEvenly: true)
        }
    }

    // MARK: Typing

    private func insert(_ text: String) throws {
        switch responderWithKeyboard() {
        case let textView as UITextView:
            if textView.delegate?.textView?(textView, shouldChangeTextIn: textView.selectedRange, replacementText: text) != false { textView.insertText(text) }
        case let field as UITextField: field.insertText(text)
        case let input as any UIKeyInput: input.insertText(text)
        default: throw GuideVideoError.nothingToTypeIn
        }
    }

    private func press(key: String) throws {
        guard let responder = responderWithKeyboard() else { throw GuideVideoError.nothingToTypeIn }
        switch (key, responder) {
        case ("return", let field as UITextField):
            if field.delegate?.textFieldShouldReturn?(field) ?? true { field.sendActions(for: .editingDidEndOnExit) }
        case ("return", _): try insert("\n")
        case ("delete", let input as any UIKeyInput): input.deleteBackward()
        default: throw GuideVideoError.nothingToTypeIn
        }
    }

    private static func firstResponder(in view: UIView) -> UIView? {
        if view.isFirstResponder, view is any UIKeyInput { return view }
        for subview in view.subviews { if let found = firstResponder(in: subview) { return found } }
        return nil
    }

    private func placeCursor(after text: String) throws {
        guard let editor = noteEditor(), case let range = (editor.text as NSString).range(of: text), range.location != NSNotFound else {
            throw GuideVideoError.targetNotFound(text)
        }
        editor.beginEditing()
        editor.selectedRange = NSRange(location: NSMaxRange(range), length: 0)
        editor.delegate?.textViewDidChangeSelection?(editor)
    }

    // MARK: Finding

    /// Where `target` is on the screen, once it has come to rest there.
    private func place(of target: GuideVideoTarget) async throws -> CGPoint {
        var place: CGPoint?
        let deadline = ContinuousClock.now + .seconds(8)
        while ContinuousClock.now < deadline {
            let found = currentPlace(of: target)
            if let found, let place, hypot(found.x - place.x, found.y - place.y) < 0.5 { return found }
            place = found
            try await expectThroughout(seconds: 0.12)
        }
        throw GuideVideoError.targetNotFound("\(target)\n" + listing(of: "").joined(separator: "\n"))
    }

    private func currentPlace(of target: GuideVideoTarget) -> CGPoint? {
        guard let area = area(of: target) else { return nil }
        let offset = target.offset ?? [0, 0]
        let x = switch target.edge {
        case "leading": area.minX + 1
        case "trailing", "end": area.maxX - 1
        default: area.midX
        }
        return CGPoint(x: x + (offset.first ?? 0), y: area.midY + (offset.last ?? 0))
    }

    private func area(of target: GuideVideoTarget) -> CGRect? {
        if let point = target.point, point.count == 2 {
            return CGRect(x: window.bounds.width * point[0], y: window.bounds.height * point[1], width: 0, height: 0)
        }
        if let text = target.text { return area(ofNoteText: text, occurrence: target.occurrence ?? 0) }
        let areas = elementsOnScreen().filter { element in
            if let label = target.label { return element.label == label }
            if let start = target.labelStart { return element.label.hasPrefix(start) }
            return false
        }.map(\.frame)
        if target.occurrence == -1 { return areas.last }
        let occurrence = target.occurrence ?? 0
        return areas.indices.contains(occurrence) ? areas[occurrence] : nil
    }

    private struct ScreenElement {
        let label: String
        let frame: CGRect
    }

    /// What an assistive technology reads on the screen, front window first, from the top left in each.
    private func elementsOnScreen() -> [ScreenElement] {
        windows().filter { window in window.isUserInteractionEnabled }
            .sorted { first, second in first.windowLevel.rawValue > second.windowLevel.rawValue }
            .flatMap { window in
                accessibilityElements(in: window).map { object in
                    ScreenElement(label: object.accessibilityLabel ?? "", frame: object.accessibilityFrame)
                }
                .filter { element in !element.frame.isEmpty && self.window.bounds.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) }
                .sorted { first, second in (first.frame.minY.rounded(), first.frame.minX) < (second.frame.minY.rounded(), second.frame.minX) }
            }
    }

    private func listing(of text: String) -> [String] {
        elementsOnScreen().filter { element in text.isEmpty || element.label.localizedCaseInsensitiveContains(text) }
            .map { element in "\(element.label.prefix(80)) | \(NSCoder.string(for: element.frame.integral))" }
    }

    private func accessibilityElements(in object: NSObject) -> [NSObject] {
        if let view = object as? UIView, view.isHidden || view.alpha < 0.01 { return [] }
        var elements: [NSObject] = object.isAccessibilityElement ? [object] : []
        let count = object.accessibilityElementCount()
        if let children = object.accessibilityElements {
            elements += children.compactMap { child in child as? NSObject }.flatMap(accessibilityElements)
        } else if count != NSNotFound, count > 0 {
            elements += (0..<count).compactMap { elementIndex in object.accessibilityElement(at: elementIndex) as? NSObject }.flatMap(accessibilityElements)
        } else if let view = object as? UIView {
            elements += view.subviews.flatMap(accessibilityElements)
        }
        return elements
    }

    private func noteEditor() -> MarkdownTextView? {
        func search(_ view: UIView) -> MarkdownTextView? {
            if let editor = view as? MarkdownTextView, editor.window != nil, editor.bounds.width > 0, !editor.isHidden { return editor }
            for subview in view.subviews { if let found = search(subview) { return found } }
            return nil
        }
        return search(window)
    }

    private func area(ofNoteText text: String, occurrence: Int) -> CGRect? {
        guard let editor = noteEditor() else { return nil }
        let source = editor.text as NSString
        var range = source.range(of: text)
        for _ in 0..<max(occurrence, 0) where range.location != NSNotFound {
            range = source.range(of: text, range: NSRange(location: NSMaxRange(range), length: source.length - NSMaxRange(range)))
        }
        guard range.location != NSNotFound, let start = editor.position(from: editor.beginningOfDocument, offset: range.location),
              let end = editor.position(from: start, offset: range.length), let textRange = editor.textRange(from: start, to: end) else { return nil }
        let area = editor.convert(editor.firstRect(for: textRange), to: window)
        return area.isNull || area.isInfinite || area.isEmpty ? nil : area
    }
}
#endif
