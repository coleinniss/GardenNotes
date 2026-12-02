//  MissedSummary.swift
//  C4 "What did I miss?": the gist of the last minute, the last five, or everything since you left the app.
//
//  The summary is written on the device: Apple's on-device model when this device has it (nothing leaves the device,
//  no account or key), otherwise the lines that matter most, picked here (homework, exams, dates, questions, your marks).

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum MissedWindow: Hashable {
    case oneMinute, fiveMinutes, sinceLeft

    var title: String {
        switch self {
        case .oneMinute: "1 min"
        case .fiveMinutes: "5 min"
        case .sinceLeft: "Since I left"
        }
    }
}

enum MissedSummary {
    /// Session time the window starts at.
    static func start(of window: MissedWindow, now: TimeInterval, leftAt: TimeInterval?) -> TimeInterval {
        switch window {
        case .oneMinute: max(0, now - 60)
        case .fiveMinutes: max(0, now - 300)
        case .sinceLeft: leftAt ?? max(0, now - 300)
        }
    }

    static func lines(_ transcript: [CaptionLine], from start: TimeInterval) -> [CaptionLine] {
        transcript.filter { $0.start >= start - 0.5 }
    }

    // MARK: Picked lines (works everywhere)

    private static let cues = ["homework", "assignment", "due", "exam", "midterm", "final", "quiz", "test", "read ", "reading",
                               "chapter", "important", "remember", "key ", "deadline", "submit", "next week", "next class",
                               "monday", "tuesday", "wednesday", "thursday", "friday", "tomorrow", "will be on"]

    /// Up to `limit` lines, in the order they were said: the ones with cues, your marks or questions first, then the longest.
    static func picked(_ lines: [CaptionLine], markedLineIDs: Set<UUID> = [], limit: Int = 4) -> [String] {
        let cleaned = lines.map { (line: $0, text: tidy($0.text)) }.filter { $0.text.count >= 12 }
        guard cleaned.count > limit else { return cleaned.map(\.text) }
        func score(_ l: (line: CaptionLine, text: String)) -> Double {
            let t = l.text.lowercased()
            var s = Double(min(l.text.count, 140)) / 140
            s += Double(cues.filter { t.contains($0) }.count) * 2
            if markedLineIDs.contains(l.line.id) { s += 3 }
            if l.text.hasSuffix("?") { s += 0.5 }
            if t.rangeOfCharacter(from: .decimalDigits) != nil { s += 0.5 }
            return s
        }
        let chosen = Set(cleaned.enumerated().sorted { score($0.element) > score($1.element) }.prefix(limit).map(\.offset))
        return cleaned.enumerated().filter { chosen.contains($0.offset) }.map(\.element.text)
    }

    /// One readable sentence: no "um"s, a capital first letter, at most ~160 characters.
    static func tidy(_ text: String) -> String {
        var t = text.replacingOccurrences(of: #"(?i)\b(um+|uh+|erm)\b,?\s*"#, with: "", options: .regularExpression)
        t = t.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        if t.count > 160, let cut = t.prefix(160).lastIndex(of: " ") { t = String(t[..<cut]) + "…" }
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    // MARK: On-device model

    static var canWrite: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26, macOS 26, *) { return SystemLanguageModel.default.availability == .available }
        #endif
        return false
    }

    /// Short bullet points written by the on-device model; nil if it isn't available or fails (use `picked` then).
    static func written(_ lines: [CaptionLine]) async -> [String]? {
        #if canImport(FoundationModels)
        guard #available(iOS 26, macOS 26, *), canWrite, !lines.isEmpty else { return nil }
        let transcript = lines.map(\.text).joined(separator: "\n")
        let session = LanguageModelSession(instructions: """
            You summarize a stretch of live class or meeting captions for someone who looked away. \
            Write 2 to 4 short bullet points, each one plain sentence under 20 words. \
            Keep homework, deadlines, exam hints and names exactly as said. Don't add anything that wasn't said. \
            Start each bullet with "- ". Write nothing else.
            """)
        do {
            let response = try await session.respond(to: "Captions:\n\(transcript)")
            let bullets = bulletLines(response.content)
            return bullets.isEmpty ? nil : Array(bullets.prefix(4))
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    /// "- - The light…" / "• The light…" / "1. The light…" → "The light…"; lines that aren't bullets are left out.
    static func bulletLines(_ text: String) -> [String] {
        text.split(separator: "\n").compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let marker = line.range(of: #"^([-•*–]|\d+[.)])(\s*[-•*–])*\s+"#, options: .regularExpression) else { return nil }
            let rest = line[marker.upperBound...].trimmingCharacters(in: .whitespaces)
            return rest.isEmpty ? nil : rest
        }
    }

    /// What "Add to notes" puts in the note.
    static func noteText(_ bullets: [String], from start: TimeInterval, to end: TimeInterval) -> String {
        "**What I missed  \(CaptionLine.stamp(start)) to \(CaptionLine.stamp(end))**\n" + bullets.map { "- \($0)" }.joined(separator: "\n")
    }
}
