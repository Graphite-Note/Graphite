/**
 * File: NotebookPaperGalleryView.swift
 * ------------------------------------
 * Layer: UI
 * Description: The New Notebook sheet's covers and papers as pictures: the covers of the Templates folder, the built-in
 *              papers in sections, and the paper of the Templates folder in its groups.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 11/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// Every cover of the Templates folder and every paper as a picture, in sections, as Goodnotes' "Paper Templates" shows
/// them. A tap chooses the paper; the dots under a picture choose its paper color.
struct NotebookPaperGalleryView: View {
    @Binding var options: NewNotebookOptions
    let pictures: NotebookPaperPictures
    /// Change Template shows only paper.
    var showsCovers = true
    @Environment(\.displayScale) private var displayScale
    @Environment(TemplateLibraryModel.self) private var templateLibrary: TemplateLibraryModel?

    private static let pictureWidthPoints: CGFloat = 112
    private let columns = [GridItem(.adaptive(minimum: pictureWidthPoints, maximum: 160), spacing: 20, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if showsCovers, let templateLibrary {
                Text("Covers")
                    .font(.title2.weight(.semibold))
                NotebookTemplateLibrarySection(kind: .cover, model: templateLibrary, chosenPath: chosenCoverPath) { template in
                    options.cover = .template(template.path)
                } chosenTemplateLeft: {
                    options.cover = nil
                }
            }
            Text("Paper Templates")
                .font(.title2.weight(.semibold))
            ForEach(NotebookPaperSection.allCases) { section in
                VStack(alignment: .leading, spacing: 12) {
                    Text(section.title)
                        .font(.headline)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                        ForEach(section.choices) { choice in tile(for: choice) }
                    }
                }
            }
            if let templateLibrary {
                NotebookTemplateLibrarySection(kind: .paper, model: templateLibrary, chosenPath: options.paperTemplatePath) { template in
                    options.choose(paperTemplate: template.path)
                } chosenTemplateLeft: {
                    options.choose(options.paperChoice)
                }
            }
        }
    }

    private var chosenCoverPath: VaultPath? {
        if case .template(let path)? = options.cover { return path }
        return nil
    }

    /// Whether a built-in paper is the chosen one: not while a paper of the Templates folder is.
    private func isChosen(_ choice: NotebookPaperChoice) -> Bool {
        options.paperTemplatePath == nil && options.paperChoice == choice
    }

    private func tile(for choice: NotebookPaperChoice) -> some View {
        let isChosen = isChosen(choice)
        return VStack(spacing: 8) {
            Button {
                options.choose(choice)
            } label: {
                NotebookPaperPicture(picture: pictures.galleryPictures[choice], pageSize: options.pageSize.pointSize, displayScale: displayScale)
                    .frame(height: Self.pictureWidthPoints * 1.15)
                    .overlay(alignment: .bottom) {
                        if isChosen {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.accentColor)
                                .padding(.bottom, 8)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(choice.title)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
            Text(choice.title)
                .font(.subheadline)
                .lineLimit(1)
            colorDots(for: choice)
        }
    }

    /// The paper colors, the chosen one ringed; choosing one also chooses this paper.
    private func colorDots(for choice: NotebookPaperChoice) -> some View {
        let chosenColor = DrawingBackground.notebookPaperColor(hex: options.paperStyle.paperColorHex)
        return HStack(spacing: 6) {
            ForEach(DrawingBackground.notebookPaperColors) { paperColor in
                Button {
                    options.choose(choice)
                    options.paperStyle.paperColorHex = DrawingBackground.storedNotebookPaperHex(of: paperColor)
                } label: {
                    NotebookPaperColorSwatch(paperColor: paperColor)
                        .padding(2)
                        .overlay {
                            if isChosen(choice), paperColor == chosenColor {
                                Circle().strokeBorder(Color.accentColor, lineWidth: 1.5)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(choice.title), \(paperColor.title)")
            }
        }
    }
}
