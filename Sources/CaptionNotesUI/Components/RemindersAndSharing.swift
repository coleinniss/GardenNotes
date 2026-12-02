//  RemindersAndSharing.swift
//  Figma: Reminder Row (Default / Scheduled / Due soon / Overdue / Completed / Editing) · Participant Row · Avatar stack

import SwiftUI

// MARK: - Reminder row

public struct ReminderModel: Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public var isDone: Bool
    public var due: Date?
    public var sourceTitle: String
    public var tag: String?
    public var assignee: String?
    public init(id: UUID = UUID(), title: String, isDone: Bool = false, due: Date? = nil, sourceTitle: String, tag: String? = nil, assignee: String? = nil) {
        self.id = id; self.title = title; self.isDone = isDone; self.due = due; self.sourceTitle = sourceTitle; self.tag = tag; self.assignee = assignee
    }

    public enum Status: Sendable { case none, scheduled, dueSoon, overdue, done }
    /// Due soon = within 60 minutes.
    public func status(now: Date = .now) -> Status {
        if isDone { return .done }
        guard let due else { return .none }
        if due < now { return .overdue }
        if due.timeIntervalSince(now) <= 3600 { return .dueSoon }
        return .scheduled
    }
}

public struct ReminderRow: View {
    @Binding var model: ReminderModel
    @State private var isEditing = false
    var now: Date
    var onOpenSource: () -> Void
    var onDelete: () -> Void

    public init(_ model: Binding<ReminderModel>, now: Date = .now, startEditing: Bool = false,
                onOpenSource: @escaping () -> Void = {}, onDelete: @escaping () -> Void = {}) {
        _model = model; self.now = now; _isEditing = State(initialValue: startEditing)
        self.onOpenSource = onOpenSource; self.onDelete = onDelete
    }

    private var status: ReminderModel.Status { model.status(now: now) }

    private var dueChip: (String, String, Color, Color)? {
        guard let due = model.due else { return model.isDone ? ("Done", "checkmark", CNColor.successBg, CNColor.successText) : nil }
        let time = due.formatted(date: .omitted, time: .shortened)
        let day = Calendar.current.isDateInToday(due) ? "Today" : (Calendar.current.isDateInYesterday(due) ? "Yesterday" : due.formatted(.dateTime.weekday(.abbreviated)))
        switch status {
        case .done: return ("Done", "checkmark", CNColor.successBg, CNColor.successText)
        case .overdue: return ("Overdue  \(day) \(time)", "clock.badge.exclamationmark", CNColor.errorBg, CNColor.errorText)
        case .dueSoon:
            let mins = max(1, Int(due.timeIntervalSince(now) / 60))
            return ("\(day) \(time)  in \(mins) min", "calendar", CNColor.warningBg, CNColor.warningText)
        default: return ("\(day) \(time)", "calendar", isEditing ? CNColor.accentSubtle : CNColor.bgSubtle, isEditing ? CNColor.accentText : CNColor.textSecondary)
        }
    }

    private var border: (Color, CGFloat) {
        if isEditing { return (CNColor.borderFocus, 1.5) }
        switch status { case .dueSoon: return (CNColor.warningBorder, 1.5); case .overdue: return (CNColor.errorBorder, 1.5); default: return (CNColor.borderDefault, 1) }
    }

    public var body: some View {
        HStack(alignment: .top, spacing: CNSpace.s3) {
            Button {
                withAnimation(CNMotion.spring) { model.isDone.toggle() }
            } label: {
                ZStack {
                    Circle().strokeBorder(model.isDone ? .clear : (status == .overdue ? CNColor.errorBorder : CNColor.borderStrong), lineWidth: 1.5)
                    if model.isDone { Circle().fill(CNColor.accentDefault); Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(CNColor.textOnAccent) }
                }
                .frame(width: 24, height: 24).frame(width: CNSpace.minTarget, height: CNSpace.minTarget)
            }
            .buttonStyle(.plain)
            .padding(.leading, -10).padding(.top, -10)
            .accessibilityLabel(model.isDone ? "Mark not done" : "Mark done")

            VStack(alignment: .leading, spacing: 6) {
                Text(model.title).cnTextStyle(.body)
                    .foregroundStyle(model.isDone ? CNColor.textTertiary : CNColor.textPrimary)
                    .strikethrough(model.isDone, color: CNColor.textTertiary)
                FlowRow(spacing: 6) {
                    if let c = dueChip { chip(c.0, c.1, c.2, c.3) }
                    chip(model.assignee.map { "Assigned to \($0)" } ?? model.sourceTitle, "doc", CNColor.accentSubtle, CNColor.accentText)
                        .onTapGesture(perform: onOpenSource)
                    if let tag = model.tag { chip(tag, nil, CNColor.bgSubtle, CNColor.textSecondary) }
                }
                if isEditing { editor.transition(.opacity.combined(with: .move(edge: .top))) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .cnCard(border: border.0, lineWidth: border.1)
        .contentShape(Rectangle())
        .onTapGesture { isEditing.toggle() }
        .cnAnimation(CNMotion.emphasized(0.22), value: isEditing)
        .accessibilityElement(children: .contain)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowRow(spacing: 6) {
                ForEach(["Today", "Tomorrow", "Thu", "Next week", "Pick…"], id: \.self) { label in
                    Button(label) { model.due = quickDate(label) ?? model.due }
                        .cnTextStyle(.labelSmall).buttonStyle(.plain)
                        .padding(.horizontal, 12).frame(minHeight: 34)
                        .background(Capsule().fill(CNColor.bgSubtle))
                }
            }
            editorRow("bell", "Alert", "Flash + haptic")
            editorRow("repeat", "Repeat", "Never")
            editorRow("doc", "From", model.sourceTitle)
            HStack(spacing: 8) {
                Button("Done") { isEditing = false }.cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                Button("Delete", role: .destructive, action: onDelete).cnTextStyle(.labelSmall).foregroundStyle(CNColor.errorText)
            }.buttonStyle(.plain)
        }
        .padding(.top, 6)
    }

    private func editorRow(_ symbol: String, _ label: String, _ value: String) -> some View {
        HStack { Image(systemName: symbol).foregroundStyle(CNColor.textSecondary); Text(label).cnTextStyle(.callout); Spacer(); Text(value).cnTextStyle(.callout).foregroundStyle(CNColor.accentText) }
    }

    private func chip(_ text: String, _ symbol: String?, _ bg: Color, _ fg: Color) -> some View {
        HStack(spacing: 4) { if let symbol { Image(systemName: symbol).font(.system(size: 11)) }; Text(text).cnTextStyle(.meta) }
            .foregroundStyle(fg).padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(bg))
    }

    private func quickDate(_ label: String) -> Date? {
        let cal = Calendar.current
        let nine = DateComponents(hour: 9)
        switch label {
        case "Today": return cal.date(bySettingHour: 17, minute: 0, second: 0, of: .now)
        case "Tomorrow": return cal.nextDate(after: .now, matching: nine, matchingPolicy: .nextTime)
        case "Thu": return cal.nextDate(after: .now, matching: DateComponents(hour: 9, weekday: 5), matchingPolicy: .nextTime)
        case "Next week": return cal.nextDate(after: .now, matching: DateComponents(hour: 9, weekday: 2), matchingPolicy: .nextTime)
        default: return nil
        }
    }
}

/// Simple wrapping row for chips (iOS 16+ Layout).
public struct FlowRow: Layout {
    var spacing: CGFloat
    public init(spacing: CGFloat = 6) { self.spacing = spacing }
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let sz = Self.size(of: s, maxWidth: maxW)
            if x > 0 && x + sz.width > maxW { y += rowH + spacing; x = 0; rowH = 0 }
            x += sz.width + spacing; rowH = max(rowH, sz.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxW), height: y + rowH)
    }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = Self.size(of: s, maxWidth: bounds.width)
            if x > bounds.minX && x + sz.width > bounds.maxX { y += rowH + spacing; x = bounds.minX; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
    }
    /// A chip's natural size, or, if it's wider than the row, the row's width (the chip truncates instead of overflowing).
    private static func size(of s: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let natural = s.sizeThatFits(.unspecified)
        guard maxWidth.isFinite, natural.width > maxWidth else { return natural }
        return s.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }
}

// MARK: - Sharing

public struct Participant: Identifiable, Sendable, Hashable {
    public enum Role: String, Sendable { case owner = "Owner", canEdit = "Can edit", viewOnly = "View only", invited = "Invited  not joined yet" }
    public let id: String
    public var name: String
    public var role: Role
    public var isCurrentUser: Bool
    public init(id: String = UUID().uuidString, name: String, role: Role, isCurrentUser: Bool = false) {
        self.id = id; self.name = name; self.role = role; self.isCurrentUser = isCurrentUser
    }
    public var initial: String { String(name.prefix(1)).uppercased() }
    public var ringColor: Color {
        switch role { case .owner: CNColor.accentDefault; case .canEdit: CNColor.successBorder; case .viewOnly: CNColor.warningBorder; case .invited: CNColor.borderStrong }
    }
}

public struct Avatar: View {
    let participant: Participant
    var size: CGFloat = 30
    public init(_ participant: Participant, size: CGFloat = 30) { self.participant = participant; self.size = size }
    public var body: some View {
        Text(participant.initial).cnTextStyle(.meta)
            .frame(width: size, height: size)
            .background(Circle().fill(CNColor.bgSubtle))
            .overlay(Circle().strokeBorder(participant.ringColor, style: StrokeStyle(lineWidth: 2, dash: participant.role == .invited ? [3, 3] : [])))
            .accessibilityLabel("\(participant.name), \(participant.role.rawValue)")
    }
}

public struct AvatarStack: View {
    let people: [Participant]
    public init(_ people: [Participant]) { self.people = people }
    public var body: some View {
        HStack(spacing: -8) { ForEach(people) { Avatar($0, size: 28) } }
            .accessibilityElement(children: .combine)
    }
}

public struct ParticipantRow: View {
    let participant: Participant
    let canManage: Bool
    let onChange: (Participant.Role?) -> Void   // nil = remove
    public init(_ participant: Participant, canManage: Bool, onChange: @escaping (Participant.Role?) -> Void = { _ in }) {
        self.participant = participant; self.canManage = canManage; self.onChange = onChange
    }
    public var body: some View {
        HStack(spacing: CNSpace.s3) {
            Avatar(participant, size: 36)
            VStack(alignment: .leading, spacing: 0) {
                Text(participant.isCurrentUser ? "\(participant.name) (you)" : participant.name).cnTextStyle(.callout)
                Text(participant.role.rawValue).cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
            }
            Spacer()
            if canManage && participant.role != .owner {
                Menu {
                    Button("Can make changes") { onChange(.canEdit) }
                    Button("View only") { onChange(.viewOnly) }
                    Divider()
                    Button("Remove \(participant.name)", role: .destructive) { onChange(nil) }
                } label: {
                    Text(participant.role == .invited ? "Resend" : "Change").cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                        .frame(minHeight: CNSpace.minTarget)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 56)
        .background(CNColor.bgSurface)
    }
}
