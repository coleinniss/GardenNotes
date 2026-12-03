import Testing
import Foundation
@testable import CaptionNotes

@MainActor struct DemoModeTests {
    @Test func demoNeverTouchesTheRealLibrary() {
        let store = DemoMode.makeStore()
        #expect(store.fileURL == nil)
        #expect(store.notes.count == 14)
        #expect(store.cloud == nil && store.widgets == nil && store.reminders == nil)
    }

    @Test func onlyTheSettingTurnsItOn() {
        #expect(DemoMode.isOn(setting: true, arguments: ["Garden"], environment: [:]))
        #expect(!DemoMode.isOn(setting: false, arguments: ["Garden"], environment: [:]))
        #expect(!DemoMode.isOn(setting: true, arguments: ["Garden", "-CNSyncTest", "x"], environment: [:]))
        #expect(!DemoMode.isOn(setting: true, arguments: [], environment: ["XCTestConfigurationFilePath": "x"]))
        #expect(!DemoMode.isOn)
    }
}
