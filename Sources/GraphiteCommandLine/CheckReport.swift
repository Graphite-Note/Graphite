/**
 * File: CheckReport.swift
 * -----------------------
 * Layer: Command Line
 * Description: The result of a check as text and as JSON, with the exit code it gives.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

struct CheckReport: Sendable {
    /// Raised when a field of the JSON changes its meaning or goes. New fields do not raise it.
    static let schemaVersion = 1

    enum Novelty: String, Codable, Sendable {
        /// In the file now and not in its baseline.
        case new
        case known
        /// The file has no baseline to compare with.
        case notCompared
    }

    struct Finding: Sendable {
        let diagnostic: VaultDiagnostic
        /// Nil for a check that compares with no baseline.
        let novelty: Novelty?

        /// Whether the finding counts for the exit code and is printed: every one, or only new ones when comparing.
        var counts: Bool { novelty == nil || novelty == .new }
    }

    let vaultRoot: URL
    let checkedFileCount: Int
    let findings: [Finding]

    var exitCode: ExitCode { count(of: .error) > 0 ? .problemsFound : .success }

    private func count(of severity: VaultDiagnosticSeverity) -> Int {
        findings.count { finding in finding.counts && finding.diagnostic.severity == severity }
    }

    // MARK: Comparing

    /// The findings of files, each marked as new or known by what its baseline holds. A problem that was there twice and is
    /// there three times is new once: the last of them, as an edit usually adds after what it found.
    static func compare(_ diagnostics: [VaultDiagnostic], with baseline: CheckBaseline, root: URL) throws(CheckBaseline.Failure) -> [Finding] {
        var knownCountsByPath: [VaultPath: [ProblemFingerprint: Int]?] = [:]
        var findings: [Finding] = []
        for diagnostic in diagnostics {
            if knownCountsByPath[diagnostic.path] == nil {
                knownCountsByPath[diagnostic.path] = .some(try baseline.problemCounts(ofFileAt: root.appending(path: diagnostic.path.rawValue)))
            }
            guard var remainingCounts = knownCountsByPath[diagnostic.path] ?? nil else {
                findings.append(Finding(diagnostic: diagnostic, novelty: .notCompared))
                continue
            }
            let fingerprint = ProblemFingerprint(diagnostic)
            let isKnown = remainingCounts[fingerprint, default: 0] > 0
            if isKnown { remainingCounts[fingerprint, default: 0] -= 1 }
            knownCountsByPath[diagnostic.path] = remainingCounts
            findings.append(Finding(diagnostic: diagnostic, novelty: isKnown ? .known : .new))
        }
        return findings
    }

    // MARK: Text

    /// One line for each finding that counts, as compilers write them, then a summary.
    var text: String {
        (findings.filter(\.counts).map(Self.line) + [summary]).joined(separator: "\n") + "\n"
    }

    private static func line(for finding: Finding) -> String {
        let diagnostic = finding.diagnostic
        let place = diagnostic.place.map { place in ":\(place.line):\(place.column)" } ?? ""
        return "\(diagnostic.path.rawValue)\(place): \(diagnostic.severity.rawValue): "
            + "\(DiagnosticPresenter.message(for: diagnostic.problem)) [\(diagnostic.rule.rawValue)]"
    }

    private var summary: String {
        let counts = "\(Self.counted(count(of: .error), "error")), \(Self.counted(count(of: .warning), "warning")), \(count(of: .information)) for information"
        var text = "\(Self.counted(checkedFileCount, "file")) checked: \(counts)."
        let knownCount = findings.count { finding in finding.novelty == .known }
        let notComparedCount = findings.count { finding in finding.novelty == .notCompared }
        if knownCount > 0 { text += " \(knownCount) more were there before the edit." }
        if notComparedCount > 0 { text += " \(notComparedCount) more are in files without a baseline, so they are not counted." }
        return text
    }

    private static func counted(_ count: Int, _ noun: String) -> String { "\(count) \(noun)\(count == 1 ? "" : "s")" }

    // MARK: JSON

    private struct Document: Encodable {
        let schemaVersion: Int
        let vault: String
        let checkedFileCount: Int
        let errorCount: Int
        let warningCount: Int
        let informationCount: Int
        let findings: [DocumentFinding]
    }

    private struct DocumentFinding: Encodable {
        let path: String
        let rule: String
        let severity: String
        let message: String
        let subject: String
        let line: Int?
        let column: Int?
        /// In UTF-16 units from the start of the file.
        let location: Int?
        let length: Int?
        let novelty: Novelty?

        init(_ finding: Finding) {
            let diagnostic = finding.diagnostic
            path = diagnostic.path.rawValue
            rule = diagnostic.rule.rawValue
            severity = diagnostic.severity.rawValue
            message = DiagnosticPresenter.message(for: diagnostic.problem)
            subject = diagnostic.problem.subject
            line = diagnostic.place?.line
            column = diagnostic.place?.column
            location = diagnostic.place?.range.location
            length = diagnostic.place?.range.length
            novelty = finding.novelty
        }
    }

    /// Every finding, also those that do not count, on one line.
    func json() throws -> String {
        let document = Document(schemaVersion: Self.schemaVersion, vault: vaultRoot.path(percentEncoded: false), checkedFileCount: checkedFileCount,
                                errorCount: count(of: .error), warningCount: count(of: .warning), informationCount: count(of: .information),
                                findings: findings.map(DocumentFinding.init))
        return try CommandJSON.line(document)
    }
}
