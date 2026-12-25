/**
 * File: Templates.swift
 * ---------------------
 * Layer: Core
 * Description: Template and Daily notes settings, and template variables written with Moment date formats.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 25/12/2026
 */

import Foundation

/// Settings of a file that Obsidian, another device and another window write too: a change here goes over what the file
/// holds by now, setting by setting.
public protocol SettingsCarryingChanges: Equatable {
    /// `current` with what differs here from `previous`.
    func carryingChanges(since previous: Self, onto current: Self) -> Self
}

/// Obsidian's Templates settings, stored in `.obsidian/templates.json`.
public struct TemplateSettings: SettingsCarryingChanges, Sendable {
    public static let configurationPath = ".obsidian/templates.json"

    /// The folder templates are chosen from; empty when none is set.
    public var folder: String
    public var dateFormat: String
    public var timeFormat: String

    public init(folder: String = "", dateFormat: String = MomentDateFormat.defaultDateFormat, timeFormat: String = MomentDateFormat.defaultTimeFormat) {
        self.folder = folder
        self.dateFormat = dateFormat
        self.timeFormat = timeFormat
    }

    /// Reads the file Obsidian writes; missing keys and empty formats take Obsidian's defaults.
    public init(configurationData: Data?) {
        let configuration = configurationData.flatMap { data in try? JSONSerialization.jsonObject(with: data) as? [String: Any] } ?? [:]
        self.init(folder: PluginConfiguration.folder(configuration["folder"]),
                  dateFormat: PluginConfiguration.nonEmpty(configuration["dateFormat"]) ?? MomentDateFormat.defaultDateFormat,
                  timeFormat: PluginConfiguration.nonEmpty(configuration["timeFormat"]) ?? MomentDateFormat.defaultTimeFormat)
    }

    /// The file with these settings, keeping any other keys it has.
    public func mergedConfigurationData(existingData: Data?) throws -> Data {
        try PluginConfiguration.merged(existingData: existingData, values: [
            "folder": .string(folder), "dateFormat": .string(dateFormat), "timeFormat": .string(timeFormat),
        ])
    }

    public func carryingChanges(since previous: TemplateSettings, onto current: TemplateSettings) -> TemplateSettings {
        var merged = current
        if folder != previous.folder { merged.folder = folder }
        if dateFormat != previous.dateFormat { merged.dateFormat = dateFormat }
        if timeFormat != previous.timeFormat { merged.timeFormat = timeFormat }
        return merged
    }

    /// These settings as they are written: a folder without slashes at its ends, and a format left empty as the default.
    public var asWritten: TemplateSettings {
        TemplateSettings(folder: PluginConfiguration.folder(folder), dateFormat: PluginConfiguration.nonEmpty(dateFormat) ?? MomentDateFormat.defaultDateFormat,
                         timeFormat: PluginConfiguration.nonEmpty(timeFormat) ?? MomentDateFormat.defaultTimeFormat)
    }

    public var folderPath: VaultPath? {
        folder.isEmpty ? nil : try? VaultPath(folder)
    }
}

/// Obsidian's Daily notes settings, stored in `.obsidian/daily-notes.json`.
public struct DailyNoteSettings: SettingsCarryingChanges, Sendable {
    public static let configurationPath = ".obsidian/daily-notes.json"

    /// The note's name as a date format; it may contain `/` for folders by year or month.
    public var format: String
    public var folder: String
    /// The template's vault path, with or without `.md`; empty for none.
    public var template: String
    /// "Open daily note on startup".
    public var opensOnStartup: Bool
    /// The vault's folder for new notes, where Obsidian makes the daily notes while `folder` is empty; empty when the vault
    /// names none. It is a setting of its own (`newFileFolderPath` in `.obsidian/app.json`), so it is not written with these.
    public var folderForNewNotes = ""

    public init(format: String = MomentDateFormat.defaultDateFormat, folder: String = "", template: String = "", opensOnStartup: Bool = false) {
        self.format = format
        self.folder = folder
        self.template = template
        self.opensOnStartup = opensOnStartup
    }

    public init(configurationData: Data?) {
        let configuration = configurationData.flatMap { data in try? JSONSerialization.jsonObject(with: data) as? [String: Any] } ?? [:]
        self.init(format: PluginConfiguration.nonEmpty(configuration["format"]) ?? MomentDateFormat.defaultDateFormat,
                  folder: PluginConfiguration.folder(configuration["folder"]),
                  template: PluginConfiguration.folder(configuration["template"]),
                  opensOnStartup: configuration["autorun"] as? Bool ?? false)
    }

    /// Whether these settings, as typed, say what `stored` says: the folder may be written in other capitals or with a slash
    /// at its end, and the folder for new notes is not chosen here.
    public func isSameChoice(as stored: DailyNoteSettings) -> Bool {
        let written = asWritten
        return written.format == stored.format && opensOnStartup == stored.opensOnStartup && written.template == stored.template
            && written.folder.caseInsensitiveCompare(stored.folder) == .orderedSame
    }

    /// These settings as they are written: folders without slashes at their ends, and a format left empty as the default.
    public var asWritten: DailyNoteSettings {
        var written = self
        written.format = PluginConfiguration.nonEmpty(format) ?? MomentDateFormat.defaultDateFormat
        written.folder = PluginConfiguration.folder(folder)
        written.template = PluginConfiguration.folder(template)
        return written
    }

    public func carryingChanges(since previous: DailyNoteSettings, onto current: DailyNoteSettings) -> DailyNoteSettings {
        var merged = current
        if format != previous.format { merged.format = format }
        if folder != previous.folder { merged.folder = folder }
        if template != previous.template { merged.template = template }
        if opensOnStartup != previous.opensOnStartup { merged.opensOnStartup = opensOnStartup }
        return merged
    }

    public func mergedConfigurationData(existingData: Data?) throws -> Data {
        try PluginConfiguration.merged(existingData: existingData, values: [
            "format": .string(format == MomentDateFormat.defaultDateFormat ? "" : format), "folder": .string(folder), "template": .string(template),
            "autorun": .bool(opensOnStartup),
        ])
    }

    /// Where the daily note of `date` is: the folder, then the date in the format.
    /// - Parameter language: The language of month and weekday names. It is a setting of the device, as in Obsidian, so
    ///   it is not in this file.
    public func notePath(for date: Date, timeZone: TimeZone = .current, language: MomentDateLanguage = .english) throws -> VaultPath {
        let name = MomentDateFormat.string(from: date, format: format, timeZone: timeZone, language: language)
        guard !name.isEmpty else { throw GraphiteError.invalidPath(format) }
        let containingFolder = folder.isEmpty ? folderForNewNotes : folder
        return try VaultPath((containingFolder.isEmpty ? "" : containingFolder + "/") + name + ".md")
    }

    /// Where the daily note of `date` may be already: `notePath`, then, while the folder for new notes stands in for a
    /// folder of their own, the vault's top level, where they were before the vault had a folder for new notes.
    public func notePathsToLookFor(for date: Date, timeZone: TimeZone = .current, language: MomentDateLanguage = .english) throws -> [VaultPath] {
        let path = try notePath(for: date, timeZone: timeZone, language: language)
        guard folder.isEmpty, !folderForNewNotes.isEmpty else { return [path] }
        var settingsAtTopLevel = self
        settingsAtTopLevel.folderForNewNotes = ""
        return try [path, settingsAtTopLevel.notePath(for: date, timeZone: timeZone, language: language)]
    }

    /// The day a note in the daily notes folder is for, from its path. While no folder is chosen, the vault's top level
    /// counts beside its folder for new notes.
    public func date(ofNoteAt path: VaultPath, timeZone: TimeZone = .current, languages: [MomentDateLanguage] = [.english]) -> Date? {
        MomentDateReader(format: format, languages: languages).flatMap { reader in date(ofNoteAt: path, using: reader, timeZone: timeZone) }
    }

    /// `date(ofNoteAt:)` with the format prepared once (`MomentDateReader(format:)`), to read the names of a whole folder.
    public func date(ofNoteAt path: VaultPath, using reader: MomentDateReader, timeZone: TimeZone = .current) -> Date? {
        guard path.fileExtension.lowercased() == "md" else { return nil }
        var relativePath = String(path.rawValue.dropLast(3))
        if !folder.isEmpty {
            guard relativePath.hasPrefix(folder + "/") else { return nil }
            relativePath = String(relativePath.dropFirst(folder.count + 1))
        } else if !folderForNewNotes.isEmpty, relativePath.hasPrefix(folderForNewNotes + "/"),
                  let date = reader.date(from: String(relativePath.dropFirst(folderForNewNotes.count + 1)), timeZone: timeZone) {
            return date
        }
        return reader.date(from: relativePath, timeZone: timeZone)
    }

    public var templatePath: VaultPath? {
        guard !template.isEmpty else { return nil }
        return try? VaultPath(template.lowercased().hasSuffix(".md") ? template : template + ".md")
    }
}

/// Why the file with a plugin's settings is not read. It is never written then either.
public enum SettingsFileProblem: LocalizedError, Equatable {
    case notAJSONObject(path: String)

    public var errorDescription: String? {
        switch self {
        case .notAJSONObject(let path): "“\(path)” is not a JSON object."
        }
    }
}

enum PluginConfiguration {
    /// `makeSettings` of the settings file at `path`. A file without content reads as the defaults, as in Obsidian; one that
    /// holds something other than a JSON object, such as one a sync has written half of, throws. Read as the defaults it
    /// sent a daily note to the vault's top folder, without its template.
    static func settings<Settings>(in configurationData: Data?, ofFileAt path: String, as makeSettings: (Data?) -> Settings) throws -> Settings {
        do { _ = try ApplicationConfigurationObject(data: configurationData) }
        catch { throw SettingsFileProblem.notAJSONObject(path: path) }
        return makeSettings(configurationData)
    }

    static func nonEmpty(_ value: Any?) -> String? {
        guard let text = value as? String, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return text
    }

    /// A folder or file path as Obsidian stores it, without surrounding slashes.
    static func folder(_ value: Any?) -> String {
        ((value as? String) ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
    }

    /// The file with these values, laid out as Obsidian lays it out. Its other keys, and those that have their value
    /// already, keep their place and their text.
    static func merged(existingData: Data?, values: [String: JSONValue]) throws -> Data {
        var configuration: ApplicationConfigurationObject
        do { configuration = try ApplicationConfigurationObject(data: existingData) }
        catch { throw GraphiteError.invalidFile("The plugin's settings file is not a JSON object.") }
        var changesFile = existingData == nil
        for (name, value) in values.sorted(by: { left, right in left.key < right.key }) {
            let writtenData = configuration.valueText(named: name).map { valueText in Data(valueText.utf8) }
            if let writtenData, try JSONDecoder().decode(JSONValue.self, from: writtenData) == value { continue }
            let valueText = String(decoding: JSONStringifyLayout.data(value), as: UTF8.self)
            configuration.setValueText(valueText.replacingOccurrences(of: "\n", with: "\n  "), forName: name) // One level further in.
            changesFile = true
        }
        if !changesFile, let existingData { return existingData }
        return configuration.formattedData
    }
}

/// Fills in Obsidian's template variables: `{{title}}`, `{{date}}` and `{{time}}`, each
/// with an optional format (`{{date:dddd, MMMM Do}}`). Graphite also reads date offsets
/// (`{{date+1d:YYYY-MM-DD}}`), `{{yesterday}}` and `{{tomorrow}}`, which daily-note
/// templates made for community plugins such as Periodic Notes use; Obsidian's own
/// Templates plugin leaves those as written.
public enum TemplateRenderer {
    private static let variablePattern = TemplateRendererPattern.variablePattern.compiled()

    /// - Parameter otherDayFormat: The format of a day other than the note's (`{{yesterday}}`, `{{date+1d}}`) that names
    ///   none; nil for `dateFormat`. A daily note's template links to other daily notes with them, so there it is the
    ///   format of their names.
    public static func render(_ template: String, title: String, date: Date, dateFormat: String, timeFormat: String, timeZone: TimeZone = .current,
                              language: MomentDateLanguage = .english, otherDayFormat: String? = nil) -> String {
        guard date.timeIntervalSinceReferenceDate.isFinite else { return template }
        let source = template as NSString
        var result = ""
        var location = 0
        for match in variablePattern.matches(in: template, range: NSRange(location: 0, length: source.length)) {
            result += source.substring(with: NSRange(location: location, length: match.range.location - location))
            location = NSMaxRange(match.range)
            let name = source.substring(with: match.range(at: 1)).lowercased()
            let format = match.range(at: 4).location == NSNotFound ? nil : source.substring(with: match.range(at: 4)).trimmingCharacters(in: .whitespaces)
            if name == "title" {
                result += title
                continue
            }
            var day = date
            let relativeDayOffset = name == "yesterday" ? -1 : (name == "tomorrow" ? 1 : 0)
            if relativeDayOffset != 0 {
                guard let shiftedDay = offset(day, by: relativeDayOffset, unit: "d", timeZone: timeZone) else {
                    result += source.substring(with: match.range)
                    continue
                }
                day = shiftedDay
            }
            if match.range(at: 2).location != NSNotFound {
                guard let amount = Int(source.substring(with: match.range(at: 2))),
                      let shiftedDay = offset(day, by: amount, unit: source.substring(with: match.range(at: 3)), timeZone: timeZone) else {
                    result += source.substring(with: match.range)
                    continue
                }
                day = shiftedDay
            }
            let isOtherDay = relativeDayOffset != 0 || match.range(at: 2).location != NSNotFound
            let defaultFormat = name == "time" ? timeFormat : (isOtherDay ? otherDayFormat ?? dateFormat : dateFormat)
            result += MomentDateFormat.string(from: day, format: format.flatMap { format in format.isEmpty ? nil : format } ?? defaultFormat, timeZone: timeZone, language: language)
        }
        return result + source.substring(from: location)
    }

    /// Keeps malformed template offsets away from integer overflow and Foundation's
    /// extreme calendar ranges. Unrepresentable variables stay written in the template.
    private static let maximumOffsetYears = 10_000

    private static func offset(_ date: Date, by amount: Int, unit: String, timeZone: TimeZone) -> Date? {
        let component: Calendar.Component
        var multiplier = 1
        let secondsPerComponent: Double
        // Only months and minutes differ by their capital.
        switch unit {
        case "y", "Y": component = .year; secondsPerComponent = 366 * 86_400
        case "Q", "q": component = .month; multiplier = 3; secondsPerComponent = 31 * 86_400
        case "M": component = .month; secondsPerComponent = 31 * 86_400
        case "w", "W": component = .day; multiplier = 7; secondsPerComponent = 86_400
        case "d", "D": component = .day; secondsPerComponent = 86_400
        case "h", "H": component = .hour; secondsPerComponent = 3_600
        case "m": component = .minute; secondsPerComponent = 60
        default: component = .second; secondsPerComponent = 1
        }
        let scaledAmount = amount.multipliedReportingOverflow(by: multiplier)
        guard !scaledAmount.overflow,
              abs(Double(scaledAmount.partialValue)) * secondsPerComponent <= Double(maximumOffsetYears) * 366 * 86_400 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(byAdding: component, value: scaledAmount.partialValue, to: date)
    }
}

/// What the person is told of a template that was not inserted whole.
public enum TemplateInsertionProblem: LocalizedError, Equatable {
    /// The note's own properties cannot be read, so the template's, named here, were not added to them.
    case notePropertiesUnreadable(leftOut: [String])

    public var errorDescription: String? {
        switch self {
        case .notePropertiesUnreadable(let leftOut):
            "The template's text was inserted, but its properties were not (\(leftOut.joined(separator: ", "))): "
                + "Graphite can't read this note's own properties. Correct them in Source mode, then add these."
        }
    }
}

/// A template inserted into a note, as Obsidian's Templates plugin does it: the body at
/// the cursor, and the template's properties added to the note's.
public enum TemplateInsertion {
    /// The template's properties and the text after them. Properties are nil when the
    /// template has none, YAML that is not a key/value mapping, or only what YAML reads as comments: a heading between
    /// two dividers (then it stays text).
    public static func parts(of renderedTemplate: String) -> (properties: [NoteProperty]?, body: String) {
        let source = renderedTemplate as NSString
        let frontmatterLength = FrontmatterLocator.length(in: source)
        guard frontmatterLength > 0, let frontmatter = try? MarkdownSemantics.parse(renderedTemplate).frontmatter,
              let properties = NoteProperties.parse(frontmatter),
              !properties.isEmpty || frontmatter.allSatisfy(\.isWhitespace) else { return (nil, renderedTemplate) }
        return (properties, source.substring(from: frontmatterLength))
    }

    /// The note's properties with the template's added. A property the note already has
    /// keeps its value, except that lists (tags, aliases, and other lists) gain the
    /// template's items they lack. Capitals do not matter in a name, as in Obsidian: `Tags` is the note's `tags`.
    public static func mergedProperties(note: [NoteProperty], template: [NoteProperty]) -> [NoteProperty] {
        var merged = note
        for templateProperty in template {
            guard let index = index(of: templateProperty.key, in: merged) else {
                merged.append(templateProperty)
                continue
            }
            switch (merged[index].value, templateProperty.value) {
            case (.list(let noteItems), .list(let templateItems)):
                merged[index].value = .list(noteItems + templateItems.filter { item in !noteItems.contains(item) })
            case (.list(let noteItems), .text(let templateItem)) where !templateItem.isEmpty:
                if !noteItems.contains(templateItem) { merged[index].value = .list(noteItems + [templateItem]) }
            case (.empty, _):
                merged[index].value = templateProperty.value
            default:
                break
            }
        }
        return merged
    }

    /// Where `properties` have the property `key`, written so or with other capitals.
    static func index(of key: String, in properties: [NoteProperty]) -> Int? {
        properties.firstIndex { property in property.key == key }
            ?? properties.firstIndex { property in property.key.caseInsensitiveCompare(key) == .orderedSame }
    }

    /// The names of the template's properties that `edit` leaves out because the note's own cannot be read: they are the
    /// person's to correct, and are never written over.
    public static func propertiesLeftOut(inserting renderedTemplate: String, into text: String) -> [String] {
        guard FrontmatterLocator.length(in: text as NSString) > 0, let templateProperties = parts(of: renderedTemplate).properties else { return [] }
        let frontmatter = try? MarkdownSemantics.parse(text).frontmatter // Unreadable: as YAML that is no mapping.
        return frontmatter.flatMap { yaml in NoteProperties.parse(yaml) } == nil ? templateProperties.map(\.key) : []
    }

    /// The edit that inserts a rendered template into `text` at `selection`. `bodyPrefix`, a line break where the
    /// template starts a line of its own, goes before the template's text, not before its properties. The person is
    /// told of `propertiesLeftOut`.
    public static func edit(inserting renderedTemplate: String, into text: String, at selection: NSRange,
                            declaredTypes: [String: PropertyType] = [:], bodyPrefix: String = "") -> MarkdownTextEdit {
        let source = text as NSString
        // A template with Windows line breaks takes the note's, and the other way round.
        let renderedTemplate = NoteLineBreaks.rewritingEveryLineBreak(of: renderedTemplate, asIn: text)
        let frontmatterLength = FrontmatterLocator.length(in: source)
        // The body never goes inside the note's frontmatter.
        let location = min(max(selection.location, frontmatterLength), source.length)
        let length = min(max(0, NSMaxRange(selection) - location), source.length - location)
        let (templateProperties, body) = parts(of: renderedTemplate)
        let noteProperties: [NoteProperty]? = {
            guard frontmatterLength > 0 else { return [] }
            guard let frontmatter = try? MarkdownSemantics.parse(text).frontmatter else { return nil }
            return NoteProperties.parse(frontmatter, declaredTypes: declaredTypes)
        }()
        guard let templateProperties, !templateProperties.isEmpty, let noteProperties else {
            // Without properties to merge, or with note frontmatter Graphite cannot read,
            // the template goes in as it is.
            let insertion = bodyPrefix + (templateProperties == nil ? renderedTemplate : body)
            return MarkdownTextEdit(range: NSRange(location: location, length: length), replacement: insertion,
                                    selectionAfter: NSRange(location: location + (insertion as NSString).length, length: 0))
        }
        // One edit from the start of the note to the cursor, so it can be undone at once.
        // What only the template has goes in as the template writes it: comments, quotes, the digits of a number.
        let templateFrontmatter = (renderedTemplate as NSString).substring(to: FrontmatterLocator.length(in: renderedTemplate as NSString))
        let lineEnding = NoteLineBreaks.lineBreak(in: text, adding: renderedTemplate) == "\r\n" ? "\r\n" : "\n"
        var newFrontmatter = templateFrontmatter
        if frontmatterLength > 0 {
            // The note's own properties keep their YAML: comments, quotes, the spelling of numbers.
            let merged = mergedProperties(note: noteProperties, template: templateProperties)
            let rewritten = NoteProperties.replacingFrontmatter(in: source.substring(to: frontmatterLength), with: merged, declaredTypes: declaredTypes)
            newFrontmatter = NotePropertyTemplateLines.frontmatter(rewritten, withLinesOf: templateFrontmatter, notInNote: noteProperties)
        }
        if !NoteLineBreaks.endsWithLineBreak(newFrontmatter) { newFrontmatter += lineEnding }
        let between = source.substring(with: NSRange(location: frontmatterLength, length: location - frontmatterLength))
        let replacement = newFrontmatter + between + (between.isEmpty || body.isEmpty ? "" : bodyPrefix) + body
        return MarkdownTextEdit(range: NSRange(location: 0, length: location + length), replacement: replacement,
                                selectionAfter: NSRange(location: (replacement as NSString).length, length: 0))
    }

    /// `edit` with the cursor at the start of the note's text after it, past the frontmatter, for a note made from a
    /// template: with the cursor at the template's end the editor scrolled to it, and a short template on a phone opened
    /// with Properties under the top bar and the title off the screen (second persona review, 2026-12-11). The start of the
    /// text is where Return in the title puts the cursor.
    public static func placingCursorAtTextStart(_ edit: MarkdownTextEdit, in text: String) -> MarkdownTextEdit {
        let editedText = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        return MarkdownTextEdit(range: edit.range, replacement: edit.replacement,
                                selectionAfter: NSRange(location: FrontmatterLocator.length(in: editedText), length: 0))
    }
}

/// The constant patterns of `TemplateRenderer`; `StaticPatternTests` compiles every case.
enum TemplateRendererPattern: String, StaticPatternSet {
    case variablePattern = #"\{\{\s*(title|date|time|yesterday|tomorrow)\s*(?:([+-]\d+)\s*([yQMwdhms]))?\s*(?::(.*?))?\s*\}\}"#

    var options: NSRegularExpression.Options {
        switch self {
        case .variablePattern: [.caseInsensitive]
        }
    }
}
