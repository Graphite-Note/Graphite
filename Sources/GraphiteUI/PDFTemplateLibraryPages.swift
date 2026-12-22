/**
 * File: PDFTemplateLibraryPages.swift
 * -----------------------------------
 * Layer: UI
 * Description: The Templates folder in a PDF's page menus: its paper in Add Page and Insert Page, in its groups, a
 *              page saved to the folder as paper or as a cover, and the sheets Change Template and saving open.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The paper Change Template puts under pages: a built-in paper, or a paper of the Templates folder.
enum PDFPaperChoice: Sendable {
    case builtIn(PaperSpecification)
    case template(URL)
}

/// A page of a PDF on its way to the Templates folder, while its name and group are chosen.
struct PDFTemplateDraftRequest: Identifiable {
    let draft: MyTemplateDraft
    let kind: TemplateKind
    var id: UUID { draft.id }
}

extension PDFPageCommands {
    /// Inserts the page of a paper of the Templates folder before `insertionIndex`, in the template's own size, as one undo
    /// step. The page is made off the main actor.
    func insertTemplatePage(at location: URL, at insertionIndex: Int) {
        changingPageStructure { [session] in
            Task {
                do {
                    let pageData = try await Task.detached(priority: .userInitiated) { try TemplateLibraryPage.pageData(ofTemplateAt: location) }.value
                    let clampedIndex = min(max(0, insertionIndex), session.pageCount)
                    try session.insertPages(pageData, at: clampedIndex, actionName: "Insert Page")
                    session.go(to: clampedIndex)
                } catch {
                    session.errorMessage.report(error)
                }
            }
        }
    }

    /// Starts saving page `pageIndex` as a cover or paper: the page as saving writes it, its ink and markup drawn into it,
    /// is offered under the name "<PDF> page N" for its group to be chosen.
    func requestSavingAsTemplate(page pageIndex: Int, as kind: TemplateKind) {
        let sourceName = Self.exportFilename(stem: session.location.deletingPathExtension().lastPathComponent, pageIndices: [pageIndex])
        Task {
            do {
                let pageData = try await session.export(pages: [pageIndex])
                let flattenedData = try await Task.detached(priority: .userInitiated) {
                    try MyPaperTemplateBuilder.flattenedTemplateData(fromPDF: pageData, pageIndex: 0)
                }.value
                templateDraftRequest = PDFTemplateDraftRequest(draft: try await MyTemplateDraft.make(from: flattenedData, sourceName: sourceName), kind: kind)
            } catch {
                session.errorMessage.report(error)
            }
        }
    }
}

/// The paper of the Templates folder at the end of an Add Page or Insert Page menu: the top group's
/// templates, then a submenu per group. Nothing when the folder holds no paper.
struct PDFLibraryPaperMenuItems: View {
    /// Called with where the chosen paper's file is.
    let choose: (URL) -> Void
    @Environment(TemplateLibraryModel.self) private var templateLibrary: TemplateLibraryModel?

    var body: some View {
        if let templateLibrary, !templateLibrary.groups(of: .paper).isEmpty {
            Section("From Templates") {
                ForEach(templateLibrary.groups(of: .paper)) { group in
                    if let title = group.title {
                        Menu(title, systemImage: "folder") { buttons(for: group, in: templateLibrary) }
                    } else {
                        buttons(for: group, in: templateLibrary)
                    }
                }
            }
        }
    }

    private func buttons(for group: TemplateGroup, in templateLibrary: TemplateLibraryModel) -> some View {
        ForEach(group.templates) { template in
            Button(template.name, systemImage: template.isPicture ? "photo" : "doc.richtext") {
                guard let location = templateLibrary.location(of: template.path) else { return }
                choose(location)
            }
        }
    }
}

extension PDFLibraryPaperMenuItems {
    /// The paper of the Templates folder in an Add Page or Insert Page menu: a choice inserts a page at `insertionIndex`.
    init(commands: PDFPageCommands, insertionIndex: Int) {
        self.init { location in commands.insertTemplatePage(at: location, at: insertionIndex) }
    }
}

/// Save as Paper… and Save as Cover… in a page's menu.
struct PDFSavePageAsTemplateMenu: View {
    let commands: PDFPageCommands
    let pageIndex: Int
    @Environment(TemplateLibraryModel.self) private var templateLibrary: TemplateLibraryModel?

    var body: some View {
        if templateLibrary != nil {
            Menu("Save Page as Template", systemImage: "square.and.arrow.down.on.square") {
                Button("Paper…", systemImage: TemplateKind.paper.systemImage) { commands.requestSavingAsTemplate(page: pageIndex, as: .paper) }
                Button("Cover…", systemImage: TemplateKind.cover.systemImage) { commands.requestSavingAsTemplate(page: pageIndex, as: .cover) }
            }
        }
    }
}

/// Shows the sheet that names a page saved as a template and chooses its group, Change Template, and which pages it
/// made larger to hold their writing.
struct PDFTemplateDraftPresentation: ViewModifier {
    @Bindable var commands: PDFPageCommands
    /// Off for the pane while its Pages sheet, which has these too, covers it.
    var isPresenting = true
    @Environment(TemplateLibraryModel.self) private var templateLibrary: TemplateLibraryModel?

    func body(content: Content) -> some View {
        content
            .sheet(item: $commands.templateDraftRequest.presented(if: isPresenting, otherwise: nil)) { request in
                if let templateLibrary { MyTemplateDraftSheet(draft: request.draft, kind: request.kind, model: templateLibrary) }
            }
            .sheet(item: $commands.changeTemplateRequest.presented(if: isPresenting, otherwise: nil)) { request in
                PDFChangeTemplateSheet(commands: commands, request: request)
            }
            .alert(commands.grownPagesReport?.title ?? "", isPresented: Binding(get: { isPresenting && commands.grownPagesReport != nil }, set: { isShown in
                if !isShown, isPresenting { commands.grownPagesReport = nil }
            })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(commands.grownPagesReport?.message ?? "")
            }
    }
}
