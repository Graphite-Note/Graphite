/**
 * File: NoteEndDrop.swift
 * -----------------------
 * Layer: UI
 * Description: A drop on a note being read: the page says where it will go while the drag is held over it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI

/// Photos, files and sidebar items dropped on a note being read are added at its end, as it has no cursor. A ring and a
/// label show the page will take them; `WorkspaceModel.receiveDrop(_:intoNote:)` says what was added once it is.
struct NoteEndDrop: ViewModifier {
    let receive: ([NSItemProvider]) -> Bool
    @State private var isTargeted = false
    @Environment(\.accent) private var accent

    func body(content: Content) -> some View {
        content
            .onDrop(of: LibraryDropReader.acceptedTypes, isTargeted: $isTargeted, perform: receive)
            .overlay {
                ZStack {
                    if isTargeted {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: GraphiteChrome.menuCornerRadius, style: .continuous)
                                .strokeBorder(accent, lineWidth: 2).padding(4)
                            Label("Add to End of Note", systemImage: "arrow.down.to.line")
                                .font(.callout.weight(.medium))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(.regularMaterial, in: Capsule())
                                .padding(.bottom, 16)
                        }
                        .transition(.opacity)
                    }
                }
                .animation(GraphiteMotion.animation(for: .control), value: isTargeted)
                .allowsHitTesting(false)
            }
    }

    /// What is said once the items are in the note; nil when none went in.
    static func confirmation(forAdded names: [String]) -> String? {
        switch names.count {
        case 0: nil
        case 1: "“\(names[0])” was added to the end of the note."
        default: "\(names.count) items were added to the end of the note."
        }
    }
}
