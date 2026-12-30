/**
 * File: BacklinkSourceBatches.swift
 * ---------------------------------
 * Layer: Index
 * Description: The notes linking to any of many files, read together for a folder's move, and the query of link rows
 *              that one file's backlinks share with it.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 30/12/2026
 */

import GRDB
import GraphiteCore

extension VaultIndex {
    /// A wikilink with code or HTML in its alias is a link now (HUNT-648), which an index made before does not have: a rename
    /// would go on leaving it out. Only the notes that may hold one, and the canvases, whose text is not kept for search, are
    /// read again on the next scan.
    static func registerCodeInAliasesMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("code-in-link-aliases-14") { database in
            try database.execute(sql: """
                UPDATE files SET size = -1 WHERE path LIKE '%.canvas'
                  OR rowid IN (SELECT rowid FROM search WHERE body LIKE '%[[%|%`%]]%' OR body LIKE '%[[%|%<%]]%')
                """)
        }
    }

    /// `Tags` and `Aliases` are read whatever their capitals now (HUNT-687): the notes that write them so are read again on
    /// the next scan, and no others.
    static func registerCapitalizedListPropertiesMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("capitalized-tags-and-aliases-15") { database in
            try database.execute(sql: """
                UPDATE files SET size = -1 WHERE path IN (
                  SELECT path FROM properties WHERE key COLLATE NOCASE IN ('aliases', 'alias', 'tags', 'tag')
                    AND key NOT IN ('aliases', 'alias', 'tags', 'tag'))
                """)
        }
    }

    /// An empty frontmatter ends at its second line now (HUNT-706), not at a divider further down: the notes that start with
    /// one, whose text above the divider was not indexed as text, are read again on the next scan, and no others.
    static func registerEmptyFrontmatterMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("empty-frontmatter-16") { database in
            try database.execute(sql: """
                UPDATE files SET size = -1 WHERE rowid IN (
                  SELECT rowid FROM search WHERE substr(replace(substr(body, 1, 9), char(13), ''), 1, 7)
                    IN ('---' || char(10) || '---', '---' || char(10) || '...'))
                """)
        }
    }

    /// A Markdown link in a property to a file with `#` or `%` in its name keeps that name now (HUNT-853), where the index had
    /// the part before the `#`: the notes with such a link are read again on the next scan, and no others.
    static func registerPropertyLinksToEscapedNamesMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("property-links-to-escaped-names-17") { database in
            try database.execute(sql: """
                UPDATE files SET size = -1 WHERE path IN (
                  SELECT path FROM properties WHERE instr(node, '](') > 0 AND (instr(node, '%23') > 0 OR instr(node, '%25') > 0))
                """)
        }
    }

    /// The Markdown links of a paragraph with a table right under it are links now (HUNT-947), first where the table is written
    /// plainly, then also where its rows are indented differently or leave their quote or list. An index made before does not
    /// have them: the notes with a Markdown link or a link definition and a table are read again on the next scan, and no others.
    static func registerLinksAboveTablesMigrations(in migrator: inout DatabaseMigrator) {
        for identifier in ["links-above-tables-20", "links-above-tables-21"] {
            migrator.registerMigration(identifier) { database in
                // The row under a table's header has a dash or a colon beside a `|`, once the spaces are gone.
                try database.execute(sql: """
                    UPDATE files SET size = -1 WHERE rowid IN (
                      SELECT rowid FROM (
                        SELECT rowid, replace(replace(body, ' ', ''), char(9), '') AS unspaced FROM search
                        WHERE (instr(body, '](') > 0 OR instr(body, ']:') > 0) AND instr(body, '|') > 0)
                      WHERE instr(unspaced, '|-') > 0 OR instr(unspaced, '|:') > 0 OR instr(unspaced, '-|') > 0 OR instr(unspaced, ':|') > 0)
                    """)
            }
        }
    }

    /// Aliases and tags are kept as they are written now, where the date `2026-12-22` was left out and `No`, `007` and `12:30`
    /// were kept as false, 7 and 750, and an alias kept the spaces around it. The notes with an alias or a tag that YAML 1.1
    /// may read so are read again on the next scan, and no others: a year (`2026`) was kept as written, and `1st draft` is text.
    static func registerAliasesAsWrittenMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("aliases-and-tags-as-written-22") { database in
            // Digits with the signs and letters of a date, a time or an exponent, or `0x1F`; no whole number written plainly.
            try database.execute(sql: """
                UPDATE files SET size = -1 WHERE path IN (
                  SELECT properties.path FROM properties
                    JOIN json_tree(CASE WHEN json_valid(properties.node) THEN properties.node ELSE '{}' END) AS item
                  WHERE properties.key COLLATE NOCASE IN ('aliases', 'alias', 'tags', 'tag') AND item.key = 'text' AND (
                    lower(item.atom) IN ('yes', 'no', 'on', 'off', 'true', 'false', '.inf', '+.inf', '-.inf', '.nan')
                    OR trim(item.atom) <> item.atom OR item.atom GLOB '0[xob][0-9a-fA-F]*' OR item.atom GLOB '[-+]0[xob][0-9a-fA-F]*'
                    OR (item.atom GLOB '[-+.0-9]*' AND item.atom NOT GLOB '*[^-+.:_ 0-9eEtTzZ]*'
                      AND NOT (item.atom NOT GLOB '*[^0-9]*' AND item.atom NOT GLOB '0?*' AND length(item.atom) < 19))))
                """)
        }
    }

    /// The links and tags of a footnote that is one link, and of a footnote's later paragraphs, are read now. An index made
    /// before does not have them: the notes with a footnote's definition, and the canvases, whose text is not kept for search,
    /// are read again on the next scan, and no others.
    static func registerLinksInFootnotesMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("links-in-footnotes-24") { database in
            try database.execute(sql: """
                UPDATE files SET size = -1 WHERE path LIKE '%.canvas'
                  OR rowid IN (SELECT rowid FROM search WHERE instr(body, '[^') > 0 AND instr(body, ']:') > 0)
                """)
        }
    }

    /// The picture of a link (`[![[Plate.png]]](https://example.com)`) is an embed of its note now, and `[[Smith 2020]](p.12)` a
    /// Wikilink. An index made before does not have them: the notes with an embed and an inline or labelled link's end after it,
    /// and those with parentheses right after a Wikilink, are read again on the next scan, and no others. The canvases are read
    /// again by the migration before.
    static func registerPicturesInLinksMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("pictures-in-links-25") { database in
            try database.execute(sql: """
                UPDATE files SET size = -1 WHERE rowid IN (SELECT rowid FROM search WHERE instr(body, ']](') > 0
                  OR (instr(body, '![[') > 0 AND (instr(substr(body, instr(body, '![[')), '](') > 0 OR instr(body, ']]][') > 0)))
                """)
        }
    }

    /// A Markdown link's relative path (`../Note.md`) means its own file alone, and a comment or a formula in a list item no
    /// longer makes code of the text below it. An index made before has the links as they were read then: the notes that may
    /// hold such a link or such a fence are read again on the next scan, and no others. The canvases are read again too.
    static func registerFencesAndRelativeLinksMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("fences-and-relative-links-28") { database in
            try database.execute(sql: """
                UPDATE files SET size = -1 WHERE path LIKE '%.canvas'
                  OR rowid IN (SELECT rowid FROM search
                        WHERE (instr(body, './') > 0 AND instr(body, '](') + instr(body, ']:') > 0)
                           OR ((instr(body, '%%') > 0 OR instr(body, '$$') > 0) AND instr(body, '```') + instr(body, '~~~') > 0))
                """)
        }
    }

    /// The notes with a link that reaches any of `destinations`, read in one pass for a folder's move: each written
    /// target is resolved once per folder and link kind, however many of the destinations it might name. Asked file by
    /// file, a folder of 3,210 notes in a vault of 32,000 took about three minutes before anything moved (2026-12-14).
    static func backlinkSources(toAnyOf destinations: Set<VaultPath>, includesPropertyLinks: Bool, in database: Database) throws -> Set<VaultPath> {
        let destinationKeys = Set(destinations.map { destination in foldedKey(destination.rawValue) })
        var sources: Set<VaultPath> = []
        var resolvedTargets: [String: String?] = [:]
        // A few hundred files a query keeps the statement within SQLite's limit on its arguments.
        let sortedDestinations = destinations.sorted()
        for groupStart in stride(from: 0, to: sortedDestinations.count, by: destinationsReadTogether) {
            let group = sortedDestinations[groupStart..<min(groupStart + destinationsReadTogether, sortedDestinations.count)]
            var candidateTargets: [String] = [], relativeEndings: Set<String> = []
            for destination in group {
                candidateTargets += try foldedLinkTargetCandidates(for: destination, in: database)
                relativeEndings.formUnion([destination.name, destination.stem].map { fileName in "%/" + escapedForLike(foldedKey(fileName)) })
            }
            let (sql, arguments) = linkRowsQuery(candidateTargets: Array(Set(candidateTargets)).sorted(), relativeEndings: relativeEndings.sorted(),
                                                 includesPropertyLinks: includesPropertyLinks)
            for row in try Row.fetchAll(database, sql: sql, arguments: arguments) {
                let source = try VaultPath(row["source"] as String)
                guard !sources.contains(source) else { continue }
                let target: String = row["target"], isWiki: Bool = row["isWiki"]
                let targetKey = foldedKey(target)
                if destinationKeys.contains(targetKey) || (target.hasPrefix("/") && destinationKeys.contains(foldedKey(String(target.dropFirst())))) {
                    sources.insert(source)
                    continue
                }
                let cacheKey = (isWiki ? "w" : "m") + source.parent.rawValue + "\u{0}" + target
                let resolvedKey: String?
                if let cached = resolvedTargets[cacheKey] {
                    resolvedKey = cached
                } else {
                    resolvedKey = try resolvedPaths(resolvableTarget(ofStored: target, isWiki: isWiki), from: source, isWiki: isWiki, in: database).first
                        .map { path in foldedKey(path.rawValue) }
                    resolvedTargets[cacheKey] = resolvedKey
                }
                if let resolvedKey, destinationKeys.contains(resolvedKey) { sources.insert(source) }
            }
        }
        return sources
    }

    /// How many destinations one query of `backlinkSources(toAnyOf:)` looks for.
    static let destinationsReadTogether = 200

    /// In SQL, whether a row of `property_links` is resolved as a Wikilink. Each is, which also finds the written path of a
    /// Markdown link (beside the note, from the vault root, or by name), but one with a `#`: a Wikilink's is stored without its
    /// heading, so that is a Markdown link to a file with a `#` in its name.
    static let isPropertyLinkWiki = "instr(target, '#') = 0"

    /// Every link of the vault, in text and in properties, as their rows are stored.
    static let everyLinkQuery = "SELECT source, target, isWiki FROM links UNION ALL SELECT path, target, \(isPropertyLinkWiki) FROM property_links"

    /// The rows of links, and of property links when asked, whose target is among the candidates or is a relative path
    /// with one of the endings.
    static func linkRowsQuery(candidateTargets: [String], relativeEndings: [String], includesPropertyLinks: Bool) -> (String, StatementArguments) {
        var targetCondition = "folded_target IN (\(databaseQuestionMarks(count: candidateTargets.count)))"
        if !relativeEndings.isEmpty {
            targetCondition += " OR (folded_target >= '.' AND folded_target < '/' AND ("
                + relativeEndings.map { _ in "folded_target LIKE ? ESCAPE '\\'" }.joined(separator: " OR ") + "))"
        }
        let targetArguments = StatementArguments(candidateTargets) + StatementArguments(relativeEndings)
        var sql = "SELECT DISTINCT source, target, isWiki FROM links WHERE \(targetCondition)"
        var arguments = targetArguments
        if includesPropertyLinks {
            sql += " UNION SELECT DISTINCT path, target, \(isPropertyLinkWiki) FROM property_links WHERE \(targetCondition)"
            arguments += targetArguments
        }
        return (sql, arguments)
    }
}
