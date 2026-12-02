//  Feedback.swift
//  Figma: Banner · Toast · Sync Status · Live Badge · Progress Dots · Permission Card

import SwiftUI

// MARK: - Banner (inline, never modal)

public struct Banner: View {
    let type: CNFeedback
    let title: String
    let message: String
    let actionTitle: String?
    let action: (() -> Void)?

    public init(_ type: CNFeedback, title: String, message: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.type = type; self.title = title; self.message = message; self.actionTitle = actionTitle; self.action = action
    }

    public var body: some View {
        HStack(alignment: .top, spacing: CNSpace.s3) {
            Image(systemName: type.symbol).font(.system(size: 20, weight: .medium)).foregroundStyle(type.foreground)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).cnTextStyle(.bodyEmphasis).foregroundStyle(type.foreground)
                Text(message).cnTextStyle(.callout).foregroundStyle(CNColor.textPrimary)
                if let actionTitle, let action {
                    Button(actionTitle, action: action).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                        .buttonStyle(.plain).frame(minHeight: 32)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(CNSpace.s4)
        .cnCard(radius: CNRadius.lg, border: type.border, fill: type.background)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(type.rawValue.capitalized): \(title). \(message)")
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

// MARK: - Toast

public struct Toast: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable { case neutral, success, error, undo }
    public let id = UUID()
    public var kind: Kind
    public var message: String
    public var actionTitle: String?
    public init(_ kind: Kind, _ message: String, actionTitle: String? = nil) {
        self.kind = kind; self.message = message; self.actionTitle = actionTitle
    }
    public static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    var hold: Double { (kind == .undo || actionTitle != nil) ? CNMotion.undoHold : CNMotion.toastHold }
    var symbol: String? {
        switch kind { case .neutral: nil; case .success: "checkmark"; case .error: "xmark.circle"; case .undo: "arrow.uturn.backward" }
    }
}

public struct ToastView: View {
    let toast: Toast
    let onAction: (() -> Void)?
    public init(_ toast: Toast, onAction: (() -> Void)? = nil) { self.toast = toast; self.onAction = onAction }
    public var body: some View {
        HStack(spacing: 10) {
            if let s = toast.symbol { Image(systemName: s).accessibilityHidden(true) }
            Text(toast.message).cnTextStyle(.callout)
            Spacer(minLength: CNSpace.s2)
            if let a = toast.actionTitle {
                Button(a) { onAction?() }.cnTextStyle(.labelSmall).buttonStyle(.plain).frame(minHeight: CNSpace.minTarget)
            }
        }
        .foregroundStyle(CNColor.textInverse)
        .padding(.horizontal, 18).padding(.vertical, 6)
        .frame(minHeight: 52)
        .background(RoundedRectangle(cornerRadius: CNRadius.xl, style: .continuous).fill(CNColor.bgInverse))
        .frame(maxWidth: 480)
        .accessibilityElement(children: .combine)
    }
}

/// Attach to a container: `.toastHost($toast) { undo() }`. One toast at a time; swipe down dismisses.
public extension View {
    func toastHost(_ toast: Binding<Toast?>, onAction: (() -> Void)? = nil) -> some View {
        modifier(ToastHost(toast: toast, onAction: onAction))
    }
}

private struct ToastHost: ViewModifier {
    @Binding var toast: Toast?
    let onAction: (() -> Void)?
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let t = toast {
                ToastView(t) { onAction?(); toast = nil }
                    .padding(.horizontal, CNSpace.s4).padding(.bottom, CNSpace.s4)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .gesture(DragGesture().onEnded { if $0.translation.height > 20 { toast = nil } })
                    .task(id: t.id) {
                        try? await Task.sleep(for: .seconds(t.hold))
                        if toast?.id == t.id { toast = nil }
                    }
            }
        }
        .cnAnimation(CNMotion.standard(), value: toast)
    }
}

// MARK: - Sync status

public struct SyncStatusView: View {
    public enum Status: String, CaseIterable, Sendable { case upToDate, syncing, offline, error }
    let status: Status
    let errorText: String
    public init(_ status: Status, errorText: String = "Can’t sync  Fix") { self.status = status; self.errorText = errorText }

    public var body: some View {
        let (bg, fg, symbol, text): (Color, Color, String, String) = switch status {
        case .upToDate: (CNColor.successBg, CNColor.successText, "checkmark", "Up to date")
        case .syncing: (CNColor.bgSubtle, CNColor.textSecondary, "arrow.triangle.2.circlepath", "Syncing…")
        case .offline: (CNColor.warningBg, CNColor.warningText, "wifi.slash", "Offline  saved on this device")
        case .error: (CNColor.errorBg, CNColor.errorText, "xmark.circle", errorText)
        }
        Label(text, systemImage: symbol).cnTextStyle(.meta).foregroundStyle(fg)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(bg))
            .cnAnimation(.easeOut(duration: CNMotion.fast), value: status)
    }
}

// MARK: - Live badge (pulsing dot, static under Reduce Motion)

public struct LiveBadge: View {
    public enum State: Sendable, Equatable { case live(elapsed: TimeInterval), paused, reconnecting, micOff }
    let state: State
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SwiftUI.State private var pulse = false
    public init(_ state: State) { self.state = state }

    private var label: String {
        switch state {
        case .live(let t): "LIVE " + Duration.seconds(t).formatted(.time(pattern: .minuteSecond))
        case .paused: "Paused"; case .reconnecting: "Reconnecting…"; case .micOff: "Mic off"
        }
    }
    private var colors: (Color, Color) {
        switch state {
        case .live, .micOff: (CNColor.errorBg, CNColor.errorText)
        case .paused: (CNColor.bgSunken, CNColor.textSecondary)
        case .reconnecting: (CNColor.warningBg, CNColor.warningText)
        }
    }

    public var body: some View {
        HStack(spacing: 6) {
            switch state {
            case .live:
                Circle().fill(CNColor.errorSolid).frame(width: 8, height: 8)
                    .opacity(pulse ? 0.35 : 1)
                    .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { pulse = true } } }
            case .paused: Image(systemName: "pause.fill").font(.system(size: 10))
            case .reconnecting: ProgressView().controlSize(.mini)
            case .micOff: Image(systemName: "mic.slash").font(.system(size: 11))
            }
            Text(label).cnTextStyle(.meta).monospacedDigit()
        }
        .foregroundStyle(colors.1)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Capsule().fill(colors.0))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Progress dots

public struct ProgressDots: View {
    let count: Int
    let current: Int   // 0-based
    public init(count: Int, current: Int) { self.count = count; self.current = current }
    public var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(i == current ? CNColor.accentDefault : CNColor.borderStrong)
                    .frame(width: i == current ? 24 : 8, height: 8)
            }
        }
        .cnAnimation(CNMotion.emphasized(0.24), value: current)
        .accessibilityElement().accessibilityLabel("Step \(current + 1) of \(count)")
    }
}

// MARK: - Permission card

public struct PermissionCard: View {
    public enum Kind: Sendable { case microphone, speech, camera, notifications, reminders }
    public enum State: Sendable { case notAsked, granted, denied }
    let kind: Kind
    let state: State
    let onAllow: () -> Void
    let onOpenSettings: () -> Void

    public init(_ kind: Kind, state: State, onAllow: @escaping () -> Void, onOpenSettings: @escaping () -> Void) {
        self.kind = kind; self.state = state; self.onAllow = onAllow; self.onOpenSettings = onOpenSettings
    }

    private var info: (String, String, String) {
        switch kind {
        case .microphone: ("mic", "Microphone", "Turns speech into live captions. Audio is processed on this device and never saved unless you choose to.")
        case .speech: ("text.bubble", "Speech recognition", "Needed for on-device captions. Works offline once the language pack downloads.")
        case .camera: ("camera", "Camera", "Scan slides, whiteboards and book pages into notes. The text becomes searchable.")
        case .notifications: ("bell", "Notifications", "Visual reminder alerts and name mentions when the app is closed.")
        case .reminders: ("checklist", "Reminders", "Sync to-dos with Apple Reminders.")
        }
    }

    public var body: some View {
        let (symbol, title, detail) = info
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 20)).frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 10).fill(CNColor.bgSubtle)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).cnTextStyle(.bodyEmphasis)
                Text(detail).cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                switch state {
                case .notAsked:
                    Button("Allow", action: onAllow).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText).buttonStyle(.plain).frame(minHeight: 32)
                case .granted:
                    Label("Allowed", systemImage: "checkmark").cnTextStyle(.labelSmall).foregroundStyle(CNColor.successText)
                case .denied:
                    Button(action: onOpenSettings) { Label("Off  Open Settings", systemImage: "xmark.circle") }
                        .cnTextStyle(.labelSmall).foregroundStyle(CNColor.errorText).buttonStyle(.plain).frame(minHeight: 32)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(CNSpace.s4)
        .cnCard(border: state == .denied ? CNColor.errorBorder : (state == .granted ? CNColor.successBorder : CNColor.borderDefault),
                lineWidth: state == .notAsked ? 1 : 1.5)
        .accessibilityElement(children: .contain)
    }
}
