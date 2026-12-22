/**
 * File: BaseFilterSheet.swift
 * ---------------------------
 * Layer: UI
 * Description: The base bar's Filter piece, a sheet on the phone and a popover on the iPad and the Mac: which notes a
 *              base shows, built from pickers in "all of", "any of" and "none of" groups, for this view or every view.
 *              Each change is saved at once and shows in the base behind it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 04/12/2026
 */

import SwiftUI
import GraphiteCore

struct BaseFilterSheet: View {
    let model: BaseDocumentModel
    let controls: BaseControls
    let vaultChoices: BaseVaultChoices
    /// The page it opens on; empty opens the list of the filters.
    var openedPages: [BaseFilterRoute] = []
    @Environment(\.dismiss) private var dismiss
    @State private var scope = BaseFilterScopeChoice.thisView
    /// The filters as the builder shows them; nil when the file's filters have forms only its text can show.
    @State private var group: BaseFilterGroup?
    @State private var path: [BaseFilterRoute] = []
    @State private var choices: [BasePropertyChoice] = []
    /// The filters last read from the base or given to it to save.
    @State private var handledGroup: BaseFilterGroup?
    /// Whether the sheet went away. A page still open writes what is typed in it only as it goes too, and the sheet's
    /// `onChange` no longer runs then (measured on the Mac: the sheet goes first, its open page after it).
    @State private var isClosed = false
    /// The view whose filters the sheet holds. A popover goes half a second after the click that closes it (measured), and
    /// that click may have shown another view, which must not get this one's filters.
    @State private var shownView: BaseViewTarget?
    /// The sheet's own saves still waiting: until they are done the base's filters are earlier ones, not another's change.
    @State private var savesUnderWay = 0

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                BaseSheetErrorSection(model: model)
                Section {
                    Picker("Applies To", selection: $scope) {
                        ForEach(BaseFilterScopeChoice.allCases, id: \.self) { scope in Text(scope.title).tag(scope) }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(scope == .thisView ? "Only this view shows these notes." : "Every view of this base starts from these notes.").explanatoryFooterText()
                }
                if group != nil {
                    BaseFilterGroupLines(group: groupBinding, groupPath: [], choices: choices, path: $path)
                } else {
                    Section {
                        Text("These filters use forms only the base's text can show.").foregroundStyle(.secondary)
                        Button("Edit as Text", systemImage: "curlybraces") { controls.openSheet = .text }
                    }
                }
            }
            .navigationDestination(for: BaseFilterRoute.self, destination: destination)
            .modifier(BaseControlPanelChrome(title: "Filter", model: model, controls: controls, afterUndo: readGroup, done: { dismiss() }))
        }
        .task { choices = await vaultChoices.properties() }
        .onAppear {
            // Opens where the filters are: a new base's filters apply to every view.
            if model.filterGroup(scope: .thisView)?.isEmpty == true, model.filterGroup(scope: .everyView)?.isEmpty == false { scope = .everyView }
            isClosed = false
            readGroup()
            path = openedPages
        }
        .onChange(of: scope) { readGroup() }
        .onChange(of: group) { _, newGroup in save(newGroup) }
        .onChange(of: model.filterGroup(scope: scope)?.filterOrNil) { followBase() }
        .onChange(of: model.selectedView.map { view in BaseViewTarget(view) }) { followBase() }
        .onDisappear {
            isClosed = true
            if group != handledGroup { save(group) }
        }
    }

    /// The filters as the pages change them: saved with the sheet's next update, or at once when it is closing.
    private var editedGroup: Binding<BaseFilterGroup?> {
        Binding(get: { group }, set: { newGroup in
            group = newGroup
            if isClosed { save(newGroup) }
        })
    }

    private var groupBinding: Binding<BaseFilterGroup> {
        Binding(get: { group ?? BaseFilterGroup() }, set: { newGroup in group = newGroup })
    }

    private func readGroup() {
        shownView = model.selectedView.map { view in BaseViewTarget(view) }
        group = model.filterGroup(scope: scope)
        handledGroup = group
        path = []
    }

    /// Shows filters changed elsewhere (another device, another window, the view now shown). Each change here saves every
    /// filter, so a sheet that kept the earlier ones would write them over that change.
    private func followBase() {
        guard savesUnderWay == 0, !isClosed, group == handledGroup, let selectedView = model.selectedView else { return }
        if scope == .thisView, BaseViewTarget(selectedView) != shownView {
            // An open page ends on the view it was opened for.
            if path.isEmpty { readGroup() }
            return
        }
        let savedGroup = model.filterGroup(scope: scope)
        guard (savedGroup == nil) != (group == nil) || savedGroup?.filterOrNil != group?.withoutUnfinishedConditions.filterOrNil else { return }
        let keepsPages = keepsOpenPages(in: savedGroup)
        group = savedGroup
        handledGroup = savedGroup
        if !keepsPages { path = [] }
    }

    /// Whether what the open pages edit is still at its place in `newGroup`.
    private func keepsOpenPages(in newGroup: BaseFilterGroup?) -> Bool {
        path.allSatisfy { route in
            switch route {
            case .condition(let itemPath), .expression(let itemPath): newGroup?.item(at: itemPath) == group?.item(at: itemPath)
            case .addCondition(let groupPath), .group(let groupPath): newGroup?.group(at: groupPath) != nil
            }
        }
    }

    /// Saves the builder's filters when they mean something other than the file's.
    private func save(_ newGroup: BaseFilterGroup?) {
        handledGroup = newGroup
        guard let newGroup, model.filterGroup(scope: scope, of: shownView) != nil else { return }
        // Filters changed back while an earlier change is being saved are saved too.
        guard savesUnderWay > 0 || model.filtersDiffer(newGroup, scope: scope, of: shownView) else { return }
        let savedScope = scope, savedView = shownView
        savesUnderWay += 1
        controls.perform { [model] in
            // An edit before this one may have saved the same filters.
            let differs = model.filtersDiffer(newGroup, scope: savedScope, of: savedView)
            let isSaved = differs ? await model.setFilters(newGroup, scope: savedScope, of: savedView) : false
            savesUnderWay -= 1
            followBase()
            return isSaved
        }
    }

    @ViewBuilder private func destination(_ route: BaseFilterRoute) -> some View {
        switch route {
        case .addCondition(let groupPath):
            BasePropertyPicker(title: "Filter By", choices: choices, recent: controls.recentProperties, dismissesOnChoice: false) { property in
                controls.noteChosen(property)
                let kind = choices.first { choice in choice.property == property }?.kind ?? .text
                guard var edited = group else { return }
                let itemPath = edited.append(.condition(.starting(on: property, kind: kind)), toGroupAt: groupPath)
                group = edited
                // The picker gives its place to the new condition, so Back leads to the group.
                path = Array(path.dropLast()) + [.condition(item: itemPath)]
            }
        case .condition(let itemPath):
            BaseFilterConditionEditor(group: editedGroup, path: itemPath, choices: choices, vaultChoices: vaultChoices, today: .now,
                                      recentProperties: controls.recentProperties, noteChosen: controls.noteChosen)
        case .group(let itemPath):
            Form { BaseFilterGroupLines(group: nestedGroupBinding(at: itemPath), groupPath: itemPath, choices: choices, path: $path) }
                .modifier(BaseControlPage(title: "Group"))
        case .expression(let itemPath):
            BaseFilterExpressionEditor(group: editedGroup, path: itemPath, choices: choices)
        }
    }

    private func nestedGroupBinding(at itemPath: BaseFilterItemPath) -> Binding<BaseFilterGroup> {
        Binding(get: { group?.group(at: itemPath) ?? BaseFilterGroup() }, set: { newGroup in group?.setItem(.group(newGroup), at: itemPath) })
    }
}

/// The lines of one group: how they combine, each line, and the buttons that add one.
struct BaseFilterGroupLines: View {
    @Binding var group: BaseFilterGroup
    let groupPath: BaseFilterItemPath
    let choices: [BasePropertyChoice]
    @Binding var path: [BaseFilterRoute]

    /// Groups nest two deep, as far as a phone shows them readably.
    private static let maximumGroupDepth = 2

    var body: some View {
        Section {
            Picker("Show Notes Matching", selection: $group.mode) {
                ForEach(BaseFilterGroupMode.allCases, id: \.self) { mode in Text(mode.title.prefix(1).uppercased() + mode.title.dropFirst()).tag(mode) }
            }
            ForEach(Array(group.items.enumerated()), id: \.offset) { position, item in
                NavigationLink(value: route(for: item, at: groupPath + [position])) { BaseFilterLineLabel(item: item, choices: choices) }
                    // The Mac has no swipe: the line's menu removes it.
                    .contextMenu { Button("Remove", systemImage: "trash", role: .destructive) { group.items.remove(at: position) } }
            }
            .onDelete { positions in group.items.remove(atOffsets: positions) }
            NavigationLink(value: BaseFilterRoute.addCondition(group: groupPath)) {
                Label("Add Condition", systemImage: "plus.circle.fill")
            }
        } header: {
            if group.items.isEmpty {
                Text(groupPath.isEmpty ? "No filter: every note shows" : "No conditions in this group yet")
            } else {
                Text("Notes that match \(group.mode.title) these")
            }
        }
        Section {
            if groupPath.count < Self.maximumGroupDepth {
                Button("Add Group", systemImage: "rectangle.stack.badge.plus") {
                    let itemPath = group.append(.group(BaseFilterGroup(mode: .any)), toGroupAt: [])
                    path.append(.group(item: groupPath + itemPath))
                }
            }
            Button("Add Typed Expression", systemImage: "chevron.left.forwardslash.chevron.right") {
                let itemPath = group.append(.expression(""), toGroupAt: [])
                path.append(.expression(item: groupPath + itemPath))
            }
        } footer: {
            Text("A group matches when any, all or none of its own conditions do. A typed expression uses Obsidian's formula syntax.").explanatoryFooterText()
        }
    }

    private func route(for item: BaseFilterItem, at itemPath: BaseFilterItemPath) -> BaseFilterRoute {
        switch item {
        case .condition: .condition(item: itemPath)
        case .expression: .expression(item: itemPath)
        case .group: .group(item: itemPath)
        }
    }
}

/// One line of a group in words: "status is done", "Any of 2 conditions", or a typed expression.
struct BaseFilterLineLabel: View {
    let item: BaseFilterItem
    let choices: [BasePropertyChoice]

    var body: some View {
        switch item {
        case .condition(let condition):
            let choice = choices.first { choice in choice.property == condition.property }
            Label {
                BaseFilterConditionText(condition: condition, propertyTitle: choice?.title ?? condition.property.defaultDisplayName,
                                        kind: choice?.kind ?? .text)
            } icon: {
                Image(systemName: choice?.systemImage ?? "text.alignleft")
            }
        case .expression(let text):
            Label(text.isEmpty ? "Empty expression" : text, systemImage: "chevron.left.forwardslash.chevron.right")
                .font(.callout.monospaced())
                .lineLimit(2)
        case .group(let group):
            Label("\(group.mode.title.prefix(1).uppercased() + group.mode.title.dropFirst()) \(group.items.count) conditions",
                  systemImage: "rectangle.stack")
        }
    }
}

/// A condition in words, the value emphasised: "status is **done**".
struct BaseFilterConditionText: View {
    let condition: BaseFilterCondition
    let propertyTitle: String
    let kind: BaseFilterValueKind

    var body: some View {
        let operatorText = Text(" " + condition.filterOperator.title(for: kind))
        if condition.filterOperator.needsValue {
            Text("\(Text(propertyTitle).fontWeight(.semibold))\(operatorText) \(Text(valueText).foregroundStyle(.tint))")
        } else {
            Text("\(Text(propertyTitle).fontWeight(.semibold))\(operatorText)")
        }
    }

    private var valueText: String {
        switch condition.value {
        case .none: return "…"
        case .date(let day):
            return BaseFilterDay.date(from: day).map { date in date.formatted(date: .abbreviated, time: .omitted) } ?? day
        case .text(let text): return kind == .tag ? "#" + text : (text.isEmpty ? "…" : text)
        case .number: return condition.value.fieldText
        }
    }
}
