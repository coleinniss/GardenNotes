//  TagLabel.swift
//  Long nested tags shown short: "#edu/introseminar101/survey" reads "#…/…/survey". Only how a tag is shown;
//  the tag itself never changes.

import SwiftUI

public enum TagLabel {
    /// Tags longer than this (the "#" included) are shortened.
    public static let longest = 24

    /// - Parameter scope: the tag page being looked at. Tags in or under it are always shortened, long or not.
    public static func short(_ tag: String, within scope: String? = nil) -> String {
        guard tag.hasPrefix("#"), tag.contains("/"), !tag.contains(" ") else { return tag }
        let t = tag.lowercased(), s = scope?.lowercased()
        let inScope = s.map { t == $0 || t.hasPrefix($0 + "/") } ?? false
        guard inScope || tag.count > longest else { return tag }
        let parts = tag.dropFirst().split(separator: "/")
        guard parts.count > 1, let last = parts.last else { return tag }
        return "#" + String(repeating: "…/", count: parts.count - 1) + last
    }
}

public extension EnvironmentValues {
    /// The tag whose page is showing, if any.
    @Entry var tagScope: String? = nil
}
