//  NemotronStream.swift
//  One continuous Nemotron stream for a live session. Audio comes in on the audio thread; text comes back in order.
//  The model keeps its context from earlier speech instead of starting over every line, which is what lets it place commas.

import Foundation
import AVFoundation
import FluidAudio

final class NemotronStream: @unchecked Sendable {
    enum Event: Sendable {
        /// Everything heard since the stream (re)started, punctuated. Earlier text never changes; new words are added.
        case text(String)
        /// The stream was flushed (a long silence, pause or stop): its final text, then it starts again empty.
        case flushed(String)
        case failed(String)
    }

    static let sampleRate = 16_000
    /// Audio kept for the second pass (16 kHz mono).
    private static let keepSamples = 120 * sampleRate

    let events: AsyncStream<Event>
    private let eventSink: AsyncStream<Event>.Continuation

    private enum Item: Sendable { case audio([Float]), flush, stop }
    private let items: AsyncStream<Item>
    private let itemSink: AsyncStream<Item>.Continuation

    private let manager: StreamingNemotronAsrManager
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(sampleRate), channels: 1, interleaved: false)!
    private var worker: Task<Void, Never>?

    // Touched on the audio thread and the main actor.
    private let lock = NSLock()
    private var converter: AVAudioConverter?
    private var recent: [Float] = []
    private var recentStart = 0
    private var _fed = 0

    init(manager: StreamingNemotronAsrManager) {
        self.manager = manager
        let (events, eventSink) = AsyncStream.makeStream(of: Event.self)
        let (items, itemSink) = AsyncStream.makeStream(of: Item.self)
        self.events = events
        self.eventSink = eventSink
        self.items = items
        self.itemSink = itemSink
    }

    /// Samples (16 kHz) sent to the model since the session began.
    var fedSamples: Int { lock.lock(); defer { lock.unlock() }; return _fed }

    func start() async {
        await manager.reset()
        let sink = eventSink
        await manager.setPartialCallback { text in sink.yield(.text(text)) }
        let items = items, manager = manager, format = format
        worker = Task.detached(priority: .userInitiated) {
            for await item in items {
                do {
                    switch item {
                    case .audio(let samples):
                        guard let buffer = Self.buffer(samples, format: format) else { continue }
                        _ = try await manager.process(audioBuffer: buffer)
                    case .flush:
                        let text = try await manager.finish()
                        await manager.reset()
                        sink.yield(.flushed(text))
                    case .stop:
                        await manager.reset()
                        sink.finish()
                        return
                    }
                } catch {
                    sink.yield(.failed(error.localizedDescription))
                    sink.finish()
                    return
                }
            }
        }
    }

    /// From the audio tap: converts to 16 kHz mono (keeping the resampler's state between buffers) and queues it.
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
        guard let converter,
              let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity:
                AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 64)
        else { lock.unlock(); return }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, out.frameLength > 0, let data = out.floatChannelData else { lock.unlock(); return }
        let samples = Array(UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
        _fed += samples.count
        recent.append(contentsOf: samples)
        if recent.count > Self.keepSamples + Self.sampleRate * 10 {
            let drop = recent.count - Self.keepSamples
            recent.removeFirst(drop)
            recentStart += drop
        }
        lock.unlock()
        itemSink.yield(.audio(samples))
    }

    /// Audio between two points (16 kHz sample counts since the session began), if it's still kept.
    func audio(from start: Int, to end: Int) -> [Float] {
        lock.lock(); defer { lock.unlock() }
        let s = max(start, recentStart) - recentStart
        let e = min(end, recentStart + recent.count) - recentStart
        guard e > s else { return [] }
        return Array(recent[s..<e])
    }

    /// Decodes what's left (padding with silence) and starts the stream again with fresh context.
    func flush() { itemSink.yield(.flush) }

    /// Flushes what's left, then ends the stream. `events` finishes after the last `.flushed`.
    func stop() {
        itemSink.yield(.flush)
        itemSink.yield(.stop)
        itemSink.finish()
    }

    /// Ends right away, dropping anything not yet decoded.
    func cancel() {
        itemSink.finish()
        worker?.cancel()
        eventSink.finish()
    }

    private static func buffer(_ samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let data = buffer.floatChannelData else { return nil }
        samples.withUnsafeBufferPointer { data[0].update(from: $0.baseAddress!, count: samples.count) }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }
}
