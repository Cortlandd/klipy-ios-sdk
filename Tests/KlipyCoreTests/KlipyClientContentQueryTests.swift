//
//  KlipyClientContentQueryTests.swift
//  KlipySDK
//
//  Created by Cortland Walker on 5/15/26.
//

import XCTest
@testable import KlipyCore
@preconcurrency import Mocker

final class KlipyClientContentQueryTests: XCTestCase {

    private var client: KlipyClient!
    private let apiKey = "test-api-key"
    private let customerId = "user-123"

    override func setUp() {
        super.setUp()

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockingURLProtocol.self]
        let session = URLSession(configuration: config)

        let klipyConfig = KlipyConfiguration(apiKey: apiKey)
        client = KlipyClient(configuration: klipyConfig, customerId: customerId, urlSession: session,
                             browserUserAgent: { "Mozilla/5.0 (SDK response tests)" },
                             adContext: Self.adContext)
        Mocker.mode = .optin
    }

    override func tearDown() {
        Mocker.removeAll()
        client = nil
        super.tearDown()
    }

    func testSearchAddsAdIframeAndAdContextToContentRequests() async throws {
        let url = URL(string: "https://api.klipy.com/api/v1/\(apiKey)/gifs/search")!
        let responseBody = """
        { "result": true, "data": { "data": [], "current_page": 1, "per_page": 24, "has_next": false } }
        """.data(using: .utf8)!

        var mock = Mock(
            url: url,
            ignoreQuery: true,
            contentType: .json,
            statusCode: 200,
            data: [.get: responseBody]
        )

        mock.onRequestHandler = OnRequestHandler(httpBodyType: Data.self) { request, _ in
            guard let url = request.url else {
                XCTFail("Expected a request URL.")
                return
            }
            let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let query = Dictionary(uniqueKeysWithValues: queryItems.map { ($0.name, $0.value ?? "") })

            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.host, "api.klipy.com")
            XCTAssertEqual(request.url?.path, "/api/v1/\(self.apiKey)/gifs/search")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
            XCTAssertTrue((request.value(forHTTPHeaderField: "User-Agent") ?? "").hasPrefix("Mozilla/5.0"))
            XCTAssertEqual(query["ad-iframe"], "1")
            XCTAssertEqual(query["ad-min-width"], "50")
            XCTAssertEqual(query["ad-min-height"], "50")
            XCTAssertEqual(query["ad-max-height"], "200")
            XCTAssertEqual(query["ad-os"], "ios")
            XCTAssertEqual(query["ad-model"], "iphone")
            XCTAssertNotNil(query["ad-device-w"])
            XCTAssertNotNil(query["ad-device-h"])
            XCTAssertNotNil(query["ad-pxratio"])
            XCTAssertTrue((query["ad-user-agent"] ?? "").hasPrefix("Mozilla/5.0"))
            XCTAssertEqual(query["customer_id"], self.customerId)
            XCTAssertEqual(query["q"], "party")
            XCTAssertEqual(query["page"], "1")
            XCTAssertEqual(query["per_page"], "24")
            XCTAssertEqual(query["locale"], "en-US")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Klipy-Client"), KlipySDKMetadata.clientIdentifier)
        }

        let requestExpectation = expectationForRequestingMock(&mock)
        let completionExpectation = expectationForCompletingMock(&mock)
        mock.register()

        _ = try await client.searchGIFs(query: "party", page: 1, perPage: 24, locale: "en-US")

        await fulfillment(
            of: [requestExpectation, completionExpectation],
            timeout: 2.0,
            enforceOrder: false
        )
    }

    func testConfiguredAPIBaseURLPreservesSearchRequests() async throws {
        let bases = [
            ("https://api-playground.klipy.com", "/api/v1"),
            ("https://api-playground.klipy.com/", "/api/v1"),
            ("https://api-playground.klipy.com/api/v1", "/api/v1"),
            ("https://api-playground.klipy.com/api/v1/", "/api/v1"),
            ("https://proxy.example.com/klipy", "/klipy/api/v1"),
            ("https://proxy.example.com/klipy/api/v1/", "/klipy/api/v1"),
            ("http://localhost:8080/klipy/api/v1", "/klipy/api/v1")
        ]
        let responseBody = """
        { "result": true, "data": { "data": [], "current_page": 2, "per_page": 12, "has_next": false } }
        """.data(using: .utf8)!

        for (base, expectedRoot) in bases {
            let baseURL = try XCTUnwrap(URL(string: base))
            var expectedComponents = try XCTUnwrap(URLComponents(url: baseURL, resolvingAgainstBaseURL: false))
            expectedComponents.path = "\(expectedRoot)/\(apiKey)/gifs/search"
            let expectedURL = try XCTUnwrap(expectedComponents.url)
            let configuredClient = makeClient(
                configuration: KlipyConfiguration(
                    apiKey: apiKey,
                    defaultLocale: "ka-GE",
                    defaultPerPage: 12,
                    apiBaseURL: baseURL
                ),
                customerId: customerId
            )
            var mock = Mock(
                url: expectedURL,
                ignoreQuery: true,
                contentType: .json,
                statusCode: 200,
                data: [.get: responseBody]
            )
            mock.onRequestHandler = OnRequestHandler(httpBodyType: Data.self) { request, _ in
                guard let url = request.url else {
                    XCTFail("Expected a request URL.")
                    return
                }
                let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let query = Dictionary(uniqueKeysWithValues: queryItems.map { ($0.name, $0.value ?? "") })

                XCTAssertEqual(url.scheme, expectedURL.scheme)
                XCTAssertEqual(url.host, expectedURL.host)
                XCTAssertEqual(url.port, expectedURL.port)
                XCTAssertEqual(url.path, expectedURL.path)
                XCTAssertEqual(request.httpMethod, "GET")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
                XCTAssertEqual(request.value(forHTTPHeaderField: "X-Klipy-Client"), KlipySDKMetadata.clientIdentifier)
                XCTAssertTrue((request.value(forHTTPHeaderField: "User-Agent") ?? "").hasPrefix("Mozilla/5.0"))
                XCTAssertEqual(query["q"], "party & dance + joy")
                XCTAssertEqual(query["page"], "2")
                XCTAssertEqual(query["per_page"], "12")
                XCTAssertEqual(query["locale"], "ka-GE")
                XCTAssertEqual(query["customer_id"], self.customerId)
                XCTAssertEqual(query["ad-iframe"], "1")
                XCTAssertTrue((query["ad-user-agent"] ?? "").hasPrefix("Mozilla/5.0"))
            }

            let requestExpectation = expectationForRequestingMock(&mock)
            let completionExpectation = expectationForCompletingMock(&mock)
            mock.register()

            _ = try await configuredClient.searchGIFs(query: "party & dance + joy", page: 2)

            await fulfillment(of: [requestExpectation, completionExpectation], timeout: 2.0)
            Mocker.removeAll()
        }
    }

    func testAPIBaseURLIsIsolatedBetweenClients() async throws {
        let playgroundURL = URL(string: "https://api-playground.klipy.com")!
        let playgroundClient = makeClient(
            configuration: KlipyConfiguration(
                apiKey: "playground-key", defaultLocale: "ka-GE", defaultPerPage: 12,
                apiBaseURL: playgroundURL
            ),
            customerId: "playground-customer"
        )
        let productionClient = makeClient(
            configuration: KlipyConfiguration(apiKey: "production-key", defaultLocale: "en-US", defaultPerPage: 24),
            customerId: "production-customer"
        )
        let requests = [
            (playgroundClient, "https://api-playground.klipy.com/api/v1/playground-key/gifs/search", "playground-customer", "ka-GE", "12"),
            (productionClient, "https://api.klipy.com/api/v1/production-key/gifs/search", "production-customer", "en-US", "24")
        ]
        let responseBody = """
        { "result": true, "data": { "data": [], "current_page": 1, "per_page": 24, "has_next": false } }
        """.data(using: .utf8)!
        var expectations: [XCTestExpectation] = []

        for (_, expectedAddress, expectedCustomer, expectedLocale, expectedPerPage) in requests {
            let expectedURL = try XCTUnwrap(URL(string: expectedAddress))
            var mock = Mock(
                url: expectedURL,
                ignoreQuery: true,
                contentType: .json,
                statusCode: 200,
                data: [.get: responseBody]
            )
            mock.onRequestHandler = OnRequestHandler(httpBodyType: Data.self) { request, _ in
                guard let url = request.url else {
                    XCTFail("Expected a request URL.")
                    return
                }
                let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let query = Dictionary(uniqueKeysWithValues: queryItems.map { ($0.name, $0.value ?? "") })

                XCTAssertEqual(url.host, expectedURL.host)
                XCTAssertEqual(url.path, expectedURL.path)
                XCTAssertEqual(query["customer_id"], expectedCustomer)
                XCTAssertEqual(query["locale"], expectedLocale)
                XCTAssertEqual(query["per_page"], expectedPerPage)
                XCTAssertEqual(query["q"], "wave")
            }
            expectations.append(expectationForRequestingMock(&mock))
            expectations.append(expectationForCompletingMock(&mock))
            mock.register()
        }

        for (configuredClient, _, _, _, _) in requests {
            _ = try await configuredClient.searchGIFs(query: "wave")
        }

        await fulfillment(of: expectations, timeout: 2.0)
    }

    func testLiveFactoryPreservesDefaultAndConfiguredAPIBaseURLs() {
        let productionURL = URL(string: "https://api.klipy.com")!
        let playgroundURL = URL(string: "https://api-playground.klipy.com")!

        XCTAssertEqual(KlipyConfiguration(apiKey: apiKey).apiBaseURL, productionURL)
        XCTAssertEqual(KlipyClient.live(apiKey: apiKey).configuration.apiBaseURL, productionURL)
        XCTAssertEqual(
            KlipyClient.live(apiKey: apiKey, apiBaseURL: playgroundURL).configuration.apiBaseURL,
            playgroundURL
        )
    }

    func testRelativeAPIBaseURLThrowsInvalidURL() async throws {
        let configuredClient = makeClient(
            configuration: KlipyConfiguration(apiKey: apiKey, apiBaseURL: URL(string: "/api/v1")!),
            customerId: customerId
        )

        do {
            _ = try await configuredClient.searchGIFs(query: "party")
            XCTFail("Expected a relative API base URL to be rejected.")
        } catch KlipyError.invalidURL {
        } catch {
            XCTFail("Expected invalidURL, received \(error).")
        }
    }

    func testRecentPreservesExplicitAdParametersAndAddsAdIframe() async throws {
        let url = URL(string: "https://api.klipy.com/api/v1/\(apiKey)/gifs/recent/\(customerId)")!
        let responseBody = """
        { "result": true, "data": { "data": [], "current_page": 1, "per_page": 24, "has_next": false } }
        """.data(using: .utf8)!

        var mock = Mock(
            url: url,
            ignoreQuery: true,
            contentType: .json,
            statusCode: 200,
            data: [.get: responseBody]
        )

        mock.onRequestHandler = OnRequestHandler(httpBodyType: Data.self) { request, _ in
            guard let url = request.url else {
                XCTFail("Expected a request URL.")
                return
            }
            let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let query = Dictionary(uniqueKeysWithValues: queryItems.map { ($0.name, $0.value ?? "") })

            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(query["ad-iframe"], "1")
            XCTAssertEqual(query["ad-min-width"], "320")
            XCTAssertEqual(query["ad-max-height"], "250")
            XCTAssertTrue((query["ad-user-agent"] ?? "").hasPrefix("Mozilla/5.0"))
        }

        let requestExpectation = expectationForRequestingMock(&mock)
        let completionExpectation = expectationForCompletingMock(&mock)
        mock.register()

        _ = try await client.recent(
            kind: .gif,
            page: 1,
            perPage: 24,
            locale: "en-US",
            adParams: [
                "ad-min-width": "320",
                "ad-max-height": "250"
            ]
        )

        await fulfillment(
            of: [requestExpectation, completionExpectation],
            timeout: 2.0,
            enforceOrder: false
        )
    }

    func testItemAddsAdIframeToSingleContentRequests() async throws {
        let slug = "hello-hi-662"
        let url = URL(string: "https://api.klipy.com/api/v1/\(apiKey)/gifs/\(slug)")!
        let responseBody = """
        { "result": true, "data": { "id": "1", "slug": "\(slug)", "type": "gif", "title": "Hello" } }
        """.data(using: .utf8)!

        var mock = Mock(
            url: url,
            ignoreQuery: true,
            contentType: .json,
            statusCode: 200,
            data: [.get: responseBody]
        )

        mock.onRequestHandler = OnRequestHandler(httpBodyType: Data.self) { request, _ in
            guard let url = request.url else {
                XCTFail("Expected a request URL.")
                return
            }
            let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let query = Dictionary(uniqueKeysWithValues: queryItems.map { ($0.name, $0.value ?? "") })

            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(query["ad-iframe"], "1")
            XCTAssertTrue((query["ad-user-agent"] ?? "").hasPrefix("Mozilla/5.0"))
        }

        let requestExpectation = expectationForRequestingMock(&mock)
        let completionExpectation = expectationForCompletingMock(&mock)
        mock.register()

        _ = try await client.gif(slug: slug)

        await fulfillment(
            of: [requestExpectation, completionExpectation],
            timeout: 2.0,
            enforceOrder: false
        )
    }

    // Fixed system context keeps request assembly tests independent of UIKit startup.
    private static let adContext: @Sendable (String) async -> [String: String] = { userAgent in
        [
            "ad-iframe": "1", "ad-min-width": "50", "ad-min-height": "50",
            "ad-max-height": "200", "ad-os": "ios", "ad-model": "iphone",
            "ad-device-w": "390", "ad-device-h": "844", "ad-pxratio": "3",
            "ad-user-agent": userAgent
        ]
    }

    private func makeClient(configuration: KlipyConfiguration, customerId: String) -> KlipyClient {
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.protocolClasses = [MockingURLProtocol.self]
        let session = URLSession(configuration: sessionConfiguration)
        addTeardownBlock { session.invalidateAndCancel() }
        return KlipyClient(configuration: configuration, customerId: customerId, urlSession: session,
                           browserUserAgent: { "Mozilla/5.0 (SDK response tests)" },
                             adContext: Self.adContext)
    }
}
