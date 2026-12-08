# SwiftNexusAPI

A Swift client for the [Nexus](https://nexus.gerowallet.io) API by Gero, generated from its OpenAPI document with [swift-openapi-generator](https://github.com/apple/swift-openapi-generator).

It covers all 256 operations in the document: Cardano (accounts, addresses, assets, blocks, epochs, governance, DReps, pools, scripts, metadata, transactions, the transaction builder, handles, tax, market data, DEX and aggregator, RealFi), plus Midnight, Bitcoin, Solana, Ethereum and Base, and IPFS.

## Requirements

- Swift 6.0 or later (Xcode 16 or later)
- iOS 14, macOS 13, watchOS 7 or tvOS 14

## Installation

```swift
.package(url: "https://github.com/Kingpin-Apps/swift-nexus-api.git", from: "0.1.0"),
```

```swift
.product(name: "SwiftNexusAPI", package: "swift-nexus-api"),
```

## Usage

```swift
import SwiftNexusAPI

let api = try Nexus(network: .preprod, apiKey: "nxs_...")
// Or leave out apiKey to read NEXUS_API_KEY_PREPROD from the environment
// (NEXUS_API_KEY for mainnet, NEXUS_API_KEY_PREVIEW for preview).

let block = try await api.client.getLatestBlock().ok.body.json
print(block.height ?? 0)
```

Nexus has one server for every network. Each API key is scoped to one chain and network, so the key picks the network: a request whose `network` parameter disagrees with the key answers `400 Network Mismatch`. The key is sent in the `X-Api-Key` header.

Operations on other chains have a chain prefix: `btcGetLatestBlock`, `solGetBalance`, `midnightGetStatus`, `evmTip`. They need a key for that chain.

## The bundled spec

`Sources/SwiftNexusAPI/openapi.json` is built from the published document (`scripts/upstream-openapi.json`) by `scripts/fix-openapi.py`, which:

- gives the one parameter with no schema a `string` schema,
- merges the duplicated `Cardano · Assets` tag,
- declares the missing `{id}` path parameter on `DELETE /api/blueprints/{id}`,
- moves structured success bodies from `*/*` to `application/json`, so they decode as typed values,
- points every 4xx and 5xx response at one `ErrorResponse` schema (the published ones are a `string`, a copy of the success schema, or `MarketDataErrorResponse`),
- replaces Springdoc's numbered operation IDs (`getLatestBlock_1`) with stable names and chain prefixes.

To refresh:

```bash
curl -sS -o scripts/upstream-openapi.json https://nexus.gerowallet.io/v3/api-docs
just fix-spec
just test
```

## Testing

```bash
just test       # offline unit tests
just live-test  # read-only smoke tests against mainnet and preprod
```

`just live-test` reads `NEXUS_API_KEY` and `NEXUS_API_KEY_PREPROD` through `op run --env-file ~/.secrets.env`. No key is stored in the repository; a test fails if one is committed.

## License

MIT. See [LICENSE](LICENSE).
