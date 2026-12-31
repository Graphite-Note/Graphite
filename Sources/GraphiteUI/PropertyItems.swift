/**
 * File: PropertyItems.swift
 * -------------------------
 * Layer: UI
 * Description: The items of a list property as chips and links, and the layout that wraps them like words.
 *
 * Authors: Bahey Shalash, felixchvl
 * Version: 0.9
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// The items of a list property: tags as accent chips, links as underlined links, and
/// other text as neutral chips, each followed by a remove button.
struct PropertyItems: View {
    enum Style { case tags, plain }

    let items: [String]
    let style: Style
    let isEditable: Bool
    let follow: ((String, Bool) -> Void)?
    /// Finds the file of the picture a link names, shown small before it; nil where links are not resolved.
    var findPicture: (@MainActor (_ linkTarget: String) async -> URL?)? = nil
    /// The phone's remove buttons take a 44-point square, Apple's minimum touch target.
    var hasLargeRemoveTargets = false
    /// What a tap on an item's words does, such as a place's chip opening the map; nil leaves them as text.
    var choose: ((_ itemIndex: Int) -> Void)? = nil
    let commit: ([String]) -> Void
    @State private var repeatedClick = RepeatedClick()
    @Environment(\.accent) private var accent
    @Environment(\.self) private var environment
    /// Opens a search for a tag; nil where the note's tags lead nowhere.
    @Environment(\.readingTagSearch) private var tagSearch

    /// How strongly a tag's chip is filled with the accent.
    static let tagFillOpacity = 0.16

    /// The tag's words in the accent, darkened in light appearance just enough to read on the chip's accent fill: an
    /// accent made to read on the page came to 4.0:1 on its own fill (measured 2026-12-04). In dark appearance the tint,
    /// which is already lightened to read on dark grounds, reads at 4.8:1 on the fill.
    private var tagTextStyle: AnyShapeStyle {
        guard environment.colorScheme == .light else { return AnyShapeStyle(.tint) }
        let resolved = accent.resolve(in: environment)
        let darkened = AccentLegibility.darkenedForOwnTint(
            red: Double(resolved.red), green: Double(resolved.green), blue: Double(resolved.blue), tintOpacity: Self.tagFillOpacity,
            targetContrast: environment.colorSchemeContrast == .increased ? AccentLegibility.increasedTextContrast : AccentLegibility.minimumTextContrast)
        return AnyShapeStyle(Color(.sRGB, red: darkened.red, green: darkened.green, blue: darkened.blue, opacity: Double(resolved.opacity)))
    }

    var body: some View {
        ForEach(Self.identified(items)) { shown in
            let itemIndex = shown.index
            let item = shown.item
            // Each item's × shows whenever the note can be changed, on the Mac too: shown only under the pointer, its
            // room stayed empty, so a chip's words sat left of its middle (2026-12-14). A read-only chip has no room for it.
            if style == .plain, Self.linkTarget(in: item) != nil || PropertyTextLinks.containsLink(item) {
                HStack(spacing: 6) {
                    // An item that is one `[[link]]` keeps the link's picture; addresses and links in text open too.
                    if Self.linkTarget(in: item) != nil {
                        PropertyLink(item: item, follow: follow, findPicture: findPicture)
                    } else {
                        PropertyLinkedText(text: item, follow: follow)
                    }
                    removeButton(for: itemIndex, item: item).foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 5) {
                    chipText(style == .tags && item.hasPrefix("#") ? String(item.dropFirst()) : item, itemIndex: itemIndex)
                    removeButton(for: itemIndex, item: item)
                }
                .font(.subheadline)
                .foregroundStyle(style == .tags ? tagTextStyle : AnyShapeStyle(.primary))
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(style == .tags ? AnyShapeStyle(.tint.opacity(Self.tagFillOpacity)) : AnyShapeStyle(Color.secondary.opacity(0.16)),
                            in: Capsule())
                .contextMenu { if style == .tags { tagMenu(for: itemIndex, item: item) } }
                .transition(GraphiteMotion.isReduced ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            }
        }
    }

    struct IdentifiedItem: Identifiable {
        struct ID: Hashable { let item: String; let occurrence: Int }
        let id: ID
        let index: Int
        let item: String
    }

    /// Each item by its words and which of the items with the same words it is: a list may hold the same words twice.
    static func identified(_ items: [String]) -> [IdentifiedItem] {
        var occurrences: [String: Int] = [:]
        return items.enumerated().map { index, item in
            let occurrence = occurrences[item, default: 0]
            occurrences[item] = occurrence + 1
            return IdentifiedItem(id: IdentifiedItem.ID(item: item, occurrence: occurrence), index: index, item: item)
        }
    }

    @ViewBuilder private func chipText(_ text: String, itemIndex: Int) -> some View {
        if let choose {
            Button { choose(itemIndex) } label: {
                Text(text).lineLimit(1).contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
        } else {
            Text(text).lineLimit(1)
        }
    }

    /// A tag chip's menu: the tag's own entries, then Remove while the note can be changed.
    @ViewBuilder private func tagMenu(for itemIndex: Int, item: String) -> some View {
        let tag = item.hasPrefix("#") ? String(item.dropFirst()) : item
        TagMenuItems(tag: tag, search: tagSearch.map { tagSearch in { tagSearch.search(tag) } })
        if isEditable {
            Divider()
            Button("Remove", systemImage: "xmark", role: .destructive) { remove(at: itemIndex) }
        }
    }

    @ViewBuilder private func removeButton(for itemIndex: Int, item: String) -> some View {
        if isEditable {
            // The next item takes the removed one's place, under the second click of a double click.
            Button { if !repeatedClick.takesPress() { remove(at: itemIndex) } } label: {
                // Quiet, so the tag's name reads first; the touch area reaches past the
                // small glyph to about 30 points, beyond Apple's 28-point minimum, and on the phone to 44.
                Image(systemName: "xmark").font(.caption2.weight(.semibold)).opacity(0.6)
                    .contentShape(hasLargeRemoveTargets ? AnyShape(Self.largeRemoveTarget) : AnyShape(Rectangle().inset(by: -10)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(item)")
        }
    }

    private func remove(at itemIndex: Int) {
        var remainingItems = items
        remainingItems.remove(at: itemIndex)
        commit(remainingItems)
    }

    /// A 44-point square around the remove glyph, reaching right and up and down rather than over the item's name.
    private static let largeRemoveTarget = Path(CGRect(x: -8, y: -16, width: 44, height: 44))

    /// Obsidian stores links in properties as quoted `[[Note]]` or `[[Note|alias]]`.
    static func linkTarget(in item: String) -> String? {
        guard item.hasPrefix("[["), item.hasSuffix("]]"), item.count > 4 else { return nil }
        // `[[A]], [[B]]` also starts and ends with brackets: it is text holding two links.
        guard !item.dropFirst(2).dropLast(2).contains("]]") else { return nil }
        return String(item.dropFirst(2).dropLast(2).split(separator: "|", maxSplits: 1).first ?? "")
    }

    static func linkLabel(in item: String) -> String {
        let content = item.dropFirst(2).dropLast(2).split(separator: "|", maxSplits: 1).map(String.init)
        return content.count == 2 ? content[1] : content.first ?? item
    }
}

/// A `[[link]]` in a property, underlined in the accent color like links in the note, after a small picture of the
/// picture it names.
struct PropertyLink: View {
    let item: String
    let follow: ((String, Bool) -> Void)?
    /// Finds the file of the picture a link target names, shown small before the link; nil where links are not resolved.
    var findPicture: (@MainActor (_ linkTarget: String) async -> URL?)? = nil
    /// Where a tap opens the link's menu (iPhone, iPad): opening it, changing it, editing its text. Nil where a click
    /// follows the link and the row's own menu edits it (the Mac), and for a value that cannot be edited.
    var editing: PropertyLinkEditing? = nil
    @State private var pictureLocation: URL?

    var body: some View {
        linkView.task(id: item) {
            guard let findPicture, let target = PropertyItems.linkTarget(in: item) else { pictureLocation = nil; return }
            pictureLocation = await findPicture(target)
        }
    }

    @ViewBuilder private var linkView: some View {
        let label = PropertyItems.linkLabel(in: item)
        let target = PropertyItems.linkTarget(in: item)
        if let editing {
            // Asked for 2026-12-11: changing a link's value "is not really straightforward … I had to go into source
            // mode to do it". A tap followed the link, and nothing on the phone edited it.
            Menu {
                if let follow, let target {
                    Button("Open \u{201C}\(label)\u{201D}", systemImage: "arrow.up.forward.square") { follow(target, true) }
                }
                Button(editing.changeTitle, systemImage: editing.changeSymbol, action: editing.change)
                Button("Edit Text", systemImage: "character.cursor.ibeam", action: editing.editText)
                if let addAnother = editing.addAnother { Button(addAnother.title, systemImage: "plus", action: addAnother.begin) }
            } label: {
                content(label)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityHint("Opens, changes or edits the link")
        } else if let follow, let target {
            Button { follow(target, true) } label: { content(label) }
                .buttonStyle(.plain)
        } else {
            content(label)
        }
    }

    private func content(_ label: String) -> some View {
        HStack(spacing: 8) {
            if let pictureLocation { VaultPictureThumbnail(location: pictureLocation, size: CGSize(width: 32, height: 32)) }
            Text(label).underline().foregroundStyle(.tint).multilineTextAlignment(.leading)
        }
    }
}

/// What a link's menu does besides opening it: `change` lists the notes and pictures to link to instead, or opens the
/// picture picker for a picture, `editText` edits the written `[[…]]`, `addAnother` adds a second link beside it (nil where
/// there can be none).
@MainActor
struct PropertyLinkEditing {
    /// Whether the property holds pictures, which are chosen in a picker.
    var isPicture = false
    let change: () -> Void
    let editText: () -> Void
    var addAnother: PropertyAnotherValue.Action? = nil

    var changeTitle: String { Self.changeTitle(isPicture: isPicture) }
    var changeSymbol: String { Self.changeSymbol(isPicture: isPicture) }

    static func changeTitle(isPicture: Bool) -> String { isPicture ? "Change Picture" : "Change Link" }
    static func changeSymbol(isPicture: Bool) -> String { isPicture ? "photo" : "link" }
}

/// Places its views left to right like words, starting a new row when the next one does
/// not fit. Rows are as tall as their tallest view, which is centered in them.
struct WrappingRowLayout: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maximumWidth = proposal.width ?? .infinity
        let rows = arrangedRows(of: subviews, maximumWidth: maximumWidth)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + verticalSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: min(width, maximumWidth), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var rowTop = bounds.minY
        for row in arrangedRows(of: subviews, maximumWidth: bounds.width) {
            var itemLeft = bounds.minX
            for index in row.indices {
                let size = fittedSize(of: subviews[index], maximumWidth: bounds.width)
                subviews[index].place(at: CGPoint(x: itemLeft, y: rowTop + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                itemLeft += size.width + horizontalSpacing
            }
            rowTop += row.height + verticalSpacing
        }
    }

    /// A view's natural size, narrowed to the available width when it is wider.
    private func fittedSize(of subview: LayoutSubview, maximumWidth: CGFloat) -> CGSize {
        let naturalSize = subview.sizeThatFits(.unspecified)
        guard naturalSize.width > maximumWidth else { return naturalSize }
        return subview.sizeThatFits(ProposedViewSize(width: maximumWidth, height: nil))
    }

    private func arrangedRows(of subviews: Subviews, maximumWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var currentRow = Row()
        for index in subviews.indices {
            let size = fittedSize(of: subviews[index], maximumWidth: maximumWidth)
            let widthWithItem = currentRow.indices.isEmpty ? size.width : currentRow.width + horizontalSpacing + size.width
            if !currentRow.indices.isEmpty && widthWithItem > maximumWidth {
                rows.append(currentRow)
                currentRow = Row(indices: [index], width: size.width, height: size.height)
            } else {
                currentRow.indices.append(index)
                currentRow.width = widthWithItem
                currentRow.height = max(currentRow.height, size.height)
            }
        }
        if !currentRow.indices.isEmpty { rows.append(currentRow) }
        return rows
    }
}
