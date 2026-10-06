import AppKit
import SwiftUI

extension NSColor {
    static var settingsText: NSColor { NSColor(named: "settingsText") ?? .labelColor }
    static var greetingBg: NSColor { NSColor(named: "greetingBg") ?? .labelColor }
    static var customRed: NSColor { NSColor(named: "customRed") ?? .labelColor }
    static var tabFg: NSColor { NSColor(named: "tabFg") ?? .labelColor }
    static var currentClosedTabBg: NSColor { NSColor(named: "currentClosedTabBg") ?? .labelColor }
    static var currentTabFg: NSColor { NSColor(named: "currentTabFg") ?? .labelColor }
    static var currentOpenTabBg: NSColor { NSColor(named: "currentOpenTabBg") ?? .labelColor }
    static var lightGrey: NSColor { NSColor(named: "lightGrey") ?? .labelColor }
    static var darkGrey: NSColor { NSColor(named: "darkGrey") ?? .labelColor }
    static var nearBlack: NSColor { NSColor(named: "nearBlack") ?? .labelColor }
    static var nearInvisible: NSColor { NSColor(named: "nearInvisible") ?? .labelColor }
}

extension Color {
    static var settingsText: Color { Color("settingsText") }
    static var greetingBg: Color { Color("greetingBg") }
    static var customRed: Color { Color("customRed") }
    static var tabFg: Color { Color("tabFg") }
    static var currentClosedTabBg: Color { Color("currentClosedTabBg") }
    static var currentTabFg: Color { Color("currentTabFg") }
    static var currentOpenTabBg: Color { Color("currentOpenTabBg") }
    static var lightGrey: Color { Color("lightGrey") }
    static var darkGrey: Color { Color("darkGrey") }
    static var nearBlack: Color { Color("nearBlack") }
    static var nearInvisible: Color { Color("nearInvisible") }
}
