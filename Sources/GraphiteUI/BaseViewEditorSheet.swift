/**
 * File: BaseViewEditorSheet.swift
 * -------------------------------
 * Layer: UI
 * Description: The sheet that edits one view of a base, with the options of a view a plugin draws.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.10
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// The settings of one view, as Obsidian's view, property, sort and filter menus edit
/// them. Saving writes only the changed keys back into the `.base` file.
struct BaseViewDraft: Equatable, Sendable {
    var name: String
    var type: BaseViewType
    var hasLimit: Bool
    var limit: Int
    var order: [BasePropertyIdentifier]
    var sort: [BaseSortKey]
    var groupProperty: BasePropertyIdentifier?
    var groupDirection: BaseSortDirection
    /// Nil when the view's filters use nested groups that only the file can express, or
    /// were not fully read: offering the readable part would drop the rest on saving.
    var filterExpressions: [String]?
    var imageProperty: BasePropertyIdentifier?
    var imageFit: BaseImageFit
    var cardSize: Double?
    var coordinatesProperty: BasePropertyIdentifier?
    var markerIconProperty: BasePropertyIdentifier?
    var markerColorProperty: BasePropertyIdentifier?
    var defaultZoom: Double?
    var calendarStartDateProperty: BasePropertyIdentifier?
    var calendarEndDateProperty: BasePropertyIdentifier?
    var calendarWeekStartDay: BaseCalendarWeekday
    /// The options of a plugin's view, as the file writes them.
    var pluginOptions: [String: BaseViewOptionValue]

    init(view: BaseView) {
        name = view.name
        type = view.type
        hasLimit = view.limit != nil
        limit = view.limit ?? 50
        order = view.order.isEmpty ? [.file("name")] : view.order
        sort = view.sort
        groupProperty = view.groupBy?.property
        groupDirection = view.groupBy?.direction ?? .ascending
        filterExpressions = view.hasUnreadableFilters ? nil : BaseFilter.flatExpressions(of: view.filters)
        imageProperty = view.cards.imageProperty
        imageFit = view.cards.imageFit
        // A `.base` file can hold `nan` or `.inf`, which the steppers cannot show and which
        // never compare equal, so they read as unset and are written only when changed.
        cardSize = view.cards.cardSize.flatMap { size in size.isFinite ? size : nil }
        coordinatesProperty = view.map.coordinatesProperty
        markerIconProperty = view.map.markerIconProperty
        markerColorProperty = view.map.markerColorProperty
        defaultZoom = view.map.defaultZoom.flatMap { zoom in zoom.isFinite ? zoom : nil }
        calendarStartDateProperty = view.calendar.startDateProperty
        calendarEndDateProperty = view.calendar.endDateProperty
        calendarWeekStartDay = view.calendar.weekStartDay
        pluginOptions = view.pluginOptions
    }

    /// Applies the fields that differ from `original`, leaving everything else as written.
    /// - Parameter viewPosition: The view's position in the file's `views` list
    ///   (`BaseView.id`), which can differ from its place in the view menu.
    func apply(to editor: inout BaseDefinitionEditor, original: BaseViewDraft, viewPosition: Int) throws {
        // Compared untrimmed, so a name written with spaces is left alone unless edited.
        if name != original.name { try editor.setName(name.trimmingCharacters(in: .whitespaces), forViewAt: viewPosition) }
        if type != original.type { try editor.setType(type, forViewAt: viewPosition) }
        if hasLimit != original.hasLimit || (hasLimit && limit != original.limit) { try editor.setLimit(hasLimit ? limit : nil, forViewAt: viewPosition) }
        if order != original.order { try editor.setOrder(order, forViewAt: viewPosition) }
        if sort != original.sort { try editor.setSort(sort, forViewAt: viewPosition) }
        if groupProperty != original.groupProperty || groupDirection != original.groupDirection {
            try editor.setGroupBy(groupProperty.map { property in BaseSortKey(property: property, direction: groupDirection) }, forViewAt: viewPosition)
        }
        if let filterExpressions, filterExpressions != original.filterExpressions { try editor.setFilterExpressions(filterExpressions, forViewAt: viewPosition) }
        if imageProperty != original.imageProperty { try editor.setOption("image", text: imageProperty?.rawValue, forViewAt: viewPosition) }
        if imageFit != original.imageFit { try editor.setOption("imageFit", text: imageFit.rawValue, forViewAt: viewPosition) }
        if cardSize != original.cardSize { try editor.setOption("cardSize", number: cardSize, forViewAt: viewPosition) }
        if coordinatesProperty != original.coordinatesProperty { try editor.setOption("coordinates", text: coordinatesProperty?.rawValue, forViewAt: viewPosition) }
        if markerIconProperty != original.markerIconProperty { try editor.setOption("markerIcon", text: markerIconProperty?.rawValue, forViewAt: viewPosition) }
        if markerColorProperty != original.markerColorProperty { try editor.setOption("markerColor", text: markerColorProperty?.rawValue, forViewAt: viewPosition) }
        if defaultZoom != original.defaultZoom { try editor.setOption("defaultZoom", number: defaultZoom, forViewAt: viewPosition) }
        try applyCalendarOptions(to: &editor, original: original, viewPosition: viewPosition)
        for key in Set(pluginOptions.keys).union(original.pluginOptions.keys) where pluginOptions[key] != original.pluginOptions[key] {
            try editor.setOption(key, value: pluginOptions[key], forViewAt: viewPosition)
        }
    }

    static let limitRange = 1...100_000
    /// Up to this many files the limit changes one at a time, and by tens above it.
    private static let limitSingleStepMaximum = 20

    /// The limit after pressing plus: 19 → 20, 20 → 30.
    static func increasedLimit(_ limit: Int) -> Int {
        min(limit + (limit < limitSingleStepMaximum ? 1 : 10), limitRange.upperBound)
    }

    /// The limit after pressing minus: 30 → 20, 25 → 20, 20 → 19, so every limit up to 20
    /// is reachable from above.
    static func decreasedLimit(_ limit: Int) -> Int {
        guard limit > limitSingleStepMaximum else { return max(limit - 1, limitRange.lowerBound) }
        return max(limit - 10, limitSingleStepMaximum)
    }

    // Rows are identified by position, and SwiftUI can still call a removed row's binding
    // while the list updates, so these accessors ignore a position past the end.

    func filterExpression(at position: Int) -> String {
        guard let filterExpressions, filterExpressions.indices.contains(position) else { return "" }
        return filterExpressions[position]
    }

    mutating func setFilterExpression(_ expression: String, at position: Int) {
        guard filterExpressions?.indices.contains(position) == true else { return }
        filterExpressions?[position] = expression
    }

    func sortDirection(at position: Int) -> BaseSortDirection {
        sort.indices.contains(position) ? sort[position].direction : .ascending
    }

    mutating func setSortDirection(_ direction: BaseSortDirection, at position: Int) {
        guard sort.indices.contains(position) else { return }
        sort[position].direction = direction
    }
}

struct BaseViewEditorSheet: View {
    private static let editableTypes: [BaseViewType] = [.table, .cards, .list, .kanban, .map, .calendar]
    private static let fileProperties: [BasePropertyIdentifier] = ["name", "basename", "path", "folder", "ext", "size", "ctime", "mtime", "tags", "links", "embeds", "backlinks"].map(BasePropertyIdentifier.file)

    let definition: BaseDefinition
    let viewIndex: Int
    let availablePropertyKeys: [String]
    /// The view types plugins registered, offered as layouts, with the options each has.
    let pluginViews: [String: CommunityPluginBasesViewRegistration]
    /// Saves the draft into the view at the given position of the file's `views` list and
    /// returns nil, or returns why the base was not saved. The sheet stays open with the
    /// draft until the save succeeds.
    let saveEdit: (_ draft: BaseViewDraft, _ original: BaseViewDraft, _ viewPosition: Int) async -> String?
    /// The phone's View Settings: the name, the layout and the layout's options, while Filter, Sort, Group and Columns
    /// have sheets of their own (`BasePhoneToolbar`).
    let showsOnlyLayout: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var editing: BaseViewEditing
    /// The values the vault's notes give a property, suggested while a filter is typed.
    private let filterValues: ((String) async -> [String])?
    @State private var isSaving = false
    @State private var failureMessage: String?

    init(definition: BaseDefinition, viewIndex: Int, availablePropertyKeys: [String], pluginViews: [String: CommunityPluginBasesViewRegistration] = [:],
         saveEdit: @escaping (_ draft: BaseViewDraft, _ original: BaseViewDraft, _ viewPosition: Int) async -> String?, showsOnlyLayout: Bool = false,
         filterValues: ((String) async -> [String])? = nil) {
        self.definition = definition
        self.filterValues = filterValues
        self.showsOnlyLayout = showsOnlyLayout
        self.viewIndex = viewIndex
        self.availablePropertyKeys = availablePropertyKeys
        self.pluginViews = pluginViews
        self.saveEdit = saveEdit
        _editing = State(initialValue: BaseViewEditing(viewAt: viewIndex, in: definition))
    }

    private var draft: BaseViewDraft {
        get { editing.draft }
        nonmutating set { editing.draft = newValue }
    }

    private var original: BaseViewDraft { editing.original }

    /// The edited view as the file has it now, or nil when it was removed.
    private var currentView: BaseView? {
        definition.views.indices.contains(viewIndex) ? definition.views[viewIndex] : nil
    }

    /// The part of the current view the draft depends on. Compared through the draft, so
    /// a value that never equals itself (`nan`) does not read as a change on every update.
    private struct CurrentViewState: Equatable {
        let viewPosition: Int
        let draft: BaseViewDraft
    }

    private var currentViewState: CurrentViewState? {
        currentView.map { view in CurrentViewState(viewPosition: view.id, draft: BaseViewDraft(view: view)) }
    }

    /// Every property a view can show: note properties seen in the results, those the
    /// base already names, file properties and formulas.
    private var choices: [BasePropertyIdentifier] { choices(including: nil) }

    /// The choices of a picker showing `chosen`, which is one of them as it is spelled, also when no note has it now.
    private func choices(including chosen: BasePropertyIdentifier?) -> [BasePropertyIdentifier] {
        Self.choices(availablePropertyKeys: availablePropertyKeys, definition: definition, including: chosen)
    }

    static func choices(availablePropertyKeys: [String], definition: BaseDefinition, including chosen: BasePropertyIdentifier?) -> [BasePropertyIdentifier] {
        let named = [chosen].compactMap { property in property } + definition.views.flatMap(\.order)
        let formulas = definition.formulas.map { formula in BasePropertyIdentifier.formula(formula.name) }
        return BasePropertyCatalog.onePerProperty(availablePropertyKeys.map(BasePropertyIdentifier.note) + named + formulas + fileProperties, spelledAs: named)
    }

    private func noteAndFormulaChoices(including chosen: BasePropertyIdentifier?) -> [BasePropertyIdentifier] {
        choices(including: chosen).filter { property in if case .file = property { return property == chosen } else { return true } }
    }

    private var filterProblems: [Int: String] {
        var problems: [Int: String] = [:]
        for (position, expression) in (draft.filterExpressions ?? []).enumerated() where !expression.trimmingCharacters(in: .whitespaces).isEmpty {
            do { _ = try BaseExpression.parse(expression) } catch { problems[position] = error.localizedDescription }
        }
        return problems
    }

    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespaces).isEmpty && filterProblems.isEmpty && editing.hasChanges && editing.fileChange == nil && !isSaving
    }

    var body: some View {
        NavigationStack {
            Form {
                fileChangeSection
                Section("View") {
                    TextField("Name", text: $editing.draft.name)
                    Picker("Layout", selection: $editing.draft.type) {
                        ForEach(Self.editableTypes, id: \.rawValue) { type in Label(type.defaultViewName, systemImage: type.systemImage).tag(type) }
                        ForEach(pluginViews.values.sorted { first, second in first.name < second.name }, id: \.viewType) { registration in
                            Label(registration.name, systemImage: registration.systemImage).tag(BaseViewType(rawValue: registration.viewType))
                        }
                        if case .unsupported(let name) = original.type, pluginViews[name] == nil { Text(name).tag(original.type) }
                    }
                    if !showsOnlyLayout { Toggle("Limit Results", isOn: $editing.draft.hasLimit) }
                    if draft.hasLimit && !showsOnlyLayout {
                        Stepper {
                            Text("\(draft.limit) files")
                        } onIncrement: {
                            draft.limit = BaseViewDraft.increasedLimit(draft.limit)
                        } onDecrement: {
                            draft.limit = BaseViewDraft.decreasedLimit(draft.limit)
                        }
                    }
                }
                if !showsOnlyLayout {
                    propertiesSection
                    sortSection
                    groupSection
                    filtersSection
                }
                if draft.type == .cards { cardsSection }
                if draft.type == .map { mapSection }
                if draft.type == .calendar { BaseCalendarOptionsSection(draft: $editing.draft, choices: choices(including:), displayName: displayName) }
                pluginOptionsSection
            }
            .formStyle(.grouped)
            .navigationTitle(showsOnlyLayout ? "View Settings" : "Edit View")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: saveDraft)
                        .disabled(!canSave)
                }
            }
        }
        // An iOS sheet takes the width it is given, which can be narrower than this in Slide
        // Over or a narrow split, so only the Mac, where a sheet fits its content, sets one.
        #if os(macOS)
        .sheetMinimumSize(width: 420, height: 560)
        #endif
        .interactiveDismissDisabled(isSaving)
        // A save reloads the base, so the file is compared again once the save has ended:
        // after a failure, with whatever the reload found.
        .onChange(of: currentViewState) { if !isSaving { editing.fileLoaded(currentView) } }
        .onChange(of: isSaving) { _, isStillSaving in if !isStillSaving { editing.fileLoaded(currentView) } }
    }

    @ViewBuilder private var fileChangeSection: some View {
        if let fileChange = editing.fileChange {
            Section {
                switch fileChange {
                case .viewChanged:
                    Text("This view changed in another window or app. Saving would undo that change, so discard your changes to edit the view as it is now.")
                    if let currentView {
                        Button("Discard My Changes", role: .destructive) { editing.discardChanges(reloading: currentView) }
                    }
                case .viewRemoved:
                    Text("This view was removed in another window or app, so your changes cannot be saved.")
                }
            }
            .foregroundStyle(.red)
        }
        if let failureMessage {
            Section { Label(failureMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
        }
    }

    private func saveDraft() {
        failureMessage = nil
        isSaving = true
        let savedEditing = editing
        Task {
            if let message = await saveEdit(savedEditing.draft, savedEditing.original, savedEditing.viewPosition) {
                failureMessage = message
                isSaving = false
            } else {
                dismiss()
            }
        }
    }

    private func displayName(_ property: BasePropertyIdentifier) -> String {
        let name = definition.displayName(for: property)
        return name.isEmpty ? property.rawValue : name
    }

    private func propertyMenu(title: String, systemImage: String, excluding excluded: [BasePropertyIdentifier], select: @escaping (BasePropertyIdentifier) -> Void) -> some View {
        let excluded = Set(excluded.map(\.ignoringCapitals))
        return Menu {
            ForEach(choices.filter { property in !excluded.contains(property.ignoringCapitals) }, id: \.self) { property in
                Button(displayName(property) + (displayName(property) == property.rawValue ? "" : "  (\(property.rawValue))")) { select(property) }
            }
        } label: {
            Label(title, systemImage: systemImage)
        }
    }

    private var propertiesSection: some View {
        Section {
            ForEach(Array(draft.order.enumerated()), id: \.element) { position, property in
                HStack {
                    Text(displayName(property))
                    Spacer()
                    Button("Move Up", systemImage: "chevron.up") { draft.order.swapAt(position, position - 1) }
                        .help("Move Up").disabled(position == 0)
                    Button("Move Down", systemImage: "chevron.down") { draft.order.swapAt(position, position + 1) }
                        .help("Move Down").disabled(position == draft.order.count - 1)
                    Button("Hide", systemImage: "eye.slash", role: .destructive) { draft.order.remove(at: position) }
                        .help("Hide").disabled(draft.order.count == 1)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
            propertyMenu(title: "Show Property", systemImage: "plus", excluding: draft.order) { property in draft.order.append(property) }
        } header: {
            Text("Properties")
        } footer: {
            Text("Shown in this order: table columns, card fields, list items.").explanatoryFooterText()
        }
    }

    private var sortSection: some View {
        Section("Sort") {
            ForEach(Array(draft.sort.enumerated()), id: \.offset) { position, sortKey in
                HStack {
                    Text(displayName(sortKey.property))
                    Spacer()
                    Picker("Direction", selection: Binding(get: { draft.sortDirection(at: position) }, set: { direction in draft.setSortDirection(direction, at: position) })) {
                        Text("Ascending").tag(BaseSortDirection.ascending)
                        Text("Descending").tag(BaseSortDirection.descending)
                    }
                    .labelsHidden()
                    .fixedSize()
                    Button("Remove Sort", systemImage: "minus.circle", role: .destructive) { draft.sort.remove(at: position) }
                        .help("Remove Sort").labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
            }
            propertyMenu(title: "Add Sort", systemImage: "arrow.up.arrow.down", excluding: draft.sort.map(\.property)) { property in
                draft.sort.append(BaseSortKey(property: property, direction: .ascending))
            }
        }
    }

    private var groupSection: some View {
        Section("Group By") {
            Picker("Property", selection: $editing.draft.groupProperty) {
                Text("None").tag(BasePropertyIdentifier?.none)
                BasePropertyMenuItems(properties: choices(including: draft.groupProperty), displayName: displayName)
            }
            if draft.groupProperty != nil {
                Picker("Order", selection: $editing.draft.groupDirection) {
                    Text("Ascending").tag(BaseSortDirection.ascending)
                    Text("Descending").tag(BaseSortDirection.descending)
                }
            }
        }
    }

    @ViewBuilder private var filtersSection: some View {
        Section {
            if let expressions = draft.filterExpressions {
                ForEach(Array(expressions.enumerated()), id: \.offset) { position, _ in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            // The sample is the field's placeholder, not a label beside it, and the typed text starts at the left.
                            BaseFilterExpressionField(text: Binding(get: { draft.filterExpression(at: position) },
                                                                    set: { text in draft.setFilterExpression(text, at: position) }),
                                                      propertyNames: availablePropertyKeys, values: filterValues)
                            Button("Remove Filter", systemImage: "minus.circle", role: .destructive) { draft.filterExpressions?.remove(at: position) }
                                .help("Remove Filter").labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                        }
                        if let problem = filterProblems[position] { Text(problem).font(.caption).foregroundStyle(.red) }
                    }
                }
                Button("Add Filter", systemImage: "line.3.horizontal.decrease") { draft.filterExpressions?.append("") }
            } else {
                Text("This view's filters use groups that can only be edited in the base file.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Filters for This View")
        } footer: {
            Text("A file is shown when all of these are true, together with the filters that apply to every view.").explanatoryFooterText()
        }
    }

    /// The options a plugin's view offers (`registerBasesView`'s `options`), which the view
    /// reads from the file, as Obsidian's view menu shows them.
    @ViewBuilder private var pluginOptionsSection: some View {
        if case .unsupported(let typeName) = draft.type, let registration = pluginViews[typeName], !registration.options.isEmpty {
            Section(registration.name) {
                ForEach(registration.options) { option in
                    BaseViewPluginOptionRow(option: option, value: Binding(get: { draft.pluginOptions[option.key] },
                        set: { value in draft.pluginOptions[option.key] = value }))
                }
            }
        }
    }

    private var cardsSection: some View {
        Section("Cards") {
            Picker("Cover Image", selection: $editing.draft.imageProperty) {
                Text("None").tag(BasePropertyIdentifier?.none)
                BasePropertyMenuItems(properties: noteAndFormulaChoices(including: draft.imageProperty), displayName: displayName)
            }
            Picker("Image Fit", selection: $editing.draft.imageFit) {
                Text("Cover").tag(BaseImageFit.cover)
                Text("Contain").tag(BaseImageFit.contain)
            }
            Stepper(value: Binding(get: { draft.cardSize ?? 220 }, set: { size in draft.cardSize = size }), in: 120...600, step: 20) {
                Text("Card width \(Int(draft.cardSize ?? 220)) pt")
            }
        }
    }

    private var mapSection: some View {
        Section {
            Picker("Coordinates", selection: $editing.draft.coordinatesProperty) {
                Text("None").tag(BasePropertyIdentifier?.none)
                BasePropertyMenuItems(properties: noteAndFormulaChoices(including: draft.coordinatesProperty), displayName: displayName)
            }
            Picker("Marker Icon", selection: $editing.draft.markerIconProperty) {
                Text("None").tag(BasePropertyIdentifier?.none)
                BasePropertyMenuItems(properties: noteAndFormulaChoices(including: draft.markerIconProperty), displayName: displayName)
            }
            Picker("Marker Color", selection: $editing.draft.markerColorProperty) {
                Text("None").tag(BasePropertyIdentifier?.none)
                BasePropertyMenuItems(properties: noteAndFormulaChoices(including: draft.markerColorProperty), displayName: displayName)
            }
            Toggle("Default Zoom", isOn: Binding(get: { draft.defaultZoom != nil }, set: { isOn in draft.defaultZoom = isOn ? BaseMapOptions.defaultZoom : nil }))
            if let zoom = draft.defaultZoom {
                Stepper(value: Binding(get: { zoom }, set: { newZoom in draft.defaultZoom = newZoom }), in: 1...18, step: 1) {
                    Text("Zoom level \(Int(zoom))")
                }
            }
        } header: {
            Text("Map")
        } footer: {
            Text("Coordinates are a property holding “latitude, longitude” or a two-item list. Icons use Lucide names, colors CSS colors.")
                .explanatoryFooterText()
        }
    }
}
