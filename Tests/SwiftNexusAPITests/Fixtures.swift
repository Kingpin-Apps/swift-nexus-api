import Foundation
import HTTPTypes
import OpenAPIRuntime
@testable import SwiftNexusAPI

/// Answers each operation with a canned JSON body and records the last request.
final class MockTransport: ClientTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _lastRequest: HTTPRequest?
    private let responses: [String: (Int, String)]

    init(_ responses: [String: (Int, String)]) { self.responses = responses }

    var lastRequest: HTTPRequest? { lock.withLock { _lastRequest } }

    func send(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        lock.withLock { _lastRequest = request }
        guard let (status, json) = responses[operationID] else {
            return (HTTPResponse(status: .notFound), nil)
        }
        return (
            HTTPResponse(status: .init(code: status), headerFields: [.contentType: "application/json"]),
            HTTPBody(json)
        )
    }
}

enum Fixture {
    static let latestBlock = """
    {"time":1765141632,"height":4212345,"hash":"\(String(repeating: "ab", count: 32))",
     "slot":112233445,"epoch":285,"era":"conway","epoch_slot":1234,"size":512,"tx_count":3,
     "output":"1234567890123456789","fees":"512345","previous_block":"\(String(repeating: "cd", count: 32))",
     "confirmations":0}
    """

    static let missingKey = """
    {"error":"Unauthorized","errorCode":"MISSING_API_KEY","message":"Send your API key in the X-Api-Key header.","status":401}
    """
}

func mockClient(_ responses: [String: (Int, String)], apiKey: String = "nxs_test") throws -> (Nexus, MockTransport) {
    let transport = MockTransport(responses)
    let client = Client(
        serverURL: try Network.preprod.url(),
        transport: transport,
        middlewares: [AuthenticationMiddleware(apiKey: apiKey), SubmitResponseMiddleware()]
    )
    return (try Nexus(network: .preprod, apiKey: apiKey, client: client), transport)
}
