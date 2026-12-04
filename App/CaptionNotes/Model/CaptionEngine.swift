//  CaptionEngine.swift
//  Live captions (Figma 15 C2). Words show as they're heard (the grey "partial" line), then the line is finished and kept.
//  Two recognizers:
//  - Nemotron (open model, on device, see SpeechModels): one continuous stream for the whole session, so it keeps
//    the context it needs for commas and periods. A line ends where the model ends a sentence, not at a breath.
//    After a line is finished, a slower second pass (Parakeet) re-hears it and only its punctuation is updated.
//  - Apple's speech recognizer (the fallback): a line ends after a pause, and the recognition task is restarted
//    after each line, which also keeps it under the system's ~1 minute limit.

import Foundation
import Speech
import AVFoundation
import Observation
import Accelerate
import FluidAudio
#if os(macOS)
import AppKit
#endif

/// One finished caption line. `start` is seconds since the session began.
struct CaptionLine: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var start: TimeInterval
    var text: String

    /// "14:02" (minutes:seconds into the session).
    var stamp: String { CaptionLine.stamp(start) }

    static func stamp(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// A live session's audio file (in the Attachments folder, like PDFs).
struct SessionRecording: Codable, Hashable, Sendable {
    var fileName: String
    var duration: TimeInterval
    var fileURL: URL? { AttachmentStore.directory?.appendingPathComponent(fileName) }

    /// Speech only: mono AAC at 32 kbps, about 14 MB an hour (half of stereo at 64 kbps, and it sounds the same for a voice).
    static func fileSettings(sampleRate: Double) -> [String: Any] {
        [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32_000]
    }

    static func newFileURL() -> (name: String, url: URL)? {
        guard let dir = AttachmentStore.directory else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = "Session-\(UUID().uuidString).m4a"
        return (name, dir.appendingPathComponent(name))
    }
}

/// The current recognition request, the recording file and the input meter, shared with the audio thread.
private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var stream: NemotronStream?
    private var file: AVAudioFile?
    /// Converts a different mic's audio into the recording's format (after switching mics mid-session).
    private var converter: AVAudioConverter?
    private var _framesWritten: AVAudioFramePosition = 0
    private var _sampleRate: Double = 0
    private var _level: Float = 0
    private var _lastSound: CFAbsoluteTime = 0
    private var _buffers = 0

    var hasFile: Bool { lock.lock(); defer { lock.unlock() }; return file != nil }
    /// 0…1, rises fast and falls slowly, like a level meter.
    var level: Float { lock.lock(); defer { lock.unlock() }; return _level }
    /// When the mic last picked up something louder than room hush.
    var lastSound: CFAbsoluteTime { lock.lock(); defer { lock.unlock() }; return _lastSound }
    /// Audio buffers received since the input (re)started; 0 means the mic sends nothing.
    var buffers: Int { lock.lock(); defer { lock.unlock() }; return _buffers }

    func set(_ r: SFSpeechAudioBufferRecognitionRequest?) { lock.lock(); request = r; lock.unlock() }
    func setStream(_ s: NemotronStream?) { lock.lock(); stream = s; lock.unlock() }
    func setFile(_ f: AVAudioFile?) {
        lock.lock(); file = f; converter = nil
        if let f { _sampleRate = f.processingFormat.sampleRate; _framesWritten = 0 }
        lock.unlock()
    }
    func resetMeter() {
        lock.lock(); _level = 0; _buffers = 0; _lastSound = CFAbsoluteTimeGetCurrent(); lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let db = 20 * log10(max(Self.rms(buffer), 1e-7))
        lock.lock(); defer { lock.unlock() }
        _buffers += 1
        _level = max(Float(max(0, min(1, (db + 60) / 50))), _level * 0.8)
        if db > -45 { _lastSound = CFAbsoluteTimeGetCurrent() } // above room hush; speech near a mic is about −35…−20 dB
        request?.append(buffer)
        stream?.append(buffer)
        write(buffer)
    }

    var recordedSeconds: TimeInterval { lock.lock(); defer { lock.unlock() }; return _sampleRate > 0 ? Double(_framesWritten) / _sampleRate : 0 }

    private func write(_ buffer: AVAudioPCMBuffer) {
        guard let file else { return }
        let target = file.processingFormat
        if buffer.format == target {
            if (try? file.write(from: buffer)) != nil { _framesWritten += AVAudioFramePosition(buffer.frameLength) }
            return
        }
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
            converter?.downmix = true // a stereo mic into the mono recording: both sides, not just the left
        }
        guard let converter,
              let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity:
                AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate) + 64) else { return }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        if error == nil, out.frameLength > 0, (try? file.write(from: out)) != nil {
            _framesWritten += AVAudioFramePosition(out.frameLength)
        }
    }

    /// The loudest channel's RMS (some USB mics only use one of their two channels).
    private static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return 0 }
        var loudest: Float = 0
        for c in 0..<Int(buffer.format.channelCount) {
            var value: Float = 0
            vDSP_rmsqv(data[c], buffer.stride, &value, vDSP_Length(buffer.frameLength))
            loudest = max(loudest, value)
        }
        return loudest
    }
}

struct MicError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor @Observable
final class CaptionEngine {
    enum State: Equatable {
        case idle, starting, live, paused
        case failed(String)
    }

    private(set) var state: State = .idle
    /// The words heard so far in the line being spoken.
    private(set) var partial = ""
    private(set) var partialStart: TimeInterval = 0
    /// The id the line being heard will have once it's finished (quick marks attach to it right away).
    private(set) var partialID = UUID()
    /// Called with each finished line.
    var onLine: (CaptionLine) -> Void = { _ in }
    /// Called when the second pass fixes a finished line's commas and periods (same line id; its words don't change).
    var onPunctuationFix: (UUID, PunctuationFix) -> Void = { _, _ in }

    enum Recognizer: Equatable { case apple, nemotron }
    /// Which recognizer is making the captions right now.
    private(set) var recognizerInUse: Recognizer = .apple

    /// The mic being listened to right now.
    private(set) var micName: String?
    /// Listening, but the mic hasn't sent any audio (unplugged, muted at the device, or in use elsewhere).
    private(set) var noAudio = false
    /// Listening, but nothing louder than a whisper for a while (wrong mic, or it's far from the speaker).
    private(set) var noSound = false
    /// 0…1 input level, for meters (read it from a TimelineView; it isn't observed).
    var level: Float { state == .live ? box.level : 0 }

    private let recognizer: SFSpeechRecognizer? = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var audio = AVAudioEngine()
    private var audioRunning = false
    private var audioStartedAt = Date()
    private let box = RequestBox()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    /// Ignores results from tasks that were already replaced.
    private var generation = 0
    private var lastHeard = Date()
    private var ticker: Timer?
    private var startedAt: Date?
    private var accumulated: TimeInterval = 0
    private var observers: [NSObjectProtocol] = []
    /// Recognition tasks that failed right away, in a row; after a few, captions stop and say why.
    private var quickFailures = 0
    private var taskStartedAt = Date()
    private var heardInTask = false
    /// On-device recognition kept failing, so Apple's servers are used instead.
    private var useServer = false

    // Nemotron
    private var streamModel: StreamingNemotronAsrManager?
    private var stream: NemotronStream?
    /// Runs until the stream's last text has been shown; the next stream waits for it.
    private var streamListener: Task<Void, Never>?
    /// Everything the stream has heard since it last (re)started, and how many Characters of it are finished lines.
    private var streamText = ""
    private var streamUsed = 0
    /// Where (16 kHz samples into the stream) the line being heard starts, for the second pass.
    private var lineAudioStart = 0
    private var streamStartedAt = 0
    private var flushPending = false

    /// Paused by a phone call, Siri or another app taking the mic (iPad).
    private var interrupted = false

    /// Seconds of listening (pauses don't count).
    var elapsed: TimeInterval { accumulated + (startedAt.map { Date().timeIntervalSince($0) } ?? 0) }

    /// Quiet this long ends a line.
    static let pause: TimeInterval = 1.4
    /// A line that runs this long is cut so captions keep moving.
    static let maxLine: TimeInterval = 40
    /// Nemotron: quiet this long starts the stream again (FluidAudio: punctuation thins out over very long streams).
    static let restartAfterQuiet: TimeInterval = 3
    /// Nemotron: after this much talk without a long silence, the stream restarts at the next sentence break.
    static let longestStream: TimeInterval = 240

    var isOnDevice: Bool {
        recognizerInUse == .nemotron || ((recognizer?.supportsOnDeviceRecognition ?? false) && !useServer)
    }

    /// Where to save the session's audio (set before `start()`); nil records nothing.
    var recordingURL: URL?
    /// Seconds of audio saved so far (pauses aren't recorded, so this matches caption times).
    var recordedSeconds: TimeInterval { box.recordedSeconds }

    // MARK: Start / pause / stop

    /// Set while the system's permission prompt is up and unanswered for a few seconds ("Microphone", "Speech Recognition").
    private(set) var waitingFor: String?
    /// The last failure was a permission that's off (the view offers Privacy settings).
    private(set) var permissionOff = false

    func start() async {
        guard state == .idle || state.isFailed else { return }
        state = .starting
        permissionOff = false
        quickFailures = 0
        // The microphone first (it's what people expect to be asked about).
        guard await waiting(for: "Microphone", Self.micAllowed) else {
            permissionOff = true
            return fail("The microphone is off for Garden. Turn it on in \(Self.privacyPlace) › Microphone, then try again.")
        }
        // The open model when it's downloaded (it doesn't need Speech Recognition permission); otherwise Apple's.
        streamModel = await SpeechModels.shared.streamForSession()
        guard state == .starting else { return releaseStreamModel() } // stopped meanwhile
        recognizerInUse = streamModel == nil ? .apple : .nemotron
        if recognizerInUse == .apple {
            guard let recognizer else { return fail("Captions aren’t available for this language.") }
            guard await waiting(for: "Speech Recognition", Self.speechAllowed) else {
                permissionOff = true
                return fail("Speech recognition is off for Garden. Turn it on in \(Self.privacyPlace) › Speech Recognition, then try again.")
            }
            guard state == .starting else { return } // stopped while the prompt was up
            guard recognizer.isAvailable else { return fail("Captions aren’t available right now. Check your connection and try again.") }
        }
        do {
            try startAudio()
        } catch {
            return fail("Couldn’t use the microphone: \(error.localizedDescription)")
        }
        // Switching mics (Settings, the Voice panel, or plugging one in) moves listening to it right away.
        observers.append(NotificationCenter.default.addObserver(forName: .microphoneChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartInput() }
        })
        startedAt = .now
        state = .live
        beginListening()
        startTicker()
    }

    func pause() {
        guard state == .live else { return }
        endListening()
        audio.pause()
        accumulated = elapsed
        startedAt = nil
        state = .paused
    }

    func resume() {
        guard state == .paused else { return }
        #if DEBUG
        if isDemo { startedAt = .now; state = .live; return } // scripted captions: no audio engine to restart
        #endif
        interrupted = false
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(true, options: .notifyOthersOnDeactivation)
        #endif
        do { try audio.start() } catch { return fail("Couldn’t use the microphone: \(error.localizedDescription)") }
        box.resetMeter()
        audioStartedAt = .now
        startedAt = .now
        state = .live
        beginListening()
    }

    func stop() {
        endListening()
        releaseStreamModel()
        ticker?.invalidate()
        ticker = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        stopAudio()
        box.setFile(nil) // closes the file
        // "Try again" after a failure must not record over what's already saved.
        if box.recordedSeconds > 0.5 { recordingURL = nil }
        accumulated = elapsed
        startedAt = nil
        noAudio = false
        noSound = false
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        if !state.isFailed { state = .idle }
    }

    private func fail(_ message: String) {
        stop()
        state = .failed(message)
    }

    // MARK: Audio + recognition

    private func startAudio() throws {
        let mics = Microphones.shared
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        // Not .measurement: it turns off the iPad's mic gain, so speech across a room records too quietly to hear.
        try session.setCategory(.record, mode: .default, options: Microphones.bluetoothOption.union(.duckOthers))
        mics.applyPreferredInput()
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        #endif
        // A fresh engine each time, so a new mic's format is picked up cleanly.
        let engine = AVAudioEngine()
        #if os(macOS)
        if let device = mics.activeDeviceID, !HAL.setInput(device, on: engine) {
            throw MicError(message: "Garden couldn’t switch to \(mics.active?.name ?? "that microphone"). Choose another one in the Voice panel.")
        }
        #endif
        let input = engine.inputNode
        let format = Self.tapFormat(for: input)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw MicError(message: "No microphone is connected, or it isn’t sending audio.")
        }
        if !box.hasFile, let url = recordingURL {
            let settings = SessionRecording.fileSettings(sampleRate: format.sampleRate)
            // If the file can't be made, captions still run; the session just has no recording.
            box.setFile(try? AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false))
        }
        Self.installTap(on: input, format: format, box: box)
        engine.prepare()
        do { try engine.start() } catch { input.removeTap(onBus: 0); throw error }
        audio = engine
        audioRunning = true
        audioStartedAt = .now
        box.resetMeter()
        #if os(iOS)
        micName = session.currentRoute.inputs.first?.portName ?? mics.active?.name
        #else
        micName = mics.active?.name
        #endif
        #if os(iOS)
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated { self?.handleInterruption(type, shouldResume: options.contains(.shouldResume)) }
        })
        #endif
        // The device changed under the engine (unplugged, sample rate changed): start it again.
        observers.append(NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartInput() }
        })
    }

    #if os(iOS)
    /// The session pauses while something else has the mic, then carries on (or waits for Resume).
    private func handleInterruption(_ type: AVAudioSession.InterruptionType?, shouldResume: Bool) {
        switch type {
        case .began where state == .live:
            pause()
            interrupted = true
        case .ended where interrupted:
            interrupted = false
            if shouldResume { resume() }
        default: break
        }
    }
    #endif

    private func stopAudio() {
        guard audioRunning else { return }
        audioRunning = false
        if audio.isRunning { audio.stop() }
        audio.inputNode.removeTap(onBus: 0)
    }

    /// Moves listening to the mic Garden should use now, keeping the session, its captions and its recording.
    private func restartInput() {
        guard state == .live || state == .paused else { return }
        let wasLive = state == .live
        if wasLive { endListening() }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        stopAudio()
        do {
            try startAudio()
        } catch {
            return fail("Couldn’t use the microphone: \(error.localizedDescription)")
        }
        observers.append(NotificationCenter.default.addObserver(forName: .microphoneChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartInput() }
        })
        noAudio = false
        noSound = false
        if wasLive { beginListening() } else { audio.pause() }
    }

    /// The format to tap the input with. After switching devices the node's output format can still be the
    /// old device's, which delivers no audio, so use the device's own rate and channels.
    nonisolated static func tapFormat(for input: AVAudioInputNode) -> AVAudioFormat {
        let hardware = input.inputFormat(forBus: 0)
        let current = input.outputFormat(forBus: 0)
        guard hardware.sampleRate > 0, hardware.channelCount > 0,
              hardware.sampleRate != current.sampleRate || hardware.channelCount != current.channelCount,
              let fixed = AVAudioFormat(standardFormatWithSampleRate: hardware.sampleRate, channels: hardware.channelCount)
        else { return current }
        return fixed
    }

    /// Nonisolated so the tap block runs on the audio thread without main-actor checks.
    private nonisolated static func installTap(on input: AVAudioInputNode, format: AVAudioFormat, box: RequestBox) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in box.append(buffer) }
    }

    private func beginTask() {
        guard let recognizer else { return }
        generation += 1
        let gen = generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition, !useServer { request.requiresOnDeviceRecognition = true }
        self.request = request
        box.set(request)
        taskStartedAt = .now
        heardInTask = false
        task = Self.recognize(recognizer, request) { [weak self] text, isFinal, error in
            Task { @MainActor in self?.handle(gen: gen, text: text, isFinal: isFinal, error: error) }
        }
    }

    private nonisolated static func recognize(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest,
                                              _ report: @escaping @Sendable (String?, Bool, String?) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            report(result?.bestTranscription.formattedString, result?.isFinal ?? false, error?.localizedDescription)
        }
    }

    private func handle(gen: Int, text: String?, isFinal: Bool, error: String?) {
        guard gen == generation, state == .live else { return }
        if let text, !text.isEmpty {
            heardInTask = true
            quickFailures = 0
            if partial.isEmpty { partialStart = elapsed }
            if text != partial { partial = text; lastHeard = .now }
        }
        guard isFinal || error != nil else { return }
        // A finished or failed task (silence timeouts end tasks too): keep the words, listen again.
        finishLine()
        guard let error, !heardInTask, Date().timeIntervalSince(taskStartedAt) < 2 else { return beginTask() }
        // It failed straight away. Try a few times, then Apple's servers, then say why.
        quickFailures += 1
        if quickFailures >= 3 {
            if recognizer?.supportsOnDeviceRecognition == true, !useServer {
                useServer = true
                quickFailures = 0
            } else {
                return fail("Speech recognition isn’t working: \(error) Check that Siri or Dictation is set up in \(Self.privacyPlace.replacingOccurrences(of: " › Privacy & Security", with: "")), then try again.")
            }
        }
        generation += 1
        let wait = generation
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, self.generation == wait, self.state == .live else { return }
            self.beginTask()
        }
    }

    private func cancelTask() {
        generation += 1
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        box.set(nil)
    }

    /// Ends the line after a pause, or when it's run long; watches for a silent mic.
    private func startTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard state == .live else { return }
        let gotAudio = box.buffers > 0
        let silentFor = CFAbsoluteTimeGetCurrent() - box.lastSound
        let audioAge = Date().timeIntervalSince(audioStartedAt)
        if noAudio != (!gotAudio && audioAge > 2.5) { noAudio.toggle() }
        if noSound != (gotAudio && silentFor > 8) { noSound.toggle() }
        if recognizerInUse == .nemotron { return tickStream() }
        guard !partial.isEmpty else { return }
        if Date().timeIntervalSince(lastHeard) > Self.pause || elapsed - partialStart > Self.maxLine {
            finishLine()
            cancelTask()
            beginTask()
        }
    }

    @discardableResult private func finishLine() -> CaptionLine? {
        let text = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        partial = ""
        guard !text.isEmpty else { return nil }
        let line = CaptionLine(id: partialID, start: partialStart, text: text)
        onLine(line)
        partialID = UUID()
        return line
    }

    // MARK: Listening with either recognizer

    private func beginListening() {
        recognizerInUse == .nemotron ? beginStream() : beginTask()
    }

    /// Pause, stop or a mic switch. Apple's: the line is kept as it is. Nemotron: the audio not yet decoded is
    /// finished first, so the last words still arrive (a moment later).
    private func endListening() {
        if let stream {
            box.setStream(nil)
            stream.stop()
            self.stream = nil
        } else {
            finishLine()
            cancelTask()
        }
    }

    private func releaseStreamModel() {
        guard streamModel != nil else { return }
        streamModel = nil
        let last = streamListener
        Task { @MainActor in
            await last?.value // the last stream may still be finishing its final words
            SpeechModels.shared.releaseStream()
        }
    }

    // MARK: Nemotron stream

    private func beginStream() {
        guard let streamModel else { recognizerInUse = .apple; return beginTask() }
        let stream = NemotronStream(manager: streamModel)
        self.stream = stream
        box.setStream(stream) // audio queues up while the previous stream finishes
        let previous = streamListener
        streamListener = Task { @MainActor in
            await previous?.value
            self.streamText = ""
            self.streamUsed = 0
            self.lineAudioStart = 0
            self.streamStartedAt = 0
            self.flushPending = false
            await stream.start()
            for await event in stream.events { self.handle(event, from: stream) }
        }
    }

    private func handle(_ event: NemotronStream.Event, from stream: NemotronStream) {
        switch event {
        case .text(let text):
            streamText = text
            showStreamText(from: stream, final: false)
        case .flushed(let text):
            streamText = text
            showStreamText(from: stream, final: true)
            // The model starts again with no text (it keeps counting audio).
            streamText = ""
            streamUsed = 0
            streamStartedAt = stream.fedSamples
            lineAudioStart = max(0, stream.fedSamples - NemotronStream.sampleRate)
            flushPending = false
        case .failed:
            // Apple's recognizer carries on for the rest of the session.
            guard stream === self.stream else { return }
            finishLine()
            box.setStream(nil)
            self.stream = nil
            releaseStreamModel()
            recognizerInUse = .apple
            if state == .live { beginTask() }
        }
    }

    /// New words go on the line being heard; each sentence the model has finished becomes a finished line.
    private func showStreamText(from stream: NemotronStream, final: Bool) {
        let fresh = String(streamText.dropFirst(streamUsed))
        let split = CaptionText.finishedSentences(in: fresh)
        for sentence in split.sentences {
            setPartial(sentence)
            finishStreamLine(from: stream)
        }
        streamUsed += split.consumed
        setPartial(split.rest)
        if final, !split.rest.isEmpty {
            finishStreamLine(from: stream)
            streamUsed = streamText.count
        }
    }

    private func setPartial(_ text: String) {
        guard text != partial else { return }
        if partial.isEmpty { partialStart = elapsed }
        partial = text
        lastHeard = .now
    }

    /// Finishes the line being heard and has the second pass check its punctuation.
    private func finishStreamLine(from stream: NemotronStream) {
        let end = stream.fedSamples
        let start = max(0, lineAudioStart - NemotronStream.sampleRate) // a second before, for context
        guard let line = finishLine() else { return }
        // The next sentence has already begun (that's how this one was known to be over): start its audio a bit back.
        lineAudioStart = max(0, end - 3 * NemotronStream.sampleRate)
        guard SpeechModels.shared.checksPunctuation else { return }
        let audio = stream.audio(from: start, to: end)
        let report = onPunctuationFix
        Task { @MainActor in
            guard let second = await SpeechModels.shared.transcribeForPunctuation(audio),
                  let fix = PunctuationFix.make(line: line.text, second: second) else { return }
            report(line.id, fix)
        }
    }

    /// A pause after a finished sentence ends the line; a long silence starts the stream again with fresh context.
    private func tickStream() {
        guard let stream else { return }
        let quiet = Date().timeIntervalSince(lastHeard)
        if !partial.isEmpty, !flushPending,
           (quiet > Self.pause && CaptionText.endsSentence(partial)) || elapsed - partialStart > Self.maxLine {
            finishStreamLine(from: stream)
            streamUsed = streamText.count
        }
        guard !flushPending, !streamText.isEmpty else { return }
        let streamSeconds = Double(stream.fedSamples - streamStartedAt) / Double(NemotronStream.sampleRate)
        if quiet > Self.restartAfterQuiet || (streamSeconds > Self.longestStream && partial.isEmpty && quiet > Self.pause) {
            flushPending = true
            stream.flush()
        }
    }

    static let privacyPlace = {
        #if os(macOS)
        "System Settings › Privacy & Security"
        #else
        "Settings › Privacy & Security"
        #endif
    }()

    /// Ask, and if the prompt sits unanswered (behind a window, on another desktop), say what it's waiting for.
    private func waiting(for what: String, _ ask: @escaping @MainActor () async -> Bool) async -> Bool {
        #if os(macOS)
        NSApplication.shared.activate() // the system prompt shows in front of the active app
        #endif
        let note = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.waitingFor = what }
        }
        let ok = await ask()
        note.cancel()
        waitingFor = nil
        return ok
    }

    // MARK: Permissions (also shown in Settings › Microphone)

    enum Permission: Equatable { case allowed, notAsked, off }

    static var micPermission: Permission {
        #if os(macOS)
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .off
        }
        #else
        switch AVAudioApplication.shared.recordPermission {
        case .granted: .allowed
        case .undetermined: .notAsked
        default: .off
        }
        #endif
    }

    static var speechPermission: Permission {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .off
        }
    }

    static func micAllowed() async -> Bool {
        #if os(macOS)
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
        #else
        return await AVAudioApplication.requestRecordPermission()
        #endif
    }

    static func speechAllowed() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .notDetermined:
            return await withCheckedContinuation { c in
                SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
            }
        default: return false
        }
    }

    #if DEBUG
    /// `-CNMicCheck <path>`: write what the mic and speech recognizer report (reads only; never prompts).
    static func writeDiagnostics(to path: String) {
        var lines: [String] = []
        lines.append("mic (AVCaptureDevice): \(AVCaptureDevice.authorizationStatus(for: .audio).rawValue)  [0 notDetermined, 1 restricted, 2 denied, 3 authorized]")
        lines.append("mic (AVAudioApplication): \(AVAudioApplication.shared.recordPermission.rawValue)")
        lines.append("speech: \(SFSpeechRecognizer.authorizationStatus().rawValue)  [0 notDetermined, 1 denied, 2 restricted, 3 authorized]")
        lines.append("locale: \(Locale.current.identifier)")
        let r = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        lines.append("recognizer: \(r == nil ? "nil" : "ok") available=\(r?.isAvailable ?? false) onDevice=\(r?.supportsOnDeviceRecognition ?? false) locale=\(r?.locale.identifier ?? "-")")
        try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        let devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
        lines.append("input devices: \(devices.map(\.localizedName))")
        lines.append("default input: \(AVCaptureDevice.default(for: .audio)?.localizedName ?? "none")")
        let probe = AVAudioEngine() // keep it alive: the input node doesn't retain its engine
        let f = probe.inputNode.outputFormat(forBus: 0)
        lines.append("input format: \(f.sampleRate) Hz, \(f.channelCount) ch")
        let mics = Microphones.shared
        lines.append("garden mics: \(mics.available.map { "\($0.name) [\($0.detail)]" })")
        lines.append("system default: \(mics.systemDefault?.name ?? "none") · chosen: \(mics.chosenID ?? "default") · active: \(mics.active?.name ?? "none")")
        try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    /// `-CNMicProbe <path>`: listens to each connected mic for 1.5 s and writes its format, buffers and loudest level.
    /// Shows whether switching inputs works and which mics actually send audio (needs mic permission; never prompts).
    static func probeMicrophones(to path: String) async {
        var lines = ["mic permission: \(micPermission)"]
        guard micPermission == .allowed else {
            try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8); return
        }
        for mic in Microphones.shared.available {
            let engine = AVAudioEngine()
            #if os(macOS)
            let switched = HAL.setInput(mic.deviceID, on: engine)
            #else
            let switched = true
            #endif
            let input = engine.inputNode
            lines.append("  \(mic.name) out=\(input.outputFormat(forBus: 0).sampleRate)/\(input.outputFormat(forBus: 0).channelCount) in=\(input.inputFormat(forBus: 0).sampleRate)/\(input.inputFormat(forBus: 0).channelCount)")
            let format = tapFormat(for: input)
            let box = RequestBox()
            guard format.sampleRate > 0 else { lines.append("\(mic.name): switched=\(switched) no format"); continue }
            installTap(on: input, format: format, box: box)
            engine.prepare()
            do { try engine.start() } catch { lines.append("\(mic.name): start failed \(error)"); input.removeTap(onBus: 0); continue }
            var peak: Float = 0
            for _ in 0..<15 { try? await Task.sleep(for: .milliseconds(100)); peak = max(peak, box.level) }
            engine.stop(); input.removeTap(onBus: 0)
            lines.append("\(mic.name) [\(mic.detail)]: switched=\(switched) \(Int(format.sampleRate)) Hz \(format.channelCount) ch, buffers=\(box.buffers), peak level=\(String(format: "%.2f", peak))")
            try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
        lines.append("done")
        try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
    #endif

    // MARK: Demo (screenshots and the simulator, which has no speech recognizer)

    #if DEBUG
    /// Captions come from a script (screenshots, recordings), not the microphone.
    private var isDemo = false

    func startDemo(_ script: [String]) {
        isDemo = true
        state = .live
        startedAt = Date().addingTimeInterval(-14 * 60)
        var remaining = script
        var words: [Substring] = []
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.state == .live else { return }
                if words.isEmpty {
                    self.finishLine()
                    guard !remaining.isEmpty else { return }
                    words = remaining.removeFirst().split(separator: " ")
                    self.partialStart = self.elapsed
                }
                self.partial += (self.partial.isEmpty ? "" : " ") + words.removeFirst()
                if remaining.isEmpty, words.isEmpty { self.ticker?.invalidate() } // leave the last line in progress
            }
        }
    }
    #endif
}

extension CaptionEngine.State {
    var isFailed: Bool { if case .failed = self { true } else { false } }
    var failedMessage: String? { if case .failed(let m) = self { m } else { nil } }
}
