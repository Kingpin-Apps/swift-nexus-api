# SwiftNexusAPI

A Swift client for [Nexus](https://nexus.gerowallet.io), the hosted blockchain API by Gero. It is generated from Nexus's OpenAPI document with [swift-openapi-generator](https://github.com/apple/swift-openapi-generator).

Nexus serves the chain over HTTP, so you need no node of your own. This package covers all 256 operations in the document:

- **Cardano:** accounts, addresses, assets and policies, blocks, epochs, network, governance, DReps, stake pools, scripts and datums, metadata, transactions (including submit and evaluate), the transaction builder, handles, tax reports, market data, DEX and aggregator, and RealFi
- **Other chains:** Midnight, Bitcoin, Solana, Ethereum and Base
- **IPFS**

To use Nexus through the `ChainContext` protocol (UTxOs, protocol parameters, submit, governance and the rest), use `NexusChainContext` in [SwiftCardanoChain](https://github.com/Kingpin-Apps/swift-cardano-chain), which is built on this package.

## Requirements

- Swift 6.0 or later (Xcode 16 or later)
- iOS 14, macOS 13, watchOS 7 or tvOS 14
- A Nexus API key (`nxs_...`) for each network you use

## Installation

```swift
.package(url: "https://github.com/Kingpin-Apps/swift-nexus-api.git", from: "0.1.1"),
```

```swift
.product(name: "SwiftNexusAPI", package: "swift-nexus-api"),
```

## Authentication and Networks

Nexus has one server, `https://nexus.gerowallet.io`, for every chain and network. Each API key is scoped to **one chain and one network** when you create it. The key, not the URL, picks the network. Create one key per network under the same account.

Every request sends the key in the `X-Api-Key` header. The key comes from the `apiKey` argument. If you leave it out, the client reads the network's own environment variable:

| `Network` | Environment variable |
|---|---|
| `.mainnet` | `NEXUS_API_KEY` |
| `.preprod` | `NEXUS_API_KEY_PREPROD` |
| `.preview` | `NEXUS_API_KEY_PREVIEW` |

To read a different variable, pass `environmentVariable:`. If no key is found, the initialiser throws `NexusError.missingAPIKey` before it sends a request.

Most operations take an optional `network` query parameter. If you leave it out, Nexus uses the key's network. If you send a network that disagrees with the key, Nexus answers `400 Network Mismatch`, so a request cannot silently read the wrong chain.

Do not put an `nxs_` key in an `Authorization: Bearer` header. Nexus refuses it with `401 API_KEY_IN_AUTHORIZATION_HEADER`. Bearer tokens are for its web and mobile sessions.

## Quick Start

```swift
import SwiftNexusAPI

let api = try Nexus(network: .preprod)   // reads NEXUS_API_KEY_PREPROD
// or: try Nexus(network: .mainnet, apiKey: "nxs_...")

// The chain tip
let block = try await api.client.getLatestBlock().ok.body.json
print(block.height ?? 0)

// The UTxOs at an address, 100 at a time
let utxos = try await api.client.getUtxosByAddress(
    path: .init(address: "addr_test1..."),
    query: .init(network: .cardanoPreprod, page: 1, pageSize: 100)
).ok.body.json
print(utxos.count)
```

Every operation is a method on `api.client`. Operations on other chains have a chain prefix (`btcGetLatestBlock`, `solGetBalance`, `midnightGetStatus`, `evmTip`) and need a key for that chain.

## Operation Groups (Cardano)

| Group | Operations | Examples |
|---|---:|---|
| Network | 3 | `getNetworkInfo`, `getSystemStart`, `getEraSummaries` |
| Blocks | 3 | `getLatestBlock`, `getBlockInformation`, `getBlocks` |
| Epochs | 4 | `getLatestEpoch`, `getLatestEpochParameters`, `getEpochParams` |
| Addresses | 14 | `getUtxosByAddress`, `getUtxosByAddresses`, `getAddressInformation` |
| Accounts | 9 | `getAccountInformation`, `getAccountRewards`, `getAccountUtxos` |
| Assets | 10 | `getAssetUtxos`, `getAssetsMetadata`, `getAssetMints` |
| Policy | 6 | `getPolicyUtxos`, `getAssetsByPolicy` |
| Transactions | 9 | `getTransactionDetails`, `transactionsCborBatch`, `submitTransaction`, `evaluateTransaction` |
| Transaction Builder | 8 | `buildTransferTx`, `buildVoteDelegationTx`, `calculateMaxAda` |
| Scripts | 3 | `getScriptByHash`, `getDatumByHash`, `getDatumsByHashes` |
| Metadata | 3 | `getMetadataByLabel`, `getMetadataCborByLabel` |
| Stake Pools | 9 | `getPools`, `getPoolInformation`, `getPoolDelegators` |
| DReps | 3 | `getDReps`, `getDRep`, `getDRepDelegators` |
| Governance | 10 | `getProposals`, `getProposal`, `getProposalVotes`, `getCommittee`, `searchGovernanceDReps` |
| Handles, Tax, RealFi | 13 | `resolve`, `events`, `buildStake` |
| Market Data | 64 | prices, DEX pools and the aggregator |

Submit takes the signed transaction as raw CBOR (`application/cbor`) and returns its hash:

```swift
import OpenAPIRuntime

let hash = try await api.client.submitTransaction(
    query: .init(network: .cardanoPreprod),
    body: .applicationCbor(HTTPBody(signedCBOR))
).ok.body.json
```

## Paging

Most list routes take `page` (from 1, at most 1,000) and `pageSize` (at most 100, default 50). Some answer with a page object (`items`, `page`, `pageSize`, `total`). Others answer with a bare array. In both cases a page shorter than `pageSize` is the last one:

```swift
var page: Int32 = 1
var proposalIDs: [String] = []
while true {
    let batch = try await api.client.getProposals(
        query: .init(network: .cardanoPreprod, page: page, pageSize: 100)
    ).ok.body.json
    proposalIDs += (batch.items ?? []).compactMap(\.govActionId)
    if (batch.items ?? []).count < 100 { break }
    page += 1
}
```

Some market-data, Midnight and EVM routes page with a `cursor` instead. Pass the `nextCursor` of the previous page.

## Errors

Every operation returns an `Output` enum with one case per documented status. Use `.ok` to get the success body. If the response has another status, `.ok` throws, and the error includes that status. To handle a status yourself, switch on the output:

```swift
switch try await api.client.getUtxosByAddress(path: .init(address: address)) {
case .ok(let ok):
    print(try ok.body.json.count)
case .notFound:
    print("No such address")
case .badRequest(let bad):
    let error = try bad.body.json
    print(error.errorCode ?? "", error.message ?? "")
case .undocumented(let status, _):
    print("Undocumented status", status)
case let other:
    print("Failed:", other)
}
```

Every 4xx and 5xx body decodes as `ErrorResponse`. All of its fields are optional: `error`, `errorCode` (such as `MISSING_API_KEY`), `message`, `status`, `retryAfter` (seconds), `details` and `timestamp`.

Nexus sometimes answers with a status its document does not list. For example, an unknown governance action answers 404. Those come through as `.undocumented`.

Network failures come through as errors from the transport (`URLSession`).

## Untrusted Answers and Redirects

The default client sends requests through `GuardedTransport`. It:

- follows a redirect only on the same scheme, host and port, so your API key never reaches another server
- keeps no cache on disk or in memory
- throws for JSON nested more than 128 levels deep, which could otherwise exhaust the stack
- drops repeated `Content-Type` parameters, which would otherwise stop the process
- throws for a path value of `.` or `..`, which would change the route

A `Client` you build yourself does not get this by default. Give it `GuardedTransport()`, or `GuardedTransport(wrapping: yourTransport)` (your own transport then decides about redirects and caching).

## Testing

```bash
just test       # offline unit tests
just live-test  # read-only tests against mainnet and preprod
```

`just live-test` runs:

```bash
op run --env-file ~/.secrets.env -- env NEXUS_LIVE_TESTS=1 swift test --filter Live
```

`op run` gets `NEXUS_API_KEY` and `NEXUS_API_KEY_PREPROD` from 1Password for that command only. Each network's tests run only when its key is set. The live tests only read: they never submit a transaction. Without `NEXUS_LIVE_TESTS=1` and a key, they are skipped, so `swift test` makes no network requests.

No key is stored in the repository, and a test fails if one is committed.

## The Bundled Spec

`Sources/SwiftNexusAPI/openapi.json` is built from the published document (`scripts/upstream-openapi.json`) by `scripts/fix-openapi.py`, which:

- gives the one parameter with no schema a `string` schema
- merges the duplicated `Cardano · Assets` tag
- declares the missing `{id}` path parameter on `DELETE /api/blueprints/{id}`
- moves structured success bodies from `*/*` to `application/json`, so they decode as typed values
- points every 4xx and 5xx response at one `ErrorResponse` schema (the published ones are a `string`, a copy of the success schema, or `MarketDataErrorResponse`)
- replaces Springdoc's numbered operation IDs (`getLatestBlock_1`) with stable names and chain prefixes

To refresh:

```bash
curl -sS -o scripts/upstream-openapi.json https://nexus.gerowallet.io/v3/api-docs
just fix-spec
just test
```

## Known Limitations

These were seen against the live API in December 2026:

- `getDReps` (`/api/dreps`) is empty on preprod. On mainnet it sends voting power in an undocumented `votingPowerLovelace` field. `searchGovernanceDReps` (`/api/governance/dreps`) works on both networks.
- `getProposalVotingSummary` answered 504 every time on preprod.
- An unknown governance action answers an undocumented 404. Governance action ids in CIP-129 form are refused with 400. Use `txHash#index`.
- Committee members' hot key hashes do not say whether they are keys or scripts.
- The proposal votes list has one vote per voter, the latest. Earlier votes are not listed.
- A concluded proposal's status (ratified, enacted, dropped, expired) comes without the epoch it reached it.
- The pool list holds every pool ever registered, more than 6,000 on mainnet.
- There is no treasury route and no KES period route.
- Only mainnet and preprod are covered by the live tests. Preview has not been tested.
- Operations on other chains, market data, the transaction builder and IPFS are generated but have no tests that call them. The only check is that the other chains' operation names have their chain prefix.
- Submit sends back the bare transaction hash, not the JSON string the spec declares, under `Content-Type: application/json`. `Nexus` adds a middleware that quotes it, so `.ok.body.json` works. It quotes only 64 hexadecimal characters. Any other success body makes the call throw, although the transaction may have been submitted, so look the transaction up by its ID before you send it again. A `Client` you build yourself needs `SubmitResponseMiddleware` too, or the call fails after the transaction was already submitted.
- Submit and evaluate are not covered by the live tests, because they need a real transaction. Submit was checked by hand on preprod in December 2026.

## License

MIT. See [LICENSE](LICENSE).
