# Getting Started

Add the package, give it a key for each network, and make your first requests.

## Overview

### Add the Package

```swift
.package(url: "https://github.com/Kingpin-Apps/swift-nexus-api.git", from: "0.1.1"),
```

```swift
.product(name: "SwiftNexusAPI", package: "swift-nexus-api"),
```

The package needs Swift 6.0 or later, on iOS 14, macOS 13, watchOS 7 or tvOS 14.

### One Key per Network

Nexus has one server, `https://nexus.gerowallet.io`, for every chain and network. Each key
(`nxs_...`) is scoped to one chain and one network when you create it, so the key, not the
URL, picks the network. Create one key per network under the same account.

``Nexus/init(network:apiKey:basePath:environmentVariable:client:)`` takes the key from
`apiKey`. If you leave it out, it reads the network's own environment variable
(``Network/defaultEnvironmentVariable``). Pass `environmentVariable:` to read a different one.
If no key is found, the initialiser throws ``NexusError/missingAPIKey(_:)`` before it sends a
request.

```swift
let mainnet = try Nexus(network: .mainnet)   // NEXUS_API_KEY
let preprod = try Nexus(network: .preprod)   // NEXUS_API_KEY_PREPROD
let preview = try Nexus(network: .preview, apiKey: "nxs_...")
```

Every request sends the key in the `X-Api-Key` header. Do not send an `nxs_` key as an
`Authorization: Bearer` token: Nexus refuses it with `401 API_KEY_IN_AUTHORIZATION_HEADER`.

Most operations take an optional `network` query parameter. If you leave it out, Nexus uses
the key's network. If you send a network that disagrees with the key, Nexus answers
`400 Network Mismatch`, so a request cannot silently read the wrong chain.

### Make Requests

Every operation is a method on ``Nexus/client``:

```swift
let utxos = try await preprod.client.getUtxosByAddress(
    path: .init(address: "addr_test1..."),
    query: .init(network: .cardanoPreprod, page: 1, pageSize: 100)
).ok.body.json
```

Submit takes the signed transaction as raw CBOR (`application/cbor`) and returns its hash:

```swift
import OpenAPIRuntime

let hash = try await preprod.client.submitTransaction(
    query: .init(network: .cardanoPreprod),
    body: .applicationCbor(HTTPBody(signedCBOR))
).ok.body.json
```

### Cardano Operation Groups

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

Operations on other chains have a chain prefix (`btcGetLatestBlock`, `solGetBalance`,
`midnightGetStatus`, `evmTip`).

### Known Gaps

These were seen against the live API in December 2026:

- `getDReps` is empty on preprod, and on mainnet sends voting power in an undocumented
  `votingPowerLovelace` field. `searchGovernanceDReps` works on both networks.
- `getProposalVotingSummary` answered 504 every time on preprod.
- Governance action ids must be `txHash#index`; CIP-129 ids are refused with 400. An unknown
  action answers an undocumented 404.
- Committee members' hot key hashes do not say whether they are keys or scripts.
- The proposal votes list has the latest vote per voter only.
- Submit sends back the bare transaction hash under `Content-Type: application/json`, not a
  JSON string. ``Nexus`` quotes it for you, so `.ok.body.json` works.
- A concluded proposal's status comes without the epoch it reached it.
- There is no treasury route and no KES period route.
- Preview has not been tested live.
