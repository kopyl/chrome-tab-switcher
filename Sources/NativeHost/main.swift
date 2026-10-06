import Foundation
import AppKit
import BridgeProtocol
import Darwin

// This process belongs to one Chrome profile/connection. stdout is exclusively
// Chrome's length-prefixed JSON protocol; diagnostics belong on stderr.
signal(SIGPIPE, SIG_IGN)
let directory = BridgePaths.root.appendingPathComponent(UUID().uuidString, isDirectory: true)
let commands = directory.appendingPathComponent("commands", isDirectory: true)
let results = directory.appendingPathComponent("results", isDirectory: true)
let ioQueue = DispatchQueue(label: "TabFinderChromeHost.commands")
let output = FileHandle.standardOutput
let testMode = CommandLine.arguments.contains("--test")

func openCompanion() {
    guard !testMode else { return }
    let executable = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    let appURL = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard appURL.pathExtension == "app" else { return }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    NSWorkspace.shared.openApplication(at: appURL, configuration: config)
}

do {
    try BridgePaths.createDirectory(commands)
    try BridgePaths.createDirectory(results)
    let timer = DispatchSource.makeTimerSource(queue: ioQueue)
    timer.schedule(deadline: .now(), repeating: .milliseconds(50))
    timer.setEventHandler {
        do {
            let files = try FileManager.default.contentsOfDirectory(at: commands, includingPropertiesForKeys: nil)
            for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where file.pathExtension == "json" {
                let data = try Data(contentsOf: file)
                try FileManager.default.removeItem(at: file)
                try NativeMessage.write(data, to: output)
            }
        } catch {
            FileHandle.standardError.write(Data("Bridge write failed: \(error)\n".utf8))
        }
    }
    timer.resume()
    defer {
        timer.cancel()
        ioQueue.sync { try? FileManager.default.removeItem(at: directory) }
    }
    try NativeMessage.write(JSONSerialization.data(withJSONObject: ["type": "ready"]), to: output)
    while let data = try NativeMessage.read(from: .standardInput) {
        guard var message = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = message["type"] as? String else { continue }
        switch type {
        case "snapshot":
            message["hostPID"] = ProcessInfo.processInfo.processIdentifier
            try BridgePaths.write(JSONSerialization.data(withJSONObject: message),
                                  to: directory.appendingPathComponent("snapshot.json"))
        case "result":
            guard let id = message["requestID"] as? String, UUID(uuidString: id) != nil else { continue }
            try BridgePaths.write(data, to: results.appendingPathComponent(id + ".json"))
        case "show": openCompanion()
        default: break
        }
    }
} catch {
    FileHandle.standardError.write(Data("Native messaging failed: \(error)\n".utf8))
    try? FileManager.default.removeItem(at: directory)
    exit(1)
}
