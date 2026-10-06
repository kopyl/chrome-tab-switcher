import SwiftUI
import KeyboardShortcuts

@MainActor func closeTab(tab: Tab) async {
    guard tab.id >= 0 else { return }
    do { try await ChromeBridge.shared.send(["type": "close", "tabId": tab.id]) }
    catch { showChromeError(error) }
}

func hideTabsPanelAndSwitchTabs() {
    guard appState.renderedTabs.indices.contains(appState.indexOfTabToSwitchTo) else {
        hideTabsPanel()
        return
    }
    // Capture the selected tab before any asynchronous work or panel refresh.
    let tab = appState.renderedTabs[appState.indexOfTabToSwitchTo]
    hideTabsPanel()
    Task { @MainActor in
        do {
            if tab.id == -1 {
                guard let url = tab.url else { return }
                try await ChromeBridge.shared.send(["type": "reopen", "url": url.absoluteString])
            } else {
                try await ChromeBridge.shared.send(["type": "activate", "tabId": tab.id])
            }
        } catch { showChromeError(error) }
    }
}

func sortByLastSeenGrouppedByDomain() -> [Tab] {
    let tabsLastSeen = Array(appState.savedOpenTabs.reversed())
    let tabsGroupedByDomain = Dictionary(grouping: tabsLastSeen) { tab in
        let host = tab.host
        return host
    }
    
    var tabsToReturn: [Tab] = []
    var processedHosts = Set<String>()

    for tab in tabsLastSeen {
        if processedHosts.contains(tab.host) {
            continue
        }

        let tabsWithSameHost = tabsGroupedByDomain[tab.host] ?? []
        tabsToReturn.append(contentsOf: tabsWithSameHost)
        processedHosts.insert(tab.host)
    }
    
    return tabsToReturn
}

func getOpenTabsDependingOnSorting() -> [Tab] {
    switch(appState.sortTabsBy) {
    case .asTheyAppearInBrowser:
        return appState.savedOpenTabs
            .sorted { $0.index < $1.index }
    case .asTheyAppearInBrowserReversed:
        return appState.savedOpenTabs
            .sorted { $0.index < $1.index }
            .reversed()
    case .lastSeen:
        return appState.savedOpenTabs.reversed()
    case .lastSeenGroupedByHost:
        return sortByLastSeenGrouppedByDomain()
    }
}

func performSearch(on tabs: [Tab]) -> [Tab] {
    let searchQuery = appState.searchQuery.lowercased()
    let searchWords = searchQuery.split(separator: " ").map { String($0) }
    
    let matchingTabs = tabs.filter { tab in
        var title = tab.title
        if tab.host == "" && tab.title == "" {
            title = "no title"
        }
        
        let textToSearch = (tab.host + " " + title).lowercased()
        return searchWords.allSatisfy { textToSearch.contains($0) }
    }
    
    let scoredTabs = matchingTabs.map { tab -> (tab: Tab,     score: Int) in
        let host = tab.host.lowercased()
        
        var title = tab.title.lowercased()
        if tab.host == "" && tab.title == "" {
            title = "no title"
        }
        
        var score = 0
        
        
        func scoreForMatch(in text: String) -> Int {
            var matchScore = 0
            let textWords = text.split(separator: " ").map { String($0) }
            
            if searchWords.allSatisfy({ word in textWords.contains(where: { $0.contains(word) }) }) {
                matchScore += 1
            }
            
            if text.contains(searchQuery) {
                matchScore += 1
            } else {
                let orderedMatch = textWords.joined(separator: " ")
                if orderedMatch.contains(searchQuery) {
                    matchScore += 1
                }
            }
            return matchScore
        }
        
        score += scoreForMatch(in: host) * 1
        score += scoreForMatch(in: title + " " + host)
        
        if title.starts(with: searchQuery) {
            score += 5
        }
        
        let hostParts = host.split(separator: ".")
        let domainZone = hostParts.last ?? ""
        
        var domainParts: [String.SubSequence] = []
        var reversedDomainParts: [String.SubSequence] = []
        if !hostParts.isEmpty {
            domainParts = hostParts
            domainParts.removeLast()
            reversedDomainParts = domainParts.reversed()
        }
        
        var scoreMultiplier = 50
        for (index, part) in reversedDomainParts.enumerated() {
            if domainParts.count == 1 {
                scoreMultiplier = 20
            }
            else if index == 0 {
                scoreMultiplier = 10
            }
            else {
                scoreMultiplier = 1
            }
            
            if part == "" {
                continue
            }
            
            if part == searchQuery.dropLast() {
                score += 10 * scoreMultiplier
            }
            else if part == searchQuery{
                score += 10 * scoreMultiplier
            }
            
            if part.starts(with: searchQuery) {
                score += 5 * scoreMultiplier
            }
            else if part.contains(searchQuery) {
                score += 2
            }
        }
        
        if score == 0 {
            if host.contains(searchQuery) {
                score += 1
            }
        }
        
        if domainZone.contains(searchQuery) {
            score += 1
        }
        
        return (tab, score)
    }
    
    let filteredAndSorted = scoredTabs
        .filter { $0.score > 0 }
        .sorted { $0.score > $1.score }
        .map { $0.tab }
    
    return filteredAndSorted
        .enumerated()
        .map { index, tab in
            var updatedTab = tab
            updatedTab.renderIndex = index
            return updatedTab
        }
}

func updateRenderIndices() {
    for idx in appState.renderedTabs.indices {
        appState.renderedTabs[idx].renderIndex = idx
    }
}

func prepareTabsForRender() {
    var openTabsToRender: [Tab]
    var closedTabsToRender: [Tab]
    
    #if LITE
    openTabsToRender = Array(getOpenTabsDependingOnSorting().prefix(5))
    closedTabsToRender = Array(appState.savedClosedTabs.prefix(5))
    #else
    openTabsToRender = getOpenTabsDependingOnSorting()
    closedTabsToRender = appState.savedClosedTabs
    #endif
    
    if !appState.searchQuery.isEmpty {
        openTabsToRender = performSearch(on: openTabsToRender)
        closedTabsToRender = performSearch(on: closedTabsToRender)
    }

    closedTabsToRender = closedTabsToRender
        .filter { tab in
            !openTabsToRender.contains { $0.url == tab.url }
        }
    
    appState.openTabsRenderedCount = openTabsToRender.count
    appState.closedTabsRenderedCount = closedTabsToRender.count
    
    appState.renderedTabs = openTabsToRender + closedTabsToRender
    
    updateRenderIndices()
}
