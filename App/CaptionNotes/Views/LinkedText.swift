//  LinkedText.swift
//  Text outside the editor (tagged parts, annotations) with its "[[Title]]" links shown as the title, in the link
//  color. Clicking one opens that note. Long tags are shown short.

import SwiftUI
import CaptionNotesUI

enum LinkedText {
    private static let scheme = "garden-link"

    /// The title as a URL, since that's what links in SwiftUI text carry.
    static func url(title: String) -> URL? {
        var c = URLComponents()
        c.scheme = scheme
        c.host = "note"
        c.queryItems = [URLQueryItem(name: "title", value: title)]
        return c.url
    }

    static func title(in url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "title" }?.value
    }

    /// - Parameter markdown: whether to show bold and italics (else the text is as written).
    static func attributed(_ text: String, markdown: Bool = false) -> AttributedString {
        let short = TagParser.shortened(text)
        let ns = short as NSString
        var out = AttributedString()
        func plain(_ s: String) -> AttributedString {
            guard markdown else { return AttributedString(s) }
            return (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                ?? AttributedString(s)
        }
        // Each link is swapped for one stand-in letter, so "**bold [[Title]]**" still reads as bold around it.
        let links = NoteMarkup.links(in: short).filter { $0.inner.length > 0 }
        let swapped = NSMutableString(string: short)
        for link in links.reversed() { swapped.replaceCharacters(in: link.full, with: "\u{E000}") }
        out = plain(swapped as String)
        for link in links {
            guard let at = out.range(of: "\u{E000}") else { break }
            let inner = ns.substring(with: link.inner)
            let shown = NoteMarkup.aliasBar(inner).map { (inner as NSString).substring(from: NSMaxRange($0)) } ?? inner
            var title = AttributedString(shown)
            title.mergeAttributes(out[at].runs.first?.attributes ?? AttributeContainer())
            title.link = url(title: inner)
            title.foregroundColor = CNColor.accentText
            title.underlineStyle = .single
            out.replaceSubrange(at, with: title)
        }
        return out
    }
}

private struct NoteLinks: ViewModifier {
    let source: Note.ID?
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { url in
            guard let title = LinkedText.title(in: url) else { return .systemAction }
            if router.liveSessionID != nil {
                router.showToast(Toast(.neutral, "You can open “\(NoteMarkup.linkTitle(title))” when the session ends"))
            } else {
                router.openLink(title: title, from: source, in: store)
            }
            return .handled
        })
    }
}

extension View {
    /// Links made by `LinkedText` open their note.
    func opensNoteLinks(from source: Note.ID? = nil) -> some View { modifier(NoteLinks(source: source)) }

    /// A pointing hand over something to click (Mac and iPad with a trackpad).
    func pointingHand() -> some View {
        #if os(macOS)
        pointerStyle(.link)
        #else
        hoverEffect(.highlight)
        #endif
    }
}
