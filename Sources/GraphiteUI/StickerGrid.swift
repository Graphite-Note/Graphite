/**
 * File: StickerGrid.swift
 * -----------------------
 * Layer: UI
 * Description: The stickers of the vault as a grid of small pictures with their names, the last used first, with a
 *              search field once there are many, and a sentence on how to make one while there are none.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// The vault's stickers to choose one from. Their pictures are decoded off the main thread at the size shown, and kept
/// in the reading view's bounded cache (`VaultPictureThumbnail`).
struct StickerGrid: View {
    let stickers: StickerCollection
    let choose: (VaultPath) -> Void
    @State private var listing = Listing.reading
    @State private var searchText = ""
    /// The sticker the Mac's arrow keys reached.
    @State private var highlighted: VaultPath?
    @FocusState private var hasKeyboard: Bool

    /// What is known of the stickers folder.
    enum Listing: Equatable {
        case reading
        case listed([VaultPath])
        case unreadable(message: String)
    }

    /// From this many stickers on the grid has a search field.
    static let searchedStickerCount = 24
    private static let pictureSide: CGFloat = 72
    private static let tileInset: CGFloat = 6
    private static let spacing: CGFloat = 12
    private static let columnWidth = pictureSide + 2 * tileInset

    /// The stickers whose name has `searchText` in it, whatever its capitals and accents; all of them for a blank text.
    static func matching(_ stickers: [VaultPath], searchText: String, locale: Locale = .current) -> [VaultPath] {
        let searchedName = searchText.trimmingCharacters(in: .whitespaces)
        guard !searchedName.isEmpty else { return stickers }
        return stickers.filter { sticker in sticker.stem.containsSearchText(searchedName, locale: locale) }
    }

    /// What the folder holds now, or why it could not be read; nil when the reading was cancelled.
    static func listing(of stickers: StickerCollection) async -> Listing? {
        do { return .listed(try await stickers.stickers()) } catch {
            var message: String?
            message.report(error)
            return message.map(Listing.unreadable)
        }
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task { if let listing = await Self.listing(of: stickers) { self.listing = listing } }
    }

    @ViewBuilder private var content: some View {
        switch listing {
        case .reading: ProgressView().appearsAfterDelay()
        case .unreadable(let message):
            ContentUnavailableView("Cannot Read Stickers", systemImage: "exclamationmark.triangle", description: Text(message))
        case .listed(let listedStickers) where listedStickers.isEmpty:
            ContentUnavailableView("No Stickers", systemImage: Self.symbolName, description: Text(howToMakeOne))
        case .listed(let listedStickers): grid(of: listedStickers)
        }
    }

    static let symbolName = "face.smiling"

    private var howToMakeOne: String {
        #if canImport(UIKit)
        "Select handwriting with the lasso, or a picture on a page, and choose Save as Sticker…, or put pictures in \(stickers.folderName)."
        #else
        "Right-click a picture on a page with the Images tool and choose Save as Sticker…, or put pictures in \(stickers.folderName)."
        #endif
    }

    private func grid(of listedStickers: [VaultPath]) -> some View {
        let shownStickers = Self.matching(listedStickers, searchText: searchText)
        return ScrollViewReader { scrolling in
            ScrollView {
                if listedStickers.count >= Self.searchedStickerCount { searchField(over: shownStickers) }
                if shownStickers.isEmpty { ContentUnavailableView.search(text: searchText) }
                tiles(for: shownStickers).padding(Self.spacing)
            }
            .onChange(of: highlighted) { _, sticker in if let sticker { scrolling.scrollTo(sticker.id) } }
        }
    }

    private func searchField(over shownStickers: [VaultPath]) -> some View {
        TextField("Find a Sticker", text: $searchText)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .padding([.horizontal, .top], Self.spacing)
            #if os(macOS)
            // Down goes on to the stickers found, and Return places the highlighted one.
            .onFieldKeyPress(.downArrow) {
                hasKeyboard = true
                return .handled
            }
            .onSubmit { if let sticker = StickerHighlight.current(highlighted, among: shownStickers) { choose(sticker) } }
            #endif
    }

    private func tiles(for shownStickers: [VaultPath]) -> some View {
        #if os(macOS)
        let keyboardSticker = StickerHighlight.current(highlighted, among: shownStickers)
        #else
        let keyboardSticker: VaultPath? = nil
        #endif
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.columnWidth), spacing: Self.spacing)], spacing: Self.spacing) {
            ForEach(shownStickers) { sticker in tile(for: sticker, isHighlighted: sticker == keyboardSticker) }
        }
        #if os(macOS)
        .modifier(StickerGridKeyboard(shownStickers: shownStickers, highlighted: $highlighted, isFocused: $hasKeyboard, columnWidth: Self.columnWidth,
                                      columnSpacing: Self.spacing, choose: choose))
        #endif
    }

    /// A sticker on white in light and dark, as on the page it goes on: black ink is not seen on a dark sheet.
    private func tile(for sticker: VaultPath, isHighlighted: Bool) -> some View {
        Button { choose(sticker) } label: {
            VStack(spacing: 4) {
                VaultPictureThumbnail(location: stickers.location(of: sticker), size: CGSize(width: Self.pictureSide, height: Self.pictureSide),
                                      contentMode: .fit, downloadsFromTheCloud: true)
                    .padding(Self.tileInset)
                    .background(.white, in: RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous)
                            .strokeBorder(isHighlighted ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isHighlighted ? 2 : 0.5)
                    }
                Text(sticker.stem).font(.caption).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The label alone: an accessibility element made in the button's place would have no press of its own.
        .accessibilityLabel(sticker.stem)
        .help(sticker.stem)
    }
}

/// Sticker…, an item of an Add Image menu; nothing while no vault is open.
struct StickerMenuButton: View {
    let action: () -> Void
    @Environment(\.stickers) private var stickers

    var body: some View {
        if stickers != nil { Button("Sticker…", systemImage: StickerGrid.symbolName, action: action) }
    }
}

#if canImport(UIKit)
/// The stickers in a sheet, as the photo picker opens from the same menu, at half height first where the screen is
/// narrow. The file of the one chosen is handed over once the sheet closes.
struct StickerPicking: ViewModifier {
    @Binding var isPresented: Bool
    let place: (URL) -> Void
    @Environment(\.stickers) private var stickers

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            if let stickers {
                NavigationStack {
                    StickerGrid(stickers: stickers) { sticker in
                        isPresented = false
                        if let location = stickers.take(sticker) { place(location) }
                    }
                    .navigationTitle("Stickers")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { isPresented = false } } }
                }
                .presentationDetents([.medium, .large])
            }
        }
    }
}
#endif
