# ``SwiftNexusAPI``

A Swift client for the Nexus multichain API by Gero.

## Overview

Nexus is a hosted blockchain API, so you need no node of your own. This package is a client
for all 256 operations in its OpenAPI document. Most are for Cardano: accounts, addresses,
assets, blocks, epochs, governance, DReps, pools, scripts, metadata, transactions (including
submit and evaluate), the transaction builder, handles, tax reports, market data and RealFi.
The rest are for Midnight, Bitcoin, Solana, Ethereum and Base, and IPFS.

Create a ``Nexus`` client for the ``Network`` your API key was issued for, then call any
generated operation on its `client`:

```swift
import SwiftNexusAPI

let api = try Nexus(network: .preprod)   // reads NEXUS_API_KEY_PREPROD
let block = try await api.client.getLatestBlock().ok.body.json
print(block.height ?? 0)
```

Each key is scoped to one chain and one network. The key is sent in the `X-Api-Key` header.
It comes from the `apiKey` argument or the network's environment variable
(``Network/defaultEnvironmentVariable``):

| Network | Environment variable |
|---|---|
| ``Network/mainnet`` | `NEXUS_API_KEY` |
| ``Network/preprod`` | `NEXUS_API_KEY_PREPROD` |
| ``Network/preview`` | `NEXUS_API_KEY_PREVIEW` |

Operations on other chains carry a chain prefix (`btc`, `sol`, `midnight`, `evm`) and need a
key for that chain.

To read Cardano through the `ChainContext` protocol, use `NexusChainContext` in
SwiftCardanoChain, which is built on this client.

## Topics

### Essentials

- <doc:Getting-Started>
- <doc:Paging-and-Errors>

### Client

- ``Nexus``
- ``Network``
- ``NexusError``
