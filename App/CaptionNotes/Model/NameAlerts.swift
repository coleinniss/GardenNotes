//  NameAlerts.swift
//  C5: when someone says your name (or any word you choose) in a live session, Garden tells you,
//  highlights that caption in peach and tags it #mentioned. If you're in another app, a notification says so.

import Foundation
import UserNotifications
#if os(macOS)
import AppKit
#endif

enum NameAlerts {
    static let namesKey = "nameAlerts.names"
    static let enabledKey = "nameAlerts.enabled"
    static let tag = "#mentioned"

    /// The words to listen for. First time: the Mac account's first name (iPad: none until you add one).
    static var names: [String] {
        get {
            if DemoMode.isOn { return [] }
            if let saved = UserDefaults.standard.string(forKey: namesKey) { return parse(saved) }
            #if os(macOS)
            if let first = NSFullUserName().split(separator: " ").first { return [String(first)] }
            #endif
            return []
        }
        set { if !DemoMode.isOn { UserDefaults.standard.set(newValue.joined(separator: ", "), forKey: namesKey) } }
    }

    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// "Cole, Mr. Inniss ,  cole" → ["Cole", "Mr. Inniss"]
    static func parse(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// The first name said in `text`, as a whole word, ignoring case and accents ("Cole" matches "cole," but not "Coleman").
    static func match(in text: String, names: [String]) -> (name: String, range: NSRange)? {
        // Accent folding keeps lengths for Latin text, so a match in the folded text points at the same characters.
        let folded = text.folding(options: .diacriticInsensitive, locale: nil)
        let source = (folded as NSString).length == (text as NSString).length ? folded : text
        for name in names {
            let word = NSRegularExpression.escapedPattern(for: name.folding(options: .diacriticInsensitive, locale: nil))
            guard let regex = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])\(word)(?![\\p{L}\\p{N}])", options: .caseInsensitive),
                  let m = regex.firstMatch(in: source, range: NSRange(location: 0, length: (source as NSString).length))
            else { continue }
            return (name, m.range)
        }
        return nil
    }

    // MARK: Notifications (only when the app isn't in front)

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func notify(name: String, line: String, stamp: String, session: String) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = "“\(name)” was said at \(stamp)"
            content.subtitle = session
            content.body = line
            content.sound = .default
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }
}
