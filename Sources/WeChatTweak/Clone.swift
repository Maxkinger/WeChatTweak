import Foundation
import Security

enum Clone {
    enum Error: LocalizedError {
        case unsupportedVersion(String)
        case invalidSource
        case invalidNumber
        case destinationExists
        case missingEntitlements
        case invalidEntitlements

        var errorDescription: String? {
            switch self {
            case let .unsupportedVersion(version):
                return "Clone mode has only been verified with WeChat build 270604 (found \(version))."
            case .invalidSource:
                return "Expected an official WeChat.app with bundle ID com.tencent.xinWeChat."
            case .invalidNumber:
                return "Clone number must be between 2 and 9."
            case .destinationExists:
                return "The clone destination already exists."
            case .missingEntitlements:
                return "Could not read WeChat's sandbox entitlements."
            case .invalidEntitlements:
                return "Could not decode WeChat's sandbox entitlements."
            }
        }
    }

    static func create(source: URL, number: Int) throws -> URL {
        guard (2...9).contains(number) else { throw Error.invalidNumber }
        let fileManager = FileManager.default
        let sourceInfoURL = source.appendingPathComponent("Contents/Info.plist")
        let sourceInfoData = try Data(contentsOf: sourceInfoURL)
        guard var sourceInfo = try PropertyListSerialization.propertyList(
            from: sourceInfoData, format: nil
        ) as? [String: Any],
        sourceInfo["CFBundleIdentifier"] as? String == "com.tencent.xinWeChat" else {
            throw Error.invalidSource
        }
        let version = sourceInfo["CFBundleVersion"] as? String ?? "unknown"
        guard version == "270604" else { throw Error.unsupportedVersion(version) }

        let name = "WeChat\(number)"
        let newBundleID = "com.tencent.xinWeChat\(number)"
        let destination = source.deletingLastPathComponent()
            .appendingPathComponent("\(name).app", isDirectory: true)
        guard !fileManager.fileExists(atPath: destination.path) else {
            throw Error.destinationExists
        }

        var finished = false
        defer {
            if !finished {
                try? fileManager.removeItem(at: destination)
            }
        }

        do {
            try Command.run("/bin/cp", ["-cR", source.path, destination.path])
        } catch {
            try? fileManager.removeItem(at: destination)
            try fileManager.copyItem(at: source, to: destination)
        }

        sourceInfo["CFBundleIdentifier"] = newBundleID
        sourceInfo["CFBundleDisplayName"] = name
        sourceInfo["CFBundleName"] = name
        let updatedInfo = try PropertyListSerialization.data(
            fromPropertyList: sourceInfo, format: .xml, options: 0
        )
        try updatedInfo.write(
            to: destination.appendingPathComponent("Contents/Info.plist"), options: .atomic
        )

        var entitlements = try readEntitlements(source: source)
        for (key, value) in entitlements {
            entitlements[key] = replaceBundleID(value, old: "com.tencent.xinWeChat", new: newBundleID)
        }
        let entitlementData = try PropertyListSerialization.data(
            fromPropertyList: entitlements, format: .xml, options: 0
        )
        let entitlementURL = fileManager.temporaryDirectory
            .appendingPathComponent("WeChatTweak-\(UUID().uuidString).plist")
        try entitlementData.write(to: entitlementURL, options: .atomic)
        defer { try? fileManager.removeItem(at: entitlementURL) }

        _ = try? Command.run("/usr/bin/xattr", ["-cr", destination.path])
        try Command.run("/usr/bin/codesign", [
            "--force", "--deep", "--preserve-metadata=flags,runtime",
            "--entitlements", entitlementURL.path, "--sign", "-", destination.path
        ])
        try Command.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", destination.path])
        finished = true
        return destination
    }

    private static func replaceBundleID(_ value: Any, old: String, new: String) -> Any {
        if let string = value as? String {
            return string.replacingOccurrences(of: old, with: new)
        }
        if let strings = value as? [String] {
            return strings.map { $0.replacingOccurrences(of: old, with: new) }
        }
        return value
    }

    private static func readEntitlements(source: URL) throws -> [String: Any] {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(source as CFURL, [], &code) == errSecSuccess,
              let code else {
            throw Error.missingEntitlements
        }
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation | kSecCSInternalInformation)
        guard SecCodeCopySigningInformation(code, flags, &info) == errSecSuccess,
              let info = info as? [String: Any],
              let data = info["entitlements-DER"] as? Data else {
            throw Error.missingEntitlements
        }
        return try DEREntitlements.decode(data)
    }
}

private enum DEREntitlements {
    struct Node {
        let tag: UInt8
        let value: Data
    }

    static func decode(_ data: Data) throws -> [String: Any] {
        // Security.framework returns the code-signing blob header before DER.
        guard data.count >= 8,
              data.prefix(4).elementsEqual([0xfa, 0xde, 0x71, 0x72]) else {
            throw Clone.Error.invalidEntitlements
        }
        let declaredSize = data[4..<8].reduce(0) { ($0 << 8) | Int($1) }
        guard declaredSize == data.count else { throw Clone.Error.invalidEntitlements }
        let data = Data(data.dropFirst(8))
        var index = 0
        let root = try read(data, index: &index)
        guard root.tag == 0x70, index == data.count else { throw Clone.Error.invalidEntitlements }
        var rootIndex = 0
        let version = try read(root.value, index: &rootIndex)
        let dictionary = try read(root.value, index: &rootIndex)
        guard version.tag == 0x02, dictionary.tag == 0xb0,
              rootIndex == root.value.count else {
            throw Clone.Error.invalidEntitlements
        }
        var result: [String: Any] = [:]
        var dictIndex = 0
        while dictIndex < dictionary.value.count {
            let pair = try read(dictionary.value, index: &dictIndex)
            guard pair.tag == 0x30 else { throw Clone.Error.invalidEntitlements }
            var pairIndex = 0
            let key = try read(pair.value, index: &pairIndex)
            let value = try read(pair.value, index: &pairIndex)
            guard key.tag == 0x0c, pairIndex == pair.value.count,
                  let name = String(data: key.value, encoding: .utf8) else {
                throw Clone.Error.invalidEntitlements
            }
            result[name] = try decodeValue(value)
        }
        return result
    }

    private static func decodeValue(_ node: Node) throws -> Any {
        switch node.tag {
        case 0x0c:
            guard let value = String(data: node.value, encoding: .utf8) else {
                throw Clone.Error.invalidEntitlements
            }
            return value
        case 0x01:
            guard node.value.count == 1 else { throw Clone.Error.invalidEntitlements }
            return node.value.first != 0
        case 0x02:
            guard !node.value.isEmpty, node.value.count <= 8 else {
                throw Clone.Error.invalidEntitlements
            }
            return node.value.reduce(0) { ($0 << 8) | Int($1) }
        case 0x30:
            var values: [Any] = []
            var index = 0
            while index < node.value.count {
                values.append(try decodeValue(read(node.value, index: &index)))
            }
            return values
        default:
            throw Clone.Error.invalidEntitlements
        }
    }

    private static func read(_ data: Data, index: inout Int) throws -> Node {
        guard index + 2 <= data.count else { throw Clone.Error.invalidEntitlements }
        let tag = data[index]
        index += 1
        let firstLength = data[index]
        index += 1
        var length = Int(firstLength)
        if firstLength & 0x80 != 0 {
            let count = Int(firstLength & 0x7f)
            guard count > 0, count <= 4, index + count <= data.count else {
                throw Clone.Error.invalidEntitlements
            }
            length = 0
            for _ in 0..<count {
                length = (length << 8) | Int(data[index])
                index += 1
            }
        }
        guard length <= data.count - index else { throw Clone.Error.invalidEntitlements }
        let value = data.subdata(in: index..<(index + length))
        index += length
        return Node(tag: tag, value: value)
    }
}
