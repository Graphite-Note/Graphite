# Graphite performance handoff

The branch `performance/graph-and-index-handoff` starts at `6a9b1e2eaf4f8ae72abd1c02206edce41973fdd3`. The audited graph and index sources are unchanged from `45702196`. This is review work. No change to app distribution, voice packages, fonts, PDF handling or the map is included.

## Local graph

The old sidebar filters the entire graph and builds incoming and outgoing dictionaries while evaluating the view. For a one-hop query centered on a visible note with no search and orphans enabled, every directly reached node has a link to the center. We can restrict the graph to these neighbors before applying the existing filters. Deeper traversals must filter first because a hidden intermediate node may break the path. The optimized path still scans the edges and nodes. It does not eliminate the initial vault graph read.

The sidebar calculates the answer off the main actor, keyed by vault, index identity, structure version, center, filters and traversal options. A canceled or stale task cannot publish a result for a different request. Until the answer to the newest request arrives, the panel keeps the last answer of the same vault on screen (`LocalGraphRequest.canStandIn(for:)`), so the canvas keeps its node positions and zoom instead of a spinner replacing it at every note or filter change. Another vault's graph never stands in. Group coloring still uses the full graph to preserve tag matches.

## Index storage

The switcher already falls back to the filename and path when their comparison keys are NULL. SQLite now omits byte-identical duplicates on insert and update. Raw filenames and folded lookup keys stay intact. No migration or forced rebuild is needed. Existing rows benefit when rewritten. Allocated SQLite pages may remain on disk for reuse.

## Reproduce on a Mac

Run from the repository root with the project's toolchain and its dependencies available.

```sh
python3 scripts/size-report.py
swift test --filter 'LocalGraphTests|LinkGraphTests|VaultComparisonKeyTests|VaultGraphTests|GraphLinkResolverTests'
swift run -c release GraphiteBenchmarks 10000
swift run -c release GraphiteBenchmarks 100000
```

The benchmark compares ordered results for five centers in the same synthetic graph. Timings exclude the initial graph read, layout and drawing. A mismatch fails the run. The original exploratory one-hop prototype took 28 ms versus 817 ms median for five centers at 100,000 notes. This version also handles the sidebar switches. Machine load and the choice of centers affect both times.

In the original disk experiment, two compacted copies of the synthetic index measured 98,451,456 and 93,548,544 bytes. All 100,000 effective key pairs agreed. This measures a synthetic cache, with no prediction of immediate space reclaimed on a real device.

## Review boundaries

The affected contracts are G-02 (ordered graph inputs to layout), G-03 (tag and unresolved targets), ST-11 (graph preferences), IX-01 and IX-02 (disposable index and schema), and N-13 (quick switcher). Rendering, tap actions, preferences, migration identifiers and ranking are unchanged.

Section 11 review, by question number

- 1–4, 6–9, 13–15 and 19–20. The request is a small value and the answer is derived from the existing graph. Core owns traversal. Tests compare the ordered graph against the prior implementation. No new workspace state, identity shortcuts or file formats.
- 5 and 28–30. The existing sidebar owns one SwiftUI task per request. Pure neighborhood work uses the concurrent executor. Cancellation suppresses stale publication. A running traversal can still finish before cancellation takes effect. The existing workspace and color-group dependencies remain.
- 22–27 and 31–33. No new ambient settings, clock in production, network, imports outside the layer, persisted settings or test switches. The benchmark owns its timing. The database change uses the existing prepared statement.
- 35, 37 and 38. Core tests cover the old and new results side by side. The index test checks effective UTF-8 bytes on insert and update. This is a performance comparison with an existing reference implementation. No behavior was moved out of the reference implementation. Platform interaction remains unverified.
- 10–12, 16–18, 21, 34 and 36 are untouched.

Before release, verify rapid note switching, filter toggles, switching vaults, and late completions in the running app on Mac and iPad. Check responsive drawing and memory on a physical iPad. The command-line benchmark cannot validate those behaviors.

## Final verification on 2026-12-18

An isolated Release build with the repository's Core, Index and benchmark sources and local dependencies passed all 28 selected XCTest cases (22 Core and 6 Index). These include LocalGraphTests, LinkGraphTests, GraphFilterOperatorsTests, VaultComparisonKeyTests, VaultTagsAndPropertiesTests, VaultGraphTests and GraphLinkResolverTests. The comparison loops exercised 608 combinations of graph inputs. SwiftUI source parsing and the repository size report passed. GraphiteUI was not built or run.

The end-to-end synthetic index benchmark built 100,000 records and a graph of 100,001 nodes and 199,999 links. The median of five neighborhood computations on that graph fell from 734.54 ms to 25.48 ms with identical ordered outputs. The initial full graph read still took 3.38 seconds. These figures describe the local computation on this Mac, not total panel opening time.
