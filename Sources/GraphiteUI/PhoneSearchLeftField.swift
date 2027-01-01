/**
 * File: PhoneSearchLeftField.swift
 * --------------------------------
 * Layer: UI
 * Description: Puts away the search field the system sometimes leaves on iPhone Duo's closed display after its search ended.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/01/2027
 */

#if canImport(UIKit)
import SwiftUI
import UIKit

/// Placed (invisibly) behind a phone's list, to reach the search controller SwiftUI made for it. On iPhone Duo's closed display
/// the field stands in the bar only while there is a search, so one on the screen without a search was left there by the system.
/// Neither dismissing the controller nor giving the field the keyboard put it away: a search begun and ended at once does
/// (iPhone Duo simulator, iOS 27.2, 2027-01-01).
struct PhoneSearchLeftField: UIViewRepresentable {
    let searchOpening: PhoneSearchOpening

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        searchOpening.putAwayLeftField = { [weak view] in
            guard let search = view?.enclosingListScreen()?.navigationItem.searchController else { return false }
            return Self.putAwayField(of: search)
        }
    }

    /// False where a search is on, or its field is not on the screen.
    static func putAwayField(of search: UISearchController) -> Bool {
        guard !search.isActive, search.searchBar.window != nil else { return false }
        search.isActive = true
        search.isActive = false
        return true
    }
}
#endif
