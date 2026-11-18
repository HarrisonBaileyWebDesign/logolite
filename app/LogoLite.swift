import SwiftUI
import AppKit
import ObjectiveC
import CoreAudio
import AudioToolbox

// LogoLite — controls the glowing Apple logo on PROLED MacBook Pros.
// Talks to macOS's brightness service (CoreBrightness) directly:
//   LEBacklightMode            0 = off, 1 = on
//   LEPWMBrightnessNitsMapping display-brightness → logo-brightness table; scaling it dims the logo
// The original table is saved on first launch and restored when the app quits.

// MARK: - App & menu

@main
struct LogoLiteApp: App {
    @StateObject private var logo = LogoController()

    var body: some Scene {
        MenuBarExtra {
            MenuView(logo: logo)
        } label: {
            Image(systemName: logo.isOn ? "circle.fill" : "circle")
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuView: View {
    @ObservedObject var logo: LogoController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: Binding(get: { logo.isOn }, set: { logo.setOn($0) })) {
                Text("Logo Light").font(.headline)
            }
            .toggleStyle(.switch)

            Group {
                Picker("Mode", selection: Binding(get: { logo.mode }, set: { logo.setMode($0) })) {
                    ForEach(LightMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                sliderRow("Brightness", "\(Int(logo.brightness * 100))%",
                          Binding(get: { logo.brightness }, set: { logo.setBrightness($0) }), 0.05...LogoController.maxBoost)

                if logo.mode == .breathe {
                    sliderRow("Speed", String(format: "%.1fs per breath", logo.breatheSeconds),
                              Binding(get: { 14 - logo.breatheSeconds }, set: { logo.setBreatheSeconds(14 - $0) }), 2...12)
                }

                if logo.mode == .music {
                    sliderRow("Sensitivity", String(format: "%.1f×", logo.sensitivity),
                              Binding(get: { logo.sensitivity }, set: { logo.setSensitivity($0) }), 0.5...3)
                    Text(logo.musicStatus).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .disabled(!logo.isOn)
            .opacity(logo.isOn ? 1 : 0.4)

            if let error = logo.lastError {
                Text(error).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if logo.hasOldSudoRule {
                Button("Remove old password-free rule (no longer needed)") { logo.removeOldSudoRule() }
                    .font(.caption)
            }

            Divider()
            HStack {
                Text("Quitting restores Apple's default").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    private func sliderRow(_ title: String, _ value: String, _ binding: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(value).foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.callout)
            Slider(value: binding, in: range)
        }
    }
}

enum LightMode: String, CaseIterable, Identifiable {
    case steady = "Steady", breathe = "Breathe", music = "Music"
    var id: String { rawValue }
}

// MARK: - Controller

@MainActor
final class LogoController: ObservableObject {
    @Published private(set) var isOn = true
    @Published private(set) var mode: LightMode = .steady
    @Published private(set) var brightness = 1.0
    @Published private(set) var breatheSeconds = 5.0
    @Published private(set) var sensitivity = 1.5
    @Published private(set) var musicStatus = ""
    @Published private(set) var hasOldSudoRule = false
    @Published var lastError: String?

    private let bs = Brightness()
    private let mapKey = "LEPWMBrightnessNitsMapping"
    private var baseMap: [[Double]] = []
    private var timer: Timer?
    private var phase = 0.0
    private var envelope = 0.0
    private var beatUntil = Date.distantPast
    private var lastBeat = Date.distantPast
    private var lastApplied = -1.0
    private let meter = AudioMeter()
    private let defaults = UserDefaults.standard
    private let floorLevel = 0.03
    static let maxBoost = 8.0   // up to 800% of Apple's default; macOS's own max-brightness cap still applies

    init() {
        mode = LightMode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .steady
        if defaults.object(forKey: "brightness") != nil { brightness = defaults.double(forKey: "brightness") }
        if defaults.object(forKey: "breatheSeconds") != nil { breatheSeconds = defaults.double(forKey: "breatheSeconds") }
        if defaults.object(forKey: "sensitivity") != nil { sensitivity = defaults.double(forKey: "sensitivity") }
        hasOldSudoRule = FileManager.default.fileExists(atPath: "/etc/sudoers.d/logolite")

        guard bs.available else { lastError = "Couldn't reach macOS's brightness service."; return }

        // Original brightness table: saved once, so a crash while dimmed can't lose it.
        if let saved = defaults.array(forKey: "baseMap") as? [[Double]], !saved.isEmpty {
            baseMap = saved
        } else if let live = bs.get(mapKey) as? [[NSNumber]] {
            baseMap = live.map { $0.map(\.doubleValue) }
            defaults.set(baseMap, forKey: "baseMap")
        } else {
            lastError = "Brightness table not found — dimming unavailable."
        }

        isOn = ((bs.get("LEBacklightMode") as? NSNumber)?.intValue ?? 1) != 0

        meter.onLevel = { [weak self] bass, average in
            MainActor.assumeIsolated { self?.handleAudio(bass: bass, average: average) }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restoreDefaultTable() }
        }
        apply()
    }

    // MARK: Settings

    func setOn(_ on: Bool) {
        guard bs.set(NSNumber(value: on ? 1 : 0), "LEBacklightMode") else {
            lastError = "macOS refused to switch the logo."
            return
        }
        isOn = on
        lastError = nil
        apply()
    }

    func setMode(_ m: LightMode) { mode = m; defaults.set(m.rawValue, forKey: "mode"); apply() }
    func setBrightness(_ v: Double) { brightness = v; defaults.set(v, forKey: "brightness"); if mode == .steady { setLevel(v) } }
    func setBreatheSeconds(_ v: Double) { breatheSeconds = v; defaults.set(v, forKey: "breatheSeconds") }
    func setSensitivity(_ v: Double) { sensitivity = v; defaults.set(v, forKey: "sensitivity") }

    // MARK: Engine

    private func apply() {
        timer?.invalidate(); timer = nil
        if mode != .music || !isOn { meter.stop(); musicStatus = "" }
        guard isOn, !baseMap.isEmpty else { return }

        switch mode {
        case .steady:
            setLevel(brightness)
        case .breathe:
            phase = 0
            startTimer()
        case .music:
            envelope = 0
            // Make the logo drop quickly between beats (macOS's default fall takes over a second)
            _ = bs.set(NSNumber(value: 0.01), "LEPWMFollowTau")
            startTimer()
            startMeter()
        }
    }

    private func startTimer() {
        let t = Timer(timeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        switch mode {
        case .breathe:
            phase += (1.0 / 20.0) / breatheSeconds
            let wave = 0.5 - 0.5 * cos(2 * .pi * phase)     // 0 → 1 → 0, smooth
            setLevel(floorLevel + (brightness - floorLevel) * wave)
        case .music:
            // Full brightness for a moment on each kick, then near-dark until the next one
            setLevel(Date() < beatUntil ? brightness : 0.02)
        case .steady:
            break
        }
    }

    /// Beat detection: a kick is bass that suddenly jumps above its recent average.
    private func handleAudio(bass: Double, average: Double) {
        let threshold = 1 + 0.6 / sensitivity                // sensitivity 0.5 → 2.2×, 3 → 1.2×
        let now = Date()
        guard bass > 0.002, bass > average * threshold, now.timeIntervalSince(lastBeat) > 0.18 else { return }
        lastBeat = now
        beatUntil = now.addingTimeInterval(0.14)
        setLevel(brightness)                                 // react immediately, don't wait for the timer
    }

    private func startMeter() {
        musicStatus = "Starting audio…"
        do {
            try meter.start()
            musicStatus = "Reacting to the bass in your Mac's audio"
        } catch {
            musicStatus = "Couldn't listen to audio (\(error.localizedDescription)). Allow LogoLite under System Settings → Privacy & Security → Screen & System Audio Recording → System Audio Recording Only."
        }
    }

    /// level 0…1 — scales the logo's brightness table.
    private func setLevel(_ raw: Double) {
        guard !baseMap.isEmpty else { return }
        let level = min(max(raw, 0.02), LogoController.maxBoost)
        if abs(level - lastApplied) < 0.004 { return }
        let scaled = baseMap.map { row in [NSNumber(value: row[0]), NSNumber(value: row[1] * level)] }
        if bs.set(scaled, mapKey) { lastApplied = level }
    }

    private func restoreDefaultTable() {
        meter.stop()
        guard !baseMap.isEmpty else { return }
        _ = bs.set(baseMap.map { $0.map { NSNumber(value: $0) } }, mapKey)
    }

    // MARK: Old sudo rule from v0.2

    func removeOldSudoRule() {
        var err: NSDictionary?
        NSAppleScript(source: "do shell script \"rm -f /etc/sudoers.d/logolite\" with administrator privileges")?
            .executeAndReturnError(&err)
        hasOldSudoRule = FileManager.default.fileExists(atPath: "/etc/sudoers.d/logolite")
    }
}

// MARK: - CoreBrightness bridge

final class Brightness {
    private typealias SetFn = @convention(c) (AnyObject, Selector, AnyObject, AnyObject) -> Bool
    private let client: NSObject?
    private let setImp: SetFn?
    private static let setSel = NSSelectorFromString("setProperty:forKey:")
    private static let copySel = NSSelectorFromString("copyPropertyForKey:")

    init() {
        let fw = "/System/Library/PrivateFrameworks/CoreBrightness.framework/Versions/A/CoreBrightness"
        if dlopen(fw, RTLD_LAZY) != nil,
           let cls = NSClassFromString("BrightnessSystemClient") as? NSObject.Type,
           let imp = class_getMethodImplementation(cls, Brightness.setSel) {
            client = cls.init()
            setImp = unsafeBitCast(imp, to: SetFn.self)
        } else {
            client = nil
            setImp = nil
        }
    }

    var available: Bool { client != nil }

    func set(_ value: Any, _ key: String) -> Bool {
        guard let client, let setImp else { return false }
        return setImp(client, Brightness.setSel, value as AnyObject, key as NSString)
    }

    func get(_ key: String) -> Any? {
        client?.perform(Brightness.copySel, with: key)?.takeRetainedValue()
    }
}

// MARK: - System audio level (Core Audio tap — audio only, no screen recording)

final class AudioMeter {
    var onLevel: ((Double, Double) -> Void)?
    private let queue = DispatchQueue(label: "logolite.audio")
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?

    // 2nd-order low-pass at ~120 Hz (kick drum / bass)
    private var b0: Float = 0, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    private var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0
    private var average: Float = 0   // bass level over the last ~0.2 s

    struct MeterError: LocalizedError {
        let step: String, status: OSStatus
        var errorDescription: String? { "\(step) failed, code \(status)" }
    }

    func start() throws {
        guard procID == nil else { return }

        // 1. A tap on everything the Mac plays (excluding nothing), left audible
        let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        desc.uuid = UUID()
        desc.muteBehavior = .unmuted
        desc.isPrivate = true
        var status = AudioHardwareCreateProcessTap(desc, &tapID)
        guard status == noErr else { throw MeterError(step: "Creating audio tap", status: status) }

        // 2. A private aggregate device that reads the tap
        let outputUID = try Self.defaultOutputUID()
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "LogoLite Listener",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        status = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &aggregateID)
        guard status == noErr else { stop(); throw MeterError(step: "Creating listener", status: status) }

        // 3. Filter tuned to the tap's real sample rate
        setUpFilter(sampleRate: Self.sampleRate(of: tapID) ?? 48_000)

        // 4. Receive audio
        status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { [weak self] _, input, _, _, _ in
            self?.process(input)
        }
        guard status == noErr else { stop(); throw MeterError(step: "Starting listener", status: status) }
        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else { stop(); throw MeterError(step: "Starting audio", status: status) }
    }

    func stop() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    private func setUpFilter(sampleRate fs: Float) {
        let fc: Float = 120, q: Float = 0.707
        let w0 = 2 * Float.pi * fc / fs
        let alpha = sin(w0) / (2 * q)
        let c = cos(w0)
        let a0 = 1 + alpha
        b0 = (1 - c) / 2 / a0
        b1 = (1 - c) / a0
        b2 = (1 - c) / 2 / a0
        a1 = -2 * c / a0
        a2 = (1 - alpha) / a0
        x1 = 0; x2 = 0; y1 = 0; y2 = 0
    }

    private func process(_ input: UnsafePointer<AudioBufferList>) {
        let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        var sum: Float = 0
        var count = 0
        // Use the first buffer; mix its channels to mono so the filter sees one continuous signal
        guard let buf = abl.first, let data = buf.mData else { return }
        let channels = max(Int(buf.mNumberChannels), 1)
        let samples = Int(buf.mDataByteSize) / MemoryLayout<Float>.size
        let p = data.assumingMemoryBound(to: Float.self)
        var i = 0
        while i + channels <= samples {
            var x: Float = 0
            for c in 0..<channels { x += p[i + c] }
            x /= Float(channels)
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            sum += y * y
            count += 1
            i += channels
        }
        guard count > 0 else { return }
        let bass = (sum / Float(count)).squareRoot()
        let previousAverage = average
        average = average * 0.9 + bass * 0.1
        let cb = onLevel
        let b = Double(bass), avg = Double(previousAverage)
        DispatchQueue.main.async { cb?(b, avg) }
    }

    private static func defaultOutputUID() throws -> String {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device)
        guard status == noErr else { throw MeterError(step: "Finding speakers", status: status) }
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        addr.mSelector = kAudioDevicePropertyDeviceUID
        status = AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &uid)
        guard status == noErr, let uid else { throw MeterError(step: "Reading speaker ID", status: status) }
        return uid.takeRetainedValue() as String
    }

    private static func sampleRate(of tap: AudioObjectID) -> Float? {
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(tap, &addr, 0, nil, &size, &asbd) == noErr, asbd.mSampleRate > 0 else { return nil }
        return Float(asbd.mSampleRate)
    }
}
