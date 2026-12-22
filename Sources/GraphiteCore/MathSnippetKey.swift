/**
 * File: MathSnippetKey.swift
 * --------------------------
 * Layer: Core
 * Description: A key as LaTeX Suite's settings write it ("Tab", "Shift-Enter", "/"), and the ones Graphite's editor can give a snippet.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// A key press in the form of CodeMirror's key bindings, which LaTeX Suite's settings use:
/// modifiers, then the key, joined with `-`. Two spellings of one press are equal.
public struct MathSnippetKey: Hashable, Sendable {
    /// The press with its modifiers in one order, such as `Shift-Tab`.
    public let name: String

    public static let tab = MathSnippetKey(normalizedName: "Tab"), shiftTab = MathSnippetKey(normalizedName: "Shift-Tab")
    public static let enter = MathSnippetKey(normalizedName: "Enter"), shiftEnter = MathSnippetKey(normalizedName: "Shift-Enter")
    public static let backspace = MathSnippetKey(normalizedName: "Backspace")

    private init(normalizedName: String) { name = normalizedName }

    /// The key that types `character`.
    public init(character: String) { name = character }

    /// Reads a key as written in the settings; nil for an empty text or an unknown modifier.
    public init?(written: String) {
        guard !written.isEmpty else { return nil }
        // The last part is the key, and may be a `-` itself.
        var parts = written.dropLast().split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard let last = written.last else { return nil }
        if parts.isEmpty || written.dropLast().hasSuffix("-") {
            if !parts.isEmpty { parts.removeLast() }
            parts.append(String(last))
        } else {
            parts[parts.count - 1].append(last)
        }
        guard var key = parts.popLast() else { return nil }
        if key == "Space" { key = " " }
        var hasOption = false, hasControl = false, hasCommand = false, hasShift = false
        for modifier in parts {
            switch modifier.lowercased() {
            // `Mod` is Command on Apple's devices.
            case "cmd", "meta", "m", "mod": hasCommand = true
            case "a", "alt": hasOption = true
            case "c", "ctrl", "control": hasControl = true
            case "s", "shift": hasShift = true
            default: return nil
            }
        }
        name = (hasShift ? "Shift-" : "") + (hasCommand ? "Meta-" : "") + (hasControl ? "Ctrl-" : "") + (hasOption ? "Alt-" : "") + key
    }

    /// Whether Graphite's editor hands this press to the snippets: a typed character, Tab or
    /// Return, alone or with Shift.
    public var isAvailable: Bool {
        name.count == 1 || self == .tab || self == .shiftTab || self == .enter || self == .shiftEnter
    }
}
