//  CaptionNotesApp.swift
//  iPadOS + macOS app. Screens follow Figma pages 12–16 (iPad + Mac).

import SwiftUI
import CaptionNotesUI

@main
struct CaptionNotesApp: App {
    @State private var store = NoteStore.forLaunch()
    #if DEBUG
    init() {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-CNMicCheck"), i + 1 < args.count { CaptionEngine.writeDiagnostics(to: args[i + 1]) }
        if let i = args.firstIndex(of: "-CNMicProbe"), i + 1 < args.count {
            let path = args[i + 1]
            Task { await CaptionEngine.probeMicrophones(to: path) }
        }
    }
    #endif
    @State private var router = Router()
    @State private var shortcuts = ShortcutStore()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("typography") private var typography = Typography()

    var body: some Scene {
        WindowGroup("Garden") {
            RootView()
                .typography(typography)
                .environment(store)
                .environment(router)
                .environment(shortcuts)
                .onChange(of: scenePhase) { _, phase in
                    if phase != .active { store.saveNow() }
                    // To-dos checked in a widget while the app was in the background.
                    if phase == .active { store.widgets?.applyWidgetActions() }
                    if phase == .active { store.cloud?.syncNow() }
                    if phase == .active { store.reminders?.schedule(after: .milliseconds(300)) }
                    #if os(macOS)
                    // New Zotero annotations come in whenever you come back to the app (silently; skipped if Zotero is closed).
                    if phase == .active, !ZoteroSync.importedKeys(in: store).isEmpty { router.syncZotero(store: store, quiet: true) }
                    #endif
                }
                .onAppear { store.widgets?.start(); store.cloud?.start() }
                // Settings › Storage rules, once sync has had a moment to send new files.
                .task {
                    try? await Task.sleep(for: .seconds(60))
                    await StorageCare.tidy(store)
                }
                .onOpenURL { router.handle(url: $0, store: store) }
                #if os(macOS)
                // Quitting doesn't always change the scene phase first.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in store.saveNow() }
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"]) // widget links reuse this window
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1440, height: 900)
        .windowResizability(.contentMinSize) // the window stops at RootView's 600pt minimum
        #endif
        .commands { AppCommands(store: store, router: router, shortcuts: shortcuts) }

        #if os(macOS)
        Settings {
            SettingsView()
                .typography(typography)
                .environment(shortcuts)
                .environment(store)
        }
        #endif
    }
}
