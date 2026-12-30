/**
 * File: PDFSession.swift
 * ----------------------
 * Layer: UI
 * Description: An open PDF: its pages, edits, saving and conflicts.
 *
 * Authors: Bahey Shalash
 * Version: 0.46
 * Date: 30/12/2026
 */

import Foundation
import Observation
import PDFKit
import GraphiteCore
import GraphiteApple

/// A private copy of the PDF as it was last read or saved. Edits are replayed on it when
/// saving, so a live `PDFDocument` never crosses actors. Its file is deleted when the
/// last owner releases it, which includes a save or export still reading it.
final class PDFBaselineSnapshot: Sendable {
    static let filenamePrefix = "Graphite-OpenPDF-"
    let location: URL

    init(location: URL) { self.location = location }

    /// The name carries the process that made the copy. iOS ends suspended apps without
    /// running deinitializers, so copies of whole textbooks would otherwise pile up; the
    /// process identifier tells a copy left by an ended process from one still in use.
    static func makeLocation() -> URL {
        _ = staleBaselinesRemoved
        let filename = "\(filenamePrefix)\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString).pdf"
        return FileManager.default.temporaryDirectory.appendingPathComponent(filename)
    }

    /// Runs once, before this process makes its first copy, so it never races one.
    private static let staleBaselinesRemoved: Void = removeStaleBaselines(in: FileManager.default.temporaryDirectory)

    /// Removes copies whose process has ended, including ones named before copies
    /// carried a process identifier.
    static func removeStaleBaselines(in directory: URL) {
        guard let filenames = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for filename in filenames where filename.hasPrefix(filenamePrefix) && filename.hasSuffix(".pdf") && !isOwnedByRunningProcess(filename) {
            // Best effort: a copy that cannot be removed now is tried again at the next launch.
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(filename))
        }
    }

    private static func isOwnedByRunningProcess(_ filename: String) -> Bool {
        let processText = filename.dropFirst(filenamePrefix.count).prefix { character in character != "-" }
        guard let processIdentifier = pid_t(processText), processIdentifier > 0 else { return false }
        // Signal 0 only checks that the process exists; EPERM means it exists but is not ours.
        return kill(processIdentifier, 0) == 0 || errno == EPERM
    }

    deinit { try? FileManager.default.removeItem(at: location) }
}

/// A newly loaded PDF has no references outside this transfer. The worker never
/// touches it again after returning. Its sole consumer is the main-actor session.
private struct LoadedPDF: @unchecked Sendable {
    let document: PDFDocument
    let revision: FileRevision
    let baseline: PDFBaselineSnapshot
    let structureEntriesLostByPageChanges: [String]
    let hasDigitalSignatures: Bool
    let formFieldPageNumbers: Set<Int>?
    let originalFileData: Data?
    /// The copy the shown document is read from when it holds densely written ink groups combined.
    let shownCopy: PDFBaselineSnapshot?
}

/// A PDF that opens only with its password.
struct PDFPasswordRequired: LocalizedError {
    /// True when a password was given and did not open it.
    let wasPasswordWrong: Bool
    var errorDescription: String? { wasPasswordWrong ? "That password does not open this PDF." : "This PDF is protected by a password." }
}

/// Why a PDF is shown without being changed. The reasons are worded differently and have
/// different remedies: only a signature can be given up, from the PDF view.
enum PDFProtection: Equatable {
    /// Encrypted, or its permissions forbid comments or changes.
    case passwordProtected
    /// Digitally signed, and the person has not accepted invalidating the signature.
    case digitallySigned
}

private actor PDFLoader {
    func load(_ location: URL, password: String?, writer: AtomicFileWriter, combinesDenseInk: Bool) throws -> LoadedPDF {
        var coordinationError: NSError?
        var loaded: Result<LoadedPDF, Error>?
        writer.makeCoordinator().coordinate(readingItemAt: location, options: [], error: &coordinationError) { source in
            loaded = Result {
                let baseline = PDFBaselineSnapshot(location: PDFBaselineSnapshot.makeLocation())
                try FileManager.default.copyItem(at: source, to: baseline.location)
                var (document, shownCopy) = try Self.shownDocument(of: baseline, combinesDenseInk: combinesDenseInk)
                if document.isLocked {
                    guard let password else { throw PDFPasswordRequired(wasPasswordWrong: false) }
                    guard document.unlock(withPassword: password) else { throw PDFPasswordRequired(wasPasswordWrong: true) }
                }
                // A separate copy of an encrypted PDF would need its password to open.
                let originalFileData = document.isEncrypted ? nil : try? Data(contentsOf: baseline.location, options: .alwaysMapped) // nil: PDFKit draws every stroke
                if let combined = shownCopy, !Self.combineInk(of: document, planAt: combined, fileData: originalFileData) {
                    // A group whose one annotation cannot draw it would show a single stroke: the page is shown whole.
                    (document, shownCopy) = (try Self.openShown(baseline.location), nil)
                }
                let (formFieldPageNumbers, kindsLosingContent) = PDFFormFieldPages.pageNumbersAndKindsLosingContent(at: baseline.location)
                let entriesLostByPageChanges = PDFStructureInspection.entriesLostByPageChanges(in: baseline.location,
                                                                                               annotationKindsLosingContent: kindsLosingContent)
                return LoadedPDF(document: document, revision: try FileRevision.read(baseline.location), baseline: baseline,
                                 structureEntriesLostByPageChanges: entriesLostByPageChanges,
                                 hasDigitalSignatures: PDFSignatureDetection.hasDigitalSignatures(at: baseline.location),
                                 formFieldPageNumbers: formFieldPageNumbers,
                                 originalFileData: originalFileData, shownCopy: shownCopy?.copy)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let loaded else { throw GraphiteError.unavailable("The PDF is unavailable.") }
        return try loaded.get()
    }

    private struct ShownCopy {
        let copy: PDFBaselineSnapshot
        let plan: PDFShownInkCombining.Plan
    }

    /// The document shown, read from a copy of the baseline that leaves combined groups' strokes out of their pages
    /// when there are any, or from the baseline itself.
    private static func shownDocument(of baseline: PDFBaselineSnapshot, combinesDenseInk: Bool) throws -> (PDFShownDocument, ShownCopy?) {
        if combinesDenseInk {
            let copy = PDFBaselineSnapshot(location: PDFBaselineSnapshot.makeLocation())
            if let plan = try? PDFShownInkCombining.writeShownCopy(of: baseline.location, to: copy.location), // Or shown from the baseline.
               let document = try? openShown(copy.location) { // As above.
                return (document, ShownCopy(copy: copy, plan: plan))
            }
        }
        return (try openShown(baseline.location), nil)
    }

    private static func openShown(_ location: URL) throws -> PDFShownDocument {
        guard let document = PDFShownDocument(url: location) else { throw GraphiteError.invalidFile("This PDF is unreadable.") }
        PDFPageManager.prepareForDisplay(document)
        return document
    }

    /// Gives each combined group's one annotation its group; false when one of them is missing or cannot draw it, or
    /// when PDFKit read a page's other apps' strokes otherwise than planned, by which their runs are found.
    private static func combineInk(of document: PDFShownDocument, planAt shownCopy: ShownCopy, fileData: Data?) -> Bool {
        guard let fileData else { return false }
        let filePageCount = document.pageCount
        for (pageIndex, groups) in shownCopy.plan.groupsByPageIndex {
            guard let page = document.page(at: pageIndex) else { return false }
            let annotations = page.annotations
            let otherAppsInk = shownCopy.plan.otherAppsInkCountsByPageIndex[pageIndex] == nil ? [] : PDFShownInkCombining.otherAppsInk(of: annotations)
            guard otherAppsInk.count == shownCopy.plan.otherAppsInkCountsByPageIndex[pageIndex] ?? 0 else { return false }
            for group in groups {
                let firstOfGroup = if let run = group.otherAppsInk {
                    otherAppsInk.indices.contains(run.placeOnShownPage) ? otherAppsInk[run.placeOnShownPage] : nil
                } else {
                    annotations.first { annotation in annotation.value(forAnnotationKey: PDFPageManager.groupKey) as? String == group.group }
                }
                guard let annotation = firstOfGroup,
                      annotation.becomeCombinedInk(PDFCombinedInkGroup(group: group.group, fileData: fileData, filePageCount: filePageCount,
                                                                         filePageIndex: pageIndex, strokes: group.strokes,
                                                                         otherAppsInk: group.otherAppsInk)) else { return false }
            }
        }
        return true
    }
}

/// Finds digital signatures. PDFKit always writes a whole new file, never an incremental
/// update after the signed bytes, so any save makes other readers report the signature
/// as broken.
enum PDFSignatureDetection {
    /// Bit 2 of the form's `/SigFlags`, AppendOnly: signing tools set it, because the
    /// signatures break unless changes are appended. Bit 1 only says a signature field
    /// exists, which blank forms waiting to be signed also have.
    private static let appendOnlyFlag: CGPDFInteger = 2
    /// Bounds the walk over form fields, whose `/Kids` a damaged file could make cyclic.
    private static let maximumInspectedFields = 10_000

    /// Reads only the document catalog and its form, which CoreGraphics loads lazily.
    static func hasDigitalSignatures(at fileLocation: URL) -> Bool {
        guard let pdfDocument = CGPDFDocument(fileLocation as CFURL) else { return false }
        // The catalog and its dictionaries belong to the document and are freed with it.
        return withExtendedLifetime(pdfDocument) {
            guard let catalog = pdfDocument.catalog else { return false }
            // Certification and usage-rights signatures are listed in the catalog's `/Perms`.
            var permissions: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(catalog, "Perms", &permissions) { return true }
            var form: CGPDFDictionaryRef?
            guard CGPDFDictionaryGetDictionary(catalog, "AcroForm", &form), let form else { return false }
            var signatureFlags: CGPDFInteger = 0
            if CGPDFDictionaryGetInteger(form, "SigFlags", &signatureFlags), signatureFlags & appendOnlyFlag != 0 { return true }
            return hasSignedSignatureField(in: form)
        }
    }

    /// A signature field with a value (`/V`) has been signed. The field type is inherited
    /// from parent fields.
    private static func hasSignedSignatureField(in form: CGPDFDictionaryRef) -> Bool {
        var fields: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(form, "Fields", &fields), let fields else { return false }
        var pendingFields: [(field: CGPDFDictionaryRef, isSignatureField: Bool)] = dictionaries(in: fields).map { field in (field, false) }
        var inspectedFieldCount = 0
        while let (field, parentIsSignatureField) = pendingFields.popLast(), inspectedFieldCount < maximumInspectedFields {
            inspectedFieldCount += 1
            var fieldType: UnsafePointer<CChar>?
            let isSignatureField = CGPDFDictionaryGetName(field, "FT", &fieldType)
                ? fieldType.map { typeName in String(cString: typeName) == "Sig" } ?? false
                : parentIsSignatureField
            var signatureValue: CGPDFDictionaryRef?
            if isSignatureField && CGPDFDictionaryGetDictionary(field, "V", &signatureValue) { return true }
            var kids: CGPDFArrayRef?
            if CGPDFDictionaryGetArray(field, "Kids", &kids), let kids {
                pendingFields.append(contentsOf: dictionaries(in: kids).map { kid in (kid, isSignatureField) })
            }
        }
        return false
    }

    private static func dictionaries(in array: CGPDFArrayRef) -> [CGPDFDictionaryRef] {
        (0..<CGPDFArrayGetCount(array)).compactMap { elementIndex in
            var dictionary: CGPDFDictionaryRef?
            return CGPDFArrayGetDictionary(array, elementIndex, &dictionary) ? dictionary : nil
        }
    }
}

/// One entry of the PDF outline (its table of contents and bookmarks).
struct PDFOutlineEntry: Identifiable, Equatable {
    /// Child indices from the outline root; stable until the outline changes.
    let path: [Int]
    let label: String
    let pageIndex: Int?
    let hasChildren: Bool
    var id: [Int] { path }
    var depth: Int { path.count - 1 }
    /// The words the outline's row shows: an entry the PDF gives no title is still a row to click.
    var shownLabel: String { label.contains { character in !character.isWhitespace } ? label : "Untitled" }
    static let bookmarkLabelPrefix = PDFPageManager.bookmarkLabelPrefix
    /// A top-level entry without children, labeled the way Graphite labels bookmarks, is
    /// shown as a bookmark of its page. The label test keeps a flat table of contents
    /// written by the PDF's author ("Introduction", "Results") from being offered for
    /// removal as the user's bookmarks.
    var isBookmark: Bool { depth == 0 && !hasChildren && pageIndex != nil && label.hasPrefix(Self.bookmarkLabelPrefix) }
}

/// The open PDF shown by the PDF pane or an embedded viewer.
///
/// Edits apply immediately to `document` and are recorded as immutable `PDFEdit`s. A
/// save replays the recorded edits on the baseline snapshot in the background, replaces
/// the file only if it is unchanged since it was read, and then makes the written file
/// the new baseline, so the next save replays only newer edits.
@MainActor @Observable
final class PDFSession {
    static let autosaveDelay = Duration.seconds(2)
    /// Steps of ink, markup, and page changes the history keeps; older steps are dropped.
    static let maximumUndoSteps = 100
    /// Autosave waits this many times as long as the last save took, so a PDF whose full
    /// rewrite is slow (a heavily annotated textbook) is not rewritten after every pause.
    private static let autosaveDelayPerSaveDuration = 10
    private static let maximumAutosaveDelay = Duration.seconds(30)
    /// A failed autosave is tried again after 4, 8, 16, 32, then 60 seconds.
    private static let maximumAutosaveRetryDoublings = 5
    private static let maximumAutosaveRetryDelay = Duration.seconds(60)
    /// Imported pages stay in memory, in the document and in the edit list, until the
    /// next save, so an import is bounded.
    nonisolated static let maximumImportedPDFBytes = 512 * 1_048_576
    /// Bounds the outline read into memory for the sidebar.
    private static let maximumOutlineEntries = 2_000

    /// The PDF's place. It changes only as the file moves (`followFile(to:)`).
    private(set) var location: URL
    /// Set while Graphite moves something: saves wait, as one would aim at the place the PDF is leaving.
    @ObservationIgnored var moveHold: SavesHeldDuringMove?
    /// The folder of the vault the PDF is in, which a copy of its edits never makes anew; nil for a PDF outside one.
    private let vaultFolder: URL?
    let document: PDFDocument
    private var revision: FileRevision {
        didSet { versionsShownBefore.insert(oldValue.digest) }
    }
    /// The versions of the file shown or saved here before this one, by digest: a sync that puts one back is no other window's save.
    @ObservationIgnored private var versionsShownBefore: Set<String> = []
    /// The version the last save here took the place of.
    @ObservationIgnored private(set) var versionReplacedByLastSave: FileRevision?
    private var edits: [PDFEdit] = []
    private var baseline: PDFBaselineSnapshot
    /// Edits before this index are being written by a running save; merging a new edit
    /// into one of them would lose it when the saved edits are dropped.
    private var firstMergeableEditIndex = 0
    private var savedVersion = 0
    private(set) var runningSave: Task<Void, Error>?
    private var autosaveTask: Task<Void, Never>?
    /// The edits each page has had.
    @ObservationIgnored let pageEdits = PDFPageEdits()
    @ObservationIgnored private var lastSaveDuration = Duration.zero
    @ObservationIgnored private var consecutiveAutosaveFailures = 0
    /// Coordinates with Graphite's vault presenter, so the session's own saves are not
    /// reported back as external changes (each one would hash the whole PDF again).
    private let writer: AtomicFileWriter
    private let fileService: PDFFileService
    /// Times the wait before autosave, how long each save takes and the other side's wait before reading ink again
    /// (`PDFAnnotationCoordinator.inkChangedElsewhere`); tests move it by hand.
    let clock: any ApplicationClock
    /// The app's turns of the PDFs whose ink is drawn, for what draws this PDF's; nil outside a window.
    let inkCopyTurns: PDFInkCopyTurns?
    /// The moves of notes this PDF's links followed while it was open, oldest first: a text box Undo puts back links to where
    /// its note is now (`PDFSessionTextBoxes`).
    @ObservationIgnored var followedNoteMoves: [[VaultPath: VaultPath]] = []
    /// Called with the file each save wrote: the PDF itself, or a separate copy beside it.
    /// The session's own writes are not reported as external changes, so this is how the
    /// workspace learns of them.
    @ObservationIgnored var didSave: (@MainActor (URL) -> Void)?
    /// The recordings its pages' ink was written during (`PDFSessionRecordedWriting.swift`).
    @ObservationIgnored let recordedWriting = PDFRecordedWriting()
    /// The lines or dots its pages show while they are written on.
    @ObservationIgnored let writingGuides = PDFWritingGuides()
    /// Opens a file one of the pages links to, for a PDF embedded in a note (`PDFSectionLinkActions.openNeighbour` in a tab).
    @ObservationIgnored var openNeighbour: (@MainActor (_ address: String) -> Void)?
    /// Write the re-editing records that Pencil canvases defer while drawing (see
    /// `PDFPageInkTracker`), keyed by the view owning the canvases. Until one runs, the
    /// page's ink reads back as not editable, so every save, export and page-structure
    /// change runs them first.
    @ObservationIgnored private var pendingInkRecordWriters: [ObjectIdentifier: () -> Void] = [:]
    @ObservationIgnored private var backgroundInkRecordWriters: [ObjectIdentifier: () async -> Void] = [:]
    @ObservationIgnored private var unrecordedInkRecorders: [ObjectIdentifier: () -> Void] = [:]
    /// Told when a page's text boxes change, keyed by the view drawing them
    /// (`registerTextBoxChangeObserver`).
    @ObservationIgnored private var textBoxChangeObservers: [ObjectIdentifier: () -> Void] = [:]
    /// Told after an edit adds, changes, removes or reorders a page's pictures, text boxes or
    /// shapes (`PDFEdit.changesPageObjects`), keyed by the view that draws or arranges them
    /// (`registerPageObjectsChangeObserver`).
    @ObservationIgnored private var pageObjectsChangeObservers: [ObjectIdentifier: () -> Void] = [:]
    /// Another device's version of the PDF while it waits for ink in hand (`PDFSessionArrivedVersion.swift`).
    @ObservationIgnored let versionWaitingForInk = PDFVersionWaitingForInk()
    #if canImport(UIKit)
    /// The views whose Pencil canvases show this PDF's ink, told when another changes a page's ink (`PDFInkSides`).
    @ObservationIgnored let inkSides = PDFInkSides()
    #endif
    #if os(macOS)
    /// Shared by the searches of this PDF's sides, which take turns (`MacPDFTextFinder`).
    @ObservationIgnored let searchTurns = PDFSearchTurns()
    #endif
    /// Identifies this session's page drags, so a page dragged from another PDF is refused.
    let identifier = UUID()

    /// The view the place, the page commands and undo act on (`PDFSessionViewer`): the only one while the PDF shows
    /// once; the side last used while it shows on both sides of a split.
    private(set) var viewerInUse = PDFSessionViewer()
    /// The viewers that showed this session, held weakly (`PDFSessionViewer.shownSession` tells which still do).
    @ObservationIgnored let viewers = NSHashTable<PDFSessionViewer>.weakObjects()

    /// Makes `viewer` the one in use: the view the session's place, page commands and undo act on. A viewer showing
    /// this session for the first time starts where the viewer in use is, as a PDF opened beside itself starts at the
    /// same place.
    func use(_ viewer: PDFSessionViewer) {
        guard viewer !== viewerInUse else { return }
        if viewer.shownSession !== self {
            let place = viewerInUse.placeToRemember()
            viewer.begin(showing: self, at: place.pageIndex < pageCount ? place : nil, pageIndex: min(currentPageIndex, max(pageCount - 1, 0)))
            viewers.add(viewer)
        }
        viewerInUse = viewer
    }

    /// The picture being moved or resized, if any; see `PDFSessionPictures.swift`.
    var selectedPicture: PDFPictureSelection? {
        didSet {
            if selectedPicture != oldValue {
                // A crop left without its Crop button is kept: tapping beside the picture, writing or choosing a tool ends it.
                let cropLeft = pictureCrop
                pictureCrop = nil
                if let cropLeft, let oldValue { keepCrop(cropLeft, of: oldValue) }
            }
            if selectedPicture != nil, textBoxActivity != .idle { textBoxActivity = .idle }
        }
    }
    /// What the PDF's text boxes are doing (`PDFSessionTextBoxes.swift`). A box selected or
    /// typed in ends arranging a picture, as arranging a picture ends it.
    var textBoxActivity: PDFTextBoxActivity = .idle {
        didSet { if textBoxActivity != .idle, selectedPicture != nil { selectedPicture = nil } }
    }
    /// The format the bar's format popover shows: of the box selected, or of the text at the
    /// caret of the box typed in; nil while no box is.
    var textBoxFormat: PDFTextBoxDefaults?
    /// Set by the view in which a box was last selected or typed in: formats that box.
    @ObservationIgnored private(set) var applyTextBoxFormat: ((PDFTextBoxFormatChange) -> Void)?
    /// The text box tool of that view. Both sides of a split can show the PDF, each with a tool of its own.
    @ObservationIgnored private weak var textBoxFormattingTool: AnyObject?
    func formatTextBoxes(with tool: AnyObject, _ applyFormat: @escaping (PDFTextBoxFormatChange) -> Void) {
        textBoxFormattingTool = tool
        applyTextBoxFormat = applyFormat
    }
    func formatsTextBoxes(with tool: AnyObject) -> Bool { textBoxFormattingTool === tool }
    /// Does nothing once the other side's tool has taken over.
    func endFormattingTextBoxes(with tool: AnyObject) {
        guard formatsTextBoxes(with: tool) else { return }
        textBoxFormattingTool = nil
        applyTextBoxFormat = nil
    }
    /// While the selected picture is cropped, the part to keep, in its page's coordinates.
    var pictureCrop: CGRect? {
        didSet { if pictureCrop != oldValue { NotificationCenter.default.post(name: Self.picturesDidChange, object: self) } }
    }
    /// Posted, with the session as its object, when a picture is turned, cropped or
    /// reordered, or a crop begins or ends, for the view that shows the selection's frame.
    static let picturesDidChange = Notification.Name("GraphitePDFSessionPicturesDidChange")
    /// Keep the pane's input mode while its view is rebuilt, without modifying the PDF.
    /// Writing is the default on an iPad and the Mac, Pencil-first; a phone opens a PDF to read, where a
    /// finger scrolls, as its finger draws once writing (`PageWritingInput.opensPDFsWriting`).
    /// Read restores PDFKit selection.
    var isWriting = PageWritingInput.current.opensPDFsWriting
    /// Changes when the PDF's view must be built again, as switching tabs builds it: a view
    /// found to take no touches is replaced (`PDFPaneHealthMonitor`).
    private(set) var viewGeneration = 0
    private(set) var pageCount: Int
    /// Document settings the next page change would remove from the file (see
    /// `PDFStructureInspection`). Empty when page changes lose nothing.
    private(set) var structureEntriesLostByPageChanges: [String]
    /// The user accepted losing those settings for this session.
    var acceptsStructureRewrite = false
    var hasExternalConflict = false
    /// The last save failed for a reason other than a conflict; the edits are still here.
    private(set) var hasFailedSave = false
    private(set) var changeVersion = 0
    /// Changes when strips of tape are uncovered or covered, which is no change of the PDF; menus redraw on it.
    private(set) var tapeCoveringVersion = 0
    /// Changes when pages are inserted, deleted, reordered or replaced by another version's; page lists redraw on it.
    private(set) var pageListVersion = 0
    /// Changes only when the pages' text can have changed: pages inserted, deleted, moved or
    /// turned. Ink, highlights, pictures, lasso moves, erasing, saving and pages whose annotations another device changed
    /// leave it alone, so the Mac's search keeps its matches while the person writes (`MacPDFTextFinder`).
    private(set) var pageTextVersion = 0
    /// Changes when bookmarks or the outline change.
    private(set) var outlineVersion = 0
    @ObservationIgnored private var cachedOutlineEntries: (version: Int, entries: [PDFOutlineEntry])?
    var errorMessage: String?
    @ObservationIgnored private var failedFileCheck = FailedFileCheck()
    /// This PDF's undo history: ink, markup, and page changes. It belongs to the session,
    /// not to a view or a page canvas, so it survives the view being rebuilt (switching
    /// tabs) and page canvases being released far from the page shown, and never mixes
    /// with another document's steps. See `PDFEditHistory.swift`.
    let undoManager: PDFUndoManager = {
        let undoManager = PDFUndoManager()
        undoManager.levelsOfUndo = PDFSession.maximumUndoSteps
        return undoManager
    }()
    /// Whether Undo and Redo can run, for the toolbar.
    @ObservationIgnored let undoAvailability = UndoAvailability()
    /// The pages the history's steps name, each kept in one box that follows the page when
    /// undo or redo puts a new copy of it in the document.
    @ObservationIgnored var historyPages = NSMapTable<PDFPage, PDFHistoryPage>(keyOptions: [.weakMemory, .objectPointerPersonality],
                                                                              valueOptions: .strongMemory)

    var isSaving: Bool { runningSave != nil }
    var hasUnsavedChanges: Bool { changeVersion != savedVersion && changeVersion != versionLetGo }
    /// The changes this session let go of, as a copy has them (`letGoOfChangesInLastCopy`); anything written after them is unsaved again.
    private var versionLetGo: Int?
    /// The copy written last, and the changes that are in it.
    @ObservationIgnored private var lastCopy: (location: URL, version: Int)?
    /// A password-protected (encrypted) PDF is shown without being changed: PDFKit would
    /// write it back without its encryption, and Graphite does not know its owner password.
    /// Its permissions are checked too, because PDFKit silently drops the ink, markup and
    /// page changes they forbid.
    let isPasswordProtected: Bool
    /// Any save rewrites the whole file and breaks the signatures, so a signed PDF is shown
    /// without changes until the user accepts that.
    let hasDigitalSignatures: Bool
    /// The pages of the file, as it was read, that hold form fields (`PDFFormFieldPages`); nil when unknown.
    let formFieldPageNumbers: Set<Int>?
    /// The file the document was read from, mapped into memory as it was read, which a save that replaces the snapshot
    /// does not change; the Mac draws the pages' ink from a separate copy of it (`MacPDFPageInkLayers`). Nil for an
    /// encrypted PDF or when it could not be mapped.
    let originalFileData: Data?
    /// Whether the shown document holds a densely written page's ink groups as one annotation each
    /// (`PDFShownInkCombining`): on the iPad; the Mac draws each page's ink in a layer of its own (`MacPDFPageInkLayers`).
    /// `open(_:combinesDenseInk:)` takes it unless told otherwise, as tests of the combined groups do on the Mac.
    #if os(iOS)
    static let combinesDenseInkByDefault = true
    #else
    static let combinesDenseInkByDefault = false
    #endif
    /// The copy of the file the document is read from while it holds densely written ink groups combined
    /// (`PDFShownInkCombining`), removed with the session; nil when the document is read from the baseline.
    private let shownCopy: PDFBaselineSnapshot?
    var acceptsSignatureInvalidation = false
    /// Why every edit is refused, or nil when the PDF takes edits. A password outranks a
    /// signature, because accepting the signature's loss does not unlock an encrypted PDF.
    var protection: PDFProtection? {
        if isPasswordProtected { return .passwordProtected }
        return hasDigitalSignatures && !acceptsSignatureInvalidation ? .digitallySigned : nil
    }
    /// The PDF is shown without being changed: every edit is refused.
    var isProtected: Bool { protection != nil }

    private init(location: URL, vaultFolder: URL?, loaded: LoadedPDF, writer: AtomicFileWriter, clock: any ApplicationClock,
                 inkCopyTurns: PDFInkCopyTurns?) {
        self.location = location
        self.vaultFolder = vaultFolder
        self.writer = writer
        self.clock = clock
        self.inkCopyTurns = inkCopyTurns
        fileService = PDFFileService(writer: writer)
        document = loaded.document
        isPasswordProtected = loaded.document.isEncrypted || !loaded.document.allowsCommenting || !loaded.document.allowsDocumentChanges
        hasDigitalSignatures = loaded.hasDigitalSignatures
        formFieldPageNumbers = loaded.formFieldPageNumbers
        originalFileData = loaded.originalFileData
        shownCopy = loaded.shownCopy
        revision = loaded.revision
        baseline = loaded.baseline
        pageCount = loaded.document.pageCount
        structureEntriesLostByPageChanges = loaded.structureEntriesLostByPageChanges
        undoAvailability.follow(undoManager)
        undoManager.beforeHistoryStep = { [weak self] in self?.recordUnrecordedInk() }
        viewerInUse.shownSession = self
        viewers.add(viewerInUse)
    }

    /// - Parameters:
    ///   - vaultFolder: The folder of the vault the PDF is in.
    ///   - password: Unlocks a PDF that opens only with a password.
    ///   - writer: The vault's writer, so saves coordinate with Graphite's file presenter.
    ///   - clock: Times autosave. It keeps a default, the live clock, only because the workspace and about a
    ///     hundred tests open sessions through here; it goes when the workspace is given its clock (`FR-47`).
    static func open(_ location: URL, inVaultFolder vaultFolder: URL? = nil, password: String? = nil, writer: AtomicFileWriter = AtomicFileWriter(),
                     clock: any ApplicationClock = LiveApplicationClock(),
                     combinesDenseInk: Bool = PDFSession.combinesDenseInkByDefault,
                     inkCopyTurns: PDFInkCopyTurns? = nil) async throws -> PDFSession {
        let loaded = try await PDFLoader().load(location, password: password, writer: writer, combinesDenseInk: combinesDenseInk)
        return PDFSession(location: location, vaultFolder: vaultFolder, loaded: loaded, writer: writer, clock: clock, inkCopyTurns: inkCopyTurns)
    }

    // MARK: Edits

    func apply(_ edit: PDFEdit) throws {
        switch protection {
        case .passwordProtected?: throw GraphiteError.unavailable("This PDF is protected by a password, so Graphite shows it without changing it.")
        case .digitallySigned?: throw GraphiteError.unavailable("This PDF is digitally signed, so Graphite shows it without changing it.")
        case nil: break
        }
        // Deferred records name pages by index, which a page-structure change would move.
        if edit.changesPageTree { writePendingInkRecords() }
        let changedPage = edit.changedPageIndex.flatMap(document.page(at:))
        let placesBeforePageChange = edit.changesPageTree ? placesOfViews() : []
        try PDFPageManager.apply(edit, to: document)
        if edit.changesPageTree { showPagesAgain(at: placesBeforePageChange) } else if edit.changesPageLayout { layOutViewsAgain() }
        record(edit)
        if let changedPage { pageEdits.record(edit, on: changedPage) }
        // Page changes can move or remove the pages outline entries point to.
        if edit.changesPageTree { pageListVersion += 1; pageTextVersion += 1 }
        if edit.changesPageTree || edit.changesOutline { outlineVersion += 1 }
        // Assigned only when they change: every view showing the page count or the current
        // page would otherwise be redrawn after each stroke.
        if pageCount != document.pageCount { pageCount = document.pageCount }
        if edit.changesPageObjects { for changed in pageObjectsChangeObservers.values { changed() } }
        if case .updateInk(let update) = edit, !update.addedStrokes.isEmpty { recordedWriting.follower?.inkWasWritten(location) }
        #if canImport(UIKit)
        if let changedPage, edit.changesInk { inkSides.tellOtherViews(of: changedPage) }
        #endif
        let currentPageIndexInRange = min(currentPageIndex, max(0, pageCount - 1))
        if currentPageIndex != currentPageIndexInRange { currentPageIndex = currentPageIndexInRange }
        changeVersion += 1
        scheduleAutosave()
        // Typing in a text box ends when its page is deleted or gets another paper; what was typed before is on it.
        if edit.changesPageTree { textBoxesDidChange() }
    }

    /// Builds the PDF's view again, at the same place; its canvases' ink is recorded as the
    /// old view is taken down.
    func rebuildView() {
        viewGeneration += 1
    }

    /// Registers the view that owns Pencil canvases; `write` applies their deferred records,
    /// and `writeInBackground`, for a save, does so without archiving them on the main actor.
    func registerPendingInkRecordWriter(for owner: AnyObject, inBackground writeInBackground: (() async -> Void)? = nil, _ write: @escaping () -> Void) {
        pendingInkRecordWriters[ObjectIdentifier(owner)] = write
        backgroundInkRecordWriters[ObjectIdentifier(owner)] = writeInBackground
    }

    func unregisterPendingInkRecordWriter(for owner: AnyObject) {
        pendingInkRecordWriters[ObjectIdentifier(owner)] = nil
        backgroundInkRecordWriters[ObjectIdentifier(owner)] = nil
        unrecordedInkRecorders[ObjectIdentifier(owner)] = nil
    }

    /// Registers what records the ink a view's canvases show and their history has not recorded yet, run before every
    /// step of the history (`PDFUndoManager`); `unregisterPendingInkRecordWriter` removes it with the view's writers.
    func registerUnrecordedInkRecorder(for owner: AnyObject, _ record: @escaping () -> Void) {
        unrecordedInkRecorders[ObjectIdentifier(owner)] = record
    }

    /// Records, as a step of its own, ink a canvas shows that the history does not know, so the next Undo takes back
    /// what the person sees last and every step meets the drawing it recorded (HUNT-005).
    func recordUnrecordedInk() {
        for record in unrecordedInkRecorders.values { record() }
    }

    func writePendingInkRecords() {
        for write in pendingInkRecordWriters.values { write() }
    }

    /// Writes every view's deferred ink records with each archived away from the main actor, as a save does: the archive
    /// grows with the page's strokes. A record a stroke deferred again meanwhile is written last, on the main actor.
    func writePendingInkRecordsInBackground() async {
        for writeInBackground in Array(backgroundInkRecordWriters.values) { await writeInBackground() }
        writePendingInkRecords()
    }

    /// Registers a view that draws the PDF's text boxes, told after each change of one.
    func registerTextBoxChangeObserver(for owner: AnyObject, _ changed: @escaping () -> Void) {
        textBoxChangeObservers[ObjectIdentifier(owner)] = changed
    }

    func unregisterTextBoxChangeObserver(for owner: AnyObject) {
        textBoxChangeObservers[ObjectIdentifier(owner)] = nil
    }

    /// Registers a view that draws a page's objects over the ink or arranges them, told after each edit of them.
    func registerPageObjectsChangeObserver(for owner: AnyObject, _ changed: @escaping () -> Void) {
        pageObjectsChangeObservers[ObjectIdentifier(owner)] = changed
    }

    func unregisterPageObjectsChangeObserver(for owner: AnyObject) {
        pageObjectsChangeObservers[ObjectIdentifier(owner)] = nil
    }

    /// Strips of tape were uncovered or covered (`PDFSessionTape.swift`): the views draw them again, and the PDF has no change.
    func tapeCoveringDidChange() {
        tapeCoveringVersion += 1
        for changed in pageObjectsChangeObservers.values { changed() }
    }

    func textBoxesDidChange() {
        for changed in textBoxChangeObservers.values { changed() }
    }

    private func record(_ edit: PDFEdit) {
        // Successive strokes on one page merge into one update, so the list grows with
        // the pages touched rather than with every stroke.
        if case .updateInk(let update) = edit, edits.count > firstMergeableEditIndex,
           case .updateInk(let previousUpdate) = edits.last, let mergedUpdate = previousUpdate.merged(with: update) {
            edits[edits.count - 1] = .updateInk(mergedUpdate)
        } else if let undoneEditIndex = PDFMarkupChange.indexOfEdit(undoneBy: edit, in: edits[min(firstMergeableEditIndex, edits.count)...]) {
            // Neither is replayed, so the file keeps the mark as another application wrote it.
            edits.remove(at: undoneEditIndex)
        } else if !PDFMarkupChange.putsBackMarkStillInFile(edit, after: edits) {
            edits.append(edit)
        }
    }

    // MARK: Saving

    /// Saves pending edits. A save already running is awaited first, so navigation,
    /// autosave, and explicit saves never reject each other.
    func save() async throws {
        repeat {
            while let previousSave = runningSave {
                _ = try? await previousSave.value
                // Whichever waiter resumes first clears the finished save, so no waiter spins on it.
                if runningSave == previousSave { runningSave = nil }
            }
            // A full page's record takes a while to archive, and a stroke begun meanwhile does not
            // wait for it (HUNT-017). Another save may have begun by the time it is done.
            if !hasExternalConflict {
                takeWaitingPagesBeforeSaving()
                for writeInBackground in Array(backgroundInkRecordWriters.values) { await writeInBackground() }
            }
            if let moveHold {
                if !hasExternalConflict { writePendingInkRecords() }
                guard hasUnsavedChanges else { return }
                try await waitForMove(holding: moveHold)
            }
        } while runningSave != nil || moveHold != nil
        // Ink a canvas shows but has not recorded yet is recorded first, so it is saved too. A
        // stroke that came during the archiving has its record archived here.
        if !hasExternalConflict { writePendingInkRecords() }
        guard hasUnsavedChanges else { return }
        guard !hasExternalConflict else { throw GraphiteError.conflict }
        let saveTask = Task { try await self.writePendingEdits() }
        runningSave = saveTask
        defer {
            if runningSave == saveTask { runningSave = nil }
            lookAtFileReportedDuringSave()
        }
        try await saveTask.value
    }

    private func writePendingEdits() async throws {
        let editsToSave = edits
        let versionToSave = changeVersion
        let currentBaseline = baseline
        let nextBaselineLocation = PDFBaselineSnapshot.makeLocation()
        firstMergeableEditIndex = editsToSave.count
        defer { firstMergeableEditIndex = 0 }
        let saveStart = clock.now
        do {
            let savedRevision = try await fileService.save(url: location, revision: revision, edits: editsToSave,
                                                           baselineURL: currentBaseline.location, savedSnapshotDestination: nextBaselineLocation)
            lastSaveDuration = clock.now - saveStart
            versionReplacedByLastSave = revision
            revision = savedRevision
            baseline = PDFBaselineSnapshot(location: nextBaselineLocation)
            edits.removeFirst(editsToSave.count)
            if editsToSave.contains(where: { edit in edit.changesPageTree || edit.changesOutline }) {
                // The rewrite has already removed them from the file.
                structureEntriesLostByPageChanges = []
            }
            savedVersion = versionToSave
            errorMessage = nil
            hasFailedSave = false
            consecutiveAutosaveFailures = 0
            didSave?(location)
            linkRecordingsWaitingForSave()
        } catch {
            // With the whole vault away the file is no conflict, as for a note: the save is tried again until the folder is back.
            let failure: any Error = isVaultFolderGone ? VaultFolderProblem.isGoneForSaving(fileName: location.lastPathComponent) : error
            if failure as? GraphiteError == .conflict {
                hasExternalConflict = true
                // The file is looked at once this is over: what another window saved may leave room for the edits here
                // (`keepsUnsavedEdits(besideVersionOf:onPages:)`). A file that is gone says nothing.
                if FileManager.default.fileExists(atPath: location.path) { wasFileReportedDuringSave = true }
            } else { hasFailedSave = true }
            errorMessage.report(failure)
            throw failure
        }
    }

    /// How long autosave waits after an edit: longer after slow saves, and longer again
    /// after each failed autosave in a row, so a save that keeps failing is retried
    /// without rewriting a large file continuously.
    static func autosaveDelay(afterSaveTaking saveDuration: Duration, consecutiveFailures: Int) -> Duration {
        let proportionalDelay = min(max(autosaveDelay, saveDuration * autosaveDelayPerSaveDuration), maximumAutosaveDelay)
        guard consecutiveFailures > 0 else { return proportionalDelay }
        let retryDelay = autosaveDelay * (1 << min(consecutiveFailures, maximumAutosaveRetryDoublings))
        return min(max(proportionalDelay, retryDelay), maximumAutosaveRetryDelay)
    }

    func scheduleAutosave() {
        autosaveTask?.cancel()
        let delay = Self.autosaveDelay(afterSaveTaking: lastSaveDuration, consecutiveFailures: consecutiveAutosaveFailures)
        autosaveTask = Task { [weak self, clock] in
            do { try await clock.sleep(for: delay) } catch { return }
            guard let self, !self.hasExternalConflict else { return }
            guard self.moveHold == nil else { return self.scheduleAutosave() }
            do {
                try await self.save()
            } catch {
                self.errorMessage.report(error)
                // A conflict waits for the user's choice; any other failure is retried, so
                // the edits reach the file without waiting for another edit.
                guard !self.hasExternalConflict, self.hasUnsavedChanges else { return }
                self.consecutiveAutosaveFailures += 1
                self.scheduleAutosave()
            }
        }
    }

    /// The PDF moved, or its vault closes, and the changes are in a copy: this session has nothing left to save at the place
    /// it names. What was written after the copy was begun stays unsaved.
    func letGoOfChangesInLastCopy() {
        guard let lastCopy else { return }
        autosaveTask?.cancel()
        versionLetGo = lastCopy.version
    }

    /// Saves before the viewer releases the session. Errors leave the edits in memory.
    func saveBeforeClosing() async throws {
        autosaveTask?.cancel()
        try await save()
    }

    /// Whether the vault's folder is gone: deleted or renamed, or on a disk taken out.
    private var isVaultFolderGone: Bool { vaultFolder.map { folder in !FileManager.default.fileExists(atPath: folder.path) } ?? false }

    /// Writes the edits to a new PDF beside this one, or in `folder`, as when the PDF has
    /// moved while its session still points at the old place. Refused with the vault's own folder gone, as a note's copy
    /// (`VaultStore.separateCopyPath`): made anew, it would hold nothing but the copy. The edits stay here, which holds closing
    /// and quitting.
    func saveSeparateCopy(inFolder folder: URL? = nil) async throws -> URL {
        guard folder != nil || !isVaultFolderGone else { throw SeparateCopyRefusal.vaultFolderOfPDFIsGone(fileName: location.lastPathComponent) }
        let directory = folder ?? location.deletingLastPathComponent()
        let filename = FileNameRules.separateCopyStem(of: location.deletingPathExtension().lastPathComponent) + " " + UUID().uuidString.prefix(8) + ".pdf"
        let destination = directory.appendingPathComponent(filename)
        // The copy has a place even when another app renamed or removed the PDF's folder.
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        writePendingInkRecords()
        let currentBaseline = baseline, copiedVersion = changeVersion
        _ = try await fileService.saveCopy(baselineURL: currentBaseline.location, edits: edits, destination: destination)
        withExtendedLifetime(currentBaseline) {}
        lastCopy = (destination, copiedVersion)
        didSave?(destination)
        return destination
    }

    /// The copy that has every change, written now unless the last one still does: closing a window asks twice on the iPad,
    /// and quitting asks again after Save a Copy, or each time it was held up.
    func copyWithEveryChange() async throws -> URL {
        writePendingInkRecords()
        if let lastCopy, lastCopy.version == changeVersion, FileManager.default.fileExists(atPath: lastCopy.location.path) { return lastCopy.location }
        return try await saveSeparateCopy()
    }

    func export(pages: [Int]) async throws -> Data {
        writePendingInkRecords()
        let currentBaseline = baseline
        let exported = try await fileService.export(baselineURL: currentBaseline.location, edits: edits, pages: pages)
        withExtendedLifetime(currentBaseline) {}
        return exported
    }

    /// Readable names of what the pages lose as they are exported, empty for a PDF without a password
    /// (`PDFStructureInspection.contentLostByExport`).
    func contentLostByExport(pages: [Int]) async -> [String] {
        guard document.isEncrypted else { return [] }
        let currentBaseline = baseline
        let lost = await fileService.contentLostByExport(baselineURL: currentBaseline.location, pages: pages)
        withExtendedLifetime(currentBaseline) {}
        return lost
    }

    /// Each run of pages about to be deleted as a PDF, as saving would write them now, and the outline entries and links
    /// that go with them; the history keeps both to put the pages back.
    func copyForUndo(pageRuns: [[Int]]) async throws -> (pageRuns: [Data], destinations: PDFRemovedPageDestinations) {
        writePendingInkRecords()
        let currentBaseline = baseline
        let copied = try await fileService.copyForUndo(baselineURL: currentBaseline.location, edits: edits, pageRuns: pageRuns)
        withExtendedLifetime(currentBaseline) {}
        return copied
    }

    /// Each run of pages as a PDF, as saving would write them now; the history keeps them
    /// to put replaced pages back.
    func export(pageRuns: [[Int]]) async throws -> [Data] {
        writePendingInkRecords()
        let currentBaseline = baseline
        let exported = try await fileService.export(baselineURL: currentBaseline.location, edits: edits, pageRuns: pageRuns)
        withExtendedLifetime(currentBaseline) {}
        return exported
    }

    /// Whether another program wrote the file. While a save runs or a move holds the saves the answer is no, and what shows the
    /// PDF looks again once that is over: a version written after the save's own was not shown until the file changed again.
    func hasChangedExternally() async throws -> Bool {
        guard !isSaving, moveHold == nil else { return lookAgainOnceSaved() }
        let location = location
        let writer = writer
        let revisionBeforeRead = revision
        // A file with the size and modification date it had at the last check that found it
        // unchanged is not read again: an embed checked its whole PDF, hashing every byte,
        // whenever any file of the vault changed.
        let stamp = PDFFileStamp(of: location)
        if let stamp, let unchangedStamp, unchangedStamp.stamp == stamp, unchangedStamp.revision == revisionBeforeRead {
            fileWasFoundUnchanged()
            return false
        }
        let currentRevision: FileRevision
        do {
            currentRevision = try await Task.detached { try PDFFileStamp.revision(of: location, writer: writer) }.value
        } catch {
            guard location == self.location, moveHold == nil else { return lookAgainOnceSaved() } // The PDF moved during the read, or is moving now.
            throw error
        }
        // A save that ran during the read replaced the file, so the hash may be of the
        // file before it. The next check compares with the revision that save wrote.
        guard !isSaving, revision == revisionBeforeRead, location == self.location, moveHold == nil else { return lookAgainOnceSaved() }
        let changed = currentRevision != revision
        isOtherVersionFromAnotherWindow = changed && isSuccessorFromAnotherWindow(currentRevision)
        if !changed {
            if let stamp { unchangedStamp = (stamp, revisionBeforeRead) }
            fileWasFoundUnchanged()
        }
        // Text being typed in a box or a note is an unsaved change too: without it the page typed on was taken from the
        // file and what was typed had nowhere to go.
        if changed && !hasExternalConflict { writePendingInkRecords() }
        // What another window saved is read first: only a page changed in both is asked about.
        if changed && hasUnsavedChanges && !isOtherVersionFromAnotherWindow {
            hasExternalConflict = true
            errorMessage = GraphiteError.conflict.localizedDescription
        }
        return changed
    }

    /// The file is the version the edits here were made on, as when it was moved away and put back, or the other device's
    /// version was taken back: a conflict with it is over and the edits are saved, as for a note and a canvas.
    private func fileWasFoundUnchanged() {
        versionWaitingForInk.drop()
        if hasExternalConflict {
            hasExternalConflict = false
            errorMessage = nil
            if hasUnsavedChanges { scheduleAutosave() }
        } else if failedFileCheck.end(whileShowing: errorMessage) { errorMessage = nil }
    }

    /// The file could not be looked at or read again; the message goes once a check finds the file as it is here.
    func reportFailedFileCheck(_ error: any Error) { failedFileCheck.report(error, in: &errorMessage) }

    /// The version of the file the pages here are from, but for the edits made since.
    var shownVersion: FileRevision { revision }

    /// The private copy of the file this session's saves replay its edits on.
    var currentBaseline: PDFBaselineSnapshot { baseline }

    /// Makes `reloaded`'s reading of the file this session's own once it took the pages that changed
    /// (`takePagesChanged(in:change:)`): later saves replay edits on that version and check the file against it.
    /// The edits not saved yet stay, to be saved over that version.
    func takeReading(of reloaded: PDFSession, pagesReplaced: Bool) {
        let keepsUnsavedEdits = hasUnsavedChanges
        revision = reloaded.revision
        baseline = reloaded.baseline
        unchangedStamp = nil
        if failedFileCheck.end(whileShowing: errorMessage) { errorMessage = nil } // Gone at an earlier check, and back with other ink.
        if keepsUnsavedEdits {
            hasExternalConflict = false
            errorMessage = nil
            scheduleAutosave()
        }
        guard pagesReplaced else { return }
        recordedWriting.recordingsMayHaveChanged()
        pageListVersion += 1
        changeVersion += 1
        if !keepsUnsavedEdits { savedVersion = changeVersion }
        for changed in pageObjectsChangeObservers.values { changed() }
    }

    /// The pages the edits not saved yet change; nil when one of them changes more than a page's annotations: the pages,
    /// their turn or the outline.
    var pagesOfUnsavedEdits: Set<Int>? {
        var pageIndices: Set<Int> = []
        for edit in edits {
            guard !edit.changesPageLayout, !edit.changesOutline, let pageIndex = edit.changedPageIndex else { return nil }
            pageIndices.insert(pageIndex)
        }
        return pageIndices
    }

    /// Whether windows of Graphite made the first version from the second, and none another from it since; a tab's window sets it.
    @ObservationIgnored var isSavedByAnotherWindow: (_ version: FileRevision, _ shownVersion: FileRevision) -> Bool = { _, _ in false }

    /// Whether another window made `version` from the one shown here. An older one, put back by a sync, lacks ink saved since.
    func isSuccessorFromAnotherWindow(_ version: FileRevision) -> Bool {
        !versionsShownBefore.contains(version.digest) && isSavedByAnotherWindow(version, revision)
    }

    /// Whether the other version the last look at the file found is one a window of Graphite made from the one shown here.
    @ObservationIgnored private(set) var isOtherVersionFromAnotherWindow = false

    /// The file's size and modification date, read before a check, and the revision the
    /// check found the file still at.
    @ObservationIgnored private var unchangedStamp: (stamp: PDFFileStamp, revision: FileRevision)?
    /// Has what shows the PDF look at its file again: the window's tabs, or the note it is embedded in.
    @ObservationIgnored var lookAtFile: (@MainActor () -> Void)?
    /// Whether the file was to be looked at while a save ran or a move held the saves.
    @ObservationIgnored var wasFileReportedDuringSave = false

    // MARK: Navigation

    func go(to pageIndex: Int) {
        guard let page = document.page(at: pageIndex) else { return }
        pdfView?.showTop(of: page)
        currentPageIndex = pageIndex
        // A page asked for is shown at its top, also by the next view of the PDF.
        keptPlace = nil
    }
}

extension PDFSession {
    // MARK: A move or rename

    /// The PDF is now at `newLocation`: its pages go on there, with their undo history and the edits not saved yet.
    func followFile(to newLocation: URL) {
        guard newLocation != location else { return }
        location = newLocation
        if hasUnsavedChanges { scheduleAutosave() }
    }

    /// The PDF moved before the changes reached it: they are saved in the file at `newLocation` while that is the version they
    /// were made on, and the session goes on there. A save at the old place found no file, which is no conflict.
    /// - Returns: False when they could not be saved there; the session is then as it was, and its changes belong in a copy.
    func saveChanges(inFileMovedTo newLocation: URL) async -> Bool {
        _ = try? await runningSave?.value // A failed save leaves its changes here, and they are saved below.
        let formerLocation = location, wasInConflict = hasExternalConflict, formerMessage = errorMessage
        location = newLocation
        hasExternalConflict = false
        do {
            try await saveBeforeClosing()
            return true
        } catch {
            location = formerLocation
            hasExternalConflict = wasInConflict
            errorMessage = formerMessage
            return false
        }
    }

    // MARK: Bookmarks and outline

    /// The outline, read again only after it or the pages change.
    var outlineEntries: [PDFOutlineEntry] {
        let version = outlineVersion
        if let cachedOutlineEntries, cachedOutlineEntries.version == version { return cachedOutlineEntries.entries }
        let entries = readOutlineEntries()
        cachedOutlineEntries = (version, entries)
        return entries
    }

    private func readOutlineEntries() -> [PDFOutlineEntry] {
        guard let root = document.outlineRoot else { return [] }
        var entries: [PDFOutlineEntry] = []
        var pending: [(item: PDFOutline, path: [Int])] = (0..<root.numberOfChildren).reversed().compactMap { childIndex in
            root.child(at: childIndex).map { child in (child, [childIndex]) }
        }
        while let (item, path) = pending.popLast(), entries.count < Self.maximumOutlineEntries {
            let pageIndex = item.destination?.page.map(document.index(for:)).flatMap { index in index == NSNotFound ? nil : index }
            entries.append(PDFOutlineEntry(path: path, label: item.label ?? "Untitled", pageIndex: pageIndex, hasChildren: item.numberOfChildren > 0))
            for childIndex in (0..<item.numberOfChildren).reversed() {
                if let child = item.child(at: childIndex) { pending.append((child, path + [childIndex])) }
            }
        }
        return entries
    }
}
