import Foundation

/// Errors thrown while configuring a ``Nexus`` client.
public enum NexusError: Error, CustomStringConvertible, Equatable, Sendable {
    /// The base path could not be turned into a URL.
    case invalidBasePath(String?)
    /// No API key was given and none was found in the environment.
    case missingAPIKey(String?)

    public var description: String {
        switch self {
            case .invalidBasePath(let message):
                return message ?? "Invalid base path."
            case .missingAPIKey(let message):
                return message ?? "The API key is missing."
        }
    }
}
