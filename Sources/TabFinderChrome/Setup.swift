import AppKit
import BridgeProtocol

func installNativeHost() throws {
    guard let idURL = Bundle.main.url(forResource: "ExtensionID", withExtension: "txt") else { return }
    let id = try String(contentsOf: idURL).trimmingCharacters(in: .whitespacesAndNewlines)
    let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Google/Chrome/NativeMessagingHosts", isDirectory: true)
    try BridgePaths.createDirectory(directory)
    let manifest: [String: Any] = [
        "name": "com.kopyl.tab_finder_chrome", "description": "Tab Finder for Chrome",
        "path": Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/TabFinderChromeHost").path,
        "type": "stdio", "allowed_origins": ["chrome-extension://\(id)/"]
    ]
    try BridgePaths.write(JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted]),
                          to: directory.appendingPathComponent("com.kopyl.tab_finder_chrome.json"))
}

func revealChromeExtension() {
    guard let folder = Bundle.main.resourceURL?.appendingPathComponent("extension") else { return }
    NSWorkspace.shared.activateFileViewerSelecting([folder])
}

// A deterministic UI smoke run renders the real panel, exercises search and
// empty-result navigation, and exits without installing anything into Chrome.
func runSmokeTest() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
        greetingWindow?.orderOut(nil)
        appState.savedOpenTabs = [
            Tab(id: 28, windowId: 1, index: 1, title: "Chrome Extensions — Documentation", url: URL(string: "https://developer.chrome.com/docs/extensions")),
            Tab(id: 7, windowId: 1, index: 0, title: "Tab Finder — GitHub", url: URL(string: "https://github.com/kopyl/tab-finder"))
        ]
        appState.savedClosedTabs = [Tab(id: -1, windowId: -1, index: -1, title: "Apple Developer", url: URL(string: "https://developer.apple.com"))]
        appState.searchQuery = ""
        prepareTabsForRender()
        setIndexOfTabToSwitchToForEmptyTexField()
        showTabsPanel()
        let controller = tabsPanel!.contentViewController as! TabHistoryView
        controller.updateTabsHeaderViews()
        controller.renderTabs()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let view = controller.view
            view.layoutSubtreeIfNeeded()
            if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds),
               let path = ProcessInfo.processInfo.environment["TAB_FINDER_SCREENSHOT"] {
                view.cacheDisplay(in: view.bounds, to: bitmap)
                if let data = bitmap.representation(using: .png, properties: [:]) {
                    try? data.write(to: URL(fileURLWithPath: path))
                }
            }
            appState.searchQuery = "zzzz-no-matching-tab"
            prepareTabsForRender()
            controller.renderTabs()
            hideTabsPanelAndSwitchTabs()
            NSApp.terminate(nil)
        }
    }
}
