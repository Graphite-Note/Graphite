/**
 * File: PDFChangeTemplateSheet.swift
 * ----------------------------------
 * Layer: UI
 * Description: Change Template for written pages, as Goodnotes has it: another paper (built in or of the Templates
 *              folder), size and orientation for the chosen pages or every page, the writing kept where it is.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The pages Change Template was asked for, from a page's menu or the pages sidebar.
struct PDFChangeTemplateRequest: Identifiable {
    let id = UUID()
    let pageIndices: [Int]
}

/// What Change Template does: which pages, on which paper, in which size (nil keeps each page's size).
struct PDFTemplateChange: Sendable {
    let pageIndices: [Int]
    let paper: PDFPaperChoice
    let pageSize: CGSize?
}

/// Pages Change Template made larger than asked to hold their writing, as page numbers.
struct PDFGrownPagesReport: Identifiable {
    let id = UUID()
    let pageNumbers: [Int]

    var title: String { pageNumbers.count == 1 ? "A Page Was Made Larger" : "Pages Were Made Larger" }

    /// Names the pages: "Page 3 is larger than the size chosen, …" or "Pages 2, 5 and 9 are …".
    var message: String {
        let numbers = ListFormatter.localizedString(byJoining: pageNumbers.map(String.init))
        if pageNumbers.count == 1 { return "Page \(numbers) is larger than the size chosen, so that nothing written on it is cut." }
        return "Pages \(numbers) are larger than the size chosen, so that nothing written on them is cut."
    }
}

extension PDFPageCommands {
    /// Opens Change Template for the pages at `pageIndices`.
    func requestTemplateChange(of pageIndices: [Int]) {
        changeTemplateRequest = PDFChangeTemplateRequest(pageIndices: pageIndices)
    }

    /// Puts the change's pages on its paper and size as one undo step; pages made larger to hold their writing are
    /// reported. Ink, markup, links and text boxes stay where they are from each page's top-left corner.
    func changeTemplate(_ change: PDFTemplateChange) {
        changingPageStructure { [weak self, session] in
            Task {
                do {
                    let paperSource: PDFPaperSource = switch change.paper {
                    case .builtIn(let paper): .builtIn(paper)
                    case .template(let location):
                        .pageData(try await Task.detached(priority: .userInitiated) { try TemplateLibraryPage.pageData(ofTemplateAt: location) }.value)
                    }
                    let grownIndices = try await session.changePaper(ofPages: change.pageIndices, actionName: "Change Template") { pageData in
                        try PDFPaperChange.pageData(changingPaperOf: pageData, to: change.pageSize) { paperSize in try paperSource.pageData(sized: paperSize) }
                    }
                    if !grownIndices.isEmpty { self?.grownPagesReport = PDFGrownPagesReport(pageNumbers: grownIndices.map { pageIndex in pageIndex + 1 }) }
                } catch {
                    session.errorMessage.report(error)
                }
            }
        }
    }
}

/// The paper a page is put on: drawn for the page's size, or a template's page that fills it.
private enum PDFPaperSource: Sendable {
    case builtIn(PaperSpecification)
    case pageData(Data)

    func pageData(sized pageSize: CGSize) throws -> Data {
        switch self {
        case .builtIn(let paper): try PDFTemplateGenerator.pageData(paper: paper, matching: pageSize)
        case .pageData(let data): data
        }
    }
}

/// Change Template: the papers of the New Notebook sheet with the Templates folder's paper, Keep Page Size or a size and
/// orientation, and whether the chosen pages or every page change.
struct PDFChangeTemplateSheet: View {
    let commands: PDFPageCommands
    let request: PDFChangeTemplateRequest
    @Environment(\.dismiss) private var dismiss
    @Environment(TemplateLibraryModel.self) private var templateLibrary: TemplateLibraryModel?
    @State private var options: NewNotebookOptions
    @State private var keepsPageSize = true
    @State private var changesEveryPage = false
    @State private var pictures = NotebookPaperPictures()

    init(commands: PDFPageCommands, request: PDFChangeTemplateRequest) {
        self.commands = commands
        self.request = request
        var initialOptions = NotebookCreationDefaults(defaults: .standard).initialOptions()
        // The paper's pictures are drawn in the shape of the page changed.
        if let page = commands.session.document.page(at: request.pageIndices.first ?? 0) {
            initialOptions.pageSize = Self.sizeChoice(matching: PDFPaperChange.shownSize(of: page))
        }
        _options = State(initialValue: initialOptions)
    }

    /// The named size and orientation a page has, within a point; else its own width and height.
    static func sizeChoice(matching size: CGSize) -> NotebookPageSizeChoice {
        for namedSize in NotebookPageSize.allCases {
            for orientation in PageOrientation.allCases {
                let namedPointSize = namedSize.pointSize(in: orientation)
                if abs(namedPointSize.width - size.width) <= 1, abs(namedPointSize.height - size.height) <= 1 {
                    return .named(namedSize, orientation)
                }
            }
        }
        return .custom(widthPoints: size.width, heightPoints: size.height)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    settings
                    NotebookPaperGalleryView(options: $options, pictures: pictures, showsCovers: false)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .navigationTitle("Change Template")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Change", systemImage: "checkmark", action: changeIfValid).disabled(sizeProblem != nil)
                }
            }
        }
        #if os(macOS)
        .sheetMinimumSize(width: 620, height: 560)
        #else
        .presentationSizing(.page)
        #endif
        .onAppear {
            pictures.draw(for: options)
            templateLibrary?.sheetOpened()
        }
        .onChange(of: options) { _, changedOptions in pictures.draw(for: changedOptions) }
        .onDisappear {
            pictures.stop()
            templateLibrary?.sheetClosed()
        }
    }

    private var pageCount: Int { commands.session.pageCount }

    private var chosenPagesTitle: String {
        request.pageIndices.count == 1 ? "Page \((request.pageIndices.first ?? 0) + 1)" : "\(request.pageIndices.count) Selected Pages"
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 6) {
            NotebookSettingsCard {
                // A PDF of one page has nothing to choose.
                if pageCount > 1 {
                    Picker("Change", selection: $changesEveryPage) {
                        Text(chosenPagesTitle).tag(false)
                        Text("All \(pageCount) Pages").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .padding(.vertical, 12)
                    Divider()
                }
                Toggle("Keep Page Size", isOn: $keepsPageSize).padding(.vertical, 12)
                if !keepsPageSize {
                    Divider()
                    NotebookPageSizeMenu(pageSize: $options.pageSize)
                }
                if options.paperTemplatePath == nil {
                    Divider()
                    NotebookPaperColorMenu(paperColorHex: $options.paperStyle.paperColorHex)
                }
            }
            Text(sizeProblem ?? footnote)
                .font(.footnote)
                .foregroundStyle(sizeProblem == nil ? Color.secondary : Color.red)
                .padding(.horizontal, 4)
            if !keepsPageSize { NotebookCustomSizeFields(pageSize: $options.pageSize) }
            if options.paperTemplatePath == nil {
                NotebookPaperStyleSettings(paperStyle: $options.paperStyle, showsLineSettings: options.paperChoice != .blank)
            }
        }
    }

    private var footnote: String {
        "Ink, highlights, links and text boxes stay where they are from the page's top-left corner. "
            + "A page smaller than its writing grows to hold it; a page turned with Rotate keeps its size."
    }

    private var sizeProblem: String? {
        guard !keepsPageSize, options.problem == .pageSizeOutOfRange else { return nil }
        return "Width and height must be from 72 to 2,880 points (1 to 40 inches)."
    }

    private func changeIfValid() {
        guard sizeProblem == nil else { return }
        let paper: PDFPaperChoice
        if let path = options.paperTemplatePath {
            guard let location = templateLibrary?.location(of: path) else { return }
            paper = .template(location)
        } else {
            paper = .builtIn(options.paper)
        }
        let pageIndices = changesEveryPage ? Array(0..<pageCount) : request.pageIndices
        commands.changeTemplate(PDFTemplateChange(pageIndices: pageIndices, paper: paper, pageSize: keepsPageSize ? nil : options.pageSize.pointSize))
        dismiss()
    }
}
