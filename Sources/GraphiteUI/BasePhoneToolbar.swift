/**
 * File: BasePhoneToolbar.swift
 * ----------------------------
 * Layer: UI
 * Description: The base's bar on the iPhone: the view's name (a menu only when there are several views) with New View
 *              beside it, the count, a labelled New and one menu; under them Filter, Sort, Group, Columns and Undo.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 04/12/2026
 */

#if os(iOS)
import SwiftUI
import GraphiteCore

struct BasePhoneToolbar: View {
    let model: BaseDocumentModel
    let controls: BasePhoneControls
    let isEmbedded: Bool
    /// The embed names its view: no menu to leave it, and nothing to edit the base from here.
    let isLockedToNamedView: Bool
    let noteActions: BaseToolbarNoteActions?
    let openBase: (VaultPath, String?) -> Void
    let deleteView: () -> Void
    /// What a base inside a note may ask of the vault, here to turn a block into a file.
    @Environment(\.baseNoteServices) private var noteServices

    private var canEdit: Bool { model.canEditDefinition && !isLockedToNamedView }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                // The name keeps its room before the count: a base inside a note is narrow.
                viewTitle.layoutPriority(1)
                if canEdit && !isEmbedded { newViewMenu }
                countLabel.layoutPriority(-1)
                if model.showsProgress { ProgressView().controlSize(.small) }
                Spacer(minLength: 4)
                if let noteActions {
                    Button(action: noteActions.newItem) {
                        ViewThatFits(in: .horizontal) {
                            Label("New", systemImage: "plus").labelStyle(.titleAndIcon)
                            Image(systemName: "plus")
                        }
                        .lineLimit(1)
                    }
                    .fontWeight(.semibold)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("New")
                }
                moreMenu
            }
            if canEdit && !model.isUnconfiguredNewBase { controlRow }
        }
        .buttonStyle(.borderless)
        // A bar, as the system's own: it grows with the text size up to where its controls still fit one line.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: controls.committedEditCount)
    }

    // MARK: The view

    @ViewBuilder private var viewTitle: some View {
        let title = HStack(spacing: 6) {
            Image(systemName: model.selectedView?.type.systemImage ?? "tablecells")
            Text(model.selectedView?.name ?? "Base").fontWeight(.semibold).lineLimit(1)
        }
        if model.views.count > 1 && !isLockedToNamedView {
            Menu {
                ForEach(Array(model.views.enumerated()), id: \.element.id) { viewIndex, view in
                    Button(view.name, systemImage: view.type.systemImage) { Task { await model.selectView(viewIndex) } }
                }
            } label: {
                HStack(spacing: 4) {
                    title
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
            }
            .accessibilityLabel("View: \(model.selectedView?.name ?? "")")
        } else {
            title.foregroundStyle(.tint)
        }
    }

    private var newViewMenu: some View {
        Menu {
            ForEach([BaseViewType.table, .cards, .list, .kanban, .map, .calendar], id: \.rawValue) { type in
                Button(type.defaultViewName, systemImage: type.systemImage) { controls.perform { [model] in await model.addView(type: type); return true } }
            }
        } label: {
            Image(systemName: "plus.square.on.square").frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("New View")
    }

    private var countLabel: some View {
        let count = model.result?.matchingCount ?? 0
        return ViewThatFits(in: .horizontal) {
            Text(count == 1 ? "1 note" : "\(count.formatted()) notes")
            Text(count.formatted())
            Color.clear.frame(width: 0)
        }
        .font(.subheadline).foregroundStyle(GraphiteChrome.explanatoryText).monospacedDigit().lineLimit(1)
        .opacity(model.result == nil ? 0 : 1)
        .accessibilityLabel(count == 1 ? "1 note" : "\(count.formatted()) notes")
    }

    // MARK: Filter, Sort, Group, Columns

    private var controlRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                controlButton("Filter", systemImage: "line.3.horizontal.decrease", count: filterCount, sheet: .filter)
                controlButton("Sort", systemImage: "arrow.up.arrow.down", count: model.selectedView?.sort.count ?? 0, sheet: .sort)
                controlButton("Group", systemImage: "rectangle.3.group", count: model.selectedView?.groupBy == nil ? 0 : 1, sheet: .group)
                controlButton(model.selectedView?.type == .table ? "Columns" : "Properties", systemImage: "tablecells", count: 0, sheet: .columns)
                Button("Undo", systemImage: "arrow.uturn.backward") { controls.perform { [model] in await model.undoNewestEdit() } }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .controlSize(.small)
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(!model.editHistory.canUndo)
            }
            .padding(.vertical, 4)
        }
        .scrollClipDisabled()
    }

    private var filterCount: Int {
        (model.filterGroup(scope: .thisView)?.conditionCount ?? 0) + (model.filterGroup(scope: .everyView)?.conditionCount ?? 0)
    }

    private func controlButton(_ title: String, systemImage: String, count: Int, sheet: BaseControlSheet) -> some View {
        Button { controls.openSheet = sheet } label: {
            // The text is the label colour either way, as grey text on the grey fill was about 2.8:1; a chip with something set
            // shows it by an accent fill and the count in its name.
            Label(count > 0 ? "\(title) \(count)" : title, systemImage: systemImage)
                .labelStyle(.titleOnly)
                .foregroundStyle(Color.primary)
        }
        .font(.subheadline)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .tint(count > 0 ? Color.accentColor : Color.secondary)
        .frame(minHeight: 44)
        .accessibilityValue(count > 0 ? "\(count) set" : "None set")
    }

    // MARK: More

    private var moreMenu: some View {
        Menu {
            if canEdit {
                Button("View Settings…", systemImage: "slider.horizontal.3") { controls.openSheet = .viewSettings }
                Button("Duplicate View", systemImage: "plus.square.on.square") {
                    controls.perform { [model] in await model.duplicateSelectedView(); return true }
                }
                Button("Delete View…", systemImage: "trash", role: .destructive, action: deleteView).disabled(model.views.count < 2)
                Divider()
            }
            if canEdit, let noteActions {
                Button("Where New Notes Go…", systemImage: "folder.badge.gearshape", action: noteActions.editNewItemSettings)
                Button("Add Column from Linked Notes…", systemImage: "link.badge.plus", action: noteActions.addRollup)
            }
            if case .file(let basePath) = model.source {
                Button("Copy Link to Show in a Note", systemImage: "link") {
                    Pasteboard.copy(BaseEmbedLink.text(basePath: basePath, viewName: model.selectedView?.name))
                }
                if canEdit { Button("Edit as Text…", systemImage: "curlybraces") { controls.openSheet = .text } }
                if isEmbedded { Button("Open Base", systemImage: "arrow.up.forward.square") { openBase(basePath, model.selectedView?.name) } }
            }
            if case .inline(let yaml) = model.source, isEmbedded, let makeBaseFile = noteServices?.makeBaseFile {
                // A block has no view controls of its own; as a file it has all of them.
                Button("Make a Base File", systemImage: "doc.badge.plus") {
                    Task { [model] in
                        if let message = await makeBaseFile(yaml, model.contextPath) { model.actionErrorMessage = message }
                    }
                }
            }
            Button("Reload", systemImage: "arrow.clockwise") { Task { await model.reload() } }
        } label: {
            Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("More")
    }
}
#endif
