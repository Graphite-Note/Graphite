/**
 * File: BaseEmbedViewChoice.swift
 * -------------------------------
 * Layer: UI
 * Description: Which view of a base a note shows: the list of the base's views in an embed's menu, with a checkmark on
 *              the one shown, whose choice rewrites the `#View` of this embed's link in the note and never the base file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import SwiftUI
import GraphiteCore

/// What an embedded base needs to let the note choose its view: set where the embed's link can be written (Live Preview).
struct BaseEmbedViewChoice {
    /// Writes the view's name into this embed's link, as one undoable edit of the note.
    let choose: (String) -> Void
}

extension EnvironmentValues {
    /// Nil where an embed's link cannot be rewritten (Reading view, a canvas card, a base in its own tab).
    @Entry var baseEmbedViewChoice: BaseEmbedViewChoice? = nil
}

/// The base's views as checkable items: choosing one writes it into the embed's link. The checkmark is on the view the
/// embed shows, which is the one its link names, or the base's first view when the link names none.
struct BaseEmbedViewChoiceItems: View {
    let model: BaseDocumentModel
    let choice: BaseEmbedViewChoice

    var body: some View {
        ForEach(model.views, id: \.id) { view in
            Toggle(view.name, isOn: Binding(get: { view.id == model.selectedView?.id }, set: { _ in choice.choose(view.name) }))
        }
    }
}

/// The embed's title as a menu of the base's views, for an embed whose link names its view or leaves it to the base.
struct BaseEmbedViewChoiceMenu<Label: View>: View {
    let model: BaseDocumentModel
    let choice: BaseEmbedViewChoice
    @ViewBuilder let label: Label

    var body: some View {
        Menu {
            Section("Show in This Note") { BaseEmbedViewChoiceItems(model: model, choice: choice) }
        } label: {
            label
        }
        .menuIndicator(.hidden)
        .help("Choose the view this note shows")
    }
}
