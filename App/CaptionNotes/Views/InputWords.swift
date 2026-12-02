//  InputWords.swift
//  Mac and iPad do the same things, but you click on one and tap on the other.
//  Help text uses these so each platform names its own gesture.

enum InputWords {
    #if os(macOS)
    /// "Click" / "Tap"
    static let click = "Click"
    static let clickLower = "click"
    static let doubleClick = "Double-click"
    /// The gesture that opens a context menu.
    static let secondaryClick = "right-click"
    #else
    static let click = "Tap"
    static let clickLower = "tap"
    static let doubleClick = "Double-tap"
    static let secondaryClick = "touch and hold"
    #endif
}
