/**
 * File: MyPaperTemplateList.swift
 * -------------------------------
 * Layer: Core
 * Description: What is read of the folder where My Templates kept paper templates until 11/12/2026, to move them into
 *              the vault's Templates folder: the folder, its arrangement file and the templates it hid.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import Foundation

/// Why `.obsidian/graphite-templates/templates.json` is refused rather than read; the file is then left as it is.
public enum MyPaperTemplateListError: Error, Equatable {
    case notAJSONObject
    case fieldNotAnArray(String)
}

/// The arrangement My Templates kept beside its paper templates (one-page PDFs in `directory`) until they moved into the
/// Templates folder (`VaultStore.moveLegacyPaperTemplatesIntoLibrary`): which templates were hidden, for them to move into
/// a group of their own. Their order is not read: the Templates folder lists by name.
public struct MyPaperTemplateList: Equatable, Sendable {
    public static let directory = ".obsidian/graphite-templates"
    public static let configurationPath = directory + "/templates.json"
    public static let fileExtension = "pdf"

    public private(set) var hiddenFileNames: Set<String> = []

    public init() {}

    /// Reads the file's data; nothing means no arrangement. Throws for a file that is not this format, which is then
    /// left in place.
    public init(configurationData: Data?) throws {
        guard let configurationData, !configurationData.isEmpty else { return }
        let decoded = try? JSONDecoder().decode(JSONValue.self, from: configurationData) // Not JSON is refused below.
        guard case .object(let object) = decoded else { throw MyPaperTemplateListError.notAJSONObject }
        switch object["hidden"] {
        case .array(let entries)?:
            hiddenFileNames = Set(entries.compactMap { entry in
                if case .string(let name) = entry, !name.isEmpty { return name }
                return nil
            })
        case nil, .null?:
            break
        default:
            throw MyPaperTemplateListError.fieldNotAnArray("hidden")
        }
    }
}
