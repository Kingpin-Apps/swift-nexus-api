# Paging and Errors

Read long lists page by page, and handle the statuses Nexus answers with.

## Overview

### Paging

Most list routes take `page` (from 1, at most 1,000) and `pageSize` (at most 100, default 50).
Some answer with a page object (`items`, `page`, `pageSize`, `total`). Others answer with a
bare array. In both cases a page shorter than `pageSize` is the last one:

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

Some market-data, Midnight and EVM routes page with a `cursor` instead. Pass the `nextCursor`
of the previous page.

### Errors

Every operation returns an `Output` enum with one case per documented status. Use `.ok` to get
the success body. If the response has another status, `.ok` throws, and the error includes that
status. To handle a status yourself, switch on the output:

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

Every 4xx and 5xx body decodes as `ErrorResponse`. All of its fields are optional: `error`,
`errorCode` (such as `MISSING_API_KEY` or `INVALID_API_KEY`), `message`, `status`,
`retryAfter` (seconds), `details` and `timestamp`.

Nexus sometimes answers with a status its document does not list. For example, an unknown
governance action answers 404. Those come through as `.undocumented`.

Network failures come through as errors from the transport (`URLSession`).

### Live Tests

The package's live tests only read; they never submit a transaction. They run only with
`NEXUS_LIVE_TESTS=1`, and each network's tests only when its key is set. `op run` gets the keys
from 1Password for that command only:

```bash
op run --env-file ~/.secrets.env -- env NEXUS_LIVE_TESTS=1 swift test --filter Live
```
