# ``SwiftNexusAPI``

A Swift client for the Nexus multichain API by Gero.

## Overview

Create a ``Nexus`` client for the ``Network`` your API key was issued for, and call any generated operation on its `client`:

```swift
let api = try Nexus(network: .preprod)
let block = try await api.client.getLatestBlock().ok.body.json
```

The API key is sent in the `X-Api-Key` header. It comes from the `apiKey` argument or the network's environment variable (``Network/defaultEnvironmentVariable``).

Each key is scoped to one chain and network. Operations on other chains carry a chain prefix (`btc`, `sol`, `midnight`, `evm`) and need a key for that chain.

## Topics

### Client

- ``Nexus``
- ``Network``
- ``NexusError``
