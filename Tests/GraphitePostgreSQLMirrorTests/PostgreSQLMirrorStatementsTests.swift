import XCTest
import GraphiteCore
@testable import GraphitePostgreSQLMirror

/// The SQL text the mirror writes itself: quoting, and the view's property columns.
final class PostgreSQLMirrorStatementsTests: XCTestCase {
    func testIdentifiersAndLiteralsAreQuotedWhateverTheyHold() {
        XCTAssertEqual(PostgreSQLMirrorStatements.quotedIdentifier("graphite"), #""graphite""#)
        XCTAssertEqual(PostgreSQLMirrorStatements.quotedIdentifier(#"my "notes""#), #""my ""notes""""#)
        XCTAssertEqual(PostgreSQLMirrorStatements.quotedLiteral("Coordonnées"), "E'Coordonnées'")
        XCTAssertEqual(PostgreSQLMirrorStatements.quotedLiteral(#"it's a \ path"#), #"E'it''s a \\ path'"#)
        XCTAssertEqual(PostgreSQLMirrorStatements(schemaName: #"Notes "2026""#).schema, #""Notes ""2026""""#)
    }

    /// Without it a device asleep in the middle of a copy keeps the vault's lock, and another device's copy waits for ever.
    func testATransactionLeftUnfinishedEndsByItself() {
        XCTAssertEqual(PostgreSQLMirrorStatements.transactionStart, ["BEGIN", "SET LOCAL idle_in_transaction_session_timeout = '120s'"])
    }

    /// Only rows nobody has written since the renamed vault's own last copy are deleted, which its copy number tells.
    func testARenamedVaultsRowsAreDeletedOnlyWithTheNumberOfItsOwnCopy() {
        let statements = PostgreSQLMirrorStatements(schemaName: "graphite")
        XCTAssertEqual(statements.renamedVaultDeletion, #"DELETE FROM "graphite".vaults WHERE vault = $1 AND copy_number = $2 RETURNING vault"#)
        XCTAssertEqual(statements.copyNumberIncrement, """
            UPDATE "graphite".vaults SET copy_number = GREATEST(copy_number + 1, (extract(epoch FROM clock_timestamp()) * 1000000)::bigint),
              copied_at = now() WHERE vault = $1 RETURNING copy_number
            """)
        XCTAssertGreaterThan(Int64(Date.now.timeIntervalSince1970 * 1_000_000), PostgreSQLMirrorStatements.firstTimedCopyNumber)
        let deletedWithTheVault = statements.schemaCreation.filter { statement in statement.contains("ON DELETE CASCADE") }
        XCTAssertEqual(deletedWithTheVault.count, 3, "Notes and properties go with their vault, and links with their note.")
    }

    func testACopyIsOutdatedOnlyInItsOwnDatabaseAndUnderAnotherName() {
        let configuration = PostgreSQLMirrorConfiguration(host: "maps.local", databaseName: "notes", userName: "graphite")
        let copy = MirroredVaultCopy(vaultName: "Caf\u{E9}", copyNumber: 7, configuration: configuration)
        XCTAssertFalse(copy.isOutdated(byName: "Caf\u{E9}", in: configuration))
        XCTAssertTrue(copy.isOutdated(byName: "Journal", in: configuration))
        XCTAssertTrue(copy.isOutdated(byName: "Cafe\u{301}", in: configuration), "For PostgreSQL these are two names.")

        var sameDatabase = configuration
        sameDatabase.host = " maps.local "
        sameDatabase.userName = "someone else"
        XCTAssertTrue(copy.isOutdated(byName: "Journal", in: sameDatabase))
        let otherPlaces: [(inout PostgreSQLMirrorConfiguration) -> Void] = [
            { place in place.host = "other.local" }, { place in place.port = 5433 },
            { place in place.databaseName = "atlas" }, { place in place.schemaName = "maps" },
        ]
        for moveElsewhere in otherPlaces {
            var elsewhere = configuration
            moveElsewhere(&elsewhere)
            XCTAssertFalse(copy.isOutdated(byName: "Journal", in: elsewhere), "\(elsewhere)")
        }
    }

    func testPropertiesMergeAcrossVaultsByNameWhateverTheirCapitals() {
        let columns = PostgreSQLMirrorStatements.viewColumns(from: [
            MirroredPropertyColumn(propertyName: "cours", propertyType: .text, noteCount: 3),
            MirroredPropertyColumn(propertyName: "Cours", propertyType: .text, noteCount: 10),
            MirroredPropertyColumn(propertyName: "pages", propertyType: .number, noteCount: 5),
            MirroredPropertyColumn(propertyName: "Pages", propertyType: .text, noteCount: 1),
        ])
        XCTAssertEqual(columns, [
            PostgreSQLMirrorStatements.ViewColumn(columnName: "Cours", spellings: ["Cours", "cours"], type: .text),
            PostgreSQLMirrorStatements.ViewColumn(columnName: "pages", spellings: ["pages", "Pages"], type: nil),
        ], "The most used spelling names the column; types that disagree are read as text.")
    }

    func testAPropertyNamedLikeAFixedColumnIsRenamedAndATooLongNameIsLeftOut() {
        let longName = String(repeating: "é", count: 32) // 64 bytes in UTF-8
        let columns = PostgreSQLMirrorStatements.viewColumns(from: [
            MirroredPropertyColumn(propertyName: "name", propertyType: .text, noteCount: 2),
            MirroredPropertyColumn(propertyName: longName, propertyType: .text, noteCount: 9),
            MirroredPropertyColumn(propertyName: "tags", propertyType: .tags, noteCount: 7),
        ])
        XCTAssertEqual(columns.map(\.columnName), ["tags (property)", "name (property)"])
        XCTAssertEqual(columns.map(\.spellings), [["tags"], ["name"]])
    }

    /// PostgreSQL refuses an empty name, and with it the whole copy: one note with `"": text` in its properties stopped the mirror.
    func testAPropertyWithoutANameHasNoColumn() {
        XCTAssertEqual(BaseFrontmatter.entries(fromYAML: "\"\": text\npages: 3")?.map(\.key), ["", "pages"])
        let columns = PostgreSQLMirrorStatements.viewColumns(from: [
            MirroredPropertyColumn(propertyName: "", propertyType: .text, noteCount: 1),
            MirroredPropertyColumn(propertyName: "pages", propertyType: .number, noteCount: 1),
        ])
        XCTAssertEqual(columns.map(\.columnName), ["pages"])
    }

    /// No text of PostgreSQL holds a zero character, which a quoted property can write (`"a\0b"`).
    func testRowsAreSentWithoutZeroCharacters() throws {
        let written = MirroredPropertyValue.list([.text("a\0b\0\u{301}"), .text(#"C:\u0000"#), .text("é\n\"")])
        XCTAssertEqual(try MirrorJSON.encodedText(written), #"["ab\#u{301}","C:\\u0000","é\n\""]"#)
        XCTAssertEqual(try MirrorJSON.encodedText(MirroredPropertyValue.text("plain")), #""plain""#)
    }

    func testOnlyTheMostUsedPropertiesGetAColumn() {
        let manyColumns = (0..<1_200).map { number in MirroredPropertyColumn(propertyName: "property \(number)", propertyType: .text, noteCount: number) }
        let columns = PostgreSQLMirrorStatements.viewColumns(from: manyColumns)
        XCTAssertEqual(columns.count, PostgreSQLMirrorStatements.maximumPropertyColumns)
        XCTAssertEqual(columns.first?.columnName, "property 1199")
    }

    func testEachTypeIsReadSafelyAndDatesNeedInputValidation() {
        let number = PostgreSQLMirrorStatements.typedExpression(of: ["pages"], type: .number, validatesInput: true)
        XCTAssertEqual(number, "CASE WHEN jsonb_typeof(note.properties -> E'pages') = 'number' THEN (note.properties -> E'pages' #>> '{}')::double precision END")
        let date = PostgreSQLMirrorStatements.typedExpression(of: ["date"], type: .date, validatesInput: true)
        XCTAssertTrue(date.contains("pg_input_is_valid((note.properties -> E'date' #>> '{}'), 'date')"), date)
        XCTAssertEqual(PostgreSQLMirrorStatements.typedExpression(of: ["date"], type: .date, validatesInput: false), "(note.properties -> E'date' #>> '{}')",
                       "Without validation a malformed date would fail the whole query, so dates stay text.")
        let list = PostgreSQLMirrorStatements.typedExpression(of: ["Auteurs", "auteurs"], type: .multitext, validatesInput: true)
        XCTAssertTrue(list.hasPrefix("CASE jsonb_typeof(COALESCE(note.properties -> E'Auteurs', note.properties -> E'auteurs')) WHEN 'array'"), list)
    }

    func testTheViewHasTheGeometryOnlyWithPostGIS() {
        let statements = PostgreSQLMirrorStatements(schemaName: "graphite")
        let columns = [MirroredPropertyColumn(propertyName: "cours", propertyType: .text, noteCount: 1)]
        XCTAssertTrue(statements.notesWithPropertiesView(columns: columns, postGISSchema: "public", validatesInput: true).contains("note.geometry"))
        XCTAssertFalse(statements.notesWithPropertiesView(columns: columns, postGISSchema: nil, validatesInput: true).contains("geometry"))
    }
}
