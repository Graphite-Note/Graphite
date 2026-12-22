/**
 * File: MathSnippetSettings.swift
 * -------------------------------
 * Layer: Core
 * Description: LaTeX Suite's settings, as its data.json in the vault holds them, and what the editing helpers read from them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// The snippets and variables LaTeX Suite comes with, for a vault that has none of its own.
public struct MathSnippetDefaults: Equatable, Sendable {
    public let snippets: String
    public let variables: String

    public init(snippets: String, variables: String) {
        self.snippets = snippets
        self.variables = variables
    }
}

/// The settings of the vault's `.obsidian/plugins/obsidian-latex-suite/data.json`. A key the
/// file leaves out has LaTeX Suite's default, as in Obsidian; a key Graphite does not know
/// stays in the file as it is.
public struct MathSnippetSettings: Equatable, Sendable {
    public static let relativePath = ".obsidian/plugins/obsidian-latex-suite/data.json"

    /// LaTeX Suite's switches that mean something in Graphite, under their names in the file.
    public enum Switch: String, CaseIterable, Sendable {
        case expandsSnippets = "snippetsEnabled"
        case trimsInlineMath = "removeSnippetWhitespace"
        case deletesEmptyMath = "autoDelete$"
        case loadsSnippetsFromFile = "loadSnippetsFromFile"
        case loadsVariablesFromFile = "loadSnippetVariablesFromFile"
        case makesFractions = "autofractionEnabled"
        case colorsBrackets = "colorPairedBracketsEnabled"
        case highlightsBrackets = "highlightCursorBracketsEnabled"
        case showsPreview = "mathPreviewEnabled"
        case showsPreviewAbove = "mathPreviewPositionIsAbove"
        case highlightsBracketsInPreview = "mathPreviewBracketHighlighting"
        case hasMatrixShortcuts = "matrixShortcutsEnabled"
        case tabsOut = "taboutEnabled"
        case tabsOutOnlyAtEnd = "taboutExitEquationOnlyOnEOL"
        case enlargesBrackets = "autoEnlargeBrackets"
        case spacesEnlargedBrackets = "autoEnlargeBracketsSpace"

        public var isOnByDefault: Bool {
            switch self {
            case .loadsSnippetsFromFile, .loadsVariablesFromFile, .highlightsBracketsInPreview: false
            case .expandsSnippets, .trimsInlineMath, .deletesEmptyMath, .makesFractions, .colorsBrackets, .highlightsBrackets, .showsPreview,
                 .showsPreviewAbove, .hasMatrixShortcuts, .tabsOut, .tabsOutOnlyAtEnd, .enlargesBrackets, .spacesEnlargedBrackets: true
            }
        }
    }

    /// LaTeX Suite's texts and keys, under their names in the file.
    public enum Field: String, CaseIterable, Sendable {
        case snippets, snippetVariables
        case snippetsFile = "snippetsFileLocation", variablesFile = "snippetVariablesFileLocation"
        case wordDelimiters
        case expandKey = "snippetsTrigger"
        case nextTabstopKey = "snippetNextTabstopTrigger", previousTabstopKey = "snippetPreviousTabstopTrigger"
        case taboutKey = "taboutTrigger"
        case matrixNewLineKey = "matrixShortcutsNewlineTrigger", matrixCellKey = "matrixShortcutsCellTrigger", matrixExitKey = "matrixShortcutsExitTrigger"
        case fractionKey = "autofractionTrigger"
        case fractionCommand = "autofractionSymbol", fractionBreakingCharacters = "autofractionBreakingChars"
        case fractionExcludedEnvironments = "autofractionExcludedEnvs"
        case matrixEnvironments = "matrixShortcutsEnvNames", matrixMacros = "matrixShortcutsMacroNames"
        case taboutClosingSymbols
        case enlargingCommands = "autoEnlargeBracketsTriggers"
        case mathCodeLanguages = "forceMathLanguages"
        case textMacros
        case previewCursor = "mathPreviewCursor"

        /// LaTeX Suite's default; the snippets' own come from `MathSnippetDefaults`.
        var defaultText: String {
            switch self {
            case .snippets, .snippetVariables, .snippetsFile, .variablesFile: ""
            case .wordDelimiters: "., +-\\n\t:;!?\\/{}[]()=~$'\"|`<>*^%#@&"
            case .expandKey, .nextTabstopKey, .taboutKey, .matrixCellKey: "Tab"
            case .previousTabstopKey: "Shift-Tab"
            case .matrixNewLineKey: "Enter"
            case .matrixExitKey: "Shift-Enter"
            case .fractionKey: "/"
            case .fractionCommand: "\\frac"
            case .fractionBreakingCharacters: "+-=\t"
            case .fractionExcludedEnvironments: "[\n\t\t[\"^{\", \"}\"],\n\t\t[\"\\\\pu{\", \"}\"]\n\t]"
            case .matrixEnvironments: "pmatrix, cases, align, gather, bmatrix, Bmatrix, vmatrix, Vmatrix, array, matrix, aligned"
            case .matrixMacros: "eqalign"
            case .taboutClosingSymbols: "), ], \\rbrack, \\}, \\rbrace, \\rangle, \\rvert, \\rVert, \\rfloor, \\rceil, \\urcorner, }"
            case .enlargingCommands: "sum, int, frac, prod, bigcup, bigcap"
            case .mathCodeLanguages: "math"
            case .textMacros:
                "{\n\t\"text\": [],\n\t\"restricted\": [\n\t\t{\n\t\t\t\"name\": \"operatorname\",\n"
                    + "\t\t\t\"arguments\": [\n\t\t\t\t0\n\t\t\t]\n\t\t}\n\t]\n}"
            case .previewCursor: "▶"
            }
        }
    }

    /// Only what differs from the default is kept, so a file without a key reads as one that has the default.
    private var switches: [Switch: Bool] = [:]
    private var texts: [Field: String] = [:]
    private let defaults: MathSnippetDefaults

    /// LaTeX Suite's defaults.
    public init(defaults: MathSnippetDefaults) { self.defaults = defaults }

    /// The settings `data` holds; the defaults without any.
    public init(data: Data?, defaults: MathSnippetDefaults) throws {
        self.init(defaults: defaults)
        let object = try Self.currentObject(data)
        for name in Switch.allCases {
            if let isOn = object.value(named: name.rawValue) as? Bool { self[name] = isOn }
        }
        for field in Field.allCases {
            if let text = object.value(named: field.rawValue) as? String { self[field] = text }
        }
    }

    public subscript(name: Switch) -> Bool {
        get { switches[name] ?? name.isOnByDefault }
        set { switches[name] = newValue == name.isOnByDefault ? nil : newValue }
    }

    public subscript(field: Field) -> String {
        get { texts[field] ?? defaultText(of: field) }
        set { texts[field] = newValue == defaultText(of: field) ? nil : newValue }
    }

    public func defaultText(of field: Field) -> String {
        switch field {
        case .snippets: defaults.snippets
        case .snippetVariables: defaults.variables
        case .snippetsFile, .variablesFile, .wordDelimiters, .expandKey, .nextTabstopKey, .previousTabstopKey, .taboutKey, .matrixNewLineKey,
             .matrixCellKey, .matrixExitKey, .fractionKey, .fractionCommand, .fractionBreakingCharacters, .fractionExcludedEnvironments,
             .matrixEnvironments, .matrixMacros, .taboutClosingSymbols, .enlargingCommands, .mathCodeLanguages, .textMacros, .previewCursor:
            field.defaultText
        }
    }

    /// `existingData` with what differs from `previous` put in, in the layout Obsidian
    /// writes. The other keys keep their text, whatever they are.
    public func mergedData(existingData: Data?, changedFrom previous: MathSnippetSettings) throws -> Data {
        var object = try Self.currentObject(existingData)
        for name in Switch.allCases where self[name] != previous[name] { object.setValueText(self[name] ? "true" : "false", forName: name.rawValue) }
        for field in Field.allCases where self[field] != previous[field] {
            object.setValueText(ApplicationConfigurationObject.jsonText(for: self[field]), forName: field.rawValue)
        }
        return object.formattedData
    }

    /// The file's object. Versions 1.8.0 to 1.8.4 kept their settings two objects deep; those
    /// are read, and written back, in the layout every later version moves them to.
    private static func currentObject(_ data: Data?) throws -> ApplicationConfigurationObject {
        let object = try ApplicationConfigurationObject(data: data)
        guard let data, object.value(named: "basicSettings") != nil else { return object }
        let written = try JSONDecoder().decode([String: JSONValue].self, from: data)
        guard case .object(var values) = written["basicSettings"] else { return object }
        if case .object(let rawSettings) = written["rawSettings"] { values.merge(rawSettings) { _, raw in raw } }
        if let snippets = written["snippets"] { values["snippets"] = snippets }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try ApplicationConfigurationObject(data: encoder.encode(values))
    }
}

/// The settings in the form the typing helpers use at each key: lists split, keys read.
struct MathSnippetRules: Sendable {
    /// Inside one of these no fraction is made: the text that opens it and the one that ends it.
    struct ExcludedEnvironment: Equatable, Sendable {
        let opening: String
        let closing: String
    }

    struct Fractions: Sendable {
        let key: MathSnippetKey?
        let command: String
        let breakingCharacters: Set<UInt16>
        let excludedEnvironments: [ExcludedEnvironment]
    }

    struct Matrices: Sendable {
        let environments: Set<String>
        let macros: Set<String>
        let cellKey: MathSnippetKey?
        let newLineKey: MathSnippetKey?
        let exitKey: MathSnippetKey?
    }

    struct Tabout: Sendable {
        let key: MathSnippetKey?
        let closingSymbols: Set<String>
        let leavesOnlyAtEnd: Bool
    }

    struct Enlarging: Sendable {
        let commands: [String]
        let addsSpace: Bool
    }

    /// The keys that act on snippets, and what surrounds one that needs a word boundary.
    struct Expansion: Sendable {
        let key: MathSnippetKey?
        let trimsInlineMath: Bool
        let wordDelimiters: Set<UInt16>
    }

    /// Nil for a helper that is off.
    let expansion: Expansion?
    let fractions: Fractions?
    let matrices: Matrices?
    let tabout: Tabout?
    let enlarging: Enlarging?
    let nextTabstopKey: MathSnippetKey?
    let previousTabstopKey: MathSnippetKey?
    let deletesEmptyMath: Bool
    let mathCodeLanguages: Set<String>
    let macroAreas: LaTeXMacroAreas

    init(_ settings: MathSnippetSettings) {
        func list(_ field: MathSnippetSettings.Field) -> [String] {
            settings[field].filter { character in !character.isWhitespace }.split(separator: ",").map(String.init)
        }
        func key(_ field: MathSnippetSettings.Field) -> MathSnippetKey? { MathSnippetKey(written: settings[field]) }
        // A line that ends in a CRLF ends a word as any other line does.
        let delimiters = settings[.wordDelimiters].replacingOccurrences(of: "\\n", with: "\n\r")
        expansion = settings[.expandsSnippets]
            ? Expansion(key: key(.expandKey), trimsInlineMath: settings[.trimsInlineMath], wordDelimiters: Set(delimiters.utf16)) : nil
        fractions = settings[.makesFractions]
            ? Fractions(key: key(.fractionKey), command: settings[.fractionCommand],
                        breakingCharacters: Set((" $([{\n" + settings[.fractionBreakingCharacters]).utf16),
                        excludedEnvironments: Self.excludedEnvironments(settings[.fractionExcludedEnvironments])) : nil
        matrices = settings[.hasMatrixShortcuts]
            ? Matrices(environments: Set(list(.matrixEnvironments)), macros: Set(list(.matrixMacros)), cellKey: key(.matrixCellKey),
                       newLineKey: key(.matrixNewLineKey), exitKey: key(.matrixExitKey)) : nil
        tabout = settings[.tabsOut]
            ? Tabout(key: key(.taboutKey), closingSymbols: Set(list(.taboutClosingSymbols)), leavesOnlyAtEnd: settings[.tabsOutOnlyAtEnd]) : nil
        // A trigger with a letter in it names a command.
        enlarging = settings[.enlargesBrackets]
            ? Enlarging(commands: list(.enlargingCommands).map { name in name.contains(where: \.isLetter) ? "\\" + name : name },
                        addsSpace: settings[.spacesEnlargedBrackets]) : nil
        nextTabstopKey = key(.nextTabstopKey)
        previousTabstopKey = key(.previousTabstopKey)
        deletesEmptyMath = settings[.deletesEmptyMath]
        mathCodeLanguages = Set(list(.mathCodeLanguages))
        macroAreas = LaTeXMacroAreas(settingsText: settings[.textMacros])
    }

    /// `[["^{", "}"], …]`; none when the text is not such a list, as in LaTeX Suite.
    private static func excludedEnvironments(_ text: String) -> [ExcludedEnvironment] {
        // LaTeX Suite answers a text that is not JSON the same way.
        guard let pairs = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String]] else { return [] } // Names none.
        return pairs.compactMap { pair in
            pair.count >= 2 && !pair[0].isEmpty && !pair[1].isEmpty ? ExcludedEnvironment(opening: pair[0], closing: pair[1]) : nil
        }
    }
}

/// The commands whose arguments are not math: text, as `\text{…}` holds, or a name or a
/// colour, where no snippet belongs unless it names the command.
struct LaTeXMacroAreas: Sendable {
    private var kindsByName: [String: [(scope: LaTeXMacroScope, kind: LaTeXArgumentKind)]] = [:]

    private static let textMacros = ["text", "textrm", "textup", "textit", "textbf", "textsf", "texttt", "textnormal", "clap", "textllap", "textrlap",
                                     "textclap", "hbox", "mbox", "fbox", "framebox"].map { name in LaTeXMacroScope(name: name, arguments: [0]) }
        + [LaTeXMacroScope(name: "colorbox", arguments: [1]), LaTeXMacroScope(name: "fcolorbox", arguments: [2])]
    private static let restrictedMacros = ["tag", "begin", "end", "unicode", "textcolor", "color", "colorbox", "style"]
        .map { name in LaTeXMacroScope(name: name, arguments: [0]) }
        + [LaTeXMacroScope(name: "mmlToken", arguments: [0, 1]), LaTeXMacroScope(name: "fcolorbox", arguments: [0, 1])]

    /// LaTeX Suite's own lists with the ones of its `textMacros` setting.
    init(settingsText: String) {
        // A text that is not JSON adds no command, which LaTeX Suite answers the same way.
        let written = (try? JSONDecoder().decode([String: JSONValue].self, from: Data(settingsText.utf8))) ?? [:] // Not JSON: names none.
        add(Self.scopes(written["text"]) + Self.textMacros, kind: .text)
        add(Self.scopes(written["restricted"]) + Self.restrictedMacros, kind: .restricted)
    }

    private mutating func add(_ scopes: [LaTeXMacroScope], kind: LaTeXArgumentKind) {
        for scope in scopes { kindsByName[scope.name, default: []].append((scope, kind)) }
    }

    private static func scopes(_ written: JSONValue?) -> [LaTeXMacroScope] {
        guard case .array(let entries) = written else { return [] }
        return entries.compactMap { entry in
            if let name = entry.stringValue { return LaTeXMacroScope(name: name, arguments: [0]) }
            guard case .object(let fields) = entry, let name = fields["name"]?.stringValue else { return nil }
            guard case .array(let arguments) = fields["arguments"] else { return LaTeXMacroScope(name: name, arguments: nil) }
            return LaTeXMacroScope(name: name, arguments: arguments.compactMap { argument in
                if case .integer(let index) = argument { Int(index) } else { nil }
            })
        }
    }

    func kind(command: String, argumentIndex: Int) -> LaTeXArgumentKind? {
        kindsByName[command]?.first { entry in entry.scope.contains(command: command, argumentIndex: argumentIndex) }?.kind
    }
}

/// What an argument holds when it is not math.
enum LaTeXArgumentKind: Equatable, Sendable {
    case text, restricted
}
