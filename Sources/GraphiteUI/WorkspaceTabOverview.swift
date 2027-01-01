import Foundation
import GraphiteCore

/// The tab overview of a window: every open tab as a card, as Safari shows them.
extension WorkspaceModel {
    /// Closes every tab that is not pinned, each saved first, as Safari's Close All Tabs; pinned tabs stay, as they do
    /// for Close Other Tabs. A tab that cannot be saved stays open.
    func closeAllUnpinnedTabs() async {
        let closingTabs = layout.allTabs.filter { tab in !tab.isPinned }.map(\.id)
        guard !closingTabs.isEmpty, await saveBeforeClosing(closingTabs) else { return }
        // One change of the tabs, which is saved and shown once, however many are closed.
        var remainingLayout = layout
        for tabID in closingTabs { remainingLayout.closeTab(tabID) }
        layout = remainingLayout
        removeTabDocuments(closingTabs)
    }

    /// Covers the window with every open tab as a card, the sides on screen captured first.
    func presentTabOverview(_ overview: TabOverviewModel) {
        overview.currentLayout = { [weak self] in self?.layout }
        overview.present(layout: layout, vaultIdentifier: currentVaultIdentifier, previewLoader: libraryPreviewLoader)
    }

    /// The tab overview's reads and requests on this window's tabs; `dismiss` leaves the
    /// overview after a tab is shown or opened.
    func tabOverviewActions(dismiss: @escaping () -> Void) -> TabOverviewActions {
        TabOverviewActions(layout: { [weak self] in self?.layout ?? TabLayout() },
                           title: { [weak self] tab in self?.title(ofTab: tab) ?? "" },
                           showTab: { [weak self] tabID in self?.chooseTab(tabID); dismiss() },
                           closeTab: { [weak self] tabID in Task { await self?.closeTab(tabID) } },
                           closeTabAndWait: { [weak self] tabID in await self?.closeTab(tabID) },
                           closeOtherTabs: { [weak self] tabID in Task { await self?.closeOtherTabs(keeping: tabID) } },
                           togglePin: { [weak self] tabID in self?.togglePin(tabID) },
                           moveTab: { [weak self] tabID, targetTabID in self?.moveTab(tabID, toPlaceOf: targetTabID) },
                           closeAllTabs: { [weak self] in Task { await self?.closeAllUnpinnedTabs() } },
                           openInNewWindow: { [weak self] path in Task { await self?.open(path, placement: .newWindow) } },
                           openNewTab: { [weak self] in
                               guard let self else { return }
                               openNewTab(inGroup: layout.focusedGroupID)
                               dismiss()
                           })
    }
}
