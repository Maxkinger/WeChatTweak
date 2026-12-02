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

    static func patch(app: URL, config: Config) async throws {
        let grouped = Dictionary(grouping: config.targets, by: \.relativeBinaryPath)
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
        }
    }

    static func resign(app: URL) async throws {
        // Keep WeChat's sandbox entitlements when replacing its signature.
        _ = try? run("/usr/bin/xattr", ["-cr", app.path])
        try run("/usr/bin/codesign", [
            "--force", "--deep", "--preserve-metadata=entitlements,flags,runtime",
            "--sign", "-", app.path
        ])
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
