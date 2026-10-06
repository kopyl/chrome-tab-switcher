import Foundation

func encode<T: Codable>(_ value: T) -> Data? {
    let encoder = JSONEncoder()
    return try? encoder.encode(value)
}

func decode<T: Codable>(_ type: T.Type, from data: Data) -> T? {
    let decoder = JSONDecoder()
    return try? decoder.decode(T.self, from: data)
}

enum SortTabsBy: String, CaseIterable {
    case lastSeen = "Last seen"
    case asTheyAppearInBrowser = "As they appear in browser"
    case asTheyAppearInBrowserReversed = "As they appear in browser (reversed)"
    case lastSeenGroupedByHost = "Last seen grouped by host"
}

enum ColumnOrder: String, CaseIterable {
    case host_title = "host | title"
    case title_host = "title | host"
    
}

struct Store {
    public static let userDefaults = UserDefaults.standard
    public static let isTabsSwitcherNeededToStayOpenStoreKey = "isTabsSwitcherNeededToStayOpen"
    public static let isTabsSwitcherNeededToStayOpenDefaultvalue = true

    public static let sortTabsByStoreKey = "sortTabsBy"
    public static let sortTabsByDefaultValue: SortTabsBy = .lastSeen
    
    public static let columnOrderStoreKey = "columnOrder"
    public static let columnOrderDefaultValue: ColumnOrder = .host_title

    public static let userSelectedAccentColorStoreKey = "userSelectedAccentColor"
    public static let userSelectedAccentColorDefaultValue = "#191919"
    
    public static let moveAppOutOfBackgroundWhenChromeClosesStoreKey = "moveAppOutOfBackgroundWhenChromeCloses"
    public static let moveAppOutOfBackgroundWhenChromeClosesDefaultValue = true
    
    public static let addStatusBarItemWhenAppMovesInBackgroundStoreKey = "addStatusBarItemWhenAppMovesInBackground"
    public static let addStatusBarItemWhenAppMovesInBackgroundDefaultValue = true

    public static let shallChromeIconBeTransparentStoreKey = "shallChromeIconBeTransparent"
    public static let shallChromeIconBeTransparentDefaultValue = false
    
    public static let isKeyboardShortcutGlobalStoreKey = "isKeyboardShortcutGlobal"
    public static let isKeyboardShortcutGlobalDefaultValue = false

    static var windows: Windows {
        ChromeBridge.shared.windows
    }

    static var isTabsSwitcherNeededToStayOpen: Bool {
        get {
            userDefaults.bool(forKey: isTabsSwitcherNeededToStayOpenStoreKey)
        }
        set {
            userDefaults.set(newValue, forKey: isTabsSwitcherNeededToStayOpenStoreKey)
        }
    }
    
    static var sortTabsBy: SortTabsBy {
        SortTabsBy(rawValue: userDefaults.string(forKey: sortTabsByStoreKey) ?? sortTabsByDefaultValue.rawValue) ?? sortTabsByDefaultValue
    }
    
    static var columnOrder: ColumnOrder {
        ColumnOrder(rawValue: userDefaults.string(forKey: columnOrderStoreKey) ?? columnOrderDefaultValue.rawValue) ?? columnOrderDefaultValue
    }
    
    static var moveAppOutOfBackgroundWhenChromeCloses: Bool {
        userDefaults.bool(forKey: moveAppOutOfBackgroundWhenChromeClosesStoreKey)
    }
    
    static var addStatusBarItemWhenAppMovesInBackground: Bool {
        get {
            userDefaults.bool(forKey: addStatusBarItemWhenAppMovesInBackgroundStoreKey)
        }
        set {
            userDefaults.set(newValue, forKey: addStatusBarItemWhenAppMovesInBackgroundStoreKey)
        }
    }
    
    static var userSelectedAccentColor: String {
        userDefaults.string(forKey: userSelectedAccentColorStoreKey) ?? userSelectedAccentColorDefaultValue
    }
    
    static var shallChromeIconBeTransparent: Bool {
        get {
            userDefaults.bool(forKey: shallChromeIconBeTransparentStoreKey)
        }
        set {
            userDefaults.set(newValue, forKey: shallChromeIconBeTransparentStoreKey)
        }
    }
    
    static var isKeyboardShortcutGlobal: Bool {
        get {
            userDefaults.bool(forKey: isKeyboardShortcutGlobalStoreKey)
        }
        set {
            userDefaults.set(newValue, forKey: isKeyboardShortcutGlobalStoreKey)
        }
    }
    
    class VisitedPagesHistory {
        static func loadAll() -> [Tab] { ChromeBridge.shared.closedTabs }
    }
}
