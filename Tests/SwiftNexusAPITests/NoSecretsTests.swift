#if os(macOS)
import Foundation
import Testing

/// Fails if an API key, or a file that usually holds one, is tracked by git.
@Suite("No secrets in the repository")
struct NoSecretsTests {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    nonisolated(unsafe) static let forbiddenPaths = try! Regex(
        #"(^|/)\.env(\..*)?$|(^|/)\.secrets|\.(key|pem|skey)$|(^|/)\.netrc$"#
    )

    nonisolated(unsafe) static let forbiddenContent: [Regex<AnyRegexOutput>] = [
        // Nexus API keys
        try! Regex(#"nxs_[A-Za-z0-9]{16,}"#),
        // Blockfrost-style project IDs
        try! Regex(#"\b(mainnet|preprod|preview)[A-Za-z0-9]{32}\b"#),
        // A bearer token written out in full
        try! Regex(#"Bearer [A-Za-z0-9._\-]{24,}"#),
        // PEM private keys
        try! Regex(#"-----BEGIN [A-Z ]*PRIVATE KEY-----"#),
    ]

    static func trackedFiles() throws -> [String]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["ls-files"]
        process.currentDirectoryURL = root
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    @Test("No key-like files are tracked")
    func noKeyFiles() throws {
        guard let files = try Self.trackedFiles() else { return }
        let bad = files.filter { $0.contains(Self.forbiddenPaths) }
        #expect(bad.isEmpty, "secret-like paths tracked by git: \(bad)")
    }

    @Test("No API keys in tracked text")
    func noKeysInText() throws {
        guard let files = try Self.trackedFiles() else { return }
        var offenders: [String] = []
        for file in files where !file.hasSuffix("NoSecretsTests.swift") {
            guard let text = try? String(contentsOf: Self.root.appendingPathComponent(file), encoding: .utf8) else {
                continue
            }
            if Self.forbiddenContent.contains(where: { text.contains($0) }) {
                offenders.append(file)
            }
        }
        #expect(offenders.isEmpty, "possible credentials in: \(offenders)")
    }
}
#endif
