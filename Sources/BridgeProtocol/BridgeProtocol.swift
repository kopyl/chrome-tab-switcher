import Foundation

public enum BridgePaths {
    public static var root: URL {
        if let override = ProcessInfo.processInfo.environment["TAB_FINDER_BRIDGE_DIR"] {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tab Finder Chrome/Bridge", isDirectory: true)
    }

    public static func createDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }

    public static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

public enum NativeMessage {
    public enum Failure: Error { case truncated, invalidSize }

    public static func read(from input: FileHandle, maxBytes: Int = 64 * 1024 * 1024) throws -> Data? {
        func readExactly(_ count: Int, allowEOF: Bool = false) throws -> Data? {
            var result = Data()
            while result.count < count {
                let chunk = try input.read(upToCount: count - result.count) ?? Data()
                if chunk.isEmpty {
                    if allowEOF && result.isEmpty { return nil }
                    throw Failure.truncated
                }
                result.append(chunk)
            }
            return result
        }
        guard let header = try readExactly(4, allowEOF: true) else { return nil }
        let size = header.enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << ($1.offset * 8) }
        guard size > 0, size <= maxBytes else { throw Failure.invalidSize }
        return try readExactly(Int(size))
    }

    public static func write(_ data: Data, to output: FileHandle) throws {
        guard !data.isEmpty, data.count <= 1024 * 1024 else { throw Failure.invalidSize }
        var size = UInt32(data.count).littleEndian
        var frame = withUnsafeBytes(of: &size) { Data($0) }
        frame.append(data)
        try output.write(contentsOf: frame)
    }
}
