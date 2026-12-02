#if os(iOS)
import Testing
import AVFoundation
@testable import CaptionNotes

@MainActor struct PlaybackTests {
    /// Pressing play changes the audio route. The mic list must not answer by going back to recording, which silences playback.
    @Test func aRouteChangeDuringPlaybackKeepsPlaying() async throws {
        _ = Microphones.shared
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio)
        NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: session)
        try await Task.sleep(for: .milliseconds(300))
        #expect(session.category == .playback)
    }
}
#endif
