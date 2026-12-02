//  ShareViews.swift
//  Figma 16 "To-dos + sharing" (iPad + Mac): S1 share popover, S2 "Shared with" banner, S5 shared meta line,
//  S7 Manage sharing (people, access, invite more, stop sharing with a confirmation).

import SwiftUI
import CaptionNotesUI

// MARK: - Note export (Send copy, and attached to invites)

enum NoteExport {
    /// The note as Markdown: "# Title" then the text. PDFs are listed by name.
    static func markdown(_ note: Note) -> String {
        var parts = ["# \(note.displayTitle)"]
        if !note.attachments.isEmpty {
            parts.append(note.attachments.map { "PDF: \($0.title) (\($0.pageCount) pages)" }.joined(separator: "\n"))
        }
        if !note.body.isEmpty { parts.append(note.body) }
        return parts.joined(separator: "\n\n") + "\n"
    }

    /// Writes "<Title>.md" to a temporary folder so the share sheet sends a real file.
    static func file(_ note: Note) -> URL {
        let safe = note.displayTitle.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: "-")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Share-\(note.id.uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(safe).md")
        try? markdown(note).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func inviteMessage(_ note: Note, space: String) -> String {
        "I shared “\(space)” with you in Garden. Here’s a copy of “\(note.displayTitle)” for now."
    }
}

// MARK: - S1 Share popover

struct SharePopover: View {
    let noteID: Note.ID
    /// After "Share": the space and the people just invited.
    var onShared: (String, [SharedPerson]) -> Void
    var onManage: () -> Void
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router

    private enum Mode: String, CaseIterable { case collaborate = "Collaborate", copy = "Send copy" }
    @State private var mode: Mode = .collaborate
    @State private var people = ""
    @State private var role: SharedPerson.Role = .canEdit
    /// Shown after sharing so the invite can be sent.
    @State private var invited: [SharedPerson] = []
    @FocusState private var fieldFocused: Bool

    var body: some View {
        if let note = store.note(noteID) {
            VStack(alignment: .leading, spacing: CNSpace.s3) {
                header(note)
                Picker("Share as", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                switch mode {
                case .collaborate: collaborate(note)
                case .copy: sendCopy(note)
                }
            }
            .padding(CNSpace.s4)
            .frame(width: 360)
            .background(CNColor.bgSurface)
            .onAppear { role = store.sharing(for: note)?.defaultRole ?? .canEdit }
        }
    }

    private func header(_ note: Note) -> some View {
        HStack(spacing: CNSpace.s3) {
            Image(systemName: note.attachments.isEmpty ? "note.text" : "doc.richtext")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(CNColor.textSecondary)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: CNRadius.sm).fill(CNColor.bgSubtle))
            VStack(alignment: .leading, spacing: 2) {
                Text(note.displayTitle).cnTextStyle(.callout).foregroundStyle(CNColor.textPrimary).lineLimit(1)
                Text(note.space.map { "Shared space  \($0)" } ?? "Garden")
                    .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Collaborate

    @ViewBuilder private func collaborate(_ note: Note) -> some View {
        let sharing = store.sharing(for: note)
        accessBox
        if let sharing, !sharing.others.isEmpty {
            HStack(spacing: CNSpace.s2) {
                AvatarStack(sharing.people.map(\.participant))
                Text("\(sharing.people.count) people").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                Spacer()
                Button("Manage sharing", action: onManage)
                    .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                    .frame(minHeight: CNSpace.minTarget)
            }
        }
        if invited.isEmpty {
            TextField("Names or emails, separated by commas", text: $people)
                .textFieldStyle(.plain)
                .cnTextStyle(.callout)
                .focused($fieldFocused)
                .padding(.horizontal, CNSpace.s3).frame(minHeight: CNSpace.minTarget)
                .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.bgSubtle))
                .overlay(RoundedRectangle(cornerRadius: CNRadius.md)
                    .strokeBorder(fieldFocused ? CNColor.borderFocus : CNColor.borderDefault, lineWidth: fieldFocused ? 2 : 1))
                .onSubmit { share(note) }
                .accessibilityLabel("People to invite")
            CNButton(sharing == nil ? "Share" : "Invite", style: .primary) { share(note) }
                .disabled(SpaceSharing.parse(people).isEmpty)
        } else {
            sendInvite(note)
        }
    }

    /// "Only invited people can make changes" — tap to switch between edit and view.
    private var accessBox: some View {
        Menu {
            Picker("Access", selection: $role) {
                Text("Can make changes").tag(SharedPerson.Role.canEdit)
                Text("View only").tag(SharedPerson.Role.viewOnly)
            }
            .pickerStyle(.inline)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(role == .viewOnly ? "Only invited people can view" : "Only invited people can make changes")
                    .cnTextStyle(.footnote).foregroundStyle(CNColor.accentText)
                Text("\(InputWords.click) to change: Can make changes  View only")
                    .cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(CNSpace.s3)
            .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.bgSubtle))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .onChange(of: role) { _, new in
            if let space = store.note(noteID)?.space, store.spaceSharing[space] != nil { store.setDefaultRole(new, in: space) }
        }
        .accessibilityLabel(role == .viewOnly ? "Access: view only" : "Access: can make changes")
        .accessibilityHint("Changes what invited people can do")
    }

    private func share(_ note: Note) {
        let names = SpaceSharing.parse(people)
        guard !names.isEmpty, let result = store.share(noteID, with: names, as: role) else { return }
        people = ""
        if result.added.isEmpty {
            router.showToast(Toast(.neutral, "Already shared with \(SpaceSharing.names(names.map { SharedPerson(name: $0, role: .invited) }))"))
            return
        }
        invited = result.added
        onShared(result.space, result.added)
    }

    /// After "Share": send the invite through Messages, Mail, AirDrop… with a copy of the note.
    @ViewBuilder private func sendInvite(_ note: Note) -> some View {
        let space = note.space ?? note.displayTitle
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            Label("Invited \(SpaceSharing.names(invited))", systemImage: "checkmark.circle.fill")
                .cnTextStyle(.callout).foregroundStyle(CNColor.successText)
            Text("Send them the invite. They’ll get a copy of this note.")
                .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
            HStack(spacing: CNSpace.s2) {
                ShareLink(item: NoteExport.file(note), subject: Text(space),
                          message: Text(NoteExport.inviteMessage(note, space: space))) {
                    Label("Send invite…", systemImage: "paperplane").cnTextStyle(.labelSmall)
                        .foregroundStyle(CNColor.textOnAccent)
                        .padding(.horizontal, CNSpace.s3).frame(minHeight: CNSpace.minTarget)
                        .background(Capsule().fill(CNColor.accentDefault))
                }
                .buttonStyle(.plain)
                Button {
                    Pasteboard.copy(NoteExport.inviteMessage(note, space: space) + "\n\n" + NoteExport.markdown(note))
                    router.showToast(Toast(.success, "Invite copied"))
                } label: {
                    Label("Copy invite", systemImage: "doc.on.doc").cnTextStyle(.labelSmall)
                        .foregroundStyle(CNColor.textPrimary)
                        .padding(.horizontal, CNSpace.s3).frame(minHeight: CNSpace.minTarget)
                        .background(Capsule().fill(CNColor.bgSubtle))
                }
                .buttonStyle(.plain)
            }
            Button("Invite someone else") { invited = [] }
                .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                .frame(minHeight: CNSpace.minTarget)
        }
    }

    // MARK: Send copy

    @ViewBuilder private func sendCopy(_ note: Note) -> some View {
        Text("Sends a copy. Changes you make later won’t reach them.")
            .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
        ShareLink(item: NoteExport.file(note), subject: Text(note.displayTitle)) {
            row("Send note as text", symbol: "doc.plaintext")
        }
        .buttonStyle(.plain)
        let pdfs = note.attachments.compactMap(\.fileURL).filter { FileManager.default.fileExists(atPath: $0.path) }
        if !pdfs.isEmpty {
            ShareLink(items: pdfs) {
                row(pdfs.count == 1 ? "Send the PDF" : "Send \(pdfs.count) PDFs", symbol: "doc.richtext")
            }
            .buttonStyle(.plain)
        }
        Button {
            Pasteboard.copy(NoteExport.markdown(note))
            router.showToast(Toast(.success, "Note copied"))
        } label: { row("Copy text", symbol: "doc.on.doc") }
        .buttonStyle(.plain)
    }

    private func row(_ title: String, symbol: String) -> some View {
        HStack(spacing: CNSpace.s3) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(CNColor.accentDefault)
                .frame(width: 24)
            Text(title).cnTextStyle(.callout).foregroundStyle(CNColor.textPrimary)
            Spacer()
        }
        .padding(.horizontal, CNSpace.s3).frame(minHeight: CNSpace.minTarget)
        .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.bgSubtle))
        .contentShape(Rectangle())
    }
}

// MARK: - S2 "Shared with" banner

struct SharedBanner: View {
    let people: [SharedPerson]
    var onManage: () -> Void
    var onClose: () -> Void

    var body: some View {
        let names = SpaceSharing.names(people)
        let canEdit = people.allSatisfy { $0.invitedAs == .canEdit }
        HStack(alignment: .top, spacing: CNSpace.s3) {
            Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(CNColor.successText)
                .padding(.top, 3)
            VStack(alignment: .leading, spacing: 4) {
                Text("Shared with \(names)").cnTextStyle(.bodyEmphasis).foregroundStyle(CNColor.successText)
                Text("\(names) \(people.count == 1 ? "is" : "are") invited and \(canEdit ? "can make changes" : "can view") once they join.")
                    .cnTextStyle(.footnote).foregroundStyle(CNColor.textPrimary)
                Button("Manage sharing", action: onManage)
                    .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
            }
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(CNColor.textSecondary)
                    .frame(width: CNSpace.minTarget, height: CNSpace.minTarget)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, CNSpace.s4).padding(.vertical, CNSpace.s3)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.successBg))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.successBorder, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }
}

/// S5 meta line under the date: "Shared space · 2 people · #class/bio".
struct SharedMeta: View {
    let space: String
    let sharing: SpaceSharing
    var onManage: () -> Void

    var body: some View {
        Button(action: onManage) {
            Label("\(space)  \(sharing.people.count) people", systemImage: "person.2")
                .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                .frame(minHeight: 22)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Shared space \(space), \(sharing.people.count) people")
        .accessibilityHint("Opens sharing settings")
    }
}

// MARK: - S7 Manage sharing

struct ManageSharingView: View {
    let space: String
    /// A note in the space, sent along with new invites.
    let noteID: Note.ID?
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var inviteText = ""
    @State private var lastInvited: [SharedPerson] = []
    @State private var confirmingStop = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CNSpace.s3) {
                HStack {
                    BackLink(title: space) { dismiss() }
                    Spacer()
                }
                Text("Sharing").cnTextStyle(.h1).foregroundStyle(CNColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let sharing = store.spaceSharing[space] {
                    content(sharing)
                } else {
                    Text("“\(space)” isn’t shared. Your notes in it are only on your devices.")
                        .cnTextStyle(.callout).foregroundStyle(CNColor.textSecondary)
                }
            }
            .padding(CNSpace.s6)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(CNColor.bgCanvas)
        .frame(minWidth: 480, minHeight: 520)
        .cnAnimation(CNMotion.standard(), value: confirmingStop)
    }

    @ViewBuilder private func content(_ sharing: SpaceSharing) -> some View {
        Text("PEOPLE  \(sharing.people.count)").cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
        VStack(spacing: 0) {
            ForEach(sharing.people) { person in
                ParticipantRow(person.participant, canManage: true) { role in
                    if role == nil {
                        store.setRole(nil, for: person.id, in: space)
                        router.showToast(Toast(.neutral, "\(person.name) removed"))
                    } else if person.role == .invited, let role, roleFor(role) == person.invitedAs {
                        resend(person)
                    } else if let role {
                        store.setRole(roleFor(role), for: person.id, in: space)
                    }
                }
                if person.id != sharing.people.last?.id { Rectangle().fill(CNColor.borderDefault).frame(height: 1) }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: CNRadius.lg))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderDefault, lineWidth: 1))

        invite(sharing)

        if confirmingStop {
            stopConfirmation(sharing)
                .transition(.opacity.combined(with: .move(edge: .top)))
        } else {
            Button("Stop sharing…", role: .destructive) { confirmingStop = true }
                .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.errorText)
                .frame(minHeight: CNSpace.minTarget)
        }
    }

    private func roleFor(_ role: Participant.Role) -> SharedPerson.Role {
        switch role { case .viewOnly: .viewOnly; default: .canEdit }
    }

    private func resend(_ person: SharedPerson) {
        router.showToast(Toast(.neutral, "Use Send invite… to send it to \(person.name) again"))
        lastInvited = [person]
    }

    @ViewBuilder private func invite(_ sharing: SpaceSharing) -> some View {
        HStack(spacing: CNSpace.s2) {
            Image(systemName: "link").foregroundStyle(CNColor.accentText)
            TextField("Invite more people", text: $inviteText)
                .textFieldStyle(.plain).cnTextStyle(.callout)
                .onSubmit(addPeople)
            if !SpaceSharing.parse(inviteText).isEmpty {
                Button("Invite", action: addPeople)
                    .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderDefault, lineWidth: 1))

        if !lastInvited.isEmpty, let note = noteID.flatMap(store.note) ?? store.notes.first(where: { $0.space == space }) {
            HStack(spacing: CNSpace.s3) {
                Text("Send the invite to \(SpaceSharing.names(lastInvited))")
                    .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                Spacer()
                ShareLink(item: NoteExport.file(note), subject: Text(space),
                          message: Text(NoteExport.inviteMessage(note, space: space))) {
                    Label("Send invite…", systemImage: "paperplane").cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func addPeople() {
        let added = store.invite(SpaceSharing.parse(inviteText), to: space)
        inviteText = ""
        if !added.isEmpty { lastInvited = added }
    }

    private func stopConfirmation(_ sharing: SpaceSharing) -> some View {
        let names = SpaceSharing.names(sharing.others)
        return VStack(alignment: .leading, spacing: CNSpace.s3) {
            Text("Stop sharing “\(space)”? \(names.isEmpty ? "No one else" : names) \(sharing.others.count == 1 ? "loses" : "lose") access. Your notes stay with you.")
                .cnTextStyle(.callout).foregroundStyle(CNColor.errorText)
            HStack(spacing: CNSpace.s3) {
                CNButton("Keep sharing", style: .secondary) { confirmingStop = false }
                CNButton("Stop sharing", style: .destructive) {
                    store.stopSharing(space)
                    router.showToast(Toast(.neutral, "Stopped sharing “\(space)”"))
                    dismiss()
                }
            }
        }
        .padding(CNSpace.s4)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.errorBg))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.errorBorder, lineWidth: 1))
    }
}
