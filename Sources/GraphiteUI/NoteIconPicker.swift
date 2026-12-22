/**
 * File: NoteIconPicker.swift
 * --------------------------
 * Layer: UI
 * Description: The note's Icon… sheet: the symbols that have a Lucide twin for Obsidian, in named groups with a
 *              search field, the system's emoji picker (its search and recent emoji, Genmoji, stickers and Memoji),
 *              on the phone a picture from Photos, Files or the vault, and Remove Icon, laid out as the folder
 *              popover is.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// What the Icon… sheet starts from: the note's icon when the sheet opened, and the note, where a map asks for another
/// note's icon than the open one.
struct NoteIconPickerRequest: Identifiable {
    let id = UUID()
    let currentIcon: NoteIcon?
    var notePath: VaultPath? = nil
}

/// Shows the Icon… sheet for a request, and writes the icon chosen into the note, reporting a note whose frontmatter
/// cannot be rewritten.
struct NoteIconPickerPresentation: ViewModifier {
    @Binding var request: NoteIconPickerRequest?
    let setIcon: (NoteIcon?) throws -> Void
    /// Opens the picker of a picture icon's source, once the sheet has gone; nil offers no picture.
    var choosePicture: ((NoteCoverSource) -> Void)? = nil
    /// Saves a Genmoji, sticker or Memoji chosen in the emoji keyboard as the note's picture icon; nil offers plain
    /// emoji only.
    var saveSticker: ((StickerPicture, NoteIconPickerRequest) -> Void)? = nil
    let report: (any Error) -> Void
    @State private var pictureSource: NoteCoverSource?

    func body(content: Content) -> some View {
        content.sheet(item: $request, onDismiss: openPicturePicker) { shownRequest in
            NoteIconPicker(currentIcon: shownRequest.currentIcon, choosePicture: choosePicture.map { _ in { source in pictureSource = source } },
                           chooseSticker: saveSticker.map { save in { sticker in save(sticker, shownRequest) } }) { icon in
                do { try setIcon(icon) } catch { report(error) }
            }
        }
    }

    private func openPicturePicker() {
        guard let pictureSource else { return }
        self.pictureSource = nil
        choosePicture?(pictureSource)
    }
}

/// A search field, the paired symbols (`NoteIconSymbols`) in their named groups, then Remove Icon and Emoji across the
/// bottom. Choosing writes the icon and closes the sheet; on the Mac, where a sheet is not swiped away, Cancel and Escape
/// close it.
struct NoteIconPicker: View {
    let currentIcon: NoteIcon?
    /// Where a picture icon comes from: the sheet closes, then that picker opens. Nil offers no picture.
    var choosePicture: ((NoteCoverSource) -> Void)? = nil
    /// Takes a Genmoji, sticker or Memoji inserted from the emoji keyboard; the sheet closes. Nil offers plain emoji only.
    var chooseSticker: ((StickerPicture) -> Void)? = nil
    let choose: (NoteIcon?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    private static let symbolCellPoints: CGFloat = 40
    static let width: CGFloat = 340

    var body: some View {
        VStack(spacing: 12) {
            Text("Icon").font(.headline)
            searchField
            ScrollView {
                symbolGrid
            }
            .frame(maxHeight: 300)
            Divider()
            HStack(spacing: 8) {
                Button { pick(nil) } label: {
                    Text("Remove Icon").foregroundStyle(currentIcon == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary)).bottomButtonLabel()
                }
                .disabled(currentIcon == nil)
                EmojiInputButton(currentEmoji: currentEmoji,
                                 chooseSticker: chooseSticker.map { take in { sticker in take(sticker); dismiss() } }) { emoji in pick(.emoji(emoji)) }
                if let choosePicture {
                    Menu {
                        ForEach(NoteCoverSource.allCases) { source in
                            Button(source.title, systemImage: source.systemImage) { choosePicture(source); dismiss() }
                        }
                    } label: {
                        Text("Picture").bottomButtonLabel()
                    }
                }
            }
            .buttonStyle(.plain)
            #if os(macOS)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            #endif
        }
        .padding(16)
        .frame(width: Self.width)
        .presentationDetents([.medium, .large])
    }

    private var searchField: some View {
        SheetSearchField(prompt: "Search Icons", text: $searchText)
    }

    /// Every group under its title, or the symbols whose names match the search in one grid.
    @ViewBuilder private var symbolGrid: some View {
        let columns = [GridItem(.adaptive(minimum: Self.symbolCellPoints), spacing: 4)]
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if query.isEmpty {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 4) {
                ForEach(NoteIconSymbols.categories, id: \.title) { category in
                    Section {
                        ForEach(category.pairings, id: \.systemName) { pairing in symbolButton(pairing) }
                    } header: {
                        Text(category.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                            .padding(.bottom, 2)
                    }
                }
            }
        } else {
            let matches = Self.pairings(matching: query)
            if matches.isEmpty {
                Text("No icon is named “\(query)”.").font(.callout).foregroundStyle(.secondary).padding(.vertical, 24)
            } else {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(matches, id: \.systemName) { pairing in symbolButton(pairing) }
                }
            }
        }
    }

    /// The pairings whose Lucide name in words, SF Symbol name or group title contains `query`, ignoring case and
    /// accents: "pin" finds Map Pin and Pin, "food" the Food and Drink group.
    static func pairings(matching query: String) -> [NoteIconSymbols.Pairing] {
        NoteIconSymbols.categories.flatMap { category in
            let categoryMatches = category.title.localizedStandardContains(query)
            return category.pairings.filter { pairing in
                categoryMatches || spokenName(ofLucideName: pairing.lucideName).localizedStandardContains(query)
                    || pairing.systemName.localizedStandardContains(query)
            }
        }
    }

    private var currentEmoji: String? {
        guard case .emoji(let emoji) = currentIcon else { return nil }
        return emoji
    }

    private func symbolButton(_ pairing: NoteIconSymbols.Pairing) -> some View {
        let systemName = pairing.systemName
        let isChosen = currentIcon == .symbol(systemName: systemName)
        return Button { pick(.symbol(systemName: systemName)) } label: {
            Image(systemName: systemName)
                .font(.system(size: 18))
                .frame(width: Self.symbolCellPoints, height: Self.symbolCellPoints)
                .background(isChosen ? AnyShapeStyle(.tint.opacity(0.2)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Self.spokenName(ofLucideName: pairing.lucideName))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    /// A Lucide name in words, as VoiceOver reads it: `GraduationCap` as "Graduation Cap".
    static func spokenName(ofLucideName lucideName: String) -> String {
        var words = ""
        for character in lucideName {
            if character.isUppercase, !words.isEmpty { words.append(" ") }
            words.append(character)
        }
        return words
    }

    private func pick(_ icon: NoteIcon?) {
        choose(icon)
        dismiss()
    }
}
