//  Sharing.swift
//  Figma 11 / 16 "Sharing + Collaboration" (S1–S8). A shared space is the unit of sharing: its people and their access.
//  Sharing a note that isn't in a space yet makes a space named after it (it shows under SHARED in the sidebar).
//  Stand-in for CloudKit sharing: people and roles are kept in the library; invites go out through the system
//  share sheet (Messages, Mail, AirDrop…) with a copy of the note. Live co-editing needs the CloudKit layer.

import Foundation
import CaptionNotesUI

struct SharedPerson: Identifiable, Codable, Hashable, Sendable {
    enum Role: String, Codable, Sendable { case owner, canEdit, viewOnly, invited }
    var id = UUID()
    var name: String
    var role: Role
    /// What an invited person gets once they join.
    var invitedAs: Role = .canEdit
    var invited = Date.now

    var participant: Participant {
        let r: Participant.Role = switch role {
        case .owner: .owner; case .canEdit: .canEdit; case .viewOnly: .viewOnly; case .invited: .invited
        }
        return Participant(id: id.uuidString, name: name, role: r, isCurrentUser: role == .owner)
    }
}

struct SpaceSharing: Codable, Hashable, Sendable {
    var people: [SharedPerson]
    /// Access given to new invites ("Only invited people can make changes" / "can view").
    var defaultRole: SharedPerson.Role = .canEdit
    /// The space was made when its first note was shared, so stopping sharing removes it again.
    var createdForSharing = false

    var others: [SharedPerson] { people.filter { $0.role != .owner } }

    /// "Jensen", "Jensen and Dr. Kim", "Jensen, Dr. Kim and alex@example.com"
    static func names(_ people: [SharedPerson]) -> String {
        let n = people.map(\.name)
        switch n.count {
        case 0: return ""
        case 1: return n[0]
        default: return n.dropLast().joined(separator: ", ") + " and " + n.last!
        }
    }

    static var ownerName: String {
        let first = NSFullUserName().split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty || ["mobile", "root"].contains(first.lowercased()) ? "Me" : first
    }

    static func new(inviting names: [String], as role: SharedPerson.Role, createdForSharing: Bool) -> SpaceSharing {
        var s = SpaceSharing(people: [SharedPerson(name: ownerName, role: .owner)], defaultRole: role,
                             createdForSharing: createdForSharing)
        s.invite(names, as: role)
        return s
    }

    /// Adds people not already in the space. Returns the ones added.
    @discardableResult
    mutating func invite(_ names: [String], as role: SharedPerson.Role) -> [SharedPerson] {
        let existing = Set(people.map { $0.name.lowercased() })
        var added: [SharedPerson] = []
        for raw in names {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !existing.contains(name.lowercased()),
                  !added.contains(where: { $0.name.lowercased() == name.lowercased() }) else { continue }
            added.append(SharedPerson(name: name, role: .invited, invitedAs: role))
        }
        people += added
        return added
    }

    /// Split "jensen@example.com, Dr. Kim; alex" into names.
    static func parse(_ text: String) -> [String] {
        text.split(whereSeparator: { ",;\n".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

extension NoteStore {
    func sharing(for note: Note) -> SpaceSharing? { note.space.flatMap { spaceSharing[$0] } }

    /// S1 "Collaborate": share the note's space (making one named after the note if needed) with these people.
    /// Returns the space name and who was newly invited.
    @discardableResult
    func share(_ noteID: Note.ID, with names: [String], as role: SharedPerson.Role) -> (space: String, added: [SharedPerson])? {
        guard let note = note(noteID) else { return nil }
        let space: String
        if let existing = note.space {
            space = existing
        } else {
            var name = note.displayTitle
            if spaces.contains(name) { name += " (shared)" }
            space = name
            update(noteID) { $0.space = name }
        }
        var info = spaceSharing[space] ?? .new(inviting: [], as: role, createdForSharing: note.space == nil)
        info.defaultRole = role
        let added = info.invite(names, as: role)
        setSharing(info, for: space)
        return (space, added)
    }

    func setRole(_ role: SharedPerson.Role?, for personID: SharedPerson.ID, in space: String) {
        guard var info = spaceSharing[space], let i = info.people.firstIndex(where: { $0.id == personID }),
              info.people[i].role != .owner else { return }
        if let role {
            if info.people[i].role == .invited { info.people[i].invitedAs = role } else { info.people[i].role = role }
        } else {
            info.people.remove(at: i)
        }
        setSharing(info, for: space)
    }

    func setDefaultRole(_ role: SharedPerson.Role, in space: String) {
        guard var info = spaceSharing[space] else { return }
        info.defaultRole = role
        setSharing(info, for: space)
    }

    func invite(_ names: [String], to space: String) -> [SharedPerson] {
        guard var info = spaceSharing[space] else { return [] }
        let added = info.invite(names, as: info.defaultRole)
        setSharing(info, for: space)
        return added
    }

    /// S7 "Stop sharing": everyone else loses access; the notes stay. A space made just for sharing goes away.
    func stopSharing(_ space: String) {
        guard let info = spaceSharing[space] else { return }
        setSharing(nil, for: space)
        if info.createdForSharing {
            for note in notes where note.space == space { update(note.id) { $0.space = nil } }
        }
    }
}
