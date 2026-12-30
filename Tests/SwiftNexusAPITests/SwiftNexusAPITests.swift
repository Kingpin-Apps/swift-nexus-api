import Foundation
import OpenAPIRuntime
import Testing
@testable import SwiftNexusAPI

@Suite("Client configuration")
struct ConfigurationTests {
    @Test("Every network uses the one documented server")
    func networkURLs() throws {
        for network in Network.allCases {
            #expect(try network.url().absoluteString == "https://nexus.gerowallet.io")
        }
    }

    @Test("Each network reads its own environment variable")
    func environmentVariables() {
        #expect(Network.mainnet.defaultEnvironmentVariable == "NEXUS_API_KEY")
        #expect(Network.preprod.defaultEnvironmentVariable == "NEXUS_API_KEY_PREPROD")
        #expect(Network.preview.defaultEnvironmentVariable == "NEXUS_API_KEY_PREVIEW")
    }

    @Test("Network raw values match the API's network parameter")
    func rawValues() {
        #expect(Network.preprod.rawValue == "CARDANO_PREPROD")
    }

    @Test("An explicit key is used")
    func explicitKey() throws {
        let api = try Nexus(network: .mainnet, apiKey: "nxs_abc")
        #expect(api.apiKey == "nxs_abc")
    }

    @Test("A missing key throws")
    func missingKey() {
        #expect(throws: NexusError.self) {
            try Nexus(network: .mainnet, environmentVariable: "NEXUS_TEST_UNSET_VARIABLE")
        }
    }

    @Test("A malformed base path throws")
    func invalidBasePath() {
        #expect(throws: NexusError.self) {
            try Nexus(network: .mainnet, apiKey: "nxs_abc", basePath: "not a url")
        }
    }

    @Test("Requests carry the key in X-Api-Key, not Authorization")
    func apiKeyHeader() async throws {
        let (api, transport) = try mockClient(["getLatestBlock": (200, Fixture.latestBlock)], apiKey: "nxs_value")
        _ = try await api.client.getLatestBlock()
        #expect(transport.lastRequest?.headerFields[.xApiKey] == "nxs_value")
        #expect(transport.lastRequest?.headerFields[.authorization] == nil)
    }
}

@Suite("Decoding")
struct DecodingTests {
    @Test("Latest block decodes from application/json")
    func latestBlock() async throws {
        let (api, _) = try mockClient(["getLatestBlock": (200, Fixture.latestBlock)])
        let block = try await api.client.getLatestBlock().ok.body.json
        #expect(block.height == 4_212_345)
        #expect(block.output == "1234567890123456789")
    }

    @Test("A query network parameter is sent when given")
    func networkQuery() async throws {
        let (api, transport) = try mockClient(["getLatestBlock": (200, Fixture.latestBlock)])
        _ = try await api.client.getLatestBlock(query: .init(network: .cardanoPreprod))
        #expect(transport.lastRequest?.path?.contains("network=CARDANO_PREPROD") == true)
    }

    @Test("An error decodes as ErrorResponse")
    func errorResponse() async throws {
        let (api, _) = try mockClient(["getLatestBlock": (503, Fixture.missingKey)])
        let error = try await api.client.getLatestBlock().serviceUnavailable.body.json
        #expect(error.errorCode == "MISSING_API_KEY")
        #expect(error.status == 401)
    }

    @Test("Other chains' operations carry a chain prefix")
    func chainPrefixes() async throws {
        let (api, _) = try mockClient(["btcGetLatestBlock": (200, "{}")])
        _ = try await api.client.btcGetLatestBlock()
    }

    static let txId = "cc910bb4827866a0c0e0a60a6eb5911357d2c76b5e1ca0a922b9828da5a31019"

    @Test("A bare transaction ID from submit decodes as a string")
    func submitBareId() async throws {
        let (api, _) = try mockClient(["submitTransaction": (200, Self.txId)])
        let response = try await api.client.submitTransaction(body: .applicationCbor(HTTPBody([0x84])))
        #expect(try response.ok.body.json == Self.txId)
    }

    @Test("A quoted transaction ID from submit is left as it is")
    func submitQuotedId() async throws {
        let (api, _) = try mockClient(["submitTransaction": (200, "\"\(Self.txId)\"\n")])
        let response = try await api.client.submitTransaction(body: .applicationCbor(HTTPBody([0x84])))
        #expect(try response.ok.body.json == Self.txId)
    }

    @Test("A submit error still decodes as ErrorResponse")
    func submitError() async throws {
        let (api, _) = try mockClient(["submitTransaction": (400, #"{"error":"Bad request","status":400}"#)])
        let response = try await api.client.submitTransaction(body: .applicationCbor(HTTPBody([0x84])))
        #expect(try response.badRequest.body.json.status == 400)
    }

    @Test("A submit success that is not a transaction ID throws", arguments: [
        #"{"error":"rejected"}"#, "null", "", "<html>maintenance</html>", "queued",
        String(txId.dropLast()), txId + "00", String(repeating: "g", count: 64),
    ])
    func submitNotAnId(body: String) async throws {
        let (api, _) = try mockClient(["submitTransaction": (200, body)])
        await #expect(throws: (any Error).self) {
            let response = try await api.client.submitTransaction(body: .applicationCbor(HTTPBody([0x84])))
            _ = try response.ok.body.json
        }
    }
}
