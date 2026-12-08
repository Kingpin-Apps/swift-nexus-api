import Foundation
import Testing
@testable import SwiftNexusAPI

/// Read-only smoke tests against the real Nexus API.
///
/// They run only when `NEXUS_LIVE_TESTS=1` and the network's key is in the
/// environment (`NEXUS_API_KEY`, `NEXUS_API_KEY_PREPROD`), so `swift test`
/// stays offline by default. Keys come from 1Password:
///
/// ```bash
/// just live-test
/// ```
enum Live {
    static func isEnabled(_ network: Network) -> Bool {
        ProcessInfo.processInfo.environment["NEXUS_LIVE_TESTS"] == "1"
            && !(ProcessInfo.processInfo.environment[network.defaultEnvironmentVariable] ?? "").isEmpty
    }

    static func smoke(_ network: Network) async throws {
        let api = try Nexus(network: network)
        let block = try await api.client.getLatestBlock().ok.body.json
        #expect(block.hash?.count == 64)
        #expect((block.height ?? 0) > 0)
        _ = try await api.client.getNetworkInfo().ok.body.json
        _ = try await api.client.getLatestEpoch().ok.body.json
    }
}

@Suite("Live mainnet", .enabled(if: Live.isEnabled(.mainnet)))
struct LiveMainnetTests {
    @Test("Latest block, network info, latest epoch")
    func smoke() async throws { try await Live.smoke(.mainnet) }
}

@Suite("Live preprod", .enabled(if: Live.isEnabled(.preprod)))
struct LivePreprodTests {
    @Test("Latest block, network info, latest epoch")
    func smoke() async throws { try await Live.smoke(.preprod) }

    @Test("The key's network is enforced")
    func networkMismatch() async throws {
        let api = try Nexus(network: .preprod)
        let output = try await api.client.getLatestBlock(query: .init(network: .cardanoMainnet))
        // /api/blocks/latest documents no 400, so the mismatch is undocumented.
        guard case .undocumented(let status, _) = output else {
            Issue.record("expected 400 Network Mismatch, got \(output)")
            return
        }
        #expect(status == 400)
    }
}
