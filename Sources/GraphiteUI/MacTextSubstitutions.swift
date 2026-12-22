/**
 * File: MacTextSubstitutions.swift
 * --------------------------------
 * Layer: UI
 * Description: The Mac's automatic text changes in a note, which are off until chosen in Edit > Substitutions.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if os(macOS)
import AppKit

/// What AppKit may change or mark by itself while a note is typed. AppKit turns most of them on, which rewrites
/// Markdown as it is typed (a corrected wikilink names another note), so a note starts with none. The person's own
/// choices in Edit > Spelling and Grammar and Edit > Substitutions, or the same submenus of the context menu, are kept.
struct MacTextSubstitutions: OptionSet {
    let rawValue: Int

    static let spellingCorrection = MacTextSubstitutions(rawValue: 1 << 0)
    static let textReplacement = MacTextSubstitutions(rawValue: 1 << 1)
    static let smartQuotes = MacTextSubstitutions(rawValue: 1 << 2)
    static let smartDashes = MacTextSubstitutions(rawValue: 1 << 3)
    static let smartInsertDelete = MacTextSubstitutions(rawValue: 1 << 4)
    static let textCompletion = MacTextSubstitutions(rawValue: 1 << 5)
    static let dataDetection = MacTextSubstitutions(rawValue: 1 << 6)
    static let linkDetection = MacTextSubstitutions(rawValue: 1 << 7)

    /// Where this Mac keeps the choices, as the raw value.
    static let preferenceKey = "GraphiteMacNoteTextSubstitutions"

    /// What a text view does now.
    @MainActor
    init(of textView: NSTextView) {
        self.init()
        if textView.isAutomaticSpellingCorrectionEnabled { insert(.spellingCorrection) }
        if textView.isAutomaticTextReplacementEnabled { insert(.textReplacement) }
        if textView.isAutomaticQuoteSubstitutionEnabled { insert(.smartQuotes) }
        if textView.isAutomaticDashSubstitutionEnabled { insert(.smartDashes) }
        if textView.smartInsertDeleteEnabled { insert(.smartInsertDelete) }
        if textView.isAutomaticTextCompletionEnabled { insert(.textCompletion) }
        if textView.isAutomaticDataDetectionEnabled { insert(.dataDetection) }
        if textView.isAutomaticLinkDetectionEnabled { insert(.linkDetection) }
    }

    init(rawValue: Int) { self.rawValue = rawValue }

    /// Gives a text view these choices, which is no new choice for it to report.
    @MainActor
    func apply(to textView: NSTextView) {
        let noteTextView = textView as? MarkdownMacTextView, report = noteTextView?.substitutionsWereChosen
        noteTextView?.substitutionsWereChosen = nil
        defer { noteTextView?.substitutionsWereChosen = report }
        textView.isAutomaticSpellingCorrectionEnabled = contains(.spellingCorrection)
        textView.isAutomaticTextReplacementEnabled = contains(.textReplacement)
        textView.isAutomaticQuoteSubstitutionEnabled = contains(.smartQuotes)
        textView.isAutomaticDashSubstitutionEnabled = contains(.smartDashes)
        textView.smartInsertDeleteEnabled = contains(.smartInsertDelete)
        textView.isAutomaticTextCompletionEnabled = contains(.textCompletion)
        textView.isAutomaticDataDetectionEnabled = contains(.dataDetection)
        textView.isAutomaticLinkDetectionEnabled = contains(.linkDetection)
    }
}

/// AppKit's own switches for them. The menus and the Substitutions panel both set these, and the panel sends no menu
/// action, so each choice is reported from here: the other notes and the next launch follow it.
extension MarkdownMacTextView {
    override var isAutomaticSpellingCorrectionEnabled: Bool { didSet { reportSubstitutions(changed: isAutomaticSpellingCorrectionEnabled != oldValue) } }
    override var isAutomaticTextReplacementEnabled: Bool { didSet { reportSubstitutions(changed: isAutomaticTextReplacementEnabled != oldValue) } }
    override var isAutomaticQuoteSubstitutionEnabled: Bool { didSet { reportSubstitutions(changed: isAutomaticQuoteSubstitutionEnabled != oldValue) } }
    override var isAutomaticDashSubstitutionEnabled: Bool { didSet { reportSubstitutions(changed: isAutomaticDashSubstitutionEnabled != oldValue) } }
    override var smartInsertDeleteEnabled: Bool { didSet { reportSubstitutions(changed: smartInsertDeleteEnabled != oldValue) } }
    override var isAutomaticTextCompletionEnabled: Bool { didSet { reportSubstitutions(changed: isAutomaticTextCompletionEnabled != oldValue) } }
    override var isAutomaticDataDetectionEnabled: Bool { didSet { reportSubstitutions(changed: isAutomaticDataDetectionEnabled != oldValue) } }
    override var isAutomaticLinkDetectionEnabled: Bool { didSet { reportSubstitutions(changed: isAutomaticLinkDetectionEnabled != oldValue) } }

    private func reportSubstitutions(changed: Bool) {
        if changed { substitutionsWereChosen?(MacTextSubstitutions(of: self)) }
    }
}
#endif
