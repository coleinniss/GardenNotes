//  DemoMode.swift
//  Settings › Demo: the next launch opens the made-up notes (MockData/garden-mock-library.json) instead of your library.
//  They're kept in memory, so nothing is saved. Reminders and iCloud never see them; widgets show them until the
//  next normal launch. Zotero is off.
//  Your own codebooks and watched names stay hidden too. DEBUG builds only, like the mock library.

import Foundation

enum DemoMode {
    static let key = "demo.on"

    /// Decided once, at launch: turning the setting on or off never swaps the library under you.
    static let isOn: Bool = {
        #if DEBUG
        isOn(setting: UserDefaults.standard.bool(forKey: key), arguments: ProcessInfo.processInfo.arguments,
             environment: ProcessInfo.processInfo.environment)
        #else
        false
        #endif
    }()

    /// Launch arguments that choose a library win, and unit tests are never a demo.
    static func isOn(setting: Bool, arguments: [String], environment: [String: String]) -> Bool {
        let chooses = ["-CNMockData", "-CNSyncTest", "-CNEmptyLibrary", "-CNSampleNotes"]
        return setting && !arguments.contains(where: chooses.contains) && environment["XCTestConfigurationFilePath"] == nil
    }

    /// Files made during a demo. Emptied at each demo launch.
    static var filesDirectory: URL? { NoteStore.url(named: "DemoFiles") }

    #if DEBUG
    @MainActor static func makeStore() -> NoteStore {
        if let filesDirectory { try? FileManager.default.removeItem(at: filesDirectory) }
        let path = Bundle.main.path(forResource: "garden-mock-library", ofType: "json") ?? ""
        // Never the real library, even if the made-up notes can't be read.
        return MockLibrary.store(arguments: ["-CNMockData", path]) ?? NoteStore(fileURL: nil, seed: [])
    }
    #endif
}
