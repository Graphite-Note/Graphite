/**
 * File: HapticCallsHostedTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: When Graphite asks UIKit for a haptic: a warning as a message appears, a tick for a view chosen in the note's
 *              view control and none for one changed another way; and a notice that comes in by moving, not by a cut.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 21/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteUI

/// Counts what UIKit's feedback generators are asked to play, which a simulator never lets anyone feel.
@MainActor
final class HapticCallSpy {
    enum Kind { case warning, selection, impact }
    private(set) var calls: [Kind] = []
    private var restorations: [() -> Void] = []

    init() {
        typealias Notify = @convention(block) (AnyObject, Int) -> Void
        typealias NotifyAt = @convention(block) (AnyObject, Int, CGPoint) -> Void
        typealias Play = @convention(block) (AnyObject) -> Void
        typealias PlayAt = @convention(block) (AnyObject, CGPoint) -> Void
        typealias Impact = @convention(block) (AnyObject, CGFloat) -> Void
        typealias ImpactAt = @convention(block) (AnyObject, CGFloat, CGPoint) -> Void
        let warning = UINotificationFeedbackGenerator.FeedbackType.warning.rawValue
        let notify: Notify = { [weak self] _, type in if type == warning { self?.calls.append(.warning) } }
        let notifyAt: NotifyAt = { [weak self] _, type, _ in if type == warning { self?.calls.append(.warning) } }
        let select: Play = { [weak self] _ in self?.calls.append(.selection) }
        let selectAt: PlayAt = { [weak self] _, _ in self?.calls.append(.selection) }
        let impact: Play = { [weak self] _ in self?.calls.append(.impact) }
        let impactAt: PlayAt = { [weak self] _, _ in self?.calls.append(.impact) }
        let impactIntensity: Impact = { [weak self] _, _ in self?.calls.append(.impact) }
        let impactIntensityAt: ImpactAt = { [weak self] _, _, _ in self?.calls.append(.impact) }
        replace(UINotificationFeedbackGenerator.self, "notificationOccurred:", notify)
        replace(UINotificationFeedbackGenerator.self, "notificationOccurred:atLocation:", notifyAt)
        replace(UISelectionFeedbackGenerator.self, "selectionChanged", select)
        replace(UISelectionFeedbackGenerator.self, "selectionChangedAtLocation:", selectAt)
        replace(UIImpactFeedbackGenerator.self, "impactOccurred", impact)
        replace(UIImpactFeedbackGenerator.self, "impactOccurredAtLocation:", impactAt)
        replace(UIImpactFeedbackGenerator.self, "impactOccurredWithIntensity:", impactIntensity)
        replace(UIImpactFeedbackGenerator.self, "impactOccurredWithIntensity:atLocation:", impactIntensityAt)
    }

    private func replace(_ generator: AnyClass, _ selectorName: String, _ block: Any) {
        guard let method = class_getInstanceMethod(generator, NSSelectorFromString(selectorName)) else { return }
        let original = method_setImplementation(method, imp_implementationWithBlock(block))
        restorations.append { method_setImplementation(method, original) }
    }

    func stop() { restorations.forEach { restore in restore() }; restorations = [] }
}

@MainActor
final class HapticCallsHostedTests: XCTestCase {
    private var spy: HapticCallSpy!

    /// Made as the test starts: XCTest makes the instances of all tests first, and the last spy made would hear every test's calls.
    override func setUp() async throws { spy = HapticCallSpy() }

    override func tearDown() async throws { spy.stop() }

    private func show(_ view: some View, size: CGSize = CGSize(width: 390, height: 500)) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        addTeardownBlock { @MainActor in
            window.rootViewController?.presentedViewController?.dismiss(animated: false)
            window.isHidden = true
            window.rootViewController = nil
        }
        return window
    }

    @Observable final class Model {
        var message: String?
        var notice: String?
        var mode = NoteViewMode.livePreview
    }

    private struct AlertHost: View {
        @Bindable var model: Model
        var body: some View { Color.clear.messageAlert($model.message) }
    }

    func testAMessageIsFeltOnceAsItAppears() async throws {
        let model = Model()
        let window = try show(AlertHost(model: model))
        try await expectThroughout(seconds: 0.2, "nothing is felt") { spy.calls.isEmpty }
        model.message = "The note could not be saved. The disk is full."
        try await waitUntil("the alert shows") { window.rootViewController?.presentedViewController != nil }
        try await waitUntil("the warning is asked for", timeoutSeconds: 5) { self.spy.calls.contains(.warning) }
        let count = spy.calls.count
        model.message = nil
        try await expectThroughout(seconds: 0.4, "a message that goes is not felt") { spy.calls.count == count }
    }

    private struct ControlHost: View {
        @Bindable var model: Model
        var body: some View { NoteViewModeControl(mode: model.mode) { mode in model.mode = mode } }
    }

    func testOnlyAViewChosenInTheControlIsFelt() async throws {
        let model = Model()
        let window = try show(ControlHost(model: model))
        try await expectThroughout(seconds: 0.2, "nothing is felt") { spy.calls.isEmpty }
        model.mode = .reading
        try await expectThroughout(seconds: 0.3, "a view a command, a link or a restored note chose is not felt") { spy.calls.isEmpty }

        try Self.setAccessibilityRuntimeEnabled(true)
        defer { try? Self.setAccessibilityRuntimeEnabled(false) }
        try await waitUntil("the control is there for VoiceOver") { Self.element(labelled: "Source", in: window) != nil }
        let source = try XCTUnwrap(Self.element(labelled: "Source", in: window))
        XCTAssertTrue(source.accessibilityActivate())
        try await waitUntil("the choice is felt", timeoutSeconds: 5) { self.spy.calls.contains(.selection) }
        XCTAssertEqual(model.mode, .source)
    }

    private struct NoticeHost: View {
        @Bindable var model: Model
        var body: some View { Color.white.overlay(alignment: .top) { NoticeBanner(notice: $model.notice) } }
    }

    /// The banner is drawn at places on its way, where a cut has only a picture without it and one with it.
    func testANoticeMovesIntoPlace() async throws {
        XCTAssertFalse(GraphiteMotion.isReduced, "This test needs Reduce Motion off: with it the notice fades.")
        let model = Model()
        let window = try show(NoticeHost(model: model))
        try await expectThroughout(seconds: 0.3)
        model.notice = "“Lecture.md” was moved to the vault's .trash folder."
        var pictures: Set<Data> = []
        let renderer = UIGraphicsImageRenderer(bounds: CGRect(x: 0, y: 0, width: window.bounds.width, height: 160))
        try await expectThroughout(seconds: 0.9) {
            let picture = renderer.image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) }
            if let data = picture.pngData() { pictures.insert(data) }
            return true
        }
        XCTAssertGreaterThan(pictures.count, 4, "The banner came in over several frames.")
    }

    private static func element(labelled label: String, in object: NSObject) -> NSObject? {
        if object.accessibilityLabel == label, object.isAccessibilityElement { return object }
        let count = object.accessibilityElementCount()
        let children: [NSObject] = if let elements = object.accessibilityElements {
            elements.compactMap { element in element as? NSObject }
        } else if count != NSNotFound, count > 0 {
            (0..<count).compactMap { elementIndex in object.accessibilityElement(at: elementIndex) as? NSObject }
        } else {
            (object as? UIView)?.subviews ?? []
        }
        return children.lazy.map { child in element(labelled: label, in: child) }.first { found in found != nil } ?? nil
    }

    /// SwiftUI builds its accessibility elements only while an assistive technology asks for them, as VoiceOver would.
    private static func setAccessibilityRuntimeEnabled(_ isEnabled: Bool) throws {
        let library = try XCTUnwrap(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW), "The simulator's accessibility library.")
        typealias Setter = @convention(c) (Int32) -> Void
        for name in ["_AXSSetAutomationEnabled", "_AXSApplicationAccessibilitySetEnabled"] {
            let symbol = try XCTUnwrap(dlsym(library, name), name)
            unsafeBitCast(symbol, to: Setter.self)(isEnabled ? 1 : 0)
        }
    }
}
#endif
