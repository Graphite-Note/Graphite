/**
 * File: NewItemPicker.swift
 * -------------------------
 * Layer: UI
 * Description: The New menu: a notebook and a note as large choices, the other kinds below, and the
 *              New button that opens it and carries out the choice once the menu has closed.
 *
 * Authors: Bahey Shalash
 * Version: 0.15
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

extension CreationKind {
    /// Whether this device can write in what the kind makes. A notebook is a PDF to write on with Apple Pencil: the Mac shows
    /// it but writes in it with no pen, so its menus do not offer to make one (a new one would open as a page nothing can be
    /// written on). Notes, bases and canvases (arranged with the mouse on the Mac since 2026-12-09) are edited everywhere.
    var canBeEditedOnThisDevice: Bool {
        switch self {
        case .note, .base, .canvas: true
        case .notebook:
            #if os(macOS)
            false
            #else
            true
            #endif
        }
    }
}

/// One thing the New menu creates.
enum CreatableItem: Hashable, Identifiable {
    case document(CreationKind)
    case dailyNote
    /// A note made from a note template of the Templates folder, chosen from the template list.
    case noteFromTemplate
    case scanDocuments
    case pictureFromPhotos
    case takePhoto
    case importFiles
    case importFromAnotherApp
    case folder

    var id: Self { self }

    var title: String {
        switch self {
        case .document(.notebook): "Notebook"
        case .document(.note): "Note"
        case .document(.canvas): "Canvas"
        case .document(.base): "Base"
        case .dailyNote: "Today's Daily Note"
        case .noteFromTemplate: "Note from Template"
        case .scanDocuments: "Scan Documents"
        case .pictureFromPhotos: "Image from Photos"
        case .takePhoto: "Take Photo"
        case .importFiles: "Import"
        case .importFromAnotherApp: "Import from Another App"
        case .folder: "Folder"
        }
    }

    /// What the item makes, under its title in the large choices.
    var subtitle: String {
        switch self {
        case .document(.notebook): "PDF pages for Apple Pencil"
        case .document(.note): "Markdown text"
        case .document(.canvas): "Cards on a board"
        case .document(.base): "A table of notes"
        case .dailyNote: "Opens or creates it"
        case .noteFromTemplate: "From the Templates folder"
        case .scanDocuments: "Paper pages into a PDF notebook"
        case .pictureFromPhotos: "A picture from your photo library, as a file here"
        case .takePhoto: "With the camera, as a file here"
        case .importFiles: "PDFs, images and other files"
        case .importFromAnotherApp: "Notion, Evernote, Bear, Google Keep and more"
        case .folder: "In this folder"
        }
    }

    var systemImage: String {
        switch self {
        case .document(.notebook): "book.closed"
        case .document(.note): "doc.text"
        case .document(.canvas): "rectangle.3.group"
        case .document(.base): "tablecells"
        case .dailyNote: "calendar"
        case .noteFromTemplate: "doc.badge.plus"
        case .scanDocuments: "doc.viewfinder"
        case .pictureFromPhotos: "photo"
        case .takePhoto: "camera"
        case .importFiles: "square.and.arrow.down"
        case .importFromAnotherApp: "tray.and.arrow.down"
        case .folder: "folder.badge.plus"
        }
    }

    /// The item's name in a menu of commands, as the Mac's New menu lists it: New Note, Import…, New Folder.
    var menuTitle: String {
        switch self {
        case .document: "New \(title)"
        case .dailyNote, .scanDocuments, .takePhoto: title
        case .pictureFromPhotos, .importFiles, .importFromAnotherApp: title + "…"
        case .noteFromTemplate: "New Note from Template…"
        case .folder: "New Folder"
        }
    }

    /// The core plugin an item needs, or nil when it is always offered.
    var requiredPlugin: CorePlugin? {
        switch self {
        case .document(.canvas): .canvas
        case .document(.base): .bases
        case .dailyNote: .dailyNotes
        case .noteFromTemplate: .templates
        case .importFromAnotherApp: .noteAppImport
        case .document(.notebook), .document(.note), .scanDocuments, .pictureFromPhotos, .takePhoto, .importFiles, .folder: nil
        }
    }

    /// The two large choices first, in the order the person's note-taking asks for, then the
    /// rest; items whose plugin is off are left out, and Scan Documents and Take Photo are left out
    /// where the device has no camera for them. A kind the device cannot edit (`isEditable`) is left out too.
    static func offered(firstKind: CreationKind, isEnabled: (CorePlugin) -> Bool, canScanDocuments: Bool, canTakePhoto: Bool,
                        isEditable: (CreationKind) -> Bool = { kind in kind.canBeEditedOnThisDevice }) -> (large: [CreatableItem], others: [CreatableItem]) {
        let largeKinds: [CreatableItem] = firstKind == .note ? [.document(.note), .document(.notebook)] : [.document(.notebook), .document(.note)]
        let others: [CreatableItem] = [.document(.canvas), .document(.base), .dailyNote, .noteFromTemplate, .scanDocuments, .pictureFromPhotos,
                                       .takePhoto, .importFiles, .importFromAnotherApp, .folder]
        func isOffered(_ item: CreatableItem) -> Bool {
            switch item {
            case .scanDocuments: canScanDocuments
            case .takePhoto: canTakePhoto
            case .document(let kind): isEditable(kind) && (item.requiredPlugin.map(isEnabled) ?? true)
            case .dailyNote, .noteFromTemplate, .pictureFromPhotos, .importFiles, .importFromAnotherApp, .folder: item.requiredPlugin.map(isEnabled) ?? true
            }
        }
        return (largeKinds.filter(isOffered), others.filter(isOffered))
    }
}

/// The New menu, after Goodnotes': a notebook and a note as large choices, the other kinds
/// below. A popover on the iPad and the Mac, a sheet on the iPhone.
struct NewItemPicker: View {
    let firstKind: CreationKind
    let isEnabled: (CorePlugin) -> Bool
    let canScanDocuments: Bool
    let canTakePhoto: Bool
    let choose: (CreatableItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// A row's icon slot, which on a phone grows with the text: a fixed 24 points let the larger icons run into the names.
    /// As wide as the widest of them (Canvas), whose name stood further right than the others.
    @ScaledMetric(relativeTo: .body) private var scaledRowIconWidth: CGFloat = 28
    private var rowIconWidth: CGFloat { isPhone ? scaledRowIconWidth : 24 }
    private var isPhone: Bool { SettingsDevice.current == .phone }

    /// On a phone at the accessibility text sizes the two large choices stack: side by side, half the sheet's width broke
    /// "Markdown" and "Notebook" in the middle (checked at the largest text size, 2026-12-02).
    private var stacksLargeChoices: Bool { dynamicTypeSize.isAccessibilitySize && SettingsDevice.current == .phone }

    var body: some View {
        let offered = CreatableItem.offered(firstKind: firstKind, isEnabled: isEnabled, canScanDocuments: canScanDocuments, canTakePhoto: canTakePhoto)
        // The whole list where it fits, as in a popover; scrolling where it does not, so the
        // sheet's half height on a phone (about 420 points of the 520 the rows need) does not
        // cut off the last kinds, and a drag inside it moves the rows, not the sheet.
        ViewThatFits(in: .vertical) {
            list(of: offered)
            ScrollView { list(of: offered) }
        }
        .frame(idealWidth: 380)
        .presentationDetents([.medium, .large])
    }

    private func list(of offered: (large: [CreatableItem], others: [CreatableItem])) -> some View {
        VStack(spacing: 14) {
            let largeChoicesLayout = stacksLargeChoices ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            largeChoicesLayout {
                ForEach(offered.large) { item in largeChoice(item) }
            }
            VStack(spacing: 0) {
                ForEach(Array(offered.others.enumerated()), id: \.element) { position, item in
                    if position > 0 { Divider().padding(.leading, 28 + rowIconWidth) }
                    row(item)
                }
            }
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(16)
    }

    private func largeChoice(_ item: CreatableItem) -> some View {
        Button {
            pick(item)
        } label: {
            VStack(spacing: 8) {
                Image(systemName: item.systemImage)
                    .font(.title)
                Text(item.title)
                    .font(.headline)
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 112)
            .padding(.horizontal, 8)
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func row(_ item: CreatableItem) -> some View {
        Button {
            pick(item)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: item.systemImage)
                    .frame(width: isPhone ? nil : 24)
                    .frame(minWidth: isPhone ? scaledRowIconWidth : nil)
                    .foregroundStyle(.tint)
                Text(item.title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(item.subtitle)
    }

    private func pick(_ item: CreatableItem) {
        dismiss()
        choose(item)
    }
}

/// What the New menu's choices do, for one folder.
struct NewItemActions {
    /// The folder new items go to; nil for the vault's location for new files.
    let directory: VaultPath?
    let create: (CreationKind, VaultPath?) -> Void
    let openDailyNote: () -> Void
    let newFolder: (VaultPath?) -> Void
    let importFiles: ([URL], VaultPath?) -> Void
    /// Saves a finished document scan as a new PDF notebook in the folder, and opens it. Nil
    /// where the device cannot scan documents, which leaves Scan Documents out of the menu.
    let saveScannedNotebook: (@MainActor (ScannedDocumentPDF, Date, VaultPath?) async -> Bool)?
    /// Tells the person why a scan could not be used.
    let reportProblem: @MainActor (String) -> Void
    /// Saves a picture (its data, when it was taken) as a file in the folder and opens it.
    let savePicture: @MainActor (Data, Date, VaultPath?) async -> Void
    /// Whether this device has a camera, which Take Photo needs.
    let canTakePhoto: Bool
    /// Opens Import from Another App's sheet for the folder.
    var importFromAnotherApp: (VaultPath?) -> Void = { _ in }
    /// Opens the list of note templates whose choice makes a new note.
    var createNoteFromTemplate: () -> Void = {}
}

/// A New button that opens `NewItemPicker`, and the file chooser its Import asks for.
struct NewItemButton<Label: View>: View {
    let firstKind: CreationKind
    let isEnabled: (CorePlugin) -> Bool
    let actions: NewItemActions
    @ViewBuilder let label: () -> Label
    /// Opens the picker each time it increases, for a New… asked for from elsewhere (the phone's file list menu).
    let pickerRequest: Int
    @State private var showsPicker = false
    /// What was chosen in the menu, carried out once the menu has closed.
    @State private var chosenItem: CreatableItem?
    @State private var showsImporter = false
    @State private var showsScanner = false
    @State private var showsPhotoPicker = false
    @State private var showsCamera = false
    /// Whether the question about stopping the scan being prepared is shown.
    @State private var showsScanCancellation = false
    @State private var scanProcessing: DocumentScanProcessing

    /// - Parameter scanProcessing: What prepares a finished scan's PDF; a test gives one it holds while preparing.
    init(firstKind: CreationKind, isEnabled: @escaping (CorePlugin) -> Bool, actions: NewItemActions, pickerRequest: Int = 0,
         scanProcessing: DocumentScanProcessing = DocumentScanProcessing(wordRecognizer: .onDevice), @ViewBuilder label: @escaping () -> Label) {
        self.firstKind = firstKind
        self.pickerRequest = pickerRequest
        self.isEnabled = isEnabled
        self.actions = actions
        self.label = label
        _scanProcessing = State(initialValue: scanProcessing)
    }

    var body: some View {
        Button(action: openPickerOrAskAboutScan) {
            // A scan takes a few seconds to become a PDF; the button shows it, and a tap asks whether to stop it.
            ZStack {
                if scanProcessing.isProcessing {
                    ProgressView().frame(width: GraphiteChrome.minimumTarget, height: GraphiteChrome.minimumTarget).transition(.opacity)
                } else {
                    label().transition(.opacity)
                }
            }
            .animation(GraphiteMotion.animation(for: .control), value: scanProcessing.isProcessing)
        }
            .accessibilityHint(scanProcessing.isProcessing ? "Preparing a scan. Asks whether to stop it." : "")
            .onChange(of: pickerRequest) { openPickerOrAskAboutScan() }
            .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: scanProcessing.savedScanCount)
            .confirmationDialog("Stop preparing the scan?", isPresented: $showsScanCancellation, titleVisibility: .visible) {
                Button("Stop and Discard the Scan", role: .destructive) { scanProcessing.cancel() }
                Button("Keep Preparing", role: .cancel) {}
            } message: {
                Text("The scanned pages are kept only until the PDF is ready, so stopping loses them.")
            }
            .popover(isPresented: $showsPicker) {
                NewItemPicker(firstKind: firstKind, isEnabled: isEnabled, canScanDocuments: actions.saveScannedNotebook != nil,
                              canTakePhoto: actions.canTakePhoto, choose: { item in chosenItem = item })
                    // On the iPad a sheet asked for while the popover is still closing is never shown,
                    // so New Notebook, the scanner and the file chooser wait until it has gone.
                    .onDisappear(perform: performChosenItem)
            }
            .modifier(scanPresentation)
            .modifier(NewItemPicturePresentation(showsPhotoPicker: $showsPhotoPicker, showsCamera: $showsCamera,
                                                 directory: actions.directory, save: actions.savePicture))
            .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
                // A cancelled chooser imports nothing; there is nothing to report.
                guard case .success(let sources) = result, !sources.isEmpty else { return }
                actions.importFiles(sources, actions.directory)
            }
    }

    private func openPickerOrAskAboutScan() {
        if scanProcessing.isProcessing { showsScanCancellation = true } else { showsPicker = true }
    }

    /// The scanner Scan Documents opens; its PDF becomes a notebook in this button's folder.
    private var scanPresentation: DocumentScanPresentation {
        let directory = actions.directory
        let saveScannedNotebook = actions.saveScannedNotebook
        return DocumentScanPresentation(isPresented: $showsScanner, processing: scanProcessing,
                                        save: { scan, scannedAt in await saveScannedNotebook?(scan, scannedAt, directory) ?? false },
                                        report: actions.reportProblem)
    }

    private func performChosenItem() {
        guard let item = chosenItem else { return }
        chosenItem = nil
        perform(item)
    }

    private func perform(_ item: CreatableItem) {
        switch item {
        case .document(let kind): actions.create(kind, actions.directory)
        case .dailyNote: actions.openDailyNote()
        case .noteFromTemplate: actions.createNoteFromTemplate()
        case .scanDocuments: showsScanner = true
        case .pictureFromPhotos: showsPhotoPicker = true
        case .takePhoto: showsCamera = true
        case .importFiles: showsImporter = true
        case .importFromAnotherApp: actions.importFromAnotherApp(actions.directory)
        case .folder: actions.newFolder(actions.directory)
        }
    }
}
