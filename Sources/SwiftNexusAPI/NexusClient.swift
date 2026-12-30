import Foundation
import OpenAPIRuntime
import OpenAPIURLSession
import HTTPTypes

/// A Cardano network served by Nexus.
///
/// Nexus has one server for every chain and network. Each API key is scoped to one
/// chain and network when it is created, so the key, not the URL, picks the network.
/// A request whose `network` parameter disagrees with the key answers
/// `400 Network Mismatch`.
public enum Network: String, Sendable, CaseIterable {
    /// The Cardano mainnet.
    case mainnet = "CARDANO_MAINNET"
    /// The Cardano pre-production testnet.
    case preprod = "CARDANO_PREPROD"
    /// The Cardano preview testnet.
    case preview = "CARDANO_PREVIEW"

    /// The base URL. It is the same for every network.
    /// - Throws: An error if the URL cannot be constructed from the generated spec.
    public func url() throws -> URL {
        try Servers.Server1.url()
    }

    /// The environment variable ``Nexus`` reads the key from by default:
    /// `NEXUS_API_KEY` for mainnet, `NEXUS_API_KEY_PREPROD` and
    /// `NEXUS_API_KEY_PREVIEW` for the testnets.
    public var defaultEnvironmentVariable: String {
        switch self {
            case .mainnet: return "NEXUS_API_KEY"
            case .preprod: return "NEXUS_API_KEY_PREPROD"
            case .preview: return "NEXUS_API_KEY_PREVIEW"
        }
    }
}

extension HTTPField.Name {
    /// The `X-Api-Key` header that carries a Nexus API key.
    public static var xApiKey: Self { .init("X-Api-Key")! }
}

/// A client middleware that sends the API key in the `X-Api-Key` header.
package struct AuthenticationMiddleware: Sendable {
    private let apiKey: String

    /// Creates a new middleware.
    /// - Parameter apiKey: The Nexus API key (`nxs_...`).
    package init(apiKey: String) { self.apiKey = apiKey }
}

extension AuthenticationMiddleware: ClientMiddleware {
    package func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var request = request
        request.headerFields[.xApiKey] = apiKey
        return try await next(request, body, baseURL)
    }
}

/// A client middleware that makes the transaction-submit answer valid JSON.
///
/// `POST /api/transactions/submit` declares a JSON string, but Nexus answers with the
/// bare transaction ID (no quotes) under `Content-Type: application/json`. The
/// generated client then fails with "not valid JSON" even though the transaction
/// was submitted. This middleware quotes a success body that is a bare transaction
/// ID: 64 hexadecimal characters. Any other body is passed through unchanged, so an
/// error object or an error page never comes back as a transaction ID.
///
/// Compare the returned ID with the ID of the transaction you signed.
///
/// ``Nexus`` adds it for you. Add it yourself only when you build a `Client` directly.
public struct SubmitResponseMiddleware: Sendable {
    /// The operations whose success body is a bare string sent as JSON.
    static let operations: Set<String> = ["submitTransaction"]
    /// The largest body this middleware reads. A transaction ID is 64 characters.
    static let maxBodyBytes = 64 * 1024

    public init() {}
}

extension SubmitResponseMiddleware: ClientMiddleware {
    public func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, responseBody) = try await next(request, body, baseURL)
        guard Self.operations.contains(operationID),
              response.status.kind == .successful,
              let responseBody
        else { return (response, responseBody) }

        let text = try await String(collecting: responseBody, upTo: Self.maxBodyBytes)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isTransactionID(trimmed), Self.isJSON(response) else { return (response, HTTPBody(text)) }

        let quoted = String(decoding: try JSONEncoder().encode(trimmed), as: UTF8.self)
        var fixed = response
        fixed.headerFields[.contentLength] = nil
        return (fixed, HTTPBody(quoted))
    }

    private static func isTransactionID(_ text: String) -> Bool {
        text.utf8.count == 64 && text.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    /// Whether the generated client will read the body as JSON.
    private static func isJSON(_ response: HTTPResponse) -> Bool {
        response.headerFields[.contentType]?.lowercased().hasPrefix("application/json") ?? true
    }
}

/// A configured Nexus API client.
///
/// `Nexus` wires together a network, an API key and the generated OpenAPI `Client`.
/// Call any operation on ``client`` to make a request:
///
/// ```swift
/// let api = try Nexus(network: .preprod, apiKey: "nxs_...")
/// let tip = try await api.client.getLatestBlock().ok.body.json
/// ```
///
/// Every request carries the key in the `X-Api-Key` header. Operations on other
/// chains have a chain prefix (`btcGetLatestBlock`, `solGetBalance`,
/// `midnightGetStatus`, `evmTip`) and need a key for that chain.
public struct Nexus: Sendable {
    /// The generated OpenAPI client. Every Nexus endpoint is a method here.
    public let client: Client
    /// The Cardano network the API key was issued for.
    public let network: Network
    /// The API key used to authenticate requests.
    public let apiKey: String

    /// Creates a new Nexus client.
    ///
    /// The API key is the `apiKey` argument if given, else the value of the
    /// environment variable named by `environmentVariable`, which defaults to
    /// ``Network/defaultEnvironmentVariable`` for `network`.
    ///
    /// - Parameters:
    ///   - network: The Cardano network the key was issued for.
    ///   - apiKey: The Nexus API key. If `nil`, it is read from the environment.
    ///   - basePath: Optional override for the base URL.
    ///   - environmentVariable: The environment variable to read when `apiKey` is `nil`.
    ///     `nil` uses the network's default.
    ///   - client: Optional pre-built generated `Client`, for tests with a mock transport.
    /// - Throws: ``NexusError/missingAPIKey(_:)`` if no key can be resolved, or
    ///   ``NexusError/invalidBasePath(_:)`` if `basePath` is malformed.
    public init(
        network: Network,
        apiKey: String? = nil,
        basePath: String? = nil,
        environmentVariable: String? = nil,
        client: Client? = nil
    ) throws {
        self.network = network
        let variable = environmentVariable ?? network.defaultEnvironmentVariable

        if let apiKey, !apiKey.isEmpty {
            self.apiKey = apiKey
        } else if let value = ProcessInfo.processInfo.environment[variable], !value.isEmpty {
            self.apiKey = value
        } else {
            throw NexusError.missingAPIKey("Environment variable \(variable) is not set or empty.")
        }

        let serverURL: URL
        if let basePath {
            guard let url = URL(string: basePath), url.scheme != nil else {
                throw NexusError.invalidBasePath("Invalid base path: \(basePath)")
            }
            serverURL = url
        } else {
            serverURL = try network.url()
        }

        self.client = client ?? Client(
            serverURL: serverURL,
            transport: GuardedTransport(),
            middlewares: [AuthenticationMiddleware(apiKey: self.apiKey), SubmitResponseMiddleware()]
        )
    }
}
