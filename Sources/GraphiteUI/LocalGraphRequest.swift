import GraphiteCore

/// The sidebar can change notes or filters while the graph is being read. Only an
/// answer matching every input, including the vault and its structure version, is shown.
struct LocalGraphRequest: Equatable, Sendable {
    let structure: VaultStructureKey
    let center: String
    let filters: GraphFilterOptions
    let options: LocalGraphOptions

    @concurrent
    func neighborhood(in graph: LinkGraph) async -> LinkGraph {
        graph.localGraph(of: center, filters: filters, options: options)
    }
}
