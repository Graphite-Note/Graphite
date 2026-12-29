/**
 * File: PropertyPicturePicker.swift
 * ---------------------------------
 * Layer: UI
 * Description: Chooses the pictures of a note's property: from the photo library, Files or the clipboard, among the
 *              pictures of the note, or among all of the vault's. A sheet on the iPhone, a popover on the iPad and the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import SwiftUI
import UniformTypeIdentifiers
import GraphiteCore

struct PropertyPicturePicker: View {
    let pick: PropertyPicturePick
    let pictures: PropertyPictureAccess
    @State private var list = PropertyPictureList()
    @State private var query = ""
    /// The pictures chosen so far for a list, in the order chosen.
    @State private var chosen: [VaultPath] = []
    @State private var gridWidth: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let spacing: CGFloat = 8
    private static let margin: CGFloat = 16

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }
    private var columnCount: Int { PropertyPictureGrid.columnCount(width: gridWidth, dynamicTypeSize: dynamicTypeSize) }

    var body: some View {
        VStack(spacing: 0) {
            header
            // The keyboard stays down until the field is tapped: the pictures are what the picker is opened for.
            SheetSearchField(prompt: "Find a picture in the vault", text: $query, takesKeyboardAtOnce: SettingsDevice.current == .mac)
                .padding(.horizontal, Self.margin).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if trimmedQuery.isEmpty { PropertyPictureSources(pick: pick, pictures: pictures) }
                    grid
                }
                .padding(.horizontal, Self.margin).padding(.bottom, Self.margin)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .frame(minWidth: 320, idealWidth: 420, minHeight: 360, idealHeight: 540)
        .task { await list.load(pictures, for: pick) }
        .task(id: trimmedQuery) { await list.search(trimmedQuery, in: pictures) }
    }

    private var header: some View {
        HStack {
            Button("Cancel", role: .cancel) { pictures.request.close(.nothingChosen) }.keyboardShortcut(.cancelAction)
            Spacer()
            Text(pick.takesSeveral ? "Choose Pictures" : "Choose Picture").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            if pick.takesSeveral {
                Button(chosen.isEmpty ? "Add" : "Add \(chosen.count)") { finish(with: chosen) }.bold().disabled(chosen.isEmpty)
            } else {
                Button("Cancel") {}.hidden() // As wide as the button on the other side, so the title is in the middle.
            }
        }
        .padding(Self.margin)
    }

    @ViewBuilder private var grid: some View {
        let picturesOfTheNote = list.picturesOfTheNote(matching: trimmedQuery)
        let picturesOfTheVault = trimmedQuery.isEmpty ? list.newestPictures : list.matches
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing, alignment: .top), count: columnCount),
                  alignment: .leading, spacing: Self.spacing) {
            if !picturesOfTheNote.isEmpty {
                Section { cells(picturesOfTheNote, in: .note) } header: { heading("In This Note") }
            }
            if !picturesOfTheVault.isEmpty {
                Section { cells(picturesOfTheVault, in: .vault, readsMore: trimmedQuery.isEmpty) } header: { heading("All Pictures") }
            }
        }
        .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in gridWidth = width }
        if picturesOfTheNote.isEmpty, picturesOfTheVault.isEmpty {
            if trimmedQuery.isEmpty {
                if list.hasLoaded {
                    ContentUnavailableView("No Pictures in This Vault", systemImage: "photo", description: Text("Add one from the photo library or Files."))
                }
            } else if list.searchedQuery == trimmedQuery {
                ContentUnavailableView.search(text: trimmedQuery)
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4).accessibilityAddTraits(.isHeader)
    }

    private func cells(_ paths: [VaultPath], in section: PropertyPicturePlace.Section, readsMore: Bool = false) -> some View {
        ForEach(PropertyPicturePlace.places(of: paths, in: section)) { place in
            let path = place.path
            PropertyPictureCell(path: path, side: PropertyPictureGrid.pictureSide(width: gridWidth, columnCount: columnCount, spacing: Self.spacing),
                                isRow: columnCount == 1, mark: mark(of: path)) { choose(path) }
                .onAppear { if readsMore { Task { await list.showsPicture(at: place.index, of: pictures) } } }
        }
    }

    private func mark(of path: VaultPath) -> PropertyPictureCell.Mark? {
        if let position = chosen.firstIndex(of: path) { return .chosen(position: position + 1) }
        return list.linkedFiles.contains(path) ? .linked : nil
    }

    private func choose(_ path: VaultPath) {
        guard pick.takesSeveral else { return finish(with: [path]) }
        if let position = chosen.firstIndex(of: path) {
            chosen.remove(at: position)
        } else if !list.linkedFiles.contains(path) { // A list has each picture once.
            chosen.append(path)
        }
    }

    private func finish(with paths: [VaultPath]) {
        pictures.request.close(.chosen)
        Task { await pictures.add(paths.map(PropertyAddedFile.vaultFile), pick) }
    }
}

/// A picture's place in the picker. The note's pictures are among the vault's too, and a lazy grid that is given one identity
/// twice draws nothing from the second one on: in a note with pictures, "All Pictures" ended at the first of them.
struct PropertyPicturePlace: Identifiable {
    enum Section { case note, vault }
    struct Identity: Hashable {
        let section: Section
        let path: VaultPath
    }

    let id: Identity
    let index: Int
    var path: VaultPath { id.path }

    static func places(of paths: [VaultPath], in section: Section) -> [PropertyPicturePlace] {
        paths.enumerated().map { index, path in PropertyPicturePlace(id: Identity(section: section, path: path), index: index) }
    }
}

/// How the pictures are laid out: three beside each other on an iPhone held upright and in a popover, more where there is
/// room, and at the accessibility text sizes one under another with the whole name beside it.
enum PropertyPictureGrid {
    private static let usualColumnCount = 3
    private static let widestPicture: CGFloat = 150
    private static let rowPictureSide: CGFloat = 88

    static func columnCount(width: CGFloat, dynamicTypeSize: DynamicTypeSize) -> Int {
        dynamicTypeSize.isAccessibilitySize ? 1 : max(usualColumnCount, Int(width / widestPicture))
    }

    static func pictureSide(width: CGFloat, columnCount: Int, spacing: CGFloat) -> CGFloat {
        guard columnCount > 1 else { return rowPictureSide }
        return max(1, ((width - spacing * CGFloat(columnCount - 1)) / CGFloat(columnCount)).rounded(.down))
    }
}

/// One picture of the picker with its name.
private struct PropertyPictureCell: View {
    enum Mark: Equatable {
        /// Chosen for the list, as the first, the second and so on.
        case chosen(position: Int)
        /// The property links to it already.
        case linked
    }

    let path: VaultPath
    let side: CGFloat
    let isRow: Bool
    let mark: Mark?
    let choose: () -> Void
    @Environment(\.vaultRoot) private var vaultRoot

    var body: some View {
        let layout = isRow ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 4))
        Button(action: choose) {
            layout {
                VaultPictureThumbnail(location: path.pictureLocation(in: vaultRoot), size: CGSize(width: side, height: side), cornerRadius: 8)
                    .overlay(alignment: .bottomTrailing) { markView }
                Text(path.stem).font(isRow ? .body : .caption2).foregroundStyle(isRow ? .primary : .secondary)
                    .lineLimit(isRow ? nil : 1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: isRow ? .leading : .center)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(path.rawValue)
        .accessibilityLabel(path.name)
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(mark == nil ? [] : .isSelected)
    }

    @ViewBuilder private var markView: some View {
        switch mark {
        case .chosen(let position):
            Text("\(position)").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                .frame(minWidth: 24, minHeight: 24).background(.tint, in: Capsule()).overlay(Capsule().strokeBorder(.white, lineWidth: 1.5)).padding(5)
        case .linked:
            Image(systemName: "checkmark.circle.fill").font(.title3).symbolRenderingMode(.palette).foregroundStyle(.white, .gray).padding(5)
        case nil: EmptyView()
        }
    }

    private var accessibilityValue: String {
        let folder = path.parent.rawValue
        return switch mark {
        case .chosen(let position): "Chosen, number \(position)"
        case .linked: "In the property"
        case nil: folder
        }
    }
}

/// The ways to a picture that is not in the vault yet, and to the keyboard.
private struct PropertyPictureSources: View {
    let pick: PropertyPicturePick
    let pictures: PropertyPictureAccess

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            Button("Type Instead", systemImage: "keyboard") { pictures.request.close(.typing) }
                .buttonStyle(.borderless)
                .frame(minHeight: SettingsDevice.current == .mac ? nil : 36)
        }
    }

    @ViewBuilder private var buttons: some View {
        Button("Photo Library", systemImage: "photo.on.rectangle") { pictures.request.close(.source(.photos)) }.lineLimit(1).fixedSize()
        Button("Files", systemImage: "folder") { pictures.request.close(.source(.files)) }.lineLimit(1).fixedSize()
        // The system's own button: it reads the clipboard without asking, and is off while no picture is on it.
        PasteButton(supportedContentTypes: [.image, .fileURL], payloadAction: paste)
            .labelStyle(.titleAndIcon)
            .fixedSize()
    }

    private func paste(_ providers: [NSItemProvider]) {
        pictures.request.close(.chosen)
        Task { await PropertyFileReceiving.receive(providers, into: pick, pictures: pictures) }
    }
}
