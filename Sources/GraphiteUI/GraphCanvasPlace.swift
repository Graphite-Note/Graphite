import Foundation
import GraphiteCore

/// What a graph shows of the vault: the vault, the filters, and for a local graph its note and depth. While it stays the
/// same, a graph that changed with the vault's files leaves the zoom and position as the person set them.
struct GraphCanvasSubject: Equatable {
    var vaultIdentifier: UUID?
    var filters = GraphFilterOptions()
    /// The local graph's note, and how far around it the graph goes; nil for the whole graph.
    var center: String?
    var localOptions: LocalGraphOptions?
}

/// Where the graph view was left: its zoom and position, what it kept in sight, and the
/// center request it already followed. The whole graph's tab keeps it while other tabs are
/// in front, so the graph comes back as the person left it rather than fitted again.
struct GraphCanvasPlace: Equatable {
    /// What the view keeps in sight while the layout moves.
    enum Framing: Equatable {
        /// Every node, fitted again as the layout moves.
        case allNodes
        /// One node in the middle, as a note's local graph asks.
        case node(String)
        /// Where the person moved or zoomed to.
        case free
    }

    var viewport: GraphViewport
    var framing: Framing
    /// The last center request the view followed, so that coming back to the graph does not
    /// center on it again.
    var servedCenterRequest: GraphCenterRequest?
    /// What the graph showed when it was left here; nil before it showed anything.
    var subject: GraphCanvasSubject?

    /// The whole graph, fitted as it settles.
    static let wholeGraph = GraphCanvasPlace(viewport: GraphViewport(), framing: .allNodes, servedCenterRequest: nil)

    /// Where the view goes on from as another graph takes the place of the one shown: all nodes are fitted again after
    /// another filter or note, and the view stays where it is when only the vault's files changed.
    func whenTheGraphChanges(from shownSubject: GraphCanvasSubject?, to subject: GraphCanvasSubject) -> GraphCanvasPlace {
        guard shownSubject != subject else { return self }
        var place = self
        place.framing = .allNodes
        return place
    }

    /// Where the view goes on from as the graph is shown again, maybe with a filter chosen meanwhile.
    func whenShownAgain(for subject: GraphCanvasSubject) -> GraphCanvasPlace {
        whenTheGraphChanges(from: self.subject, to: subject)
    }

    /// Where the view starts: on the node of a center request it has not followed yet, else
    /// where it was kept, else the whole graph.
    static func starting(from kept: GraphCanvasPlace?, centerRequest: GraphCenterRequest?) -> GraphCanvasPlace {
        let place = kept ?? wholeGraph
        guard let centerRequest, centerRequest != place.servedCenterRequest else { return place }
        return GraphCanvasPlace(viewport: place.viewport, framing: .node(centerRequest.identifier), servedCenterRequest: centerRequest)
    }
}
