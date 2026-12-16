//
//  KlipyClientTests+POST.swift
//  KlipySDK
//
//  Created by Cortland Walker on 11/23/25.
//

import XCTest
@testable import KlipyCore
@preconcurrency import Mocker

final class KlipyClientPostTests: XCTestCase {

    private var client: KlipyClient!
    private let apiKey = "test-api-key"
    
    let customerId = "user-123"

    override func setUp() {
        super.setUp()

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockingURLProtocol.self]
        let session = URLSession(configuration: config)

        let klipyConfig = KlipyConfiguration(apiKey: apiKey)
        client = KlipyClient(configuration: klipyConfig, customerId: customerId, urlSession: session,
                             browserUserAgent: { "Mozilla/5.0 (SDK response tests)" },
            adContext: { _ in [:] })

        // opt-in so only registered mocks are intercepted
        Mocker.mode = .optin
    }

    override func tearDown() {
        Mocker.removeAll()
        client = nil
        super.tearDown()
    }

    // MARK: - Share Trigger

    func testTriggerShare_usesCorrectURLMethodAndBody() async throws {
        let slug = "hello-hi-662"
        let query = "hello"

        let url = URL(string: "https://api.klipy.com/api/v1/\(apiKey)/gifs/share/\(slug)")!

        // Response envelope KlipyClient expects
        let responseBody = """
        { "result": true, "data": {} }
        """.data(using: .utf8)!

        var mock = Mock(
            url: url,
            contentType: .json,
            statusCode: 200,
            data: [.post: responseBody]
        )

        // Verify body payload
        mock.onRequestHandler = OnRequestHandler(
            httpBodyType: [String: String].self
        ) { request, body in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Klipy-Client"), KlipySDKMetadata.clientIdentifier)
            XCTAssertTrue((request.value(forHTTPHeaderField: "User-Agent") ?? "").hasPrefix("Mozilla/5.0"))
            XCTAssertEqual(body!["customer_id"], self.customerId)
            XCTAssertEqual(body!["q"], query)
        }

        let requestExpectation = expectationForRequestingMock(&mock)
        let completionExpectation = expectationForCompletingMock(&mock)
        mock.register()

        try await client.triggerShare(
            kind: .gif,
            slug: slug,
            searchQuery: query
        )

        await fulfillment(
            of: [requestExpectation, completionExpectation],
            timeout: 2.0,
            enforceOrder: false
        )
    }

    // MARK: - Hide from Recent

    func testHideFromRecent_usesCorrectURLAndMethod() async throws {
        let slug = "hello-hi-662"

        let url = URL(string: "https://api.klipy.com/api/v1/\(apiKey)/gifs/recent/\(customerId)/\(slug)")!

        let responseBody = """
        { "result": true, "data": {} }
        """.data(using: .utf8)!

        var mock = Mock(
            url: url,
            contentType: .json,
            statusCode: 200,
            data: [.delete: responseBody]
        )

        mock.onRequestHandler = OnRequestHandler(
            httpBodyType: Data.self
        ) { request, _ in
            XCTAssertEqual(request.httpMethod, "DELETE")
            XCTAssertEqual(request.url, url)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Klipy-Client"), KlipySDKMetadata.clientIdentifier)
            XCTAssertTrue((request.value(forHTTPHeaderField: "User-Agent") ?? "").hasPrefix("Mozilla/5.0"))
        }

        let requestExpectation = expectationForRequestingMock(&mock)
        let completionExpectation = expectationForCompletingMock(&mock)
        mock.register()

        try await client.hideFromRecent(
            kind: .gif,
            slug: slug
        )

        await fulfillment(
            of: [requestExpectation, completionExpectation],
            timeout: 2.0,
            enforceOrder: false
        )
    }

    func testActionsAcceptSuccessfulResultWithoutData() async throws {
        for action in Action.allCases {
            Mocker.removeAll()
            register(action, responseBody: Data(#"{"result":true}"#.utf8))

            try await perform(action)
        }
    }

    func testActionsRejectFalseResultAndPreserveResponseBody() async throws {
        for action in Action.allCases {
            for response in [#"{"result":false,"message":"Rejected"}"#,
                             #"{"result":false,"data":{},"message":"Rejected"}"#] {
                Mocker.removeAll()
                let body = Data(response.utf8)
                register(action, responseBody: body)

                do {
                    try await perform(action)
                    XCTFail("Expected \(action) to reject result:false.")
                } catch let KlipyError.apiError(responseBody) {
                    XCTAssertEqual(responseBody, body)
                } catch {
                    XCTFail("Expected an API rejection for \(action), got \(error).")
                }
            }
        }
    }

    func testActionsRejectMissingInvalidAndMalformedResults() async throws {
        let responses = [
            #"{"data":{}}"#,
            #"{"result":null}"#,
            #"{"result":"true"}"#,
            #"{"result":1}"#,
            #"{"result":true"#,
            "",
        ]

        for action in Action.allCases {
            for response in responses {
                Mocker.removeAll()
                register(action, responseBody: Data(response.utf8))

                do {
                    try await perform(action)
                    XCTFail("Expected \(action) to reject an invalid result envelope.")
                } catch KlipyError.decodingError {
                    // An invalid success flag must not manufacture a successful action.
                } catch {
                    XCTFail("Expected a decoding error for \(action), got \(error).")
                }
            }
        }
    }

    func testActionsPreserveHTTPFailuresBeforeResultValidation() async throws {
        for action in Action.allCases {
            Mocker.removeAll()
            let body = Data("invalid JSON".utf8)
            register(action, responseBody: body, statusCode: 422)

            do {
                try await perform(action)
                XCTFail("Expected \(action) to preserve the HTTP failure.")
            } catch let KlipyError.httpError(statusCode, responseBody) {
                XCTAssertEqual(statusCode, 422)
                XCTAssertEqual(responseBody, body)
            } catch {
                XCTFail("Expected an HTTP error for \(action), got \(error).")
            }
        }
    }

    private enum Action: String, CaseIterable {
        case share, hide, report
    }

    private func register(_ action: Action, responseBody: Data, statusCode: Int = 200) {
        let route = action == .hide ? "recent/\(customerId)" : action.rawValue
        let url = URL(string: "https://api.klipy.com/api/v1/\(apiKey)/gifs/\(route)/hello-hi-662")!
        let method: Mock.HTTPMethod = action == .hide ? .delete : .post
        Mock(url: url, contentType: .json, statusCode: statusCode, data: [method: responseBody]).register()
    }

    private func perform(_ action: Action) async throws {
        switch action {
        case .share:
            try await client.triggerShare(kind: .gif, slug: "hello-hi-662", searchQuery: "hello")
        case .hide:
            try await client.hideFromRecent(kind: .gif, slug: "hello-hi-662")
        case .report:
            try await client.report(kind: .gif, slug: "hello-hi-662", reason: "inappropriate")
        }
    }
}
