/**
 * File: BaseControlRow.swift
 * --------------------------
 * Layer: UI
 * Description: The base bar's row of Filter, Sort, Group and Columns (Properties outside a table) and Undo, over a
 *              base on every device: the phone opens each piece in a sheet, the iPad and the Mac in a popover under
 *              its button.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

struct BaseControlRow: View {
    let model: BaseDocumentModel
    let controls: BaseControls
    let vaultChoices: BaseVaultChoices
    let pluginViews: [String: CommunityPluginBasesViewRegistration]
    /// The iPad and the Mac: each piece in a popover under its button rather than a sheet.
    let opensPopovers: Bool
    /// Beside the view's name rather than under it: what does not fit scrolls behind its neighbours' edges.
    var sharesRow = false

    /// Wide enough for a filter's sentence and its pickers; tall enough for a few conditions and their buttons.
    private static let popoverSize = CGSize(width: 380, height: 480)

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                pieceButton("Filter", count: filterCount, piece: .filter)
                pieceButton("Sort", count: model.selectedView?.sort.count ?? 0, piece: .sort)
                pieceButton("Group", count: model.selectedView?.groupBy == nil ? 0 : 1, piece: .group)
                pieceButton(model.selectedView?.type == .table ? "Columns" : "Properties", count: 0, piece: .columns)
                Button("Undo", systemImage: "arrow.uturn.backward") { controls.perform { [model] in await model.undoNewestEdit() } }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .controlSize(.small)
                    .frame(minWidth: BaseControlPanelChrome.rowMinimumHeight, minHeight: BaseControlPanelChrome.rowMinimumHeight)
                    .disabled(!model.editHistory.canUndo)
                    .help("Undo the newest change to this base")
            }
            .padding(.vertical, sharesRow ? 0 : 4)
        }
        .scrollClipDisabled(!sharesRow)
    }

    private var filterCount: Int {
        (model.filterGroup(scope: .thisView)?.conditionCount ?? 0) + (model.filterGroup(scope: .everyView)?.conditionCount ?? 0)
    }

    private func pieceButton(_ title: String, count: Int, piece: BaseControlSheet) -> some View {
        Button { controls.openSheet = piece } label: {
            // The text is the label colour either way, as grey text on the grey fill was about 2.8:1; a piece with something
            // set shows it by an accent fill and the count in its name.
            // The count is a word of its own, so the capsule stretches to take it and its digits roll.
            HStack(spacing: 4) {
                Text(title)
                if count > 0 {
                    Text(count, format: .number)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(count)))
                        .transition(.opacity)
                }
            }
            .foregroundStyle(Color.primary)
        }
        .animation(GraphiteMotion.animation(for: .control), value: count)
        .accessibilityLabel(count > 0 ? "\(title) \(count)" : title)
        .font(.subheadline)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .tint(count > 0 ? Color.accentColor : Color.secondary)
        .frame(minHeight: BaseControlPanelChrome.rowMinimumHeight)
        .accessibilityValue(count > 0 ? "\(count) set" : "None set")
        .popover(isPresented: popoverBinding(for: piece), arrowEdge: .bottom) {
            BaseControlPanel(sheet: piece, model: model, controls: controls, vaultChoices: vaultChoices, pluginViews: pluginViews)
                .frame(width: Self.popoverSize.width, height: Self.popoverSize.height)
                .laidOutAsAPanel()
        }
    }

    /// Shown while `piece` is open, on the devices that open popovers; closing it closes the piece.
    private func popoverBinding(for piece: BaseControlSheet) -> Binding<Bool> {
        Binding(get: { opensPopovers && controls.openSheet == piece }, set: { isShown in
            if !isShown && controls.openSheet == piece { controls.openSheet = nil }
        })
    }
}
