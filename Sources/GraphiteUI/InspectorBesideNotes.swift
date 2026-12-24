/**
 * File: InspectorBesideNotes.swift
 * --------------------------------
 * Layer: UI
 * Description: The inspector of a window: shown beside a note while it is asked for, hidden while something else is in front, and
 *              back with the next note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Observation
import SwiftUI

/// The window's right sidebar (`NoteLinksInspector`) beside a note, while the person asks for it. SwiftUI makes the views of a closed
/// sidebar too, so the panels are made once the sidebar was first opened, and rest while it is closed.
struct InspectorBesideNotes<Panels: View>: ViewModifier {
    @Binding var isAskedFor: Bool
    let isNoteInFront: () -> Bool
    /// The note in front once it is read; the sidebar is empty for the moment in which a note opened in a new tab is.
    let note: () -> MarkdownSession?
    /// The sidebar's panels for a note, and whether they are shown.
    @ViewBuilder let panels: (_ note: MarkdownSession, _ isShown: Bool) -> Panels
    /// Whether the sidebar was open in this window: its panels then stay, with their folded headings and their place.
    @State private var wasShown = false
    @State private var hiding = InspectorHiding()

    func body(content: Content) -> some View {
        #if os(macOS)
        // No branch here: with one around the inspector a hidden sidebar did not come back (MacWindowToolbarAndSidebarTests).
        besideInspector(content)
        #else
        // Which device this is never changes, so neither does the branch. An iPhone has no inspector (`PhoneLinksPanel` says why),
        // and its panel reports nothing but what the person does, so nothing is awaited from it.
        if SettingsDevice.current == .phone {
            content.modifier(PhoneLinksPanel(isPresented: phonePresentation) { if let note = note() { panels(note, true) } })
        } else {
            besideInspector(content)
        }
        #endif
    }

    #if !os(macOS)
    private var phonePresentation: Binding<Bool> {
        let isNoteInFront = isNoteInFront()
        return Binding(get: { isAskedFor && isNoteInFront }, set: { isPresented in
            isAskedFor = InspectorHiding.request(afterPresentation: isPresented, showsNote: isNoteInFront, current: isAskedFor)
        })
    }
    #endif

    private func besideInspector(_ content: Content) -> some View {
        let isNoteInFront = isNoteInFront()
        return content
            .inspector(isPresented: Binding(get: { [showsAgainCount = hiding.showsAgainCount] in
                showsAgainCount >= 0 && isAskedFor && isNoteInFront
            }, set: { isPresented in
                guard !hiding.takeReport() || isPresented else { return hiding.showAgain() }
                isAskedFor = InspectorHiding.request(afterPresentation: isPresented, showsNote: isNoteInFront, current: isAskedFor)
            })) {
                ZStack {
                    if let note = note(), isAskedFor || wasShown { panels(note, isAskedFor) }
                }
                .inspectorColumnWidth(min: 240, ideal: 280)
                // In a sheet (a narrow window) SwiftUI need not report a hiding of its own: the next close is the person's.
                .onAppear { hiding.isReportAwaited = false }
            }
            .onChange(of: isAskedFor, initial: true) { if isAskedFor { wasShown = true } }
            .onChange(of: isNoteInFront) { if isAskedFor, !isNoteInFront { hiding.isReportAwaited = true } }
    }
}

/// Whether the inspector was hidden because no note is in front, which SwiftUI has yet to report. A report that came once the
/// next note was there passed for the person closing the inspector: it closed for good.
@MainActor @Observable final class InspectorHiding {
    @ObservationIgnored var isReportAwaited = false
    /// The reports passed over, which the inspector's presentation reads: SwiftUI has the inspector hidden after one and asks
    /// no more, so with the next note in front already it stayed hidden, while the menu said "Hide Inspector".
    private(set) var showsAgainCount = 0

    func showAgain() { showsAgainCount += 1 }

    func takeReport() -> Bool {
        defer { isReportAwaited = false }
        return isReportAwaited
    }

    /// Whether the inspector is asked for once SwiftUI reports it shown or hidden. It hides the inspector while no note is
    /// in front (an empty tab, a PDF), and that is not a request: the inspector closed for good and stayed closed when a
    /// note came back (seen 2026-12-14). Only a change while a note is in front, its own close, is.
    static func request(afterPresentation isPresented: Bool, showsNote: Bool, current: Bool) -> Bool {
        showsNote ? isPresented : current
    }
}
