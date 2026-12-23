/**
 * File: VaultChecker.swift
 * ------------------------
 * Layer: Command Line
 * Description: Checks files of a vault by the rules of VaultDiagnosticRule: links and embeds, headings and blocks,
 *              properties, bases, canvases and drawings.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore
import GraphiteIndex

/// Checks files of one vault. Every link is resolved by the names of the walk, and each note a link points into is read once,
/// however many links name its headings.
struct VaultChecker: Sendable {
    /// A link that waits for the sections of the note it leads to.
    private struct SectionLink: Sendable {
        let source: VaultPath
        let destination: VaultPath
        let subpath: NoteSubpath
        let target: String
        let place: TextPlace?
    }

    private struct FileFindings: Sendable {
        var diagnostics: [VaultDiagnostic] = []
        var sectionLinks: [SectionLink] = []
    }

    let root: URL
    let access: VaultFileAccess
    private let names: VaultLinkNames
    private let unlistedFolders: [VaultFolderWalk.UnlistedFolder]
    private let declaredTypes: [String: PropertyType]
    /// The problem of `.obsidian/types.json` itself, without which no property's type can be told.
    private let configurationDiagnostic: VaultDiagnostic?

    init(root: URL, walk: VaultFolderWalk, access: VaultFileAccess) {
        self.root = root
        self.access = access
        names = VaultLinkNames(paths: walk.files)
        unlistedFolders = walk.unlistedFolders
        let typesLocation = root.appending(path: VaultStore.propertyTypesPath)
        switch access.contents(ofFileAt: typesLocation, maximumBytes: VaultStore.maximumConfigurationBytes) {
        case .success(let data):
            declaredTypes = (try? VaultStore.propertyTypes(configurationData: data)) ?? [:] // Damaged, it assigns nothing, as in Obsidian.
            configurationDiagnostic = nil
        case .failure(let reason):
            declaredTypes = [:]
            // A vault whose properties were never given a type has no such file.
            configurationDiagnostic = reason == .failed(.ENOENT) ? nil : (try? VaultPath(VaultStore.propertyTypesPath)) // A valid path as written.
                .map { path in VaultDiagnostic(path: path, problem: .unknownFile(reason)) }
        }
    }

    /// Everything found in the files, in the order of the paths, and within a file in the order of the text.
    func diagnostics(of paths: [VaultPath]) async -> [VaultDiagnostic] {
        let findings = await Self.inParallel(paths) { path in check(path) }
        let sectionLinks = findings.flatMap(\.sectionLinks)
        let linksByDestination = Dictionary(grouping: sectionLinks, by: \.destination)
        let sectionDiagnostics = await Self.inParallel(linksByDestination.keys.sorted()) { destination in
            check(linksByDestination[destination] ?? [], into: destination)
        }
        let diagnosticsByPath = Dictionary(grouping: findings.flatMap(\.diagnostics) + sectionDiagnostics.flatMap { diagnostics in diagnostics }, by: \.path)
        let ordered = paths.flatMap { path in (diagnosticsByPath[path] ?? []).sorted(by: Self.isEarlier) }
        return ([configurationDiagnostic].compactMap { diagnostic in diagnostic }) + ordered
    }

    private static func isEarlier(_ firstDiagnostic: VaultDiagnostic, _ secondDiagnostic: VaultDiagnostic) -> Bool {
        let firstLocation = firstDiagnostic.place?.range.location ?? -1, secondLocation = secondDiagnostic.place?.range.location ?? -1
        if firstLocation != secondLocation { return firstLocation < secondLocation }
        if firstDiagnostic.rule != secondDiagnostic.rule { return firstDiagnostic.rule.rawValue < secondDiagnostic.rule.rawValue }
        return firstDiagnostic.problem.subject < secondDiagnostic.problem.subject
    }

    // MARK: One file

    private func check(_ path: VaultPath) -> FileFindings {
        switch DocumentKind(path: path) {
        case .markdown: withText(of: path, maximumBytes: VaultIndex.maximumIndexedNoteBytes) { text in checkNote(path, text: text) }
        case .base: withText(of: path, maximumBytes: BaseDefinition.maximumSourceBytes) { text in checkBase(path, text: text) }
        case .canvas: checkCanvas(path)
        case .image, .pdf: checkDrawing(path)
        case .media, .other: FileFindings()
        }
    }

    private func withText(of path: VaultPath, maximumBytes: Int, _ body: (String) -> FileFindings) -> FileFindings {
        switch access.text(ofFileAt: location(of: path), maximumBytes: maximumBytes) {
        case .success(let text): body(text)
        case .failure(let reason): FileFindings(diagnostics: [VaultDiagnostic(path: path, problem: .unknownFile(reason))])
        }
    }

    private func location(of path: VaultPath) -> URL { root.appending(path: path.rawValue) }

    private func checkNote(_ path: VaultPath, text: String) -> FileFindings {
        let lines = TextLines(text)
        var findings = FileFindings()
        if let (problem, place) = FrontmatterCheck.problem(inNoteText: text, lines: lines) {
            findings.diagnostics.append(VaultDiagnostic(path: path, problem: .invalidFrontmatter(problem), place: place))
        } else {
            findings.diagnostics += FrontmatterCheck.typeMismatches(inNoteText: text, declaredTypes: declaredTypes, lines: lines).map { mismatch in
                VaultDiagnostic(path: path, problem: .propertyTypeMismatch(key: mismatch.key, declaredType: mismatch.declaredType), place: mismatch.place)
            }
        }
        check(links(in: text), of: path, lines: lines, into: &findings)
        return findings
    }

    /// The links of a text; none for one Graphite refuses to parse, which nests deeper than any note a person writes.
    private func links(in text: String) -> [NoteLink] {
        let source = text as NSString
        let links = (try? NoteLinkScanner.links(in: text)) ?? [] // The app shows no links in it either.
        let frontmatterLength = FrontmatterLocator.length(in: source)
        // A formula such as `$A[[1]]$` is written with the brackets of a link.
        let formulas = !links.isEmpty && text.contains("$") ? TextColorMarkup.codeAndMathRanges(in: text) : []
        return links.filter { link in
            guard link.length > 0 else { return true }
            let linkText = source.substring(with: link.range)
            if link.location < frontmatterLength { return Self.isWholeQuotedValue(linkText) }
            guard !formulas.contains(where: { formula in NSIntersectionRange(formula, link.range).length == link.length }) else { return false }
            return link.isWiki || !Self.isDefinitionOrFootnote(linkText)
        }
    }

    /// Whether a link in the properties is all its quoted value holds (`up: "[[Note]]"`). Obsidian takes no other for a link:
    /// `[[Note]]` without quotes is a list in a list, and one inside a sentence is text. The scanner gives a link that is alone in
    /// a quoted value with the quotes.
    private static func isWholeQuotedValue(_ linkText: String) -> Bool {
        linkText.wholeMatch(of: /(["'])\s*!?\[.*[\])]\s*\1/.dotMatchesNewlines()) != nil
    }

    /// Whether the text of a Markdown link is the definition of a reference (`[name]: Note.md`), whose uses are links of their
    /// own, or belongs to a footnote (`[^1]`, `[^1]: Source.`), which the scanner reads as a reference.
    private static func isDefinitionOrFootnote(_ linkText: String) -> Bool {
        linkText.hasPrefix("[^") || linkText.prefixMatch(of: /\[(?:[^\[\]\\]|\\.)*\]:/) != nil
    }

    private func checkBase(_ path: VaultPath, text: String) -> FileFindings {
        do {
            let issues = try BaseDefinition.parse(text).issues
            return FileFindings(diagnostics: issues.map { issue in VaultDiagnostic(path: path, problem: .incompleteBase(issue: issue)) })
        } catch let error as BaseDefinitionError {
            return FileFindings(diagnostics: [VaultDiagnostic(path: path, problem: .invalidBase(error))])
        } catch {
            return FileFindings(diagnostics: [VaultDiagnostic(path: path, problem: .invalidBase(.invalidYAML(error.localizedDescription)))])
        }
    }

    private func checkCanvas(_ path: VaultPath) -> FileFindings {
        let data: Data
        switch access.contents(ofFileAt: location(of: path), maximumBytes: CanvasFile.maximumSourceBytes) {
        case .success(let contents): data = contents
        case .failure(let reason): return FileFindings(diagnostics: [VaultDiagnostic(path: path, problem: .unknownFile(reason))])
        }
        do {
            return checkLinks(ofCanvas: try CanvasFile(data: data), at: path)
        } catch let error as CanvasFileError {
            return FileFindings(diagnostics: [VaultDiagnostic(path: path, problem: .invalidCanvas(error), place: place(of: error, in: data))])
        } catch {
            let problem = VaultProblem.invalidCanvas(.invalidJSON(byteOffset: 0, reason: error.localizedDescription))
            return FileFindings(diagnostics: [VaultDiagnostic(path: path, problem: problem)])
        }
    }

    /// A canvas is JSON, where a link has no line of its own to name.
    private func checkLinks(ofCanvas canvas: CanvasFile, at path: VaultPath) -> FileFindings {
        var findings = FileFindings()
        for source in canvas.linkSources {
            switch source.kind {
            case .text: check(links(in: source.value), of: path, lines: nil, into: &findings)
            // Obsidian finds a card's file only by its exact path from the vault's root.
            case .filePath, .groupBackground:
                if let file = try? VaultPath(source.value), names.contains(file) { continue } // A path no file can have is not answered.
                findings.diagnostics.append(VaultDiagnostic(path: path, problem: problem(ofUnansweredTarget: source.value, isEmbed: true)))
            }
        }
        return findings
    }

    private func place(of error: CanvasFileError, in data: Data) -> TextPlace? {
        guard case .invalidJSON(let byteOffset, _) = error, let text = String(data: data, encoding: .utf8) else { return nil }
        let location = String(decoding: data.prefix(byteOffset), as: UTF8.self).utf16.count
        return TextLines(text).place(of: NSRange(location: location, length: 0))
    }

    private func checkDrawing(_ path: VaultPath) -> FileFindings {
        guard let format = DrawingFormat(fileExtension: path.fileExtension) else { return FileFindings() }
        let maximumBytes = DrawingMetadataReader.maximumFileBytes(for: format)
        let problem: VaultProblem? = switch access.status(at: location(of: path)) {
        case .failure(let reason): .unknownFile(reason)
        case .success(let status) where status.isInTheCloud: .unknownFile(.inTheCloud)
        case .success(let status) where status.byteCount > maximumBytes: .unknownFile(.tooLarge(maximumBytes: maximumBytes))
        case .success: access.refusal(toOpenFileAt: location(of: path)).map(VaultProblem.unknownFile)
            ?? DrawingEditingDataCheck.problem(inFileAt: location(of: path), path: path)
        }
        return FileFindings(diagnostics: [problem].compactMap { problem in problem }.map { problem in VaultDiagnostic(path: path, problem: problem) })
    }

    // MARK: Links

    private func check(_ links: [NoteLink], of path: VaultPath, lines: TextLines?, into findings: inout FileFindings) {
        for link in links where !WikiLinkResolver.isExternalAddress(link.target, isWiki: link.isWiki) {
            let place = link.length > 0 ? lines?.place(of: link.range) : nil
            // A Markdown link is written percent-encoded, its heading too: `My%20Note.md#A%20heading`.
            let target = link.isWiki ? link.target : (link.target.removingPercentEncoding ?? link.target)
            guard let destination = names.file(for: link.target, from: path, isWiki: link.isWiki) else {
                findings.diagnostics.append(VaultDiagnostic(path: path, problem: problem(ofUnansweredTarget: target, isEmbed: link.isEmbed), place: place))
                continue
            }
            guard DocumentKind(path: destination) == .markdown, let subpath = NoteSubpath(ofTarget: target) else { continue }
            findings.sectionLinks.append(SectionLink(source: path, destination: destination, subpath: subpath, target: target, place: place))
        }
    }

    /// No file answers the link. While a folder could not be listed, whether one there would is not known.
    private func problem(ofUnansweredTarget target: String, isEmbed: Bool) -> VaultProblem {
        guard let folder = unlistedFolders.first(where: { folder in folder.reason.isAFault }) ?? unlistedFolders.first else {
            return .unresolvedTarget(target: target, isEmbed: isEmbed)
        }
        return .unknownTarget(target: target, file: nil, contents: folder.reason)
    }

    private func check(_ links: [SectionLink], into destination: VaultPath) -> [VaultDiagnostic] {
        switch access.text(ofFileAt: location(of: destination), maximumBytes: VaultIndex.maximumIndexedNoteBytes) {
        case .success(let text):
            let sections = NoteSections(noteText: text)
            return links.filter { link in !sections.holds(link.subpath) }.map { link in
                VaultDiagnostic(path: link.source, problem: .missingSection(subpath: link.subpath, note: destination), place: link.place)
            }
        case .failure(let reason):
            return links.map { link in
                VaultDiagnostic(path: link.source, problem: .unknownTarget(target: link.target, file: destination, contents: reason), place: link.place)
            }
        }
    }

    // MARK: Work in parallel

    /// The results in the order of the inputs. As many run at once as the Mac has processors, so a large vault's files are not
    /// all in memory together.
    private static func inParallel<Input: Sendable, Output: Sendable>(_ inputs: [Input], _ body: @escaping @Sendable (Input) -> Output) async -> [Output] {
        await withTaskGroup(of: (Int, Output).self) { group in
            var outputs = [Output?](repeating: nil, count: inputs.count)
            var nextIndex = 0
            func startNext() {
                guard nextIndex < inputs.count else { return }
                let index = nextIndex, input = inputs[index]
                nextIndex += 1
                group.addTask { (index, body(input)) }
            }
            for _ in 0..<ProcessInfo.processInfo.activeProcessorCount { startNext() }
            while let (index, output) = await group.next() {
                outputs[index] = output
                startNext()
            }
            return outputs.compactMap { output in output }
        }
    }
}
