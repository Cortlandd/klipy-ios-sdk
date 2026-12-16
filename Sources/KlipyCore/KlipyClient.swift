//
//  KlipyClient.swift
//  KlipySDK
//
//  Created by Cortland Walker on 11/21/25.
//

import Foundation

/// Core Klipy API client using `URLSession` and `async/await`.
public final class KlipyClient: @unchecked Sendable {

    public let configuration: KlipyConfiguration
    private let urlSession: URLSession
    private let browserUserAgent: @Sendable () async -> String
    private let adContext: @Sendable (String) async -> [String: String]
    
    private let resolvedCustomerId: String

    public convenience init(
        configuration: KlipyConfiguration,
        customerId: String? = nil,
        urlSession: URLSession = .shared
    ) {
        self.init(
            configuration: configuration,
            customerId: customerId,
            urlSession: urlSession,
            browserUserAgent: { await KlipyBrowserUserAgentProvider.shared.userAgent() }
        )
    }

    init(
        configuration: KlipyConfiguration,
        customerId: String? = nil,
        urlSession: URLSession = .shared,
        browserUserAgent: @escaping @Sendable () async -> String,
        adContext: @escaping @Sendable (String) async -> [String: String] = {
            await KlipyAdRequestContext.defaultQueryItems(userAgent: $0)
        }
    ) {
        self.configuration = configuration
        self.urlSession = urlSession
        self.browserUserAgent = browserUserAgent
        self.adContext = adContext
        self.resolvedCustomerId = KlipyCustomerIdProvider.resolve(provided: customerId)
    }

    /// Creates a client with default base URL.
    public static func live(apiKey: String) -> KlipyClient {
        live(apiKey: apiKey, apiBaseURL: KlipyConfiguration.defaultAPIBaseURL)
    }

    /// Creates an independent client for an explicit API origin or versioned API root.
    public static func live(apiKey: String, apiBaseURL: URL) -> KlipyClient {
        KlipyClient(
            configuration: KlipyConfiguration(apiKey: apiKey, apiBaseURL: apiBaseURL),
            urlSession: .shared
        )
    }
}

// MARK: - Core request helpers

private extension KlipyClient {
    func buildURL(
        pathComponents: [String],
        queryItems: [String: String] = [:]
    ) throws -> URL {
        guard let base = URLComponents(url: configuration.apiBaseURL, resolvingAgainstBaseURL: false),
              let scheme = base.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = base.host, !host.isEmpty,
              base.user == nil, base.password == nil, base.query == nil, base.fragment == nil
        else { throw KlipyError.invalidURL }

        var url = configuration.apiBaseURL
        let hasAPIRoot = url.path.split(separator: "/").suffix(2).elementsEqual(["api", "v1"])
        let componentsToAppend = hasAPIRoot && pathComponents.starts(with: ["api", "v1"])
            ? Array(pathComponents.dropFirst(2)) : pathComponents
        for component in componentsToAppend {
            url.appendPathComponent(component)
        }

        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if !queryItems.isEmpty {
            components?.queryItems = queryItems.map {
                URLQueryItem(name: $0.key, value: $0.value)
            }
        }

        guard let finalURL = components?.url else {
            throw KlipyError.invalidURL
        }
        return finalURL
    }

    func request<T: Decodable & Sendable>(
        pathComponents: [String],
        queryItems: [String: String] = [:],
        method: String = "GET",
        body: Data? = nil
    ) async throws -> T {
        let url = try buildURL(pathComponents: pathComponents, queryItems: queryItems)
        let browserUserAgent = await self.browserUserAgent()
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(KlipySDKMetadata.clientIdentifier, forHTTPHeaderField: "X-Klipy-Client")
        if body != nil {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        do {
            let (data, response) = try await urlSession.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw KlipyError.httpError(statusCode: -1, body: data)
            }
            guard (200..<300).contains(http.statusCode) else {
                throw KlipyError.httpError(statusCode: http.statusCode, body: data)
            }

            do {
                let decoder = JSONDecoder()
                let status = try decoder.decode(ResponseResult.self, from: data)
                guard status.result else { throw KlipyError.apiError(body: data) }
                return try decoder.decode(T.self, from: data)
            } catch let error as KlipyError {
                throw error
            } catch {
                throw KlipyError.decodingError(underlying: error)
            }
        } catch let error as KlipyError {
            throw error
        } catch {
            throw KlipyError.transportError(underlying: error)
        }
    }
}

// MARK: - Generic media endpoints (by type)

public extension KlipyClient {
    private func defaultContentQueryItems() async -> [String: String] {
        let browserUserAgent = await self.browserUserAgent()
        return await adContext(browserUserAgent)
    }

    private func contentPage(
        pathComponents: [String],
        queryItems: [String: String]
    ) async throws -> KlipyPage<KlipyContentItem> {
        let envelope: KlipyEnvelope<KlipyPage<KlipyContentItem>> = try await request(
            pathComponents: pathComponents,
            queryItems: queryItems
        )
        return envelope.data
    }

    /// Trending items for a given media type, preserving ads alongside media items.
    func trendingContent(
        kind: KlipyMediaType,
        page: Int? = nil,
        perPage: Int? = nil,
        locale: String? = nil
    ) async throws -> KlipyPage<KlipyContentItem> {
        var params = await defaultContentQueryItems()
        if let page = page { params["page"] = String(page) }
        if let per = perPage ?? configuration.defaultPerPage {
            params["per_page"] = String(per)
        }
        if let loc = locale ?? configuration.defaultLocale {
            params["locale"] = loc
        }

        params["customer_id"] = resolvedCustomerId

        return try await contentPage(
            pathComponents: ["api", "v1", configuration.apiKey, kind.pathSegment, "trending"],
            queryItems: params
        )
    }

    /// Search API for a given media type, preserving ads alongside media items.
    func searchContent(
        kind: KlipyMediaType,
        query: String,
        page: Int? = nil,
        perPage: Int? = nil,
        locale: String? = nil
    ) async throws -> KlipyPage<KlipyContentItem> {
        var params = await defaultContentQueryItems()
        params["q"] = query
        if let page = page { params["page"] = String(page) }
        if let per = perPage ?? configuration.defaultPerPage {
            params["per_page"] = String(per)
        }
        if let loc = locale ?? configuration.defaultLocale {
            params["locale"] = loc
        }

        params["customer_id"] = resolvedCustomerId

        return try await contentPage(
            pathComponents: ["api", "v1", configuration.apiKey, kind.pathSegment, "search"],
            queryItems: params
        )
    }

    /// Recent items per user for a given media type, preserving ads alongside media items.
    func recentContent(
        kind: KlipyMediaType,
        page: Int? = nil,
        perPage: Int? = nil,
        locale: String? = nil,
        adParams: [String: String]? = nil
    ) async throws -> KlipyPage<KlipyContentItem> {
        var params = await defaultContentQueryItems()
        if let page = page { params["page"] = String(page) }
        if let per = perPage ?? configuration.defaultPerPage {
            params["per_page"] = String(per)
        }
        if let loc = locale ?? configuration.defaultLocale {
            params["locale"] = loc
        }
        if let adParams = adParams {
            for (k, v) in adParams {
                params[k] = v
            }
        }

        return try await contentPage(
            pathComponents: ["api", "v1", configuration.apiKey, kind.pathSegment, "recent", resolvedCustomerId],
            queryItems: params
        )
    }

    /// Trending items for a given media type.
    func trending(
        kind: KlipyMediaType,
        page: Int? = nil,
        perPage: Int? = nil,
        locale: String? = nil
    ) async throws -> KlipyPage<KlipyMedia> {
        let page = try await trendingContent(
            kind: kind,
            page: page,
            perPage: perPage,
            locale: locale
        )
        return page.mediaPage
    }

    /// Search API for a given media type.
    func search(
        kind: KlipyMediaType,
        query: String,
        page: Int? = nil,
        perPage: Int? = nil,
        locale: String? = nil
    ) async throws -> KlipyPage<KlipyMedia> {
        let page = try await searchContent(
            kind: kind,
            query: query,
            page: page,
            perPage: perPage,
            locale: locale
        )
        return page.mediaPage
    }

    /// Recent items per user for a given media type.
    func recent(
        kind: KlipyMediaType,
        page: Int? = nil,
        perPage: Int? = nil,
        locale: String? = nil,
        adParams: [String: String]? = nil
    ) async throws -> KlipyPage<KlipyMedia> {
        let page = try await recentContent(
            kind: kind,
            page: page,
            perPage: perPage,
            locale: locale,
            adParams: adParams
        )
        return page.mediaPage
    }


    /// {kind} - Items API: fetch items by ID/slug list.
    ///
    /// Exact parameter name (e.g. `slugs` or `ids`) should be aligned with docs.

    func items(
        kind: KlipyMediaType,
        ids: String?,
        slugs: String?
    ) async throws -> [KlipyMedia] {
        var params = await defaultContentQueryItems()
        let hasIds = ids?.isEmpty == false
        let hasSlugs = slugs?.isEmpty == false

        if let ids, !ids.isEmpty {
            params["ids"] = ids
        }
        
        if let slugs, !slugs.isEmpty {
            params["slugs"] = slugs
        }
        
        // Require exactly one of ids or slugs.
        if hasIds == hasSlugs {
            throw KlipyError.invalidParameters(message: "Provide either ids OR slugs (comma-separated), not both.")
        }

        let envelope: KlipyEnvelope<KlipyMediaListPayload> = try await request(
            pathComponents: ["api", "v1", configuration.apiKey, kind.pathSegment, "items"],
            queryItems: params
        )

        return envelope.data.data
    }

    /// Items API using a strongly typed selector for IDs or slugs.
    func items(
        kind: KlipyMediaType,
        selector: KlipyItemsSelector
    ) async throws -> [KlipyMedia] {
        switch selector {
        case .ids(let ids):
            return try await items(
                kind: kind,
                ids: ids.joined(separator: ","),
                slugs: nil
            )
        case .slugs(let slugs):
            return try await items(
                kind: kind,
                ids: nil,
                slugs: slugs.joined(separator: ",")
            )
        }
    }

    /// Single item by slug/ID.
    func item(
        kind: KlipyMediaType,
        slugOrId: String
    ) async throws -> KlipyMedia {
        let envelope: KlipyEnvelope<KlipyMedia> = try await request(
            pathComponents: ["api", "v1", configuration.apiKey, kind.pathSegment, slugOrId],
            queryItems: await defaultContentQueryItems()
        )
        return envelope.data
    }


    /// Categories for a given media type.
    func categories(
        kind: KlipyMediaType,
        locale: String? = nil
    ) async throws -> [KlipyCategory] {
        var params = await defaultContentQueryItems()
        if let loc = locale ?? configuration.defaultLocale {
            params["locale"] = loc
        }

        // The API returns:
        // { "result": true, "data": { "locale": "...", "categories": [ ... ] } }
        let envelope: KlipyEnvelope<KlipyCategoryPayload> = try await request(
            pathComponents: ["api", "v1", configuration.apiKey, kind.pathSegment, "categories"],
            queryItems: params
        )

        return envelope.data.categories
    }

    /// Hide an item from a user's Recent list.
    ///
    /// DELETE /api/v1/{app_key}/{kind}/recent/{customer_id}/{slug}
    func hideFromRecent(
        kind: KlipyMediaType,
        slug: String
    ) async throws {
        _ = try await request(
            pathComponents: [
                "api", "v1", configuration.apiKey,
                kind.pathSegment, "recent", resolvedCustomerId, slug
            ],
            method: "DELETE"
        ) as EmptyResponse
    }


    /// Share trigger: notify Klipy that a user shared an item.
    ///
    /// POST /api/v1/{app_key}/{kind}/share/{slug}
    /// Body: { "customer_id": "...", "q": "search string that led to this share" }
    func triggerShare(
        kind: KlipyMediaType,
        slug: String,
        searchQuery: String
    ) async throws {
        struct Payload: Codable {
            let customer_id: String
            let q: String
        }

        let payload = Payload(customer_id: resolvedCustomerId, q: searchQuery)
        let body = try JSONEncoder().encode(payload)

        _ = try await request(
            pathComponents: [
                "api", "v1", configuration.apiKey,
                kind.pathSegment, "share", slug
            ],
            method: "POST",
            body: body
        ) as EmptyResponse
    }

    /// Report API: flag an item as inappropriate / problematic.
    ///
    /// POST /api/v1/{app_key}/{kind}/report/{slug}
    /// Body: { "customer_id"?: "...", "reason": "..." }
    func report(
        kind: KlipyMediaType,
        slug: String,
        reason: String
    ) async throws {
        struct Payload: Codable {
            let customer_id: String?
            let reason: String
        }

        let payload = Payload(customer_id: resolvedCustomerId, reason: reason)
        let body = try JSONEncoder().encode(payload)

        _ = try await request(
            pathComponents: [
                "api", "v1", configuration.apiKey, kind.pathSegment, "report", slug
            ],
            method: "POST",
            body: body
        ) as EmptyResponse
    }

    /// Search Suggestions API.
    func searchSuggestions(
        limit: Int = 10,
        query: String
    ) async throws -> [String] {
        var params: [String: String] = [:]
        
        params["limit"] = limit.description

        let envelope: KlipyEnvelope<[String]> = try await request(
            pathComponents: ["api", "v1", configuration.apiKey, "search-suggestions", query],
            queryItems: params
        )
        return envelope.data
    }
    
    func autocomplete(
        limit: Int = 10,
        q: String
    ) async throws -> [String] {
        let path = [
            "api", "v1", configuration.apiKey,
            "autocomplete", q
        ]
        let params = ["limit": limit.description]

        let envelope: KlipyEnvelope<[String]> = try await request(
            pathComponents: path,
            queryItems: params
        )
        return envelope.data
    }

}

/// Marker type for endpoints that return an empty response.
private struct EmptyResponse: Codable {}

/// Every SDK endpoint must explicitly confirm success before its payload is decoded.
private struct ResponseResult: Decodable {
    let result: Bool
}
