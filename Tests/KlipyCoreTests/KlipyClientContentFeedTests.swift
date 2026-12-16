//
//  KlipyClientContentFeedTests.swift
//  KlipySDK
//
//  Created by Cortland Walker on 5/15/26.
//

import XCTest
@testable import KlipyCore
@preconcurrency import Mocker

final class KlipyClientContentFeedTests: XCTestCase {

    private var client: KlipyClient!
    private let apiKey = "test-api-key"
    private let customerId = "user-123"

    override func setUp() {
        super.setUp()

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockingURLProtocol.self]
        let session = URLSession(configuration: config)

        client = KlipyClient(
            configuration: .init(apiKey: apiKey),
            customerId: customerId,
            urlSession: session,
            browserUserAgent: { "Mozilla/5.0 (SDK response tests)" },
            adContext: { _ in [:] }
        )
        Mocker.mode = .optin
    }

    override func tearDown() {
        Mocker.removeAll()
        client = nil
        super.tearDown()
    }

    func testTrendingContentPreservesAdvertisementsInFeedOrder() async throws {
        let url = URL(string: "https://api.klipy.com/api/v1/\(apiKey)/gifs/trending")!
        let responseBody = """
        {
          "result": true,
          "data": {
            "data": [
              { "id": "1", "slug": "wave", "type": "gif", "title": "Wave" },
              { "content": "https://klipy.com/advertisement/example", "width": 320, "height": 100, "type": "ad" },
              { "id": "2", "slug": "party", "type": "gif", "title": "Party" }
            ],
            "meta": {
              "item_min_width": 110,
              "ad_max_resize_percent": 30
            },
            "current_page": 1,
            "per_page": 24,
            "has_next": false
          }
        }
        """.data(using: .utf8)!

        let mock = Mock(
            url: url,
            ignoreQuery: true,
            contentType: .json,
            statusCode: 200,
            data: [.get: responseBody]
        )
        mock.register()

        let page = try await client.trendingContent(kind: .gif, page: 1, perPage: 24, locale: "en-US")

        XCTAssertEqual(page.data.count, 3)
        XCTAssertEqual(page.data[0].media?.slug, "wave")
        XCTAssertEqual(page.data[1].advertisement?.content, "https://klipy.com/advertisement/example")
        XCTAssertEqual(page.data[2].media?.slug, "party")
        XCTAssertEqual(page.meta?.itemMinWidth, 110)
        XCTAssertEqual(page.meta?.adMaxResizePercent, 30)
    }

    func testLegacyTrendingAPIFiltersAdvertisementsOutOfMediaResults() async throws {
        let url = URL(string: "https://api.klipy.com/api/v1/\(apiKey)/gifs/trending")!
        let responseBody = """
        {
          "result": true,
          "data": {
            "data": [
              { "id": "1", "slug": "wave", "type": "gif", "title": "Wave" },
              { "content": "https://klipy.com/advertisement/example", "width": 320, "height": 100, "type": "ad" },
              { "id": "2", "slug": "party", "type": "gif", "title": "Party" }
            ],
            "current_page": 1,
            "per_page": 24,
            "has_next": false
          }
        }
        """.data(using: .utf8)!

        let mock = Mock(
            url: url,
            ignoreQuery: true,
            contentType: .json,
            statusCode: 200,
            data: [.get: responseBody]
        )
        mock.register()

        let page = try await client.trending(kind: .gif, page: 1, perPage: 24, locale: "en-US")

        XCTAssertEqual(page.data.map(\.slug), ["wave", "party"])
        XCTAssertEqual(page.meta?.itemMinWidth, 110)
        XCTAssertEqual(page.meta?.adMaxResizePercent, 30)
    }

    func testSearchContentPreservesAdvertisementsInFeedOrder() async throws {
        let url = URL(string: "https://api.klipy.com/api/v1/\(apiKey)/gifs/search")!
        let responseBody = """
        {
          "result": true,
          "data": {
            "data": [
              { "id": "10", "slug": "cheer", "type": "gif", "title": "Cheer" },
              { "content": "https://klipy.com/advertisement/search-example", "width": 320, "height": 50, "type": "ad" },
              { "id": "11", "slug": "celebrate", "type": "gif", "title": "Celebrate" }
            ],
            "current_page": 1,
            "per_page": 24,
            "has_next": false
          }
        }
        """.data(using: .utf8)!

        let mock = Mock(
            url: url,
            ignoreQuery: true,
            contentType: .json,
            statusCode: 200,
            data: [.get: responseBody]
        )
        mock.register()

        let page = try await client.searchContent(kind: .gif, query: "celebrate", page: 1, perPage: 24, locale: "en-US")

        XCTAssertEqual(page.data.count, 3)
        XCTAssertEqual(page.data[0].media?.slug, "cheer")
        XCTAssertEqual(page.data[1].advertisement?.content, "https://klipy.com/advertisement/search-example")
        XCTAssertEqual(page.data[2].media?.slug, "celebrate")
    }

    func testFeedRejectsFalseResultBeforeDecodingItsPayload() async throws {
        for response in [
            #"{"result":false,"data":{"data":[],"current_page":1,"per_page":24,"has_next":false},"message":"Rejected"}"#,
            #"{"result":false,"message":"Rejected"}"#,
        ] {
            Mocker.removeAll()
            let body = Data(response.utf8)
            registerGET(path: "gifs/trending", responseBody: body)

            do {
                _ = try await client.trendingContent(kind: .gif)
                XCTFail("Expected result:false to reject the feed.")
            } catch let KlipyError.apiError(responseBody) {
                XCTAssertEqual(responseBody, body)
            } catch {
                XCTFail("Expected an API rejection, got \(error).")
            }
        }
    }

    func testFeedRejectsInvalidResultFlagsAndPayloadTypes() async throws {
        let page = #"{"data":[],"current_page":1,"per_page":24,"has_next":false}"#
        let responses = [
            "{\"data\":\(page)}",
            "{\"result\":null,\"data\":\(page)}",
            "{\"result\":\"true\",\"data\":\(page)}",
            "{\"result\":1,\"data\":\(page)}",
            #"{"result":true"#,
            #"{"result":true}"#,
            #"{"result":true,"data":null}"#,
            #"{"result":true,"data":"invalid page"}"#,
            #"{"result":true,"data":{"data":[42],"current_page":1,"per_page":24,"has_next":false}}"#,
        ]

        for response in responses {
            Mocker.removeAll()
            registerGET(path: "gifs/search", responseBody: Data(response.utf8))

            do {
                _ = try await client.searchContent(kind: .gif, query: "hello")
                XCTFail("Expected an invalid feed response to fail decoding.")
            } catch KlipyError.decodingError {
                // A true result still requires the requested page and item types.
            } catch {
                XCTFail("Expected a decoding error, got \(error).")
            }
        }
    }

    func testAutocompletePropagatesAPIRejections() async throws {
        for response in [#"{"result":false,"data":[]}"#, #"{"result":false}"#] {
            Mocker.removeAll()
            let body = Data(response.utf8)
            registerGET(path: "autocomplete/hello", responseBody: body)

            do {
                _ = try await client.autocomplete(q: "hello")
                XCTFail("Expected autocomplete to propagate result:false.")
            } catch let KlipyError.apiError(responseBody) {
                XCTAssertEqual(responseBody, body)
            } catch {
                XCTFail("Expected an API rejection, got \(error).")
            }
        }
    }

    func testAutocompletePropagatesInvalidResponses() async throws {
        for response in [
            #"{"data":[]}"#,
            #"{"result":null,"data":[]}"#,
            #"{"result":"true","data":[]}"#,
            #"{"result":true"#,
            #"{"result":true}"#,
            #"{"result":true,"data":{}}"#,
            #"{"result":true,"data":[42]}"#,
        ] {
            Mocker.removeAll()
            registerGET(path: "autocomplete/hello", responseBody: Data(response.utf8))

            do {
                _ = try await client.autocomplete(q: "hello")
                XCTFail("Expected autocomplete to propagate an invalid response.")
            } catch KlipyError.decodingError {
                // Invalid responses must remain distinguishable from an empty suggestion list.
            } catch {
                XCTFail("Expected a decoding error, got \(error).")
            }
        }
    }

    func testAutocompleteAcceptsSuccessfulEmptySuggestions() async throws {
        registerGET(path: "autocomplete/hello", responseBody: Data(#"{"result":true,"data":[]}"#.utf8))

        let suggestions = try await client.autocomplete(q: "hello")

        XCTAssertEqual(suggestions, [])
    }

    private func registerGET(path: String, responseBody: Data) {
        let url = URL(string: "https://api.klipy.com/api/v1/\(apiKey)/\(path)")!
        Mock(url: url, ignoreQuery: true, contentType: .json, statusCode: 200, data: [.get: responseBody]).register()
    }
}
