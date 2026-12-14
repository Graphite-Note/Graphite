/**
 * File: PropertyNewNameKindMenu.swift
 * -----------------------------------
 * Layer: UI
 * Description: The kind a new property's name is added with on the Mac, chosen beside the Properties panel's name
 *              field among the phone's kinds. Pointer-sized, without the phone's sheet.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import SwiftUI
import GraphiteCore

/// The kind chosen beside a new property's name field, shown while the name is one the note and the vault have not used:
/// a name the vault knows keeps its vault type.
struct PropertyNewNameKindMenu: View {
    @Binding var kind: PropertyKind

    var body: some View {
        Picker("Type", selection: $kind) {
            ForEach(PropertyKind.allCases) { kind in Label(kind.title, systemImage: kind.systemImage).tag(kind) }
        }
        .pickerStyle(.menu)
        .fixedSize()
        .help("The type the new property gets in every note")
        .accessibilityLabel("Type of the new property")
    }
}
