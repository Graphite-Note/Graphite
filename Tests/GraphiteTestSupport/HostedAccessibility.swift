/**
 * File: HostedAccessibility.swift
 * -------------------------------
 * Layer: Tests
 * Description: The accessibility elements a SwiftUI view has in a Mac window, read and pressed as VoiceOver reads and
 *              presses them, without VoiceOver on and without a window anyone sees
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import ObjectiveC
import XCTest

/// SwiftUI makes no accessibility elements in a process until an assistive technology asks for them, which it does by
/// setting `AXEnhancedUserInterface` on the application. A test sets it on its own process, so nothing outside hears of it.
@MainActor
public enum HostedAccessibility {
    /// Lets the hosting views of this process have their accessibility elements until the test has ended.
    public static func turnOn(for testCase: XCTestCase) {
        setEnhancedUserInterface(true)
        testCase.addTeardownBlock { @MainActor in setEnhancedUserInterface(false) }
    }

    /// Tells the views of this process that VoiceOver is on until the test has ended. SwiftUI reads it from the workspace
    /// as a hosting view is made, and gives no way to set it for one view. VoiceOver itself stays off.
    public static func claimVoiceOverIsOn(for testCase: XCTestCase) throws {
        let getter = try XCTUnwrap(class_getInstanceMethod(NSWorkspace.self, #selector(getter: NSWorkspace.isVoiceOverEnabled)))
        let answersYes: @convention(block) (NSWorkspace) -> Bool = { _ in true }
        let systemsAnswer = method_setImplementation(getter, imp_implementationWithBlock(answersYes))
        noteVoiceOverChanged()
        testCase.addTeardownBlock { @MainActor in
            method_setImplementation(getter, systemsAnswer)
            noteVoiceOverChanged()
        }
    }

    /// SwiftUI keeps the answer until the workspace says that it changed.
    private static func noteVoiceOverChanged() {
        NSWorkspace.shared.willChangeValue(for: \.isVoiceOverEnabled)
        NSWorkspace.shared.didChangeValue(for: \.isVoiceOverEnabled)
    }

    /// Every element in `view`, outer ones first, as they are now. The rows of a `List` are left out: asked for from a test's
    /// task, SwiftUI's own code for them ends the process.
    public static func elements(in view: NSView) -> [HostedAccessibilityElement] {
        view.layoutSubtreeIfNeeded()
        var found: [HostedAccessibilityElement] = []
        func visit(_ object: NSObject, depth: Int) {
            let element = HostedAccessibilityElement(object: object)
            found.append(element)
            // Deeper than any view of Graphite, in case an element were its own descendant.
            guard depth < 80, !(object is NSTableView) else { return }
            for child in element.attribute("accessibilityChildren") as? [NSObject] ?? [] { visit(child, depth: depth + 1) }
        }
        visit(view, depth: 0)
        return found
    }

    /// The method is deprecated in favour of properties an application has not for this attribute.
    private static func setEnhancedUserInterface(_ isOn: Bool) {
        NSApplication.shared.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: isOn as NSNumber, with: "AXEnhancedUserInterface")
    }
}

/// One element as VoiceOver has it. Its attributes are read by the getters' names, which AppKit's views and SwiftUI's own
/// elements both answer, though SwiftUI's are not declared to.
@MainActor
public struct HostedAccessibilityElement {
    let object: NSObject

    public var role: String { attribute("accessibilityRole") as? String ?? "" }
    public var isButton: Bool { role == NSAccessibility.Role.button.rawValue }
    /// The name spoken for the element. A menu has it as its title; a text without a name of its own is its value.
    public var label: String {
        if let label = attribute("accessibilityLabel") as? String { return label }
        let title = attribute("accessibilityTitle")
        return (title as? NSAttributedString)?.string ?? title as? String ?? ""
    }
    public var value: String { attribute("accessibilityValue") as? String ?? "" }
    public var hint: String { attribute("accessibilityHelp") as? String ?? "" }
    /// Nil for what has no place on the screen.
    public var screenFrame: CGRect? { (attribute("accessibilityFrame") as? CGRect).flatMap { frame in frame.isEmpty ? nil : frame } }
    public var actionNames: [String] { customActions.map(\.name) }

    /// VoiceOver's press (Control-Option-Space). False when the element has nothing to press.
    @discardableResult
    public func press() -> Bool { attribute("accessibilityPerformPress") as? Bool ?? false }

    /// Chooses an action from VoiceOver's Actions menu. False when the element does not offer it.
    @discardableResult
    public func perform(actionNamed name: String) -> Bool {
        customActions.first { action in action.name == name }?.handler?() ?? false
    }

    private var customActions: [NSAccessibilityCustomAction] { attribute("accessibilityCustomActions") as? [NSAccessibilityCustomAction] ?? [] }

    func attribute(_ getter: String) -> Any? {
        object.responds(to: Selector(getter)) ? object.value(forKey: getter) : nil
    }
}
#endif
