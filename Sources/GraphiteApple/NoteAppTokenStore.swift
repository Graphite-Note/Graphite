/**
 * File: NoteAppTokenStore.swift
 * -----------------------------
 * Layer: Apple
 * Description: The tokens Import from Another App reads Notion and Airtable with, kept in the device's keychain: never in
 *              the vault, the preferences, a file or a log.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import Foundation
import Security

/// The token of an app that is imported from through its API, in the device's keychain. It is read only when such an
/// import starts, and handed to the transport that adds it to the requests to that app's API alone.
public struct NoteAppTokenStore: Sendable {
    /// The keychain item's service: stored values, since changing one forgets the token.
    enum Service: String, Sendable {
        case notion = "Graphite Notion Import"
        case airtable = "Graphite Airtable Import"
    }

    private let service: Service
    private let account: String

    /// The store of the device's one Notion integration token (`ntn_…`). Tests give an account of their own.
    public static func notion(account: String = "integration token") -> NoteAppTokenStore {
        NoteAppTokenStore(service: .notion, account: account)
    }

    /// The store of the device's one Airtable personal access token (`pat…`). Tests give an account of their own.
    public static func airtable(account: String = "personal access token") -> NoteAppTokenStore {
        NoteAppTokenStore(service: .airtable, account: account)
    }

    private var item: KeychainGenericPasswordItem {
        KeychainGenericPasswordItem(service: service.rawValue, account: account)
    }

    /// The stored token, nil when none is stored or the keychain cannot be read.
    public func token() -> String? {
        let (status, data) = item.read()
        guard status == errSecSuccess, let data, !data.isEmpty else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Keeps `token`, its spaces and line breaks trimmed, or forgets the stored one when it is empty.
    public func setToken(_ token: String) throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return try forgetToken() }
        let status = item.write(Data(trimmed.utf8))
        guard status == errSecSuccess else { throw NoteAppTokenStoreError(status: status) }
    }

    public func forgetToken() throws {
        let status = item.delete()
        guard status == errSecSuccess || status == errSecItemNotFound else { throw NoteAppTokenStoreError(status: status) }
    }
}

public struct NoteAppTokenStoreError: LocalizedError, Equatable {
    let status: OSStatus
    public var errorDescription: String? { "The keychain did not keep the token (\(status))." }
}
