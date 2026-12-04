//  SpeechModels.swift
//  Garden's open, on-device speech models, run through FluidAudio (Core ML, Apple silicon):
//  - Nemotron Speech Streaming 0.6B, 1120 ms chunks: live captions with commas and periods, as one continuous stream.
//    (FluidAudio notes punctuation thins out over long streams at 560 ms; 1120 ms keeps it, and the stream is
//    restarted in long silences.)
//  - Parakeet TDT 0.6B v2 (English): the slower second pass that checks each finished line's punctuation.
//  Apple's recognizer stays the fallback: Intel Macs, before the models are downloaded, or if loading fails.

import Foundation
import Network
import Observation
import FluidAudio

@MainActor @Observable
final class SpeechModels {
    static let shared = SpeechModels()

    enum Status: Equatable {
        case notDownloaded
        case loading(Double)   // 0…1 while downloading, then loading
        case ready
        case failed(String)
        case unsupported       // Intel Mac

        var canPrepare: Bool {
            switch self {
            case .notDownloaded, .failed: true
            default: false
            }
        }
    }

    private(set) var status: Status

    /// Settings: caption with the open models when they're ready (on by default; off always uses Apple's).
    var enabled: Bool = UserDefaults.standard.object(forKey: SpeechModels.enabledKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.enabledKey) }
    }
    static let enabledKey = "captionsUseOpenModels"

    /// The second pass needs ~0.5 GB more memory, so iPhones and iPads with less than 8 GB skip it.
    var checksPunctuation: Bool {
        #if os(macOS)
        true
        #else
        ProcessInfo.processInfo.physicalMemory >= 7_500_000_000
        #endif
    }

    private(set) var streaming: StreamingNemotronAsrManager?
    private var parakeet: AsrManager?
    /// One session uses the stream at a time; another one started meanwhile uses Apple's.
    private var streamInUse = false
    private var loadTask: Task<Void, Never>?
    /// Second-pass jobs run one after another.
    private var passChain: Task<Void, Never>?

    static let chunk: NemotronChunkSize = .ms1120

    private init() {
        #if arch(arm64)
        status = .notDownloaded // when they're on disk already, the first session loads them
        #else
        status = .unsupported
        #endif
    }

    /// FluidAudio's default cache: Application Support/FluidAudio/Models/nemotron-streaming/1120ms.
    static var isOnDisk: Bool {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return false }
        let dir = support.appendingPathComponent("FluidAudio/Models").appendingPathComponent(chunk.repo.folderName)
        return FileManager.default.fileExists(atPath: dir.appendingPathComponent("tokenizer.json").path)
    }

    // MARK: Getting ready

    /// Downloads (first time, about 1 GB) and loads the models. Safe to call repeatedly.
    func prepare() {
        guard status != .unsupported, status != .ready, loadTask == nil else { return }
        status = .loading(0)
        let withPass = checksPunctuation
        loadTask = Task { [weak self] in
            do {
                let stream = StreamingNemotronAsrManager(requestedChunkSize: Self.chunk)
                try await stream.loadModels(to: nil, configuration: nil) { p in
                    Task { @MainActor in self?.status = .loading(p.fractionCompleted * (withPass ? 0.55 : 1)) }
                }
                var pass: AsrManager?
                if withPass {
                    let models = try await AsrModels.downloadAndLoad(version: .v2) { p in
                        Task { @MainActor in self?.status = .loading(0.55 + p.fractionCompleted * 0.45) }
                    }
                    let manager = AsrManager(config: .default)
                    try await manager.loadModels(models)
                    pass = manager
                }
                await MainActor.run {
                    self?.streaming = stream
                    self?.parakeet = pass
                    self?.status = .ready
                    self?.loadTask = nil
                }
            } catch {
                await MainActor.run {
                    self?.status = .failed(error.localizedDescription)
                    self?.loadTask = nil
                }
            }
        }
    }

    /// The models when they're ready now, or after loading from disk (up to `wait` seconds). Starts a background
    /// download when they aren't downloaded yet and the connection isn't metered; that session uses Apple's captions.
    func streamForSession(wait: Duration = .seconds(20)) async -> StreamingNemotronAsrManager? {
        guard enabled, status != .unsupported, !streamInUse else { return nil }
        if status != .ready {
            let onDisk = Self.isOnDisk
            let metered = onDisk ? false : await Self.connectionIsMetered()
            if onDisk || !metered { prepare() }
            guard onDisk else { return nil }
            let deadline = ContinuousClock.now + wait
            while status != .ready, loadTask != nil, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        guard status == .ready, let streaming else { return nil }
        streamInUse = true
        return streaming
    }

    func releaseStream() { streamInUse = false }

    // MARK: Second pass

    /// Transcribes 16 kHz mono audio with Parakeet TDT v2. nil when the pass is off, not loaded, or fails.
    /// Calls run one at a time, in the order made.
    func transcribeForPunctuation(_ samples: [Float]) async -> String? {
        guard let parakeet, samples.count >= 16_000 else { return nil }
        let previous = passChain
        let job = Task<String?, Never> {
            await previous?.value
            var state = TdtDecoderState.make(decoderLayers: AsrModelVersion.v2.decoderLayers)
            return try? await parakeet.transcribe(samples, decoderState: &state).text
        }
        passChain = Task { _ = await job.value }
        return await job.value
    }

    // MARK: Network

    /// Cellular or Low Data Mode: don't start a 1 GB download unasked.
    private static func connectionIsMetered() async -> Bool {
        await withCheckedContinuation { c in
            let monitor = NWPathMonitor()
            let once = OnceFlag()
            monitor.pathUpdateHandler = { path in
                guard once.claim() else { return }
                monitor.cancel()
                c.resume(returning: path.isExpensive || path.isConstrained)
            }
            monitor.start(queue: .global(qos: .utility))
        }
    }
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
}
