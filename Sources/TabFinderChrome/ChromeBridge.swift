import AppKit
import Foundation
import BridgeProtocol
import Darwin

struct Tab: Codable, Identifiable, Hashable {
    var id: Int
    var windowId: Int
    var index: Int
    var renderIndex: Int = 0
    var title: String
    var url: URL?
    var host: String { (url?.host ?? "").replacingOccurrences(of: "www.", with: "") }

    init(id: Int, windowId: Int, index: Int, renderIndex: Int = 0, title: String, url: URL?) {
        self.id = id; self.windowId = windowId; self.index = index
        self.renderIndex = renderIndex; self.title = title; self.url = url
    }

    /// `URL`'s own decoding throws on strings that its strict parser rejects (e.g. `|` in query
    /// strings, which Chrome allows). One such history entry used to make the whole snapshot
    /// undecodable, so the switcher found no tabs. Fall back to a percent-encoded URL, else nil.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        windowId = try c.decode(Int.self, forKey: .windowId)
        index = try c.decode(Int.self, forKey: .index)
        renderIndex = try c.decodeIfPresent(Int.self, forKey: .renderIndex) ?? 0
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        url = (try? c.decodeIfPresent(String.self, forKey: .url)).flatMap { string in
            URL(string: string) ?? string
                .addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed.union(["#", "%"]))
                .flatMap(URL.init(string:))
        }
    }
}

struct Tabs {
    var tabs: [Tab] = []
    init(_ tabs: [Tab] = []) { self.tabs = tabs }
}
struct _Window { var tabs: Tabs }
struct Windows { var windows: [_Window] = [] }

private struct Snapshot: Decodable {
    var hostPID: Int32
    var focusedAt: Double
    var windowId: Int
    var tabs: [Tab]
    var history: [Tab]
}

final class ChromeBridge {
    static let shared = ChromeBridge()
    private var directory: URL?
    private var snapshot: Snapshot?
    private var modificationDate: Date?
    private var refreshTimer: Timer?
    var windows: Windows { Windows(windows: snapshot.map { [_Window(tabs: Tabs($0.tabs))] } ?? []) }
    var closedTabs: [Tab] { snapshot?.history ?? [] }

    @discardableResult func refresh(selectProfile: Bool = false) -> Bool {
        let fm = FileManager.default
        if selectProfile {
            let folders = (try? fm.contentsOfDirectory(at: BridgePaths.root, includingPropertiesForKeys: nil)) ?? []
            let candidates: [(URL, Snapshot)] = folders.compactMap { folder in
                guard let data = try? Data(contentsOf: folder.appendingPathComponent("snapshot.json")),
                      let value = try? JSONDecoder().decode(Snapshot.self, from: data),
                      kill(value.hostPID, 0) == 0 else { return nil }
                return (folder, value)
            }
            let newest = candidates.max { $0.1.focusedAt < $1.1.focusedAt }
            directory = newest?.0
            snapshot = newest?.1
            modificationDate = nil
        } else if let directory {
            if let snapshot, kill(snapshot.hostPID, 0) != 0 {
                self.snapshot = nil
                modificationDate = nil
                return true
            }
            let file = directory.appendingPathComponent("snapshot.json")
            let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let date, date == modificationDate { return false }
            modificationDate = date
            guard let data = try? Data(contentsOf: file),
                  let value = try? JSONDecoder().decode(Snapshot.self, from: data),
                  kill(value.hostPID, 0) == 0 else { snapshot = nil; return true }
            snapshot = value
        }
        return true
    }

    func start() {
        refresh(selectProfile: true)
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self, appState.isTabsPanelOpen else { return }
            self.refresh()
            guard self.snapshot != nil else { hideTabsPanel(); return }
            let tabs = self.windows.windows.last?.tabs.tabs ?? []
            let history = self.closedTabs
            guard tabs != appState.savedOpenTabs || history != appState.savedClosedTabs else { return }
            let selected = appState.renderedTabs.indices.contains(appState.indexOfTabToSwitchTo)
                ? appState.renderedTabs[appState.indexOfTabToSwitchTo] : nil
            appState.savedOpenTabs = tabs
            appState.savedClosedTabs = history
            prepareTabsForRender()
            if let selected, let index = appState.renderedTabs.firstIndex(where: { $0.id == selected.id && $0.url == selected.url }) {
                appState.indexOfTabToSwitchTo = index
            } else { appState.indexOfTabToSwitchTo = min(appState.indexOfTabToSwitchTo, max(0, appState.renderedTabs.count - 1)) }
            let view = tabsPanel?.contentViewController as? TabHistoryView
            view?.updateTabsHeaderViews()
            view?.updateSearchFieldPlaceholderText()
            view?.renderTabs()
        }
    }

    @MainActor
    func send(_ command: [String: Any]) async throws {
        guard let directory, let snapshot, kill(snapshot.hostPID, 0) == 0 else {
            throw NSError(domain: "Tab Finder Chrome", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Connect the Chrome extension, then try again."])
        }
        let id = UUID().uuidString
        var message = command
        message["requestID"] = id
        message["windowId"] = command["windowId"] ?? snapshot.windowId
        message["expiresAt"] = Date().timeIntervalSince1970 * 1000 + 4000
        let file = directory.appendingPathComponent("commands/\(id).json")
        let result = directory.appendingPathComponent("results/\(id).json")
        try BridgePaths.write(JSONSerialization.data(withJSONObject: message), to: file)
        defer { try? FileManager.default.removeItem(at: file); try? FileManager.default.removeItem(at: result) }
        for _ in 0..<80 {
            if let data = try? Data(contentsOf: result),
               let response = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let error = response["error"] as? String {
                    throw NSError(domain: "Tab Finder Chrome", code: 2, userInfo: [NSLocalizedDescriptionKey: error])
                }
                refresh()
                return
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw NSError(domain: "Tab Finder Chrome", code: 3,
                      userInfo: [NSLocalizedDescriptionKey: "Chrome did not respond. Reconnect the extension and try again."])
    }
}

@MainActor func showChromeError(_ error: Error) {
    let alert = NSAlert(error: error)
    alert.runModal()
}

let log: (Any...) -> Void = { values in
    NSLog("%@", values.map { String(describing: $0) }.joined(separator: " "))
}
