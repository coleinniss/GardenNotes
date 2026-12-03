//  SyncMerge.swift
//  Combines two versions of a note that changed on different devices. Pure, so it's easy to test.
//  `base` is the version both devices last agreed on. A part only one side changed takes that side's change.
//  If both changed the title or text, the cloud's stays and this device's is kept as a second note.
//  Annotations, captions and marks are combined one by one.

import Foundation

enum SyncMerge {
    struct Result {
        var note: Note
        /// This device's text, when both sides changed it.
        var copy: Note?
    }

    static func merge(base: Note?, local: Note, remote: Note, copySuffix: String = "this device’s copy") -> Result {
        guard local != remote else { return Result(note: remote) }
        var out = remote
        func pick<T: Equatable>(_ path: WritableKeyPath<Note, T>) {
            if let base, remote[keyPath: path] == base[keyPath: path] { out[keyPath: path] = local[keyPath: path] }
        }
        pick(\.title); pick(\.body); pick(\.kind); pick(\.space); pick(\.trashed)
        pick(\.synthesisOf)
        pick(\.recording)
        if out.recording == nil, base?.recording == nil { out.recording = local.recording }
        out.created = min(local.created, remote.created)
        out.modified = max(local.modified, remote.modified)
        out.attachments = list(base?.attachments ?? [], local.attachments, remote.attachments) { b, l, r in
            var a = r
            if let b, r.title == b.title { a.title = l.title }
            if let b, r.display == b.display { a.display = l.display }
            if let b, r.zotero == b.zotero { a.zotero = l.zotero }
            a.annotationsInNotes = l.annotationsInNotes || r.annotationsInNotes
            a.annotations = list(b?.annotations ?? [], l.annotations, r.annotations) { b, l, r in newer(b, l, r) }
            return a
        }
        out.transcript = list(base?.transcript ?? [], local.transcript, remote.transcript) { newer($0, $1, $2) }
            .sorted { $0.start < $1.start }
        out.captionMarks = list(base?.captionMarks ?? [], local.captionMarks, remote.captionMarks) { newer($0, $1, $2) }
        if let base, remote.pageVisits == base.pageVisits {
            out.pageVisits = local.pageVisits
        } else if local.pageVisits != base?.pageVisits ?? [] {
            out.pageVisits = remote.pageVisits + local.pageVisits.filter { !remote.pageVisits.contains($0) }
        }
        // Text this device wrote that isn't in the result is kept as its own note.
        var copy: Note?
        let lost = out.body != local.body && local.body != base?.body
        let lostTitle = out.title != local.title && local.title != base?.title
        let blank = local.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if (lost && !blank) || (lostTitle && !local.title.trimmingCharacters(in: .whitespaces).isEmpty) {
            copy = Note(title: "\(local.displayTitle) (\(copySuffix))", body: local.body, space: local.space,
                        created: local.created, modified: local.modified)
        }
        // Deleted to the Trash on one side while its text changed on the other: the note stays out of the Trash.
        if let base, out.trashed != nil, base.trashed == nil {
            let other = local.trashed == nil ? local : remote
            if other.trashed == nil, other.body != base.body || other.title != base.title { out.trashed = nil }
        }
        return Result(note: out, copy: copy)
    }

    /// Both sides changed it: the cloud's. Otherwise the side that changed.
    private static func newer<T: Equatable>(_ base: T?, _ local: T, _ remote: T) -> T {
        if let base, remote == base { return local }
        return remote
    }

    /// Items by id: added on either side stay; removed on one side and untouched on the other go.
    static func list<T: Identifiable & Equatable>(_ base: [T], _ local: [T], _ remote: [T],
                                                  both: (T?, T, T) -> T) -> [T] {
        func index(_ items: [T]) -> [T.ID: T] { Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
        let b = index(base), l = index(local), r = index(remote)
        var out: [T] = []
        for item in remote {
            if let mine = l[item.id] { out.append(both(b[item.id], mine, item)) }
            else if let old = b[item.id], old == item { continue } // removed here
            else { out.append(item) }
        }
        for item in local where r[item.id] == nil {
            if let old = b[item.id], old == item { continue } // removed there
            out.append(item)
        }
        return out
    }

    static func colors(base: [String: TagColor], local: [String: TagColor], remote: [String: TagColor]) -> [String: TagColor] {
        var out = remote
        for key in Set(base.keys).union(local.keys) where local[key] != base[key] && remote[key] == base[key] {
            out[key] = local[key]
        }
        return out
    }

    /// Two notes made separately on two devices that say exactly the same thing and hold nothing else.
    static func isSameText(_ a: Note, _ b: Note) -> Bool {
        func bare(_ n: Note) -> Bool {
            n.attachments.isEmpty && n.transcript.isEmpty && n.recording == nil && n.captionMarks.isEmpty
        }
        return a.title == b.title && a.body == b.body && a.kind == b.kind && a.space == b.space
            && a.synthesisOf == b.synthesisOf && (a.trashed == nil) == (b.trashed == nil) && bare(a) && bare(b)
    }
}
