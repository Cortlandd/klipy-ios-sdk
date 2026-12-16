//
//  KlipyConfiguration.swift
//  KlipySDK
//
//  Created by Cortland Walker on 11/21/25.
//

import Foundation

/// Configuration for the Klipy API client.
/// Use this to provide your API key and client defaults.
/// Create and inject it from your app's configuration boundary rather than hardcoding
/// a live key directly in committed source files.
public struct KlipyConfiguration: Sendable {
    /// Production origin used by existing clients unless another API base URL is supplied.
    public static let defaultAPIBaseURL = URL(string: "https://api.klipy.com")!

    /// Absolute HTTP(S) origin or API root, optionally ending in `/api/v1`.
    /// Query strings, fragments, and embedded credentials are not supported.
    public var apiBaseURL: URL

    /// Your Klipy API key. This is typically part of the path
    /// for all API requests, e.g. `/api/v1/{API_KEY}/gifs/search`.
    public var apiKey: String

    /// Optional default locale (e.g. "en-US") used when
    /// no locale is explicitly passed to client methods.
    public var defaultLocale: String?

    /// Optional default page size used when no `perPage`
    /// value is provided to client methods.
    public var defaultPerPage: Int?

    public init(
        apiKey: String,
        defaultLocale: String? = nil,
        defaultPerPage: Int? = nil
    ) {
        self.init(
            apiKey: apiKey,
            defaultLocale: defaultLocale,
            defaultPerPage: defaultPerPage,
            apiBaseURL: Self.defaultAPIBaseURL
        )
    }

    /// Creates a client configuration for an explicit API origin or versioned API root.
    public init(
        apiKey: String,
        defaultLocale: String? = nil,
        defaultPerPage: Int? = nil,
        apiBaseURL: URL
    ) {
        self.apiBaseURL = apiBaseURL
        self.apiKey = apiKey
        self.defaultLocale = defaultLocale
        self.defaultPerPage = defaultPerPage
    }
}
