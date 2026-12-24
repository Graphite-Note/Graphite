/**
 * File: GraphitePreferences.swift
 * -------------------------------
 * Layer: UI
 * Description: The settings Graphite keeps on this device, read and written through their keys, and the per-feature
 *              stores it hands out (the library, new notebooks, Export to PDF).
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.37
 * Date: 23/12/2026
 */

import Foundation
import Observation
import SwiftUI
import GraphiteCore
import GraphiteApple
import GraphiteIndex
import GraphitePostgreSQLMirror

/// How a note opens and is edited, matching Obsidian's three views.
enum NoteViewMode: String, CaseIterable, Identifiable, Codable {
    case reading, livePreview, source
    var id: String { rawValue }
}

enum EditingMode: String, CaseIterable, Identifiable, Codable {
    case livePreview, source
    var id: String { rawValue }
    var title: String { self == .livePreview ? "Live Preview" : "Source mode" }
}

enum DefaultNoteView: String, CaseIterable, Identifiable, Codable {
    case editing, reading
    var id: String { rawValue }
    var title: String { self == .editing ? "Editing view" : "Reading view" }
}

/// Where a switch between reading and editing is remembered: each note keeps its own view,
/// or the vault keeps one view that every note opens in.
enum NoteViewMemory: String, CaseIterable, Identifiable, Codable {
    case perNote, perVault
    var id: String { rawValue }
    var title: String { self == .perNote ? "Per Note" : "Per Vault" }
}

enum AppearanceMode: String, CaseIterable, Identifiable, Codable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "Adapt to System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    /// The scheme a window asks for: none on an iPhone, which follows the system's light and dark and offers no choice
    /// of its own (decided 2026-12-03, as Apple's guidelines ask), so a choice stored before, or made on this device's
    /// iPad build, never keeps a phone in one look; the choice elsewhere.
    func windowColorScheme(isPhone: Bool) -> ColorScheme? { isPhone ? nil : colorScheme }
}

/// A named color for menus. Notes only ever store the hex.
struct PaletteColor: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var hex: String

    /// The defaults of the Colors plugin for Obsidian, so both apps offer the same colors.
    static let defaultPalette = [
        PaletteColor(name: "red", hex: "#e93147"), PaletteColor(name: "orange", hex: "#ec7500"),
        PaletteColor(name: "yellow", hex: "#e0ac00"), PaletteColor(name: "green", hex: "#08b94e"),
        PaletteColor(name: "cyan", hex: "#00bfbc"), PaletteColor(name: "blue", hex: "#086ddd"),
        PaletteColor(name: "purple", hex: "#7852ee"), PaletteColor(name: "pink", hex: "#d53984"),
    ]

    /// Light colors to mark text with, which text stays readable under; the first is the
    /// highlighter's own yellow, and most are the tints of PDF text highlights.
    static let defaultHighlighterPalette = [
        PaletteColor(name: "yellow", hex: "#f6d743"), PaletteColor(name: "green", hex: "#8fe378"),
        PaletteColor(name: "blue", hex: "#85c7ff"), PaletteColor(name: "pink", hex: "#ff9ec9"),
        PaletteColor(name: "purple", hex: "#c7a3ff"), PaletteColor(name: "orange", hex: "#ffb35c"),
    ]
}

/// Graphite's own preferences on this device. Settings Obsidian shares with the vault,
/// such as the attachment folder, live in `.obsidian/app.json` (`ObsidianSettings`).
@MainActor @Observable
final class GraphitePreferences {
    private enum Key {
        /// Stored by earlier builds and never read again; removed when the preferences are read.
        static let abandonedKeys = ["GraphiteKeyboardBarShownItems", "GraphiteKeyboardBarHiddenItems"]
        static let drawingFormat = "GraphiteDrawingFormat"
        static let drawingBackground = "GraphiteDrawingBackground"
        static let usesReadableLineLength = "GraphiteUsesReadableLineLength"
        static let postgreSQLMirrorConfiguration = "GraphitePostgreSQLMirrorConfiguration"
        static let defaultNoteView = "GraphiteDefaultNoteView"
        static let defaultEditingMode = "GraphiteDefaultEditingMode"
        static let noteViewMemory = "GraphiteNoteViewMemory"
        static let appearanceMode = "GraphiteAppearanceMode"
        static let textSize = "GraphiteTextSize"
        static let usesSpellChecking = "GraphiteUsesSpellChecking"
        static let formatsCodeBlocks = "GraphiteFormatsCodeBlocks"
        static let codeColorTheme = "GraphiteCodeColorTheme"
        static let colorPalette = "GraphiteColorPalette"
        static let highlighterPalette = "GraphiteHighlighterPalette"
        static let embedsRecordingsInNote = "GraphiteEmbedsRecordingsInNote"
        static let recordingCamera = "GraphiteRecordingCamera"
        static let accentHex = "GraphiteAccentColor"
        static let showsInlineTitle = "GraphiteShowsInlineTitle"
        static let showsFileExtensions = "GraphiteShowsFileExtensions"
        static let searchSortOrder = "GraphiteSearchSortOrder"
        static let recentCommandIdentifiers = "GraphiteRecentCommands"
        static let snapshotIntervalMinutes = "GraphiteSnapshotIntervalMinutes"
        static let snapshotHistoryDays = "GraphiteSnapshotHistoryDays"
        static let drawsOnPencilDoubleTap = "GraphiteDrawsOnPencilDoubleTap"
        static let drawingPaperPattern = "GraphiteDrawingPaperPattern"
        static let drawingPaperAppearsInNotes = "GraphiteDrawingPaperAppearsInNotes"
        static let drawingPaperSpacing = "GraphiteDrawingPaperSpacing"
        static let drawingPaperLineColor = "GraphiteDrawingPaperLineColor"
        static let drawingPaperLineStrength = "GraphiteDrawingPaperLineStrength"
        static let notebookPaperSpacing = "GraphiteNotebookPaperSpacing"
        static let notebookPaperColor = "GraphiteNotebookPaperColor"
        static let notebookLineColor = "GraphiteNotebookLineColor"
        static let notebookLineStrength = "GraphiteNotebookLineStrength"
        static let makesShapesOnHold = StrokeHoldPreference.key
        static let erasesByScribbling = ScribbleErasePreference.key
        static let pencilToolbarStyle = PencilToolbarStyle.preferenceKey
        static let usesVaultTheme = "GraphiteUsesVaultTheme"
        static let annotationAuthorName = PDFAnnotationAuthor.preferenceKey
    }
    /// The smallest text a note draws, such as a footnote number: Apple's minimum text size
    /// on iPhone and iPad.
    static let smallestNoteTextSize: Double = 11

    /// The size a note's text is drawn at: the vault's font size (Settings › Appearance › Font), which is the size at
    /// the system's default text size, scaled as body text is when Larger Text is changed, so
    /// notes grow with the rest of the system (up to about three times at the largest size).
    /// macOS has no system text size, so the choice is used as it is.
    static func noteTextSize(_ chosenTextSize: Double, for dynamicTypeSize: DynamicTypeSize) -> Double {
        #if canImport(UIKit)
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        return Double(UIFontMetrics(forTextStyle: .body).scaledValue(for: CGFloat(chosenTextSize), compatibleWith: traits))
        #else
        return chosenTextSize
        #endif
    }

    private let defaults: UserDefaults
    /// The observer of `defaults` that keeps the values other views also store as stored (`followValuesOtherViewsStore`).
    @ObservationIgnored private var valuesOtherViewsStoreObserver: (any NSObjectProtocol)?
    /// The library's own settings, kept apart from the rest.
    let library: NotebookLibraryPreferences
    /// The paper and size the next notebook starts with.
    let notebookCreation: NotebookCreationDefaults
    /// The options the last note was exported to PDF with.
    let notePDFExport: NotePDFExportDefaults
    /// The language of month and weekday names in dates.
    let dateNames: DateNamePreferences
    /// The vault folder the stickers are in, and the last ones used.
    let stickers: StickerPreferences

    /// The name written as the author of the ink, highlights, text boxes and pictures added to a PDF
    /// (Settings › General › You); empty when none is chosen, which writes the Mac owner's name, or none on an
    /// iPad or iPhone (`PDFAnnotationAuthor`). A blank name is not stored.
    var annotationAuthorName: String {
        didSet {
            let trimmedName = annotationAuthorName.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedName.isEmpty {
                defaults.removeObject(forKey: Key.annotationAuthorName)
            } else {
                defaults.set(annotationAuthorName, forKey: Key.annotationAuthorName)
            }
        }
    }

    var drawingFormat: DrawingFormat { didSet { defaults.set(drawingFormat.rawValue, forKey: Key.drawingFormat) } }
    var drawingBackground: DrawingBackground { didSet { defaults.set(drawingBackground.rawValue, forKey: Key.drawingBackground) } }
    /// Limits the editor to a comfortable column width, like Obsidian's option.
    var usesReadableLineLength: Bool { didSet { defaults.set(usesReadableLineLength, forKey: Key.usesReadableLineLength) } }
    /// Which core plugins are on (`GraphiteDisabledCorePlugins` and `GraphiteEnabledCorePlugins`).
    private(set) var corePluginSwitches: CorePluginSwitches {
        didSet { corePluginSwitches.store(in: defaults) }
    }
    /// The PostgreSQL Mirror's server, on this device; its password is in the keychain (`PostgreSQLPasswordStore`).
    var postgreSQLMirrorConfiguration: PostgreSQLMirrorConfiguration {
        didSet { defaults.set(try? JSONEncoder().encode(postgreSQLMirrorConfiguration), forKey: Key.postgreSQLMirrorConfiguration) } // Plain values encode.
    }
    var defaultNoteView: DefaultNoteView { didSet { defaults.set(defaultNoteView.rawValue, forKey: Key.defaultNoteView) } }
    var defaultEditingMode: EditingMode { didSet { defaults.set(defaultEditingMode.rawValue, forKey: Key.defaultEditingMode) } }
    var noteViewMemory: NoteViewMemory { didSet { defaults.set(noteViewMemory.rawValue, forKey: Key.noteViewMemory) } }
    var appearanceMode: AppearanceMode { didSet { defaults.set(appearanceMode.rawValue, forKey: Key.appearanceMode) } }
    /// The text size this device chose before the font size moved into the vault's
    /// `appearance.json`, or nil when none was chosen. A vault whose file sets no size is
    /// shown at it, so notes keep their size until a size is chosen for the vault.
    let legacyChosenTextSize: Double?
    var usesSpellChecking: Bool { didSet { defaults.set(usesSpellChecking, forKey: Key.usesSpellChecking) } }
    /// Whether a code block is formatted when the cursor leaves it after an edit.
    var formatsCodeBlocks: Bool { didSet { defaults.set(formatsCodeBlocks, forKey: Key.formatsCodeBlocks) } }
    /// The colors code blocks are drawn in.
    var codeColorTheme: CodeColorTheme { didSet { defaults.set(codeColorTheme.rawValue, forKey: Key.codeColorTheme) } }
    /// The palette as saved, for code without the preferences object, such as the Pencil
    /// palette's Favorite Colors menu.
    nonisolated static func storedColorPalette(in defaults: UserDefaults = .standard) -> [PaletteColor] {
        colorPalette(decoding: defaults.data(forKey: Key.colorPalette))
    }

    /// Where the palette is kept, for views that follow changes to it (`@AppStorage`) while
    /// Settings is open beside them, as the Pencil tool bar does.
    nonisolated static let colorPaletteKey = Key.colorPalette

    /// The palette from what is kept under `colorPaletteKey`; the default colors when
    /// nothing, or something unreadable, is kept there.
    nonisolated static func colorPalette(decoding storedPalette: Data?) -> [PaletteColor] {
        storedPalette.flatMap { storedPalette in try? JSONDecoder().decode([PaletteColor].self, from: storedPalette) }
            ?? PaletteColor.defaultPalette
    }

    var colorPalette: [PaletteColor] {
        didSet { defaults.set(try? JSONEncoder().encode(colorPalette), forKey: Key.colorPalette) }
    }

    /// The palette's colors by name, which `~={name}text=~` markup is drawn with; the first
    /// color of a repeated name wins.
    var colorPaletteHexByName: [String: String] {
        Dictionary(colorPalette.map { color in (color.name, color.hex) }, uniquingKeysWith: { firstHex, _ in firstHex })
    }

    /// The chosen accent, for views made outside SwiftUI's environment.
    nonisolated static func storedAccentHex(in defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: Key.accentHex).flatMap(TextColorMarkup.canonicalHex) ?? GraphiteTheme.defaultAccentHex
    }
    /// The highlighter's colors, as saved, for the Pencil tools.
    nonisolated static func storedHighlighterPalette(in defaults: UserDefaults = .standard) -> [PaletteColor] {
        highlighterPalette(decoding: defaults.data(forKey: Key.highlighterPalette))
    }

    /// Where the highlighter's colors are kept, for views that follow changes to them
    /// (`@AppStorage`) while Settings is open beside them.
    nonisolated static let highlighterPaletteKey = Key.highlighterPalette

    /// The highlighter's colors from what is kept under `highlighterPaletteKey`; the default
    /// colors when nothing, or something unreadable, is kept there.
    nonisolated static func highlighterPalette(decoding storedPalette: Data?) -> [PaletteColor] {
        storedPalette.flatMap { storedPalette in try? JSONDecoder().decode([PaletteColor].self, from: storedPalette) }
            ?? PaletteColor.defaultHighlighterPalette
    }

    /// The colors the Pencil tools offer while a highlighter is in use, apart from the
    /// favorite colors, which are for writing.
    var highlighterPalette: [PaletteColor] {
        didSet { defaults.set(try? JSONEncoder().encode(highlighterPalette), forKey: Key.highlighterPalette) }
    }
    /// Whether a finished recording is embedded at the cursor of the note it started in.
    var embedsRecordingsInNote: Bool { didSet { defaults.set(embedsRecordingsInNote, forKey: Key.embedsRecordingsInNote) } }
    /// The camera a video recording starts with.
    var recordingCamera: CameraPosition { didSet { defaults.set(recordingCamera.rawValue, forKey: Key.recordingCamera) } }
    /// The accent chosen on this device in Settings › Appearance, or nil when none was chosen.
    var chosenAccentHex: String? {
        didSet {
            if let chosenAccentHex { defaults.set(chosenAccentHex, forKey: Key.accentHex) } else { defaults.removeObject(forKey: Key.accentHex) }
        }
    }
    /// The open vault's Obsidian accent (`accentColor` in `appearance.json`), set by the workspace.
    var vaultAccentHex: String?
    /// The accent for links, checkboxes, selection and controls, like Obsidian's accent color:
    /// the accent chosen on this device, else the vault's Obsidian accent, else Graphite's
    /// default, which is Obsidian's default purple. A choice made on this device wins, because
    /// it was made in Graphite on purpose; the vault's accent is never written over by it.
    var accentHex: String { chosenAccentHex ?? vaultAccentHex ?? GraphiteTheme.defaultAccentHex }
    /// Shows the note's name as a large title above its content, like Obsidian's inline title.
    var showsInlineTitle: Bool { didSet { defaults.set(showsInlineTitle, forKey: Key.showsInlineTitle) } }
    /// Settings › Appearance › Use the Vault's Obsidian Theme: notes take the colors, sizes and
    /// fonts of the vault's theme and snippets. On by default; off keeps Graphite's own look.
    var usesVaultTheme: Bool { didSet { defaults.set(usesVaultTheme, forKey: Key.usesVaultTheme) } }
    /// Shows every file with its extension (`Lecture.md`) in lists and the title bar.
    var showsFileExtensions: Bool { didSet { defaults.set(showsFileExtensions, forKey: Key.showsFileExtensions) } }

    /// Whether a device that was never told shows `.md`: none does. Notes are listed by name, as Obsidian and Notes list
    /// them: on the iPad every note of the tree ended in a grey `.md`, the window's title and its tab too, and a long name
    /// was cut before it ("Week 1 - Voltage and c….md", persona review, 2026-12-04), and the Mac's tree did the same
    /// (Mac review, 2026-12-14). Files other than notes keep theirs everywhere, which tells a lecture's note from its slides.
    static let showsFileExtensionsByDefault = false
    /// Commands used lately, listed first in the command palette.
    var recentCommandIdentifiers: [String] { didSet { defaults.set(recentCommandIdentifiers, forKey: Key.recentCommandIdentifiers) } }
    /// The order of search results, as in Obsidian's search.
    var searchSortOrder: SearchSortOrder { didSet { defaults.set(searchSortOrder.rawValue, forKey: Key.searchSortOrder) } }
    /// The accent as drawn: the chosen color, lightened in dark appearance to stay readable.
    var accentColor: Color { Self.accentColor(forHex: accentHex) }

    /// One color per accent. The accent follows the appearance through a dynamic platform
    /// color, a new object each time it is made, and SwiftUI compares colors by that object:
    /// made again on each read, the accent counted as changed on every redraw of the root
    /// view and redrew every view that reads it, such as all 24,712 rows of a large vault's
    /// file tree on the Mac each time a note opened (measured 2026-10-16).
    private static var accentColorsByHex: [String: Color] = [:]

    /// Every view that is given an accent takes it from here: the texts of Live Preview's rendered blocks are identified by it,
    /// and with one made anew at each update a table was built again under the cell being edited.
    static func accentColor(forHex hex: String) -> Color {
        if let accentColor = accentColorsByHex[hex] { return accentColor }
        let accentColor = Color.graphiteAccent(hex: hex) ?? Color.graphiteAccent(hex: GraphiteTheme.defaultAccentHex) ?? .blue
        accentColorsByHex[hex] = accentColor
        return accentColor
    }
    /// The accent exactly as chosen, for the color picker.
    var chosenAccentColor: Color { Color(graphiteHex: accentHex) ?? Color(graphiteHex: GraphiteTheme.defaultAccentHex) ?? .blue }
    /// File recovery's "Snapshot Interval": at most one copy of a note per this many minutes.
    var snapshotIntervalMinutes: Int { didSet { defaults.set(snapshotIntervalMinutes, forKey: Key.snapshotIntervalMinutes) } }
    /// File recovery's "History Length": copies older than this many days are removed.
    var snapshotHistoryDays: Int { didSet { defaults.set(snapshotHistoryDays, forKey: Key.snapshotHistoryDays) } }
    /// Double-tapping Apple Pencil in a note being written starts a drawing at the cursor.
    var drawsOnPencilDoubleTap: Bool { didSet { defaults.set(drawsOnPencilDoubleTap, forKey: Key.drawsOnPencilDoubleTap) } }
    /// The paper new drawings start with: plain, squared, ruled or dotted.
    var drawingPaperPattern: DrawingPaperPattern { didSet { defaults.set(drawingPaperPattern.rawValue, forKey: Key.drawingPaperPattern) } }
    /// Whether the paper of new drawings is part of the saved drawing, so notes show it, or
    /// only a guide while drawing.
    var drawingPaperAppearsInNotes: Bool { didSet { defaults.set(drawingPaperAppearsInNotes, forKey: Key.drawingPaperAppearsInNotes) } }
    var drawingPaperSpacing: DrawingPaperSpacing { didSet { defaults.set(drawingPaperSpacing.rawValue, forKey: Key.drawingPaperSpacing) } }
    var drawingPaperLineColor: DrawingPaperLineColor { didSet { defaults.set(drawingPaperLineColor.rawValue, forKey: Key.drawingPaperLineColor) } }
    var drawingPaperLineStrength: DrawingPaperLineStrength { didSet { defaults.set(drawingPaperLineStrength.rawValue, forKey: Key.drawingPaperLineStrength) } }
    var drawingPaper: DrawingPaper {
        DrawingPaper(pattern: drawingPaperPattern, appearsInSavedDrawing: drawingPaperAppearsInNotes,
                     spacing: drawingPaperSpacing, lineColor: drawingPaperLineColor, lineStrength: drawingPaperLineStrength)
    }
    /// The paper of new notebooks and of pages inserted into a PDF, apart from its pattern and size.
    var notebookPaperSpacing: Double { didSet { defaults.set(notebookPaperSpacing, forKey: Key.notebookPaperSpacing) } }
    var notebookPaperColor: DrawingBackground { didSet { defaults.set(notebookPaperColor.rawValue, forKey: Key.notebookPaperColor) } }
    var notebookLineColor: DrawingPaperLineColor { didSet { defaults.set(notebookLineColor.rawValue, forKey: Key.notebookLineColor) } }
    var notebookLineStrength: DrawingPaperLineStrength { didSet { defaults.set(notebookLineStrength.rawValue, forKey: Key.notebookLineStrength) } }

    /// Notebook paper of a template in Settings' spacing and colors.
    nonisolated static func storedNotebookPaper(template: PaperTemplate, in defaults: UserDefaults = .standard) -> PaperSpecification {
        let storedSpacing = defaults.double(forKey: Key.notebookPaperSpacing)
        let paperColor = defaults.string(forKey: Key.notebookPaperColor).flatMap(DrawingBackground.init(rawValue:)) ?? .white
        return PaperSpecification(template: template, spacing: NotebookPaperSpacing.choices.contains(storedSpacing) ? storedSpacing : PaperSpecification.standardSpacing,
                                  paperColorHex: paperColor == .white ? nil : paperColor.colorHex,
                                  lineColor: defaults.string(forKey: Key.notebookLineColor).flatMap(DrawingPaperLineColor.init(rawValue:)) ?? .gray,
                                  lineStrength: defaults.string(forKey: Key.notebookLineStrength).flatMap(DrawingPaperLineStrength.init(rawValue:)) ?? .standard)
    }
    /// Resting the Pencil at the end of a stroke turns the stroke into its shape.
    var makesShapesOnHold: Bool { didSet { defaults.set(makesShapesOnHold, forKey: Key.makesShapesOnHold) } }
    /// Scribbling over ink with a drawing tool erases it.
    var erasesByScribbling: Bool { didSet { defaults.set(erasesByScribbling, forKey: Key.erasesByScribbling) } }
    /// The floating palette of the system, or a bar fixed above the page. Views read the
    /// same key with `AppStorage`.
    var pencilToolbarStyle: PencilToolbarStyle { didSet { defaults.set(pencilToolbarStyle.rawValue, forKey: Key.pencilToolbarStyle) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        library = NotebookLibraryPreferences(defaults: defaults)
        notebookCreation = NotebookCreationDefaults(defaults: defaults)
        notePDFExport = NotePDFExportDefaults(defaults: defaults)
        dateNames = DateNamePreferences(defaults: defaults)
        stickers = StickerPreferences(defaults: defaults)
        // Settings › Editor › Keyboard Bar is gone: the iPhone's bar has seven fixed buttons since 2026-12-03.
        for key in Key.abandonedKeys { defaults.removeObject(forKey: key) }
        annotationAuthorName = defaults.string(forKey: Key.annotationAuthorName) ?? ""
        drawingFormat = defaults.string(forKey: Key.drawingFormat).flatMap(DrawingFormat.init(rawValue:)) ?? .png
        drawingBackground = defaults.string(forKey: Key.drawingBackground).flatMap(DrawingBackground.init(rawValue:)) ?? .white
        drawsOnPencilDoubleTap = defaults.object(forKey: Key.drawsOnPencilDoubleTap) as? Bool ?? true
        drawingPaperPattern = defaults.string(forKey: Key.drawingPaperPattern).flatMap(DrawingPaperPattern.init(rawValue:)) ?? .plain
        drawingPaperAppearsInNotes = defaults.bool(forKey: Key.drawingPaperAppearsInNotes)
        drawingPaperSpacing = defaults.string(forKey: Key.drawingPaperSpacing).flatMap(DrawingPaperSpacing.init(rawValue:)) ?? .standard
        drawingPaperLineColor = defaults.string(forKey: Key.drawingPaperLineColor).flatMap(DrawingPaperLineColor.init(rawValue:)) ?? .gray
        drawingPaperLineStrength = defaults.string(forKey: Key.drawingPaperLineStrength).flatMap(DrawingPaperLineStrength.init(rawValue:)) ?? .standard
        let storedNotebookPaper = Self.storedNotebookPaper(template: .blank, in: defaults)
        notebookPaperSpacing = storedNotebookPaper.spacing
        notebookPaperColor = defaults.string(forKey: Key.notebookPaperColor).flatMap(DrawingBackground.init(rawValue:)).flatMap { color in color == .transparent ? nil : color } ?? .white
        notebookLineColor = storedNotebookPaper.lineColor
        notebookLineStrength = storedNotebookPaper.lineStrength
        makesShapesOnHold = StrokeHoldPreference.isOn(in: defaults)
        erasesByScribbling = ScribbleErasePreference.isOn(in: defaults)
        pencilToolbarStyle = defaults.string(forKey: Key.pencilToolbarStyle).flatMap(PencilToolbarStyle.init(rawValue:)) ?? .floating
        usesReadableLineLength = defaults.object(forKey: Key.usesReadableLineLength) as? Bool ?? true
        corePluginSwitches = CorePluginSwitches(storedIn: defaults)
        postgreSQLMirrorConfiguration = Self.storedPostgreSQLMirrorConfiguration(in: defaults)
        defaultNoteView = defaults.string(forKey: Key.defaultNoteView).flatMap(DefaultNoteView.init(rawValue:)) ?? .editing
        defaultEditingMode = defaults.string(forKey: Key.defaultEditingMode).flatMap(EditingMode.init(rawValue:)) ?? .livePreview
        noteViewMemory = defaults.string(forKey: Key.noteViewMemory).flatMap(NoteViewMemory.init(rawValue:)) ?? .perNote
        appearanceMode = defaults.string(forKey: Key.appearanceMode).flatMap(AppearanceMode.init(rawValue:)) ?? .system
        let storedTextSize = defaults.double(forKey: Key.textSize)
        legacyChosenTextSize = (12...28).contains(storedTextSize) ? storedTextSize : nil
        usesSpellChecking = defaults.object(forKey: Key.usesSpellChecking) as? Bool ?? true
        formatsCodeBlocks = defaults.object(forKey: Key.formatsCodeBlocks) as? Bool ?? true
        codeColorTheme = defaults.string(forKey: Key.codeColorTheme).flatMap(CodeColorTheme.init(rawValue:)) ?? .obsidian
        colorPalette = Self.storedColorPalette(in: defaults)
        highlighterPalette = Self.storedHighlighterPalette(in: defaults)
        embedsRecordingsInNote = defaults.object(forKey: Key.embedsRecordingsInNote) as? Bool ?? true
        recordingCamera = defaults.string(forKey: Key.recordingCamera).flatMap(CameraPosition.init(rawValue:)) ?? .back
        chosenAccentHex = defaults.string(forKey: Key.accentHex).flatMap(TextColorMarkup.canonicalHex)
        showsInlineTitle = defaults.object(forKey: Key.showsInlineTitle) as? Bool ?? true
        usesVaultTheme = defaults.object(forKey: Key.usesVaultTheme) as? Bool ?? true
        // A stored choice is kept on every device.
        showsFileExtensions = defaults.object(forKey: Key.showsFileExtensions) as? Bool ?? Self.showsFileExtensionsByDefault
        searchSortOrder = defaults.string(forKey: Key.searchSortOrder).flatMap(SearchSortOrder.init(rawValue:)) ?? .fileNameAscending
        recentCommandIdentifiers = defaults.stringArray(forKey: Key.recentCommandIdentifiers) ?? []
        // Obsidian's defaults: a snapshot at most every 5 minutes, kept for 7 days.
        let storedInterval = defaults.integer(forKey: Key.snapshotIntervalMinutes)
        snapshotIntervalMinutes = (1...60).contains(storedInterval) ? storedInterval : 5
        let storedHistory = defaults.integer(forKey: Key.snapshotHistoryDays)
        snapshotHistoryDays = (1...365).contains(storedHistory) ? storedHistory : 7
        followValuesOtherViewsStore()
    }

    isolated deinit {
        if let valuesOtherViewsStoreObserver { NotificationCenter.default.removeObserver(valuesOtherViewsStoreObserver) }
    }

    /// Follows the values other views store too: the palettes, which the Pencil bar changes (moving, adding and removing
    /// its colors through `FavoriteColorEditing`), and where the Pencil tools show, which the floating palette's Use
    /// Fixed Bar changes (`PencilToolPalette.fixedBarAction`). Without it this copy would be stale, and the next change
    /// in Settings would write the stale value back over theirs.
    private func followValuesOtherViewsStore() {
        valuesOtherViewsStoreObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: defaults,
                                                                                queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.takeValuesOtherViewsStored() }
        }
    }

    /// Takes the stored values where they differ from this copy; the same value is not assigned again, which would
    /// write it back and post another change.
    func takeValuesOtherViewsStored() {
        let storedColors = Self.storedColorPalette(in: defaults)
        if storedColors != colorPalette { colorPalette = storedColors }
        let storedHighlighterColors = Self.storedHighlighterPalette(in: defaults)
        if storedHighlighterColors != highlighterPalette { highlighterPalette = storedHighlighterColors }
        let storedToolbarStyle = defaults.string(forKey: Key.pencilToolbarStyle).flatMap(PencilToolbarStyle.init(rawValue:)) ?? .floating
        if storedToolbarStyle != pencilToolbarStyle { pencilToolbarStyle = storedToolbarStyle }
    }

    func isEnabled(_ plugin: CorePlugin) -> Bool { corePluginSwitches.isEnabled(plugin) }

    /// The mirror's server as this device stored it; empty when none is stored.
    private static func storedPostgreSQLMirrorConfiguration(in defaults: UserDefaults) -> PostgreSQLMirrorConfiguration {
        guard let data = defaults.data(forKey: Key.postgreSQLMirrorConfiguration) else { return PostgreSQLMirrorConfiguration() }
        let stored = try? JSONDecoder().decode(PostgreSQLMirrorConfiguration.self, from: data) // Unreadable settings start empty again.
        return stored ?? PostgreSQLMirrorConfiguration()
    }

    /// A file's name as lists and the title bar show it: with its extension, or, when
    /// extensions are hidden, without `.md` (other files keep theirs, as in Obsidian).
    func displayName(for path: VaultPath) -> String {
        showsFileExtensions || DocumentKind(path: path) != .markdown ? path.name : path.stem
    }

    /// Records the switch only. Settings goes through `WorkspaceModel.setCorePluginEnabled`,
    /// which also starts or ends what the plugin runs.
    func setEnabled(_ plugin: CorePlugin, _ isEnabled: Bool) {
        corePluginSwitches.setEnabled(plugin, isEnabled)
    }

    /// The view a note opens in when none was remembered for it (`WorkspaceNoteViews`), from
    /// "Default view for new notes" and the editing mode.
    var initialNoteViewMode: NoteViewMode {
        defaultNoteView == .reading ? .reading : (defaultEditingMode == .livePreview ? .livePreview : .source)
    }
}

extension DrawingFormat {
    var title: String {
        switch self {
        case .png: "PNG Image"
        case .pdf: "PDF (Vector)"
        case .svg: "SVG (Vector)"
        }
    }

    var summary: String {
        switch self {
        case .png: "Keeps the exact look of every brush. Best for sketches and shading."
        case .pdf: "Sharp at any zoom and prints cleanly. Brush texture is simplified."
        case .svg: "Sharp at any zoom and small for line drawings. Brush texture is simplified."
        }
    }
}

extension DrawingBackground {
    var title: String {
        switch self {
        case .white: "White"
        case .ivory: "Ivory"
        case .yellow: "Yellow"
        case .gray: "Gray"
        case .transparent: "None"
        }
    }
}

/// The spacings offered for notebook paper, in points: 4, 5, 6, 8 and 10 millimeters, and
/// a quarter inch, the spacing notebooks had before there was a choice.
enum NotebookPaperSpacing {
    static let choices: [Double] = [4, 5, 6, 6.35, 8, 10].map { millimeters in millimeters == 6.35 ? PaperSpecification.standardSpacing : (millimeters * 72 / 25.4 * 100).rounded() / 100 }

    static func title(of spacing: Double) -> String {
        if spacing == PaperSpecification.standardSpacing { return "¼ inch" }
        return "\(Int((spacing * 25.4 / 72).rounded())) mm"
    }
}

extension DrawingPaperSpacing {
    var title: String {
        switch self {
        case .narrow: "Narrow"
        case .standard: "Standard"
        case .wide: "Wide"
        }
    }
}

extension DrawingPaperLineColor {
    var title: String {
        switch self {
        case .gray: "Gray"
        case .blue: "Blue"
        case .green: "Green"
        case .red: "Red"
        }
    }
}

extension DrawingPaperLineStrength {
    var title: String {
        switch self {
        case .light: "Light"
        case .standard: "Standard"
        case .strong: "Strong"
        }
    }
}

extension LinkFormat {
    var title: String {
        switch self {
        case .shortest: "Shortest Path When Possible"
        case .relative: "Relative Path to File"
        case .absolute: "Absolute Path in Vault"
        }
    }
}
