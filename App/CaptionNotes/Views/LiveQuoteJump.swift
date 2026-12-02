//  LiveQuoteJump.swift
//  Outside a live session, double-clicking a coded quote in the notes offers to go back to the moment it was
//  said (in a live session one click jumps straight there). This is the offer.

import SwiftUI

/// A coded quote double-clicked in the notes: the caption it came from.
struct LiveQuoteJump: Identifiable {
    var id: UUID { line.id }
    let line: CaptionLine
    let quote: String

    /// The caption a quote's link points to in `transcript`, or nil (not a live quote, or not from this session).
    init?(link: String, in transcript: [CaptionLine]) {
        guard let line = LiveQuote.line(forLink: link, in: transcript) else { return nil }
        self.line = line
        self.quote = Synthesis.parseCitationLink(link)?.quote ?? line.text
    }
}

extension View {
    /// Asks "Go to 14:02 in the session?" for a double-clicked quote; `go` takes the caption to jump to.
    func liveQuoteJump(_ jump: Binding<LiveQuoteJump?>, actionTitle: (LiveQuoteJump) -> String = { "Go to \($0.line.stamp) in the session" },
                       go: @escaping (CaptionLine) -> Void) -> some View {
        confirmationDialog(jump.wrappedValue.map { "“\($0.quote)”" } ?? "",
                           isPresented: Binding(get: { jump.wrappedValue != nil }, set: { if !$0 { jump.wrappedValue = nil } }),
                           titleVisibility: .visible, presenting: jump.wrappedValue) { target in
            Button(actionTitle(target)) { go(target.line) }
            Button("Cancel", role: .cancel) {}
        } message: { target in
            Text("Said at \(target.line.stamp).")
        }
    }
}
