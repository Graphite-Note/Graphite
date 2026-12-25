/**
 * File: MarkdownSessionCommands.swift
 * -----------------------------------
 * Layer: UI
 * Description: What commands ask of an open note: insertions, ticking a task, its properties, and the find bar.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

extension MarkdownSession {
    /// Runs a command that a window beside the note asks for later, as the Mac's colour panel does: only while an editor
    /// shows the note, never on one out of sight.
    func applyWhileShown(_ command: EditorCommand, indentUnit: String, tabSize: Int) {
        guard isEditorAttached, !runsOnEachSelection(command),
              let edit = MarkdownEditing.edit(for: command, in: text as NSString, selection: selection,
                                             indentUnit: indentUnit, tabSize: tabSize) else { return }
        apply(edit)
    }

    /// Moves the cursor or selection of the editor on screen, or the one a new editor of the
    /// note starts with.
    func requestSelection(_ range: NSRange) {
        selection = range
        selectionRequest = range
    }

    /// Runs a menu's or the palette's command on every piece of a selection of several; false for one piece and where a
    /// selection has only one, as on the iPad.
    func runsOnEachSelection(_ command: EditorCommand) -> Bool {
        #if os(macOS)
        runOnEachSelection?(command) ?? false
        #else
        false
        #endif
    }

    /// Rewrites only the frontmatter, in Obsidian's property format, and saves through the normal autosave path. The
    /// properties were parsed with `declaredPropertyTypes`, so unchanged values keep their exact YAML. The text is set as
    /// a whole: the editor on screen takes only what differs, in its text storage rather than through UIKit's text input
    /// (which turns `---` into a dash on a text view without the keyboard), keeps its scroll place, and on iOS records
    /// the change as one undo step (`NativeMarkdownEditor.Coordinator.replaceText`).
    ///
    /// Only properties the panel can show are written over. A field left as its row goes, because the YAML is being typed in
    /// another window or came from another device, would otherwise write the whole older list over it.
    func replaceProperties(_ properties: [NoteProperty]) {
        let frontmatter = (text as NSString).substring(to: FrontmatterLocator.length(in: text as NSString))
        guard !frontmatter.isEmpty, !ReadingUnreadableProperties.isUnreadable(frontmatter: frontmatter) else { return }
        // The same properties in another order (a drag, Move Up) move their lines whole, comments and spellings kept.
        if let rearranged = NoteFrontmatterArrangement.rearranged(text, toOrderOf: properties, declaredTypes: declaredPropertyTypes) {
            text = rearranged
            return
        }
        // A number whose type was changed to text keeps its digits.
        let writtenProperties = NoteProperties.keepingNumberSpellings(of: text, in: properties, declaredTypes: declaredPropertyTypes)
        text = NoteProperties.replacingFrontmatter(in: text, with: writtenProperties, declaredTypes: declaredPropertyTypes)
    }

    /// Places the cover's picture at `verticalFocus` (0 its top, 1 its bottom), in the position property the cover
    /// plugins read (`NoteFrontmatterArrangement.coverPosition`), as one edit that can be undone.
    func setCoverPosition(_ verticalFocus: Double) throws {
        let frontmatterLength = FrontmatterLocator.length(in: text as NSString)
        let frontmatter = (text as NSString).substring(to: frontmatterLength)
        let properties = (try? MarkdownSemantics.parse(frontmatter).frontmatter).flatMap { yaml in NoteProperties.parse(yaml) } ?? [] // None: a new key.
        let position = NoteFrontmatterArrangement.coverPosition(verticalFocus, in: properties)
        let editedText = try BasePropertyEditing.settingProperty(position.key, to: position.value, in: text, declaredTypes: declaredPropertyTypes)
        if !editedText.isExactly(text) { text = editedText }
    }

    /// Adds a property from the note's menu or the command palette: the Properties panel opens a new property's name
    /// field in Live Preview (the reading view changes to it first), a new YAML line takes the keyboard in Source mode.
    func beginAddingProperty(editingMode: EditingMode) {
        if viewMode == .reading { viewMode = editingMode == .source ? .source : .livePreview }
        guard viewMode == .livePreview else { return beginTypingPropertyInSource() }
        // The panel is at the note's top: the editor goes just after the YAML, so the panel is drawn (not its YAML) and
        // takes the request.
        let frontmatterLength = FrontmatterLocator.length(in: text as NSString)
        if frontmatterLength > 0, selection.location != frontmatterLength { requestSelection(NSRange(location: frontmatterLength, length: 0)) }
        beginAddingPropertyInPanel()
    }

    /// Writes `icon` into the note's `icon` property, or removes the property, as one edit of the note that can be
    /// undone. Throws when the frontmatter cannot be rewritten without changing other properties.
    func setIcon(_ icon: NoteIcon?) throws {
        guard let edit = try NoteIconEditing.edit(setting: icon, in: text, selection: selection, declaredTypes: declaredPropertyTypes) else { return }
        apply(edit)
    }

    /// Renames the property `key` where it is written, as `replaceProperties` writes; false when the name is empty or
    /// taken, or the YAML is written in a way the rename cannot check.
    @discardableResult
    func renameProperty(_ key: String, to newName: String) -> Bool {
        guard let edit = NoteFrontmatterEdit.renamingProperty(key, to: newName, in: text, selection: selection) else { return false }
        text = Self.applying(edit, to: text)
        return true
    }

    /// Writes `picture` into the note's `banner` property as a link (`[[Covers/beach.jpg]]`), the cover Banners and
    /// Pixel Banner draw, or removes the property and the cover's position, as `replaceProperties` writes.
    func setCover(_ picture: VaultPath?) throws {
        var editedText = text
        if let picture {
            editedText = try BasePropertyEditing.settingProperty(NoteBanner.propertyKey, to: .text(NoteBanner.linkText(to: picture.rawValue)),
                                                                 in: editedText, declaredTypes: declaredPropertyTypes)
        } else {
            for key in NoteBanner.coverPropertyKeys.sorted() {
                editedText = try BasePropertyEditing.settingProperty(key, to: nil, in: editedText, declaredTypes: declaredPropertyTypes)
            }
        }
        if !editedText.isExactly(text) { text = editedText }
    }

    /// Source mode's Add Property: an empty line at the end of the frontmatter, made when the note has none, with the
    /// keyboard on it, where a property is typed as `name: value`.
    func beginTypingPropertyInSource() {
        propertyEntry.cancelNameRequest()
        let edit = NoteFrontmatterEdit.newPropertyLine(in: text)
        text = Self.applying(edit, to: text)
        requestSelection(edit.selectionAfter)
        startsEditingWhenShown = true
    }

    /// Live Preview's Add Property: the Properties panel opens a new property's name field, in an empty frontmatter
    /// made for it when the note has none, which goes again if the name is left unwritten. While the cursor is in the
    /// YAML, the YAML shows as text and no panel is there to ask, so the property is typed as YAML.
    func beginAddingPropertyInPanel() {
        let frontmatterLength = FrontmatterLocator.length(in: text as NSString)
        if frontmatterLength > 0, selection.location < frontmatterLength { return beginTypingPropertyInSource() }
        guard let edit = NoteFrontmatterEdit.emptyFrontmatter(in: text, selection: selection) else {
            return propertyEntry.requestName(madeFrontmatter: false)
        }
        propertyEntry.requestName(madeFrontmatter: true)
        text = Self.applying(edit, to: text)
        // After the new frontmatter, so the panel shows rather than its YAML.
        requestSelection(edit.selectionAfter)
    }

    private static func applying(_ edit: MarkdownTextEdit, to text: String) -> String {
        (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    /// Inserts `content` at `range` of the current text, or at the cursor.
    func insert(_ content: String, at range: NSRange? = nil) {
        let target = insertionTarget(for: range)
        request(EditorInsertion(text: content, range: target.range))
    }

    /// Inserts a block such as an embed on its own line. Blank lines around the cursor
    /// are kept, so paragraphs never merge and a following `---` never turns the
    /// block into a heading.
    /// - Parameter separatedByBlankLines: Keeps an empty line around the block (quotes).
    /// - Parameter placedByTheEditor: `range` is a place the editor follows itself (a paste or a
    ///   drop it remembered), so it is asked for as given, not moved past the insertions still
    ///   waiting: the editor pairs each such insertion with its request by that range, oldest first,
    ///   and puts it after the items of the same drop already inserted.
    func insertBlock(_ block: String, at range: NSRange? = nil, separatedByBlankLines: Bool = false, placedByTheEditor: Bool = false) {
        let target = placedByTheEditor && range != nil ? (text: text as NSString, range: range ?? selection) : insertionTarget(for: range)
        let insertionRange = target.range
        let source = target.text
        // Never split the frontmatter: Obsidian would stop reading the note's properties.
        let frontmatterLength = FrontmatterLocator.length(in: source)
        let location = max(min(insertionRange.location, source.length), frontmatterLength)
        let endLocation = max(min(insertionRange.location + insertionRange.length, source.length), location)
        let insertion = MarkdownBlockInsertion.text(inserting: block, into: source, replacing: NSRange(location: location, length: endLocation - location),
                                                    separatedByBlankLines: separatedByBlankLines)
        request(EditorInsertion(text: insertion, range: NSRange(location: location, length: endLocation - location)))
    }

    /// Ticks or unticks the task at `location`, as a tap on its checkbox in reading view
    /// does, leaving the cursor where it is. False when the text no longer has the task
    /// there.
    @discardableResult
    func toggleTask(at location: ReadingTasks.Location) -> Bool {
        guard let edit = ReadingTasks.togglingEdit(at: location, in: text, selection: selection) else { return false }
        apply(edit.addingNextOccurrences(in: text as NSString), named: "Change Task")
        return true
    }

    /// Opens the find bar in the editor, leaving reading view first: it searches the text.
    func requestFind(_ request: FindRequest, editingMode: EditingMode) {
        if viewMode == .reading { viewMode = editingMode == .source ? .source : .livePreview }
        findRequest = request
    }

    /// Obsidian's "Toggle reading view": reading, or back to the editing mode.
    func toggleReadingView(editingMode: EditingMode) {
        viewMode = viewMode != .reading ? .reading : (editingMode == .source ? .source : .livePreview)
    }
}
