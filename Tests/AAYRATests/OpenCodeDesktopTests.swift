import Foundation
import Testing

@testable import AAYRA

/// OpenCode Desktop writes sessions to the CLI's own database and ships its own copy of the CLI.
struct OpenCodeDesktopTests {
    @Test func desktopCLIsAreFoundNewestFirstAndOnlyWhenExecutable() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("aayra-ocd-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let support = home.appendingPathComponent("Library/Application Support", isDirectory: true)
        func install(_ relative: String, executable: Bool = true, age: TimeInterval) throws -> String {
            let binary = support.appendingPathComponent(relative)
            let folder = binary.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("#!/bin/sh\n".utf8).write(to: binary)
            try FileManager.default.setAttributes([.posixPermissions: executable ? 0o755 : 0o644], ofItemAtPath: binary.path)
            try FileManager.default.setAttributes(
                [.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: folder.path)
            return binary.path
        }
        let older = try install("rune-opencode.stable/cli/2.6.6-arm64/opencode-cli", age: 86_400)
        let newer = try install("rune-opencode.beta/cli/2.7.0-arm64/opencode-cli", age: 60)
        _ = try install("rune-opencode.stable/cli/broken/opencode-cli", executable: false, age: 0)
        _ = try install("other-app/cli/1.0/opencode-cli", age: 0)

        // The temporary folder is reached through the /var → /private/var symlink, so compare resolved paths.
        let resolved = { (paths: [String]) in paths.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } }
        #expect(resolved(AgentUsageProvider.openCodeDesktopCLIs(home: home)) == resolved([newer, older]))
        #expect(AgentUsageProvider.openCodeDesktopCLIs(home: home.appendingPathComponent("missing")).isEmpty)
    }
}
