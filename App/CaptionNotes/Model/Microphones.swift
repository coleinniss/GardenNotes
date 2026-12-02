//  Microphones.swift
//  Which microphones are connected, which one Garden listens with, and switching between them.
//  Mac: Core Audio input devices (the choice is applied to the caption engine's input unit).
//  iPad: the audio session's available inputs (the choice becomes the session's preferred input).
//  The choice is saved by device UID; when that mic isn't connected, the system default is used.

import Foundation
import AVFoundation
import Observation
#if os(macOS)
import CoreAudio
import AudioToolbox
#endif

struct Microphone: Identifiable, Hashable, Sendable {
    enum Kind: Sendable { case builtIn, usb, bluetooth, iPhone, wired, virtual, other }

    /// Core Audio device UID (Mac) or audio session port UID (iPad).
    let id: String
    let name: String
    let kind: Kind
    #if os(macOS)
    let deviceID: AudioDeviceID
    #endif

    var detail: String {
        switch kind {
        case .builtIn: "Built-in"
        case .usb: "USB"
        case .bluetooth: "Bluetooth"
        case .iPhone: "iPhone"
        case .wired: "Wired"
        case .virtual: "Virtual"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch kind {
        case .builtIn: "mic"
        case .usb, .wired: "mic.fill"
        case .bluetooth: "headphones"
        case .iPhone: "iphone"
        case .virtual: "waveform"
        case .other: "mic"
        }
    }
}

extension Notification.Name {
    /// The mic Garden should listen with changed (a new choice, or the chosen/default mic was connected or removed).
    static let microphoneChanged = Notification.Name("Garden.microphoneChanged")
}

@MainActor @Observable
final class Microphones {
    static let shared = Microphones()
    static let choiceKey = "microphone.uid"

    /// Connected inputs, in the system's order.
    private(set) var available: [Microphone] = []
    /// The system's default input right now.
    private(set) var systemDefaultID: String?
    /// The mic picked in Settings or the Voice panel; nil follows the system default.
    private(set) var chosenID: String? = UserDefaults.standard.string(forKey: Microphones.choiceKey)

    /// The mic captions use: the chosen one if it's connected, otherwise the system default.
    var active: Microphone? {
        available.first { $0.id == chosenID } ?? available.first { $0.id == systemDefaultID } ?? available.first
    }
    var systemDefault: Microphone? { available.first { $0.id == systemDefaultID } }
    /// The chosen mic isn't connected (captions fall back to the default).
    var chosenIsMissing: Bool { chosenID != nil && !available.contains { $0.id == chosenID } }

    @ObservationIgnored private var lastActiveID: String?
    #if os(macOS)
    @ObservationIgnored private var listening = false
    #else
    @ObservationIgnored private var observer: NSObjectProtocol?
    #endif

    private init() {
        refresh()
        startListening()
    }

    /// nil = follow the system default.
    func choose(_ id: String?) {
        chosenID = id
        UserDefaults.standard.set(id, forKey: Self.choiceKey)
        #if os(iOS)
        applyPreferredInput()
        #endif
        refresh(force: true)
    }

    func refresh(force: Bool = false) {
        #if os(macOS)
        available = HAL.inputDevices()
        systemDefaultID = HAL.defaultInputUID()
        #else
        let session = AVAudioSession.sharedInstance()
        Self.prepareSession(session)
        available = (session.availableInputs ?? []).map(Self.microphone)
        systemDefaultID = session.currentRoute.inputs.first?.uid ?? available.first?.id
        #endif
        let now = active?.id
        if force || now != lastActiveID {
            lastActiveID = now
            NotificationCenter.default.post(name: .microphoneChanged, object: nil)
        }
    }

    private func startListening() {
        #if os(macOS)
        guard !listening else { return }
        listening = true
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice] {
            var address = HAL.address(selector)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { _, _ in
                MainActor.assumeIsolated { Microphones.shared.refresh() }
            }
        }
        #else
        observer = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                // Playing a recording changes the route too. Refreshing then would switch back to recording and silence it.
                guard AVAudioSession.sharedInstance().category != .playback else { return }
                Microphones.shared.refresh()
            }
        }
        #endif
    }

    #if os(macOS)
    /// The Core Audio device to listen with. Always a real device, even when following the system default:
    /// the engine's own default path goes through an aggregate with the output device, which came through
    /// nearly silent here (Bluetooth earbuds as output, USB mic as input).
    var activeDeviceID: AudioDeviceID? { active?.deviceID }
    #endif

    #if os(iOS)
    /// A record-capable category, so the session lists every input (Bluetooth ones too).
    static func prepareSession(_ session: AVAudioSession) {
        guard session.category != .record, session.category != .playAndRecord else { return }
        try? session.setCategory(.record, mode: .default, options: bluetoothOption)
    }

    static var bluetoothOption: AVAudioSession.CategoryOptions {
        [.allowBluetoothHFP]
    }

    /// Makes the chosen mic the session's preferred input (nil clears it).
    func applyPreferredInput() {
        let session = AVAudioSession.sharedInstance()
        let port = chosenID.flatMap { id in session.availableInputs?.first { $0.uid == id } }
        try? session.setPreferredInput(port)
    }

    private static func microphone(_ port: AVAudioSessionPortDescription) -> Microphone {
        let kind: Microphone.Kind = switch port.portType {
        case .builtInMic: .builtIn
        case .usbAudio: .usb
        case .bluetoothHFP, .bluetoothLE, .bluetoothA2DP: .bluetooth
        case .headsetMic, .lineIn: .wired
        default: .other
        }
        return Microphone(id: port.uid, name: port.portName, kind: kind)
    }
    #endif
}

#if os(macOS)
/// Small Core Audio helpers (input devices, names, UIDs, and pointing an input unit at a device).
enum HAL {
    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func inputDevices() -> [Microphone] {
        allDevices().compactMap { id in
            // Skip hidden devices and the private aggregates audio engines make for themselves.
            guard inputChannels(id) > 0, !isHidden(id), let uid = string(id, kAudioDevicePropertyDeviceUID),
                  !uid.hasPrefix("CADefaultDeviceAggregate") else { return nil }
            let name = string(id, kAudioObjectPropertyName) ?? "Microphone"
            return Microphone(id: uid, name: name, kind: kind(id), deviceID: id)
        }
    }

    static func defaultInputUID() -> String? {
        var address = address(kAudioHardwarePropertyDefaultInputDevice)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr, id != 0
        else { return nil }
        return string(id, kAudioDevicePropertyDeviceUID)
    }

    /// Points AVAudioEngine's input node at a device. Call before reading its format or starting the engine.
    static func setInput(_ device: AudioDeviceID, on engine: AVAudioEngine) -> Bool {
        do { try engine.inputNode.auAudioUnit.setDeviceID(device); return true } catch { return false }
    }

    private static func allDevices() -> [AudioDeviceID] {
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func uint32(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var address = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return 0 }
        return value
    }

    private static func isHidden(_ id: AudioObjectID) -> Bool { uint32(id, kAudioDevicePropertyIsHidden) != 0 }

    private static func inputChannels(_ id: AudioObjectID) -> Int {
        var address = address(kAudioDevicePropertyStreamConfiguration, kAudioDevicePropertyScopeInput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func kind(_ id: AudioObjectID) -> Microphone.Kind {
        switch uint32(id, kAudioDevicePropertyTransportType) {
        case kAudioDeviceTransportTypeBuiltIn: .builtIn
        case kAudioDeviceTransportTypeUSB: .usb
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: .bluetooth
        case kAudioDeviceTransportTypeContinuityCaptureWired, kAudioDeviceTransportTypeContinuityCaptureWireless: .iPhone
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: .virtual
        default:
            // Continuity mics sometimes report no transport; their names end in "Microphone" and come from Apple.
            string(id, kAudioDevicePropertyDeviceUID)?.contains("Continuity") == true ? .iPhone : .other
        }
    }
}
#endif
