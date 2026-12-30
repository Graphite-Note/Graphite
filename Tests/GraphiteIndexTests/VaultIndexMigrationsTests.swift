/**
 * File: VaultIndexMigrationsTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The shape of the index database: the migrations it records, its full-text tokenizer, the
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 30/12/2026
 */

import XCTest
import GRDB
import GraphiteCore
@testable import GraphiteIndex

/// The shape of the index database: the migrations it records, its full-text tokenizer, the
/// tables and columns they leave, and the SQL function a search calls.
final class VaultIndexMigrationsTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("VaultIndexMigrationsTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory) // Best-effort removal of a temporary folder.
    }

    private static let migrationIdentifiers = [
        "inventory-and-links-1", "bounded-update-lookups-2", "filename-search-and-row-identities-3",
        "vault-path-markdown-link-targets-4", "base-properties-and-creation-dates-5", "unicode-name-keys-6",
        "search-whole-note-text-7", "case-folded-link-keys-8", "markdown-link-written-targets-9", "unreadable-canvas-state-10",
        "finished-scan-fact-11", "natural-file-name-order-12", "pdf-section-links-13", "code-in-link-aliases-14",
        "capitalized-tags-and-aliases-15", "empty-frontmatter-16", "property-links-to-escaped-names-17",
        "trimmed-link-targets-18", "properties-by-note-and-name-19", "links-above-tables-20",
        "links-above-tables-21", "aliases-and-tags-as-written-22", "words-of-two-scripts-23",
        "links-in-footnotes-24", "pictures-in-links-25", "unread-notes-26", "remembered-bases-27",
        "fences-and-relative-links-28", "composed-texts-29",
    ]

    private func recordedMigrations(in index: VaultIndex) async throws -> [String] {
        try await index.databasePool.read { database in
            try String.fetchAll(database, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid")
        }
    }

    func testANewDatabaseRecordsEveryMigrationInOrder() async throws {
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))

        let recorded = try await recordedMigrations(in: index)

        XCTAssertEqual(recorded, Self.migrationIdentifiers)
    }

    func testOpeningAMigratedDatabaseAgainChangesNothing() async throws {
        let databaseURL = directory.appendingPathComponent("index.sqlite")
        let firstIndex = try VaultIndex(databaseURL: databaseURL)
        let firstSchema = try await schemaDescription(of: firstIndex)

        let reopened = try VaultIndex(databaseURL: databaseURL)

        let reopenedMigrations = try await recordedMigrations(in: reopened)
        let reopenedSchema = try await schemaDescription(of: reopened)
        XCTAssertEqual(reopenedMigrations, Self.migrationIdentifiers)
        XCTAssertEqual(reopenedSchema, firstSchema)
    }

    /// An index made by the version before holds `[[Note | shown]]` with the target "Note ", which reaches no file: those
    /// notes, and no others, are read again.
    func testAnIndexFromTheVersionBeforeReadsNotesWithSpacedLinkTargetsAgain() async throws {
        let vault = directory.appendingPathComponent("Vault", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        for (name, text) in ["Note.md": "a note", "Spaced.md": "[[Note | shown]]", "Plain.md": "[[Note]]",
                             "Property.md": "---\nrelated: \"[[Note | shown]]\"\n---\n"] {
            try Data(text.utf8).write(to: vault.appendingPathComponent(name))
        }
        let databaseURL = directory.appendingPathComponent("index.sqlite")
        let previous = try VaultIndex(databaseURL: databaseURL)
        _ = try await previous.reconcile(root: vault)
        try await previous.databasePool.write { database in
            try database.execute(sql: """
                UPDATE links SET target = 'Note ', folded_target = 'note ' WHERE source = 'Spaced.md';
                UPDATE property_links SET target = 'Note ', folded_target = 'note ' WHERE path = 'Property.md';
                DELETE FROM grdb_migrations WHERE identifier = 'trimmed-link-targets-18';
                """)
        }

        let index = try VaultIndex(databaseURL: databaseURL)
        let marked = try await index.databasePool.read { database in
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE size = -1 ORDER BY path")
        }
        XCTAssertEqual(marked, ["Property.md", "Spaced.md"])

        _ = try await index.reconcile(root: vault)
        let backlinks = try await index.backlinks(to: VaultPath("Note.md"))
        XCTAssertEqual(backlinks.map(\.rawValue), ["Plain.md", "Spaced.md"])
        let propertyTargets = try await index.databasePool.read { database in try String.fetchAll(database, sql: "SELECT target FROM property_links") }
        XCTAssertEqual(propertyTargets, ["Note"])
    }

    func testTheSearchTableUsesTheDiacriticFoldingUnicodeTokenizer() async throws {
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))

        let statement = try await index.databasePool.read { database in
            try String.fetchOne(database, sql: "SELECT sql FROM sqlite_master WHERE name = 'search'")
        }

        let createStatement = try XCTUnwrap(statement)
        XCTAssertTrue(createStatement.contains("fts5(path, title, body, tokenize='unicode61 remove_diacritics 2')"), createStatement)
    }

    func testTheTablesHoldTheseColumnsAndIndexes() async throws {
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))

        let schema = try await schemaDescription(of: index)

        XCTAssertEqual(schema.columnsByTable, [
            "files": ["path", "basename", "title", "size", "modified", "generation", "contentIndexed", "created",
                      "path_key", "name_key", "folded_path", "folded_name", "sort_name"],
            "links": ["source", "target", "isWiki", "isEmbed", "folded_target"],
            "aliases": ["alias", "path", "folded_alias"],
            "tags": ["tag", "path"],
            "headings": ["heading", "path"],
            "properties": ["path", "position", "key", "node"],
            "property_links": ["path", "target", "folded_target"],
        ])
        XCTAssertEqual(schema.indexNames, [
            "aliases_folded_alias", "aliases_name", "aliases_path", "files_basename", "files_folded_name", "files_folded_path", "files_sort_name",
            "files_unread_notes", "headings_path", "links_folded_target", "links_source", "links_target", "properties_key_path_node",
            "property_links_folded_target", "property_links_path", "property_links_target", "tags_name", "tags_path",
        ])
    }

    func testTheRegularExpressionFunctionReadsItsCaseFromTheArgumentPrefix() async throws {
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))

        let results = try await index.databasePool.read { database in
            try [
                Bool.fetchOne(database, sql: "SELECT graphite_regexp('c:a+b', 'xaab')"),
                Bool.fetchOne(database, sql: "SELECT graphite_regexp('c:A+B', 'xaab')"),
                Bool.fetchOne(database, sql: "SELECT graphite_regexp('i:A+B', 'xaab')"),
                Bool.fetchOne(database, sql: "SELECT graphite_regexp('i:z', 'xaab')"),
            ]
        }

        XCTAssertEqual(results, [true, false, true, false])
        XCTAssertEqual(RegularExpressionFunction.argument(pattern: "a+b", isCaseSensitive: true), "c:a+b")
        XCTAssertEqual(RegularExpressionFunction.argument(pattern: "a+b", isCaseSensitive: false), "i:a+b")
    }

    /// An index made before links with code in their alias were links reads the notes that may hold one again, and no others.
    func testNotesWithCodeInALinksAliasAreReadAgainOnce() async throws {
        let databaseURL = directory.appendingPathComponent("index.sqlite")
        let index = try VaultIndex(databaseURL: databaseURL)
        try await index.update([
            ("Code.md", "See [[Plan|the `plan`]]."), ("Tag.md", "See [[Plan|<i>plan</i>]]."), ("Plain.md", "See [[Plan|the plan]]."),
        ].map { path, text in
            IndexedFile(path: try VaultPath(path), size: text.utf8.count, modified: .distantPast, markdown: text)
        }, generation: "test")
        try await index.databasePool.write { database in
            try database.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'code-in-link-aliases-14'")
        }

        let migratedIndex = try VaultIndex(databaseURL: databaseURL)

        let pathsToRead = try await migratedIndex.databasePool.read { database in
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE size = -1 ORDER BY path")
        }
        XCTAssertEqual(pathsToRead, ["Code.md", "Tag.md"])
    }

    /// Prints how long `composed-texts-29`, which reads every indexed text once, takes at the first start after the update. The
    /// time depends on the machine and the build, so nothing is asserted about it.
    func testTheTimeOfTheComposedTextsMigrationIsPrinted() async throws {
        let databaseURL = directory.appendingPathComponent("index.sqlite")
        let index = try VaultIndex(databaseURL: databaseURL)
        let text = String(repeating: "The quick brown fox reads a lecture note about charge sharing, then links [[Plan]].\n", count: 48)
        let textWithMarksApart = text + "한글 мой".decomposedStringWithCanonicalMapping
        let noteCount = 5_000
        // The migration reads the `search` table alone, so the made-up notes go straight into it.
        try await index.databasePool.write { database in
            let insertion = try database.cachedStatement(sql: "INSERT INTO search(rowid, path, title, body) VALUES (?, ?, ?, ?)")
            for number in 1...noteCount {
                try insertion.execute(arguments: [number, "Note \(number).md", "Note \(number)", number.isMultiple(of: 100) ? textWithMarksApart : text])
            }
            try database.execute(sql: "DROP TABLE composed_texts")
            try database.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'composed-texts-29'")
        }

        let start = ContinuousClock.now
        let migratedIndex = try VaultIndex(databaseURL: databaseURL)
        let milliseconds = (ContinuousClock.now - start) / .milliseconds(1)

        print("composed-texts-29 over \(noteCount) notes of \(text.utf8.count) bytes, one in 100 with marks apart, the index opened "
            + "included: \(Int(milliseconds)) ms")
        let composedCount = try await migratedIndex.databasePool.read { database in try Int.fetchOne(database, sql: "SELECT count(*) FROM composed_texts") }
        XCTAssertEqual(composedCount, noteCount / 100)
    }

    /// An index made before `Tags` and `Aliases` were read reads the notes that write them so again, and no others.
    func testNotesWithCapitalizedTagsOrAliasesAreReadAgainOnce() async throws {
        let databaseURL = directory.appendingPathComponent("index.sqlite")
        let index = try VaultIndex(databaseURL: databaseURL)
        try await index.update([
            ("Capital.md", "---\nTags: [course]\n---\n"), ("Alias.md", "---\nALIASES: Nickname\n---\n"), ("Usual.md", "---\ntags: [course]\n---\n"),
        ].map { path, text in
            IndexedFile(path: try VaultPath(path), size: text.utf8.count, modified: .distantPast, markdown: text)
        }, generation: "test")
        try await index.databasePool.write { database in
            try database.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'capitalized-tags-and-aliases-15'")
        }

        let migratedIndex = try VaultIndex(databaseURL: databaseURL)

        let pathsToRead = try await migratedIndex.databasePool.read { database in
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE size = -1 ORDER BY path")
        }
        XCTAssertEqual(pathsToRead, ["Alias.md", "Capital.md"])
    }

    /// An index made while an empty frontmatter ran on to a divider reads the notes that start with one again, and no others.
    func testNotesThatStartWithAnEmptyFrontmatterAreReadAgainOnce() async throws {
        let databaseURL = directory.appendingPathComponent("index.sqlite")
        let index = try VaultIndex(databaseURL: databaseURL)
        try await index.update([
            ("Empty.md", "---\n---\n# Lecture\n\n---\n"), ("Windows.md", "---\r\n---\r\nText\r\n---\r\n"), ("Usual.md", "---\na: 1\n---\nText\n\n---\n"),
            ("Divider.md", "Text\n\n---\n\n---\n"),
        ].map { path, text in
            IndexedFile(path: try VaultPath(path), size: text.utf8.count, modified: .distantPast, markdown: text)
        }, generation: "test")
        try await index.databasePool.write { database in
            try database.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'empty-frontmatter-16'")
        }

        let migratedIndex = try VaultIndex(databaseURL: databaseURL)

        let pathsToRead = try await migratedIndex.databasePool.read { database in
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE size = -1 ORDER BY path")
        }
        XCTAssertEqual(pathsToRead, ["Empty.md", "Windows.md"])
    }

    func testNotesWithAPropertyLinkToAnEscapedNameAreReadAgainOnce() async throws {
        let databaseURL = directory.appendingPathComponent("index.sqlite")
        let index = try VaultIndex(databaseURL: databaseURL)
        try await index.update([
            ("Cover.md", "---\nbanner: \"![](Photo%20%233.png)\"\n---\n"), ("Listed.md", "---\nsources:\n  - \"[report](100%25.pdf)\"\n---\n"),
            ("Usual.md", "---\nbanner: \"![](Photo%203.png)\"\nup: \"[[Cover]]\"\n---\n"), ("Text.md", "![](Photo%20%233.png)\n"),
        ].map { path, text in
            IndexedFile(path: try VaultPath(path), size: text.utf8.count, modified: .distantPast, markdown: text)
        }, generation: "test")
        try await index.databasePool.write { database in
            try database.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'property-links-to-escaped-names-17'")
        }

        let migratedIndex = try VaultIndex(databaseURL: databaseURL)

        let pathsToRead = try await migratedIndex.databasePool.read { database in
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE size = -1 ORDER BY path")
        }
        XCTAssertEqual(pathsToRead, ["Cover.md", "Listed.md"])
    }

    func testNotesWithALinkAndATableAreReadAgainOnce() async throws {
        let databaseURL = directory.appendingPathComponent("index.sqlite")
        let index = try VaultIndex(databaseURL: databaseURL)
        try await index.update([
            ("Above.md", "See [t](T.md)\n| a |\n| --- |\n| 1 |\n"), ("Aligned.md", "[t](T.md)\na | b\n:-: | :-:\n"),
            ("Table.md", "[[T]]\n| a |\n| --- |\n"), ("Usual.md", "See [t](T.md)\n\n---\n"),
            ("Lazy.md", "> [t](T.md)\n> a | b\n-|-\n"), ("Reference.md", "[t][r]\n| a |\n| --- |\n\n[r]: T.md\n"),
            ("Quoted.md", "> [t](T.md)\r\n> | a |\r\n> | --- |\r\n"),
        ].map { path, text in
            IndexedFile(path: try VaultPath(path), size: text.utf8.count, modified: .distantPast, markdown: text)
        }, generation: "test")
        try await index.databasePool.write { database in
            try database.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'links-above-tables-21'")
        }

        let migratedIndex = try VaultIndex(databaseURL: databaseURL)

        let pathsToRead = try await migratedIndex.databasePool.read { database in
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE size = -1 ORDER BY path")
        }
        XCTAssertEqual(pathsToRead, ["Above.md", "Aligned.md", "Lazy.md", "Quoted.md", "Reference.md"])
    }

    /// An index made while YAML 1.1 read the aliases reads the notes whose alias or tag it changed again, and no others.
    func testNotesWithAnAliasLikeANumberOrADateAreReadAgainOnce() async throws {
        let databaseURL = directory.appendingPathComponent("index.sqlite")
        let index = try VaultIndex(databaseURL: databaseURL)
        try await index.update([
            ("Date.md", "---\naliases:\n  - Exam\n  - 2026-12-22\n---\n"), ("Bond.md", "---\nAlias: 007\n---\n"),
            ("Norway.md", "---\naliases: [Norge, No]\n---\n"), ("Usual.md", "---\naliases: [Norge, Week 3]\ntags: [course]\nyear: 2026\n---\n"),
            ("Spaced.md", "---\naliases: [\" Book \"]\n---\n"), ("Year.md", "---\ntags: [2026, 0]\naliases: [1st draft, 3D]\n---\n"),
        ].map { path, text in
            IndexedFile(path: try VaultPath(path), size: text.utf8.count, modified: .distantPast, markdown: text)
        }, generation: "test")
        try await index.databasePool.write { database in
            try database.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'aliases-and-tags-as-written-22'")
        }

        let migratedIndex = try VaultIndex(databaseURL: databaseURL)

        let pathsToRead = try await migratedIndex.databasePool.read { database in
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE size = -1 ORDER BY path")
        }
        XCTAssertEqual(pathsToRead, ["Bond.md", "Date.md", "Norway.md", "Spaced.md"])
    }

    /// An index made before the links of every footnote were read reads the notes with a footnote again, the canvases, whose
    /// cards may hold one, and no others.
    func testNotesWithAFootnoteAreReadAgainOnce() async throws {
        let databaseURL = directory.appendingPathComponent("index.sqlite")
        let index = try VaultIndex(databaseURL: databaseURL)
        try await index.update([
            ("Link.md", "Text[^1]\n\n[^1]: [Paper](Paper.pdf)\n"), ("Paragraphs.md", "Text[^a]\n\n[^a]: First.\n\n    See [[Plan]].\n"),
            ("Inline.md", "Text^[See [[Plan]].]\n"), ("Reference.md", "[Plan][p]\n\n[p]: Plan.md\n"),
            ("Board.canvas", "{\"nodes\":[],\"edges\":[]}"),
        ].map { path, text in
            IndexedFile(path: try VaultPath(path), size: text.utf8.count, modified: .distantPast, markdown: text)
        }, generation: "test")
        try await index.databasePool.write { database in
            try database.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'links-in-footnotes-24'")
        }

        let migratedIndex = try VaultIndex(databaseURL: databaseURL)

        let pathsToRead = try await migratedIndex.databasePool.read { database in
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE size = -1 ORDER BY path")
        }
        XCTAssertEqual(pathsToRead, ["Board.canvas", "Link.md", "Paragraphs.md"])
    }

    /// An index made before a link's picture was an embed, and `[[Smith]](p.12)` a Wikilink, reads the notes that may hold one
    /// again, and no others.
    func testNotesWithAPictureInALinkAreReadAgainOnce() async throws {
        let databaseURL = directory.appendingPathComponent("index.sqlite")
        let index = try VaultIndex(databaseURL: databaseURL)
        try await index.update([
            ("Badge.md", "[![[Plate.png]]](https://example.com)\n"), ("Words.md", "[See ![[Plate.png|200]] here](Plates.md)\n"),
            ("Reference.md", "[See ![[Plate.png]]][site]\n\n[site]: https://example.com\n"),
            ("Cited.md", "[[Smith 2020]](p.12)\n"), ("Usual.md", "[The plates](Plates.md) and ![[Plate.png]]\n"), ("Task.md", "- [ ] ![[Plate.png]]\n"),
        ].map { path, text in
            IndexedFile(path: try VaultPath(path), size: text.utf8.count, modified: .distantPast, markdown: text)
        }, generation: "test")
        try await index.databasePool.write { database in
            try database.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'pictures-in-links-25'")
        }

        let migratedIndex = try VaultIndex(databaseURL: databaseURL)

        let pathsToRead = try await migratedIndex.databasePool.read { database in
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE size = -1 ORDER BY path")
        }
        XCTAssertEqual(pathsToRead, ["Badge.md", "Cited.md", "Reference.md", "Words.md"])
    }

    /// A database as the first release of the index made it: only the first migration applied.
    func testADatabaseFromTheFirstMigrationIsBroughtToTheCurrentSchemaAndEmptied() async throws {
        let databaseURL = directory.appendingPathComponent("index.sqlite")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let firstReleaseQueue = try DatabaseQueue(path: databaseURL.path)
        var firstReleaseMigrator = DatabaseMigrator()
        firstReleaseMigrator.registerMigration("inventory-and-links-1") { database in
            try database.execute(sql: """
                CREATE TABLE files (
                  path TEXT PRIMARY KEY, basename TEXT NOT NULL, title TEXT NOT NULL,
                  size INTEGER NOT NULL, modified REAL NOT NULL, generation TEXT NOT NULL,
                  contentIndexed INTEGER NOT NULL DEFAULT 0
                );
                CREATE INDEX files_basename ON files(basename COLLATE NOCASE);
                CREATE VIRTUAL TABLE search USING fts5(path, title, body, tokenize='unicode61 remove_diacritics 2');
                CREATE TABLE links (source TEXT NOT NULL, target TEXT NOT NULL, isWiki INTEGER NOT NULL, isEmbed INTEGER NOT NULL);
                CREATE INDEX links_source ON links(source);
                CREATE INDEX links_target ON links(target COLLATE NOCASE);
                CREATE TABLE aliases (alias TEXT NOT NULL, path TEXT NOT NULL);
                CREATE INDEX aliases_name ON aliases(alias COLLATE NOCASE);
                CREATE TABLE tags (tag TEXT NOT NULL, path TEXT NOT NULL);
                CREATE INDEX tags_name ON tags(tag COLLATE NOCASE);
                CREATE TABLE headings (heading TEXT NOT NULL, path TEXT NOT NULL);
                """)
        }
        try firstReleaseMigrator.migrate(firstReleaseQueue)
        try await firstReleaseQueue.write { database in
            try database.execute(sql: "INSERT INTO files(path, basename, title, size, modified, generation, contentIndexed) VALUES ('Old.md', 'Old.md', 'Old', 3, 0, 'g', 1)")
            try database.execute(sql: "INSERT INTO search(rowid, path, title, body) VALUES (1, 'Old.md', 'Old', 'old text')")
            try database.execute(sql: "INSERT INTO links(source, target, isWiki, isEmbed) VALUES ('Old.md', 'Other', 1, 0)")
        }
        try firstReleaseQueue.close()

        let index = try VaultIndex(databaseURL: databaseURL)

        let migrations = try await recordedMigrations(in: index)
        XCTAssertEqual(migrations, Self.migrationIdentifiers)
        let counts = try await index.databasePool.read { database in
            try ["files", "search", "links"].map { table in try Int.fetchOne(database, sql: "SELECT count(*) FROM \(table)") }
        }
        XCTAssertEqual(counts, [0, 0, 0], "The fourth migration empties the cache; the next scan rebuilds it from the vault.")
        let schema = try await schemaDescription(of: index)
        XCTAssertEqual(schema.columnsByTable["files"], ["path", "basename", "title", "size", "modified", "generation", "contentIndexed", "created",
                                                         "path_key", "name_key", "folded_path", "folded_name", "sort_name"])
    }

    /// The rows of an index from before the properties were sorted by note stay, without reading the notes again.
    func testAnOlderIndexKeepsItsPropertiesWhenTheyAreSortedByNote() async throws {
        let databaseURL = directory.appendingPathComponent("index.sqlite")
        var olderIndex: VaultIndex? = try VaultIndex(databaseURL: databaseURL)
        for (path, markdown) in [("B.md", "---\nstatus: open\nCity: Bern\n---\n"), ("A.md", "---\ncity: Basel\n---\n")] {
            try await olderIndex?.update([IndexedFile(path: try VaultPath(path), size: 1, modified: .now, markdown: markdown)], generation: "older")
        }
        olderIndex = nil
        let olderQueue = try DatabaseQueue(path: databaseURL.path)
        let propertiesQuery = "SELECT path || ' ' || position || ' ' || key || ' ' || node FROM properties ORDER BY path, position"
        let olderRows = try await olderQueue.write { database in
            try database.execute(sql: """
                CREATE TABLE older (path TEXT NOT NULL, position INTEGER NOT NULL, key TEXT NOT NULL, node TEXT NOT NULL);
                INSERT INTO older SELECT * FROM properties ORDER BY path DESC, position;
                DROP TABLE properties;
                ALTER TABLE older RENAME TO properties;
                CREATE INDEX properties_path ON properties(path);
                CREATE INDEX properties_key ON properties(key COLLATE NOCASE);
                DELETE FROM grdb_migrations WHERE identifier = 'properties-by-note-and-name-19';
                """)
            return try String.fetchAll(database, sql: propertiesQuery)
        }
        try olderQueue.close()

        let index = try VaultIndex(databaseURL: databaseURL)

        let rows = try await index.databasePool.read { database in try String.fetchAll(database, sql: propertiesQuery) }
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows, olderRows)
        let usages = try await index.propertyUsages()
        XCTAssertEqual(usages.map(\.key), ["city", "status"])
        XCTAssertEqual(usages.map(\.fileCount), [2, 1])
        let newSchema = try await schemaDescription(of: index)
        let freshSchema = try await schemaDescription(of: VaultIndex(databaseURL: directory.appendingPathComponent("fresh.sqlite")))
        XCTAssertEqual(newSchema, freshSchema)
    }

    // MARK: Helpers

    private struct SchemaDescription: Equatable {
        var columnsByTable: [String: [String]]
        var indexNames: [String]
    }

    private func schemaDescription(of index: VaultIndex) async throws -> SchemaDescription {
        try await index.databasePool.read { database in
            var columnsByTable: [String: [String]] = [:]
            for table in ["files", "links", "aliases", "tags", "headings", "properties", "property_links"] {
                columnsByTable[table] = try Row.fetchAll(database, sql: "PRAGMA table_info(\(table))").map { row in row["name"] as String }
            }
            let indexNames = try String.fetchAll(database, sql: "SELECT name FROM sqlite_master WHERE type = 'index' AND name NOT LIKE 'sqlite_%' ORDER BY name")
            return SchemaDescription(columnsByTable: columnsByTable, indexNames: indexNames)
        }
    }
}
