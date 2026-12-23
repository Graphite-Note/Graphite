/**
 * File: NewNotebookSheet.swift
 * ----------------------------
 * Layer: UI
 * Description: Creating a notebook after Goodnotes' New Notebook sheet: the first page large, its settings beside it, every paper below.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// Creating a notebook, after Goodnotes' New Notebook sheet: the first page large, the
/// name, size and paper color beside it, and every paper below as a picture to choose.
struct NewNotebookSheet<PlacementContent: View>: View {
    /// Where the new notebook goes, as the sheet describes it.
    let folderDescription: String
    let initialOptions: NewNotebookOptions
    /// Choices about where the notebook lives, shown above the paper when creating from a note.
    @ViewBuilder let placementContent: () -> PlacementContent
    let create: (String, NewNotebookOptions) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(TemplateLibraryModel.self) private var templateLibrary: TemplateLibraryModel?
    @State private var name = ""
    @State private var options: NewNotebookOptions
    @State private var pictures = NotebookPaperPictures()

    init(folderDescription: String, initialOptions: NewNotebookOptions, @ViewBuilder placementContent: @escaping () -> PlacementContent,
         create: @escaping (String, NewNotebookOptions) -> Void) {
        self.folderDescription = folderDescription
        self.initialOptions = initialOptions
        self.placementContent = placementContent
        self.create = create
        _options = State(initialValue: initialOptions)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    summary
                    placementContent()
                    NotebookPaperGalleryView(options: $options, pictures: pictures)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .navigationTitle("New Notebook")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create", systemImage: "checkmark", action: createIfValid)
                        .disabled(nameProblem != nil || options.problem != nil)
                }
            }
        }
        #if os(macOS)
        .sheetMinimumSize(width: 620, height: 560)
        #else
        // As large as Goodnotes' sheet, so the page sits beside its settings above the papers.
        .presentationSizing(.page)
        #endif
        .modifier(PaperPicturesLifecycle(options: options, pictures: pictures, templateLibrary: templateLibrary,
                                         cover: CoverPicture(title: chosenName, pageSize: pageSize)))
    }

    /// The chosen paper template's first page, once drawn.
    private var templatePreview: MyPaperTemplatePreview? {
        options.paperTemplatePath.flatMap { path in templateLibrary?.previews[path] }
    }

    /// The size of the notebook's pages: the chosen template's, or the chosen size.
    private var pageSize: CGSize {
        options.paperTemplatePath == nil ? options.pageSize.pointSize : (templatePreview?.pageSize ?? CGSize(width: 595, height: 842))
    }

    private var paperTitle: String {
        options.paperTemplatePath?.stem ?? options.paperChoice.title
    }

    /// The first page as it will be made: the cover when there is one, else the chosen template's page or the chosen paper.
    /// A cover of the Templates folder is shown as its picture, which fills the page as the cover will.
    private var firstPage: NotebookFirstPagePreview {
        switch options.cover {
        case .color?:
            return NotebookFirstPagePreview(picture: pictures.coverPicture, pageSize: pageSize, title: "Cover, then \(paperTitle)")
        case .template(let coverPath)?:
            return NotebookFirstPagePreview(picture: templateLibrary?.previews[coverPath]?.image, pageSize: pageSize,
                                            title: "\(coverPath.stem), then \(paperTitle)")
        case nil:
            let picture = options.paperTemplatePath == nil ? pictures.chosenPicture : templatePreview?.image
            return NotebookFirstPagePreview(picture: picture, pageSize: pageSize, title: paperTitle)
        }
    }

    /// The chosen first page beside its settings; one above the other on a narrow screen.
    @ViewBuilder private var summary: some View {
        if horizontalSizeClass == .compact {
            VStack(spacing: 20) {
                firstPage
                settings
            }
        } else {
            HStack(alignment: .top, spacing: 28) {
                firstPage
                    .frame(width: 240)
                settings
            }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 6) {
            NotebookSettingsCard {
                TextField(CreationKind.notebook.untitledName, text: $name)
                    .submitLabel(.done)
                    .onSubmit(createIfValid)
                    .focusedWithHardwareKeyboard()
                    .accessibilityLabel("Name")
                    .padding(.vertical, 12)
                Divider()
                if options.paperTemplatePath == nil {
                    NotebookPageSizeMenu(pageSize: $options.pageSize)
                    Divider()
                    NotebookPaperColorMenu(paperColorHex: $options.paperStyle.paperColorHex)
                } else {
                    // A template is a page as it is: its size and colors are its own.
                    LabeledContent("Page size", value: "From the template").padding(.vertical, 12)
                }
                Divider()
                NotebookPageCountControl(pageCount: $options.pageCount)
                    .padding(.vertical, 8)
                Divider()
                NotebookCoverSettings(cover: $options.cover)
            }
            Text(footnote)
                .font(.footnote)
                .foregroundStyle(problemText == nil ? Color.secondary : Color.red)
                .padding(.horizontal, 4)
            if options.paperTemplatePath == nil {
                NotebookCustomSizeFields(pageSize: $options.pageSize)
                NotebookPaperStyleSettings(paperStyle: $options.paperStyle, showsLineSettings: options.paperChoice != .blank)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footnote: String {
        problemText ?? "In “\(folderDescription)”"
    }

    private var problemText: String? {
        if let nameProblem, !name.isEmpty { return nameProblem }
        switch options.problem {
        case .pageSizeOutOfRange: return "Width and height must be from 72 to 2,880 points (1 to 40 inches)."
        case .pageCountOutOfRange: return "A notebook can have 1 to 1,000 pages."
        case nil: return nil
        }
    }

    /// An empty name is allowed: the notebook is then called "Untitled Notebook".
    private var nameProblem: String? {
        FileNameRules.problem(with: chosenName, isNote: false)
    }

    private var chosenName: String { CreationKind.notebook.chosenName(typed: name) }

    private func createIfValid() {
        guard nameProblem == nil, options.problem == nil else { return }
        create(chosenName, options)
        dismiss()
    }
}

extension NewNotebookSheet where PlacementContent == EmptyView {
    init(folderDescription: String, initialOptions: NewNotebookOptions, create: @escaping (String, NewNotebookOptions) -> Void) {
        self.init(folderDescription: folderDescription, initialOptions: initialOptions, placementContent: { EmptyView() }, create: create)
    }
}

/// Draws the sheet's pictures while it is open: the papers' (drawn again when the options change)
/// and the chosen template's, and gives them back when it closes.
private struct PaperPicturesLifecycle: ViewModifier {
    let options: NewNotebookOptions
    let pictures: NotebookPaperPictures
    let templateLibrary: TemplateLibraryModel?
    let cover: CoverPicture

    func body(content: Content) -> some View {
        content
            .onAppear {
                pictures.draw(for: options)
                templateLibrary?.sheetOpened()
            }
            .onChange(of: options) { _, changedOptions in pictures.draw(for: changedOptions) }
            .onChange(of: options.paperTemplatePath, initial: true) { _, path in requestPreview(of: path, kind: .paper) }
            .onChange(of: coverTemplatePath, initial: true) { _, path in requestPreview(of: path, kind: .cover) }
            .onChange(of: cover, initial: true) { pictures.drawCover(titled: cover.title, color: coverColor, pageSize: cover.pageSize) }
            .onChange(of: options.cover) { pictures.drawCover(titled: cover.title, color: coverColor, pageSize: cover.pageSize) }
            .onDisappear {
                pictures.stop()
                templateLibrary?.sheetClosed()
            }
    }

    private var coverColor: NotebookCoverColor? {
        if case .color(let color)? = options.cover { return color }
        return nil
    }

    private var coverTemplatePath: VaultPath? {
        if case .template(let path)? = options.cover { return path }
        return nil
    }

    private func requestPreview(of path: VaultPath?, kind: TemplateKind) {
        guard let path else { return }
        templateLibrary?.requestPreview(of: TemplateLibraryEntry(path: path, kind: kind, group: ""))
    }
}

/// What the cover's picture depends on besides its color.
private struct CoverPicture: Equatable {
    let title: String
    let pageSize: CGSize
}

/// Rows on one rounded background, as the sheet's settings and Goodnotes' are grouped.
struct NotebookSettingsCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(.horizontal, 16)
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
