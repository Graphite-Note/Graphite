/**
 * File: NotePDFExportPresentation.swift
 * -------------------------------------
 * Layer: UI
 * Description: Export to PDF and Print for a window: the action the note's More menu, the menu bar (Export as
 *              PDF…, Print… ⌘P on the Mac), the command palette and the file list call, and the sheets they open.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore

/// What a note's PDF is made for.
enum NotePDFPurpose {
    /// Saved where the person picks, after they choose the options.
    case save
    /// Handed to the system's print panel, made with the last options.
    case print
}

/// Makes a PDF of a note: the note in front when `path` is nil, otherwise the note at `path`. Two values are equal when
/// they print the same, so views that read the action do not update needlessly.
struct NotePDFExportAction: Equatable {
    /// What a PDF is made from; nil in tests, which make none.
    var source: NotePDFExportActionSource?
    let start: (_ path: VaultPath?, _ purpose: NotePDFPurpose) -> Void

    static func == (leftAction: NotePDFExportAction, rightAction: NotePDFExportAction) -> Bool { leftAction.source == rightAction.source }
}

/// The note in front, the vault and the settings a `NotePDFExportAction` prints with.
struct NotePDFExportActionSource: Equatable {
    let focusedNote: ObjectIdentifier?
    let vaultRoot: URL
    let index: ObjectIdentifier
    let store: ObjectIdentifier?
    let usesStrictLineBreaks: Bool
    let appearance: NotePDFAppearance
}

extension EnvironmentValues {
    /// Set by `NotePDFExportPresentation` around a window while a vault is open.
    @Entry var notePDFExport: NotePDFExportAction? = nil
}

extension FocusedValues {
    /// The same action, for the menu bar's File menu (`GraphiteCommands`).
    @Entry var notePDFExport: NotePDFExportAction?
}

/// More › Export to PDF… and Print… in a note's menu.
struct NotePDFExportButton: View {
    @Environment(\.notePDFExport) private var notePDFExport

    var body: some View {
        Button("Export to PDF…", systemImage: "doc.richtext") { notePDFExport?.start(nil, .save) }
            .disabled(notePDFExport == nil)
        Button("Print…", systemImage: "printer") { notePDFExport?.start(nil, .print) }
            .disabled(notePDFExport == nil)
    }
}

/// File list › Export to PDF… on a note, which is read from its file unless it is in front.
struct NotePDFFileMenuButton: View {
    let path: VaultPath
    @Environment(\.notePDFExport) private var notePDFExport

    var body: some View {
        Button("Export to PDF…", systemImage: "doc.richtext") { notePDFExport?.start(path, .save) }
            .disabled(notePDFExport == nil)
    }
}

/// The command palette's Export to PDF, Print and Start Presentation, added to its commands while a note is in front.
struct NotePDFPaletteCommands<Content: View>: View {
    let hasNoteInFront: Bool
    /// The vault's shortcuts, shown beside the commands as the palette's own are.
    let shortcuts: VaultKeyboardShortcuts
    @ViewBuilder let content: ([PaletteCommand]) -> Content
    @Environment(\.notePDFExport) private var notePDFExport
    /// Start Presentation, the note's other way out of the editor, listed beside them (`NotePresentationLauncher`).
    @Environment(\.notePresentation) private var notePresentation

    var body: some View {
        content(commands + NotePresentationPaletteCommand.commands(hasNoteInFront: hasNoteInFront, action: notePresentation, shortcuts: shortcuts))
    }

    private var commands: [PaletteCommand] { Self.commands(hasNoteInFront: hasNoteInFront, export: notePDFExport, shortcuts: shortcuts) }

    /// Export as PDF and Print while a note is in front and the window can export (`export` is nil outside the window's
    /// `.notePDFExport(...)` scope, where the palette would list neither).
    static func commands(hasNoteInFront: Bool, export notePDFExport: NotePDFExportAction?, shortcuts: VaultKeyboardShortcuts) -> [PaletteCommand] {
        guard hasNoteInFront, let notePDFExport else { return [] }
        return [PaletteCommand(id: "export-pdf", command: .exportToPDF, systemImage: "doc.richtext") { notePDFExport.start(nil, .save) },
                PaletteCommand(id: "print-file", command: .printNote, systemImage: "printer") { notePDFExport.start(nil, .print) }]
            .map { command in command.showingShortcut(from: shortcuts.builtInTable) }
    }
}

extension View {
    /// Lets the window's menus make a PDF of a note (`NotePDFExportPresentation`).
    func notePDFExport(note: MarkdownSession?, openNote: @escaping @MainActor (VaultPath) -> MarkdownSession?, vault: ReadingVault?,
                       preferences: GraphitePreferences, usesStrictLineBreaks: Bool, appearance: NotePDFAppearance, cover: WindowCover) -> some View {
        modifier(NotePDFExportPresentation(focusedNote: note, openNote: openNote, vault: vault, preferences: preferences,
                                           usesStrictLineBreaks: usesStrictLineBreaks, appearance: appearance, cover: cover))
    }
}

/// Presents a window's Export to PDF sheet, or the progress of a PDF made to print. The note in
/// front, or another open one, is printed as it is now, edits not yet saved included; any other
/// is read from its file. Nothing is written into the vault.
struct NotePDFExportPresentation: ViewModifier {
    /// The note in front, whose text may be ahead of its file.
    let focusedNote: MarkdownSession?
    /// The note at a path when a tab has it open, whose text may be ahead of its file too.
    let openNote: @MainActor (VaultPath) -> MarkdownSession?
    /// The open vault; nil while none is, which leaves the menu items dimmed.
    let vault: ReadingVault?
    let preferences: GraphitePreferences
    let usesStrictLineBreaks: Bool
    let appearance: NotePDFAppearance
    /// The window's own, by which the print panel finds the window.
    let cover: WindowCover
    /// The export whose sheet is on screen; nil while none is.
    @State private var export: NotePDFExport?
    /// A finished PDF, and its title, that the print panel shows once the progress sheet has closed.
    @State private var pendingPrint: (pdf: NotePDF, title: String)?
    @State private var failureMessage: String?

    /// The largest note file read to print, 16 MiB: far beyond any lecture note.
    static let maximumNoteBytes = 16 * 1_048_576

    func body(content: Content) -> some View {
        let action = vault.map { vault in
            NotePDFExportAction(source: NotePDFExportActionSource(focusedNote: focusedNote.map(ObjectIdentifier.init), vaultRoot: vault.root,
                                                                  index: ObjectIdentifier(vault.index), store: vault.store.map(ObjectIdentifier.init),
                                                                  usesStrictLineBreaks: usesStrictLineBreaks, appearance: appearance)) { path, purpose in
                Task { await start(path, purpose: purpose) }
            }
        }
        content
            .environment(\.notePDFExport, action)
            .focusedSceneValue(\.notePDFExport, action)
            .sheet(isPresented: Binding(get: { export != nil }, set: { isShown in if !isShown { export = nil } }), onDismiss: printPending) {
                if let export {
                    switch export.purpose {
                    case .save: NotePDFExportSheet(export: export)
                    case .print: NotePDFPrintProgressSheet(export: export) { pdf in pendingPrint = (pdf, export.title) }
                    }
                }
            }
            .alert("The note could not be read", isPresented: Binding(get: { failureMessage != nil },
                                                                     set: { isShown in if !isShown { failureMessage = nil } })) {
                Button("OK") { failureMessage = nil }
            } message: {
                Text(failureMessage ?? "")
            }
    }

    private func start(_ path: VaultPath?, purpose: NotePDFPurpose) async {
        guard let vault, export == nil else { return }
        do {
            let source = try await Self.source(ofNoteAt: path, in: vault, focusedNote: focusedNote, openNote: openNote, preferences: preferences,
                                               usesStrictLineBreaks: usesStrictLineBreaks, appearance: appearance)
            export = NotePDFExport(source: source, defaults: preferences.notePDFExport, purpose: purpose)
        } catch {
            failureMessage = NotePDFExport.message(for: error)
        }
    }

    /// What a note's PDF is made from, the same for Export to PDF…, Print… and Share (`NoteSharing`).
    static func source(ofNoteAt path: VaultPath?, in vault: ReadingVault, focusedNote: MarkdownSession?,
                       openNote: @MainActor (VaultPath) -> MarkdownSession? = { _ in nil }, preferences: GraphitePreferences,
                       usesStrictLineBreaks: Bool, appearance: NotePDFAppearance) async throws -> NotePDFSource {
        let note = try await printedNote(at: path, in: vault, focusedNote: focusedNote, openNote: openNote)
        // The reading view's settings of this vault that change how a note prints.
        var configuration = ReadingConfiguration()
        configuration.usesStrictLineBreaks = usesStrictLineBreaks
        configuration.colorsEnabled = preferences.isEnabled(.colors)
        configuration.paletteHexByName = preferences.colorPaletteHexByName
        configuration.declaredPropertyTypes = note.declaredPropertyTypes
        return NotePDFSource(text: note.text, path: note.path, vault: vault, readingConfiguration: configuration, title: note.path.stem,
                             appearance: appearance)
    }

    /// The note's text: an open note as it is now, with the property or the table's cell being typed, another note from its
    /// file. Either is printed with the vault's assigned property types, so its properties look as they do on screen.
    static func printedNote(at path: VaultPath?, in vault: ReadingVault, focusedNote: MarkdownSession?,
                            openNote: @MainActor (VaultPath) -> MarkdownSession? = { _ in nil }) async throws
        -> (text: String, path: VaultPath, declaredPropertyTypes: [String: PropertyType]) {
        if let focusedNote, path == nil || path == focusedNote.path {
            focusedNote.takeInEverythingTyped()
            return (focusedNote.text, focusedNote.path, focusedNote.declaredPropertyTypes)
        }
        if let path, let session = openNote(path) {
            session.takeInEverythingTyped()
            // A tab not shown yet has not read the types itself.
            return (session.text, session.path, await vault.store?.propertyTypes() ?? session.declaredPropertyTypes)
        }
        guard let path else { throw NotePDFExportError.noNoteInFront }
        let location = try path.url(in: vault.root)
        let maximumBytes = Self.maximumNoteBytes
        let text = try await Task.detached(priority: .userInitiated) {
            let snapshot = try AtomicFileWriter().read(location, maximumBytes: maximumBytes)
            guard let text = String(data: snapshot.data, encoding: .utf8) else { throw NotePDFExportError.noteNotText }
            return text
        }.value
        return (text, path, await vault.store?.propertyTypes() ?? [:])
    }

    private func printPending() {
        guard let (pdf, title) = pendingPrint else { return }
        pendingPrint = nil
        NotePDFPrinting.showPrintPanel(for: pdf.data, title: title, cover: cover)
    }
}
