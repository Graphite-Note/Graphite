#if canImport(UIKit)
import SwiftUI
import GraphiteCore
import GraphiteApple

/// Shown while a text box is selected or typed in, where the Pencil palette otherwise is: the
/// box's format, typing in it, duplicating and deleting it, and Done.
struct PDFTextBoxArrangementBar: View {
    let session: PDFSession
    @State private var showsFormat = false

    var body: some View {
        ArrangementBar(hint: session.textBoxActivity.isEditing ? "Type, or write with Apple Pencil."
                       : "Drag the box to move it, a corner to change its width, or the arrow handle to rotate it.") {
            Group {
                Button("Format", systemImage: "textformat") { showsFormat = true }
                    .help("Format")
                    .popover(isPresented: $showsFormat) { formatPopover }
                if !session.textBoxActivity.isEditing {
                    Button("Edit Text", systemImage: "character.cursor.ibeam") { beginEditing() }
                        .help("Edit Text")
                    Button("Duplicate Text Box", systemImage: "plus.square.on.square") { run { try session.duplicateSelectedTextBox() } }
                        .help("Duplicate Text Box")
                    PDFArrangeMenu(offeredArrangements: PDFArrangement.menuArrangements, possibleArrangements: possibleArrangements,
                                   objects: .item) { arrangement in
                        run { try session.arrangeSelectedTextBox(arrangement) }
                    }
                    Button("Delete Text Box", systemImage: "trash", role: .destructive) { run { try session.deleteSelectedTextBox() } }
                        .help("Delete Text Box")
                }
            }
            .labelStyle(.iconOnly)
            .tint(.primary)
            .frame(minWidth: 44, minHeight: 44)
            Button("Done") { session.textBoxActivity = .idle }
                .fontWeight(.semibold)
                .tint(.primary)
                .frame(minWidth: 44, minHeight: 44)
        }
    }

    @ViewBuilder private var formatPopover: some View {
        let format = session.textBoxFormat ?? PDFTextBoxDefaults.original
        PDFTextFormatControls(attributes: format.attributes, style: format.boxStyle) { change in
            session.applyTextBoxFormat?(change)
        }
        .presentationCompactAdaptation(.popover)
    }

    /// Read again whenever the session's edits change, as each arrangement does.
    private var possibleArrangements: Set<PDFArrangement> {
        _ = session.changeVersion
        return session.possibleArrangementsOfSelectedTextBox
    }

    private func beginEditing() {
        guard case .selected(let selection) = session.textBoxActivity else { return }
        session.textBoxActivity = .editing(selection)
    }

    private func run(_ change: () throws -> Void) {
        do { try change() } catch { session.reportFailedChange(error) }
    }
}
#endif
