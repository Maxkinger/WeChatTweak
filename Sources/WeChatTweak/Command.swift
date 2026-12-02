import Foundation

struct Command {
    enum Error: LocalizedError {
        case invalidBinaryPath(String)
        case executing(program: String, status: Int32, output: String)

        var errorDescription: String? {
            switch self {
            case let .invalidBinaryPath(path):
                return "Invalid binary path in config: \(path)"
            case let .executing(program, status, output):
                return "\(program) failed (\(status)): \(output)"
            }
        }
    }

    static func version(app: URL) async throws -> String? {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return info["CFBundleVersion"] as? String
    }

    static func patch(app: URL, config: Config) async throws -> [URL] {
        let grouped = Dictionary(grouping: config.targets, by: \.relativeBinaryPath)
        var modifiedFiles: [URL] = []
        for (relativePath, targets) in grouped.sorted(by: { $0.key < $1.key }) {
            let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.first == "Contents", !parts.contains(".."), !parts.contains(""),
                  !relativePath.hasPrefix("/") else {
                throw Error.invalidBinaryPath(relativePath)
            }
            let binary = app.appendingPathComponent(relativePath).resolvingSymlinksInPath()
            let appPath = app.resolvingSymlinksInPath().standardizedFileURL.path
            guard binary.standardizedFileURL.path.hasPrefix(appPath + "/") else {
                throw Error.invalidBinaryPath(relativePath)
            }
            try Patcher.patch(
                binary: binary,
                config: Config(version: config.version, targets: targets)
            )
            modifiedFiles.append(binary)
        }
        return modifiedFiles
    }

    static func resign(app: URL, modifiedFiles: [URL]) async throws {
        // Resources/wechat.dylib is not nested code to codesign --deep, so sign
        // each patched Mach-O explicitly before signing the bundle.
        _ = try? run("/usr/bin/xattr", ["-cr", app.path])
        for file in modifiedFiles {
            try run("/usr/bin/codesign", ["--force", "--sign", "-", file.path])
        }
        // Keep sandbox entitlements, but do not preserve hardened runtime:
        // an ad-hoc main executable has no Team ID to match Tencent's libraries.
        try run("/usr/bin/codesign", [
            "--force", "--deep", "--preserve-metadata=entitlements",
            "--sign", "-", app.path
        ])
        for file in modifiedFiles {
            try run("/usr/bin/codesign", ["--verify", file.path])
        }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
    }

    @discardableResult
    static func run(_ program: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let message = String(decoding: data, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            throw Error.executing(program: program, status: process.terminationStatus, output: message)
        }
        return message
    }
}
