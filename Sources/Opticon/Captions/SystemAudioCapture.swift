import AVFoundation
import AppKit
import CoreAudio
import Foundation

/// Captures what the Mac is playing (all apps except Opticon and excluded ones) through a Core
/// Audio process tap (macOS 14.2+), as mono PCM buffers. Needs the "System Audio Recording"
/// permission (asked for on first start). While it runs, macOS shows a purple dot by Control Center,
/// so it's only started while something is actually playing (see `AudioActivity`).
@available(macOS 14.2, *)
final class SystemAudioCapture: @unchecked Sendable {
  /// Called on a Core Audio thread with each buffer and the wall-clock time of its first sample.
  var onBuffer: ((AVAudioPCMBuffer, Date) -> Void)?

  private var tapID = AudioObjectID(kAudioObjectUnknown)
  private var aggregateID = AudioObjectID(kAudioObjectUnknown)
  private var procID: AudioDeviceIOProcID?
  private var format: AVAudioFormat?
  /// Guards `format` and `lastBuffer`, and is held while a buffer is handed over: once `stop()` has
  /// returned, no more arrive.
  private let lock = NSLock()
  private var lastBuffer = Date()
  /// The processes left out (as Core Audio knows them) and the output device, as of `start`.
  private(set) var excludedObjects: Set<AudioObjectID> = []
  private var outputUID: String?
  private let queue = DispatchQueue(label: "opticon.audio.capture", qos: .userInitiated)

  var isRunning: Bool { procID != nil }

  /// The Mac now plays through another device than the one this capture follows (its clock): the
  /// capture gets nothing more, or audio in a format it doesn't expect.
  var outputChanged: Bool { isRunning && Self.defaultOutputUID() != outputUID }

  /// The rate the audio really arrives at, measured, when it isn't the one the tap said at the start (Bluetooth
  /// headphones go to 16 kHz while their microphone is in use, and a device can switch between 44.1 and 48 kHz):
  /// the audio would be taken for faster or slower than it is (garbled captions, the archive cut every fraction of a
  /// second). Start another capture at this rate.
  var rateChanged: Double? { lock.withLock { meter.detected } }
  /// The rate the audio is taken to be at.
  var sampleRate: Double? { lock.withLock { format?.sampleRate } }
  private var meter = RateMeter(rate: 0)

  /// The output device changed, or no audio has arrived for a while: stop this capture and start another.
  var needsRestart: Bool {
    isRunning && (outputChanged || Date().timeIntervalSince(lock.withLock { lastBuffer }) > 6)
  }

  /// The Core Audio process objects of these PIDs (only processes that have opened audio have one).
  static func audioObjects(forPIDs pids: Set<pid_t>) -> Set<AudioObjectID> {
    Set(pids.compactMap(audioObject(forPID:)))
  }

  enum CaptureError: Error { case tap(OSStatus), aggregate(OSStatus), format, start(OSStatus) }

  /// Starts capturing everything except the processes with these PIDs (Opticon is always left out). `rate`: the
  /// rate the audio was measured at by the capture before this one (`rateChanged`), if the tap says otherwise.
  func start(excludingPIDs: Set<pid_t>, rate: Double? = nil) throws {
    guard !isRunning else { return }
    var exclude = excludingPIDs
    exclude.insert(ProcessInfo.processInfo.processIdentifier)
    let excluded = exclude.compactMap(Self.audioObject(forPID:))
    excludedObjects = Set(excluded)

    let desc = CATapDescription(monoGlobalTapButExcludeProcesses: excluded)
    desc.uuid = UUID()
    desc.isPrivate = true
    desc.muteBehavior = .unmuted
    var tap = AudioObjectID(kAudioObjectUnknown)
    var err = AudioHardwareCreateProcessTap(desc, &tap)
    guard err == noErr else { throw CaptureError.tap(err) }
    tapID = tap

    // A private aggregate device with the tap as its input; its IO proc receives the audio.
    self.outputUID = Self.defaultOutputUID()
    let outputUID = self.outputUID ?? ""
    let aggregate: [String: Any] = [
      kAudioAggregateDeviceNameKey: "Opticon audio tap",
      kAudioAggregateDeviceUIDKey: UUID().uuidString,
      kAudioAggregateDeviceMainSubDeviceKey: outputUID,
      kAudioAggregateDeviceIsPrivateKey: true,
      kAudioAggregateDeviceIsStackedKey: false,
      kAudioAggregateDeviceTapAutoStartKey: true,
      kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
      kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]],
    ]
    var agg = AudioObjectID(kAudioObjectUnknown)
    err = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &agg)
    guard err == noErr else {
      stop()
      throw CaptureError.aggregate(err)
    }
    aggregateID = agg

    var asbd = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(tap, &addr, 0, nil, &size, &asbd) == noErr else {
      stop()
      throw CaptureError.format
    }
    if let rate, rate > 0, abs(rate - asbd.mSampleRate) > 1 {
      NSLog("Opticon: the audio tap says \(Int(asbd.mSampleRate)) Hz, but its audio was measured at \(Int(rate)) Hz")
      asbd.mSampleRate = rate
    }
    guard let fmt = AVAudioFormat(streamDescription: &asbd) else {
      stop()
      throw CaptureError.format
    }
    lock.withLock {
      format = fmt
      meter = RateMeter(rate: fmt.sampleRate)
      lastBuffer = Date()
    }

    var proc: AudioDeviceIOProcID?
    err = AudioDeviceCreateIOProcIDWithBlock(&proc, agg, queue) { [weak self] _, input, inputTime, _, _ in
      guard let self else { return }
      self.lock.withLock {
        guard let format = self.format,  // (nil: stopped)
          let copy = Self.copy(input, format: format)
        else { return }
        self.lastBuffer = Date()
        // Host time of the first sample → wall clock.
        let host = inputTime.pointee.mHostTime
        if host > 0 { self.meter.add(frames: Int(copy.frameLength), at: Double(host) * Self.hostTicksToSeconds) }
        let ageSeconds = host > 0
          ? Double(Int64(mach_absolute_time()) - Int64(host)) * Self.hostTicksToSeconds : 0
        self.onBuffer?(copy, Date().addingTimeInterval(-ageSeconds))
      }
    }
    guard err == noErr, let proc else {
      stop()
      throw CaptureError.start(err)
    }
    procID = proc
    err = AudioDeviceStart(agg, proc)
    guard err == noErr else {
      stop()
      throw CaptureError.start(err)
    }
  }

  func stop() {
    if let procID, aggregateID != kAudioObjectUnknown {
      AudioDeviceStop(aggregateID, procID)
      AudioDeviceDestroyIOProcID(aggregateID, procID)
    }
    procID = nil
    if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
    aggregateID = kAudioObjectUnknown
    if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
    tapID = kAudioObjectUnknown
    lock.withLock { format = nil }
  }

  deinit { stop() }

  // MARK: Helpers

  private static let hostTicksToSeconds: Double = {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return Double(info.numer) / Double(info.denom) / 1e9
  }()

  /// The buffer's memory belongs to Core Audio and is reused: copy it before handing it off.
  static func copy(_ src: UnsafePointer<AudioBufferList>, format: AVAudioFormat) -> AVAudioPCMBuffer? {
    let bytesPerFrame = format.streamDescription.pointee.mBytesPerFrame
    guard src.pointee.mNumberBuffers > 0, bytesPerFrame > 0 else { return nil }
    let frames = src.pointee.mBuffers.mDataByteSize / bytesPerFrame
    guard frames > 0, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
    out.frameLength = frames
    let dst = out.mutableAudioBufferList
    let n = Int(src.pointee.mNumberBuffers)
    let s = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: src))
    let d = UnsafeMutableAudioBufferListPointer(dst)
    guard n == d.count else { return nil }
    for i in 0..<n {
      guard let from = s[i].mData, let to = d[i].mData, s[i].mDataByteSize >= d[i].mDataByteSize else { return nil }
      memcpy(to, from, Int(d[i].mDataByteSize))
    }
    return out
  }

  static func audioObject(forPID pid: pid_t) -> AudioObjectID? {
    var p = pid
    var obj = AudioObjectID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    let err = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr,
                                         UInt32(MemoryLayout<pid_t>.size), &p, &size, &obj)
    return err == noErr && obj != kAudioObjectUnknown ? obj : nil
  }

  private static func defaultOutputUID() -> String? {
    var dev = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr else { return nil }
    var uid: Unmanaged<CFString>?
    size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    addr.mSelector = kAudioDevicePropertyDeviceUID
    guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &uid) == noErr,
      let uid = uid?.takeRetainedValue()
    else { return nil }
    return uid as String
  }
}

/// The rate audio really arrives at: frames received over the time they took, against the rate it's taken to be at.
/// A different (standard) rate, the same over two stretches of a couple of seconds in a row, is `detected`.
struct RateMeter {
  let rate: Double
  private(set) var detected: Double?
  private var windowStart: Double?
  private var windowFrames = 0
  private var last: Double?
  private var candidate: Double?

  static let window: TimeInterval = 2
  static let standard: [Double] = [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000, 88200, 96000, 176400, 192000]

  init(rate: Double) { self.rate = rate }

  /// A buffer of `frames` whose first sample was at `time` (host clock, seconds).
  mutating func add(frames: Int, at time: Double) {
    // A gap (the device stalled, or nothing was delivered) isn't a rate: start measuring again.
    if let last, time - last > 0.5 || time < last { windowStart = nil }
    last = time
    guard let start = windowStart else {
      windowStart = time
      windowFrames = frames
      return
    }
    let elapsed = time - start
    guard elapsed >= Self.window else {
      windowFrames += frames
      return
    }
    // (Frames from the window's first buffer up to this one's first sample, over the time between them.)
    let measured = Double(windowFrames) / elapsed
    windowStart = time
    windowFrames = frames
    guard let nearest = Self.standard.min(by: { abs($0 - measured) < abs($1 - measured) }),
      abs(nearest - measured) / nearest < 0.02
    else { candidate = nil; return }
    if abs(nearest - rate) < 1 {
      candidate = nil
      detected = nil
    } else if candidate == nearest {
      detected = nearest
    } else {
      candidate = nearest
    }
  }
}

/// Which apps are playing audio right now (Core Audio's per-process state, macOS 14+). No
/// permission needed: nothing is captured to read it.
enum AudioActivity {
  struct Snapshot: Sendable {
    var playing: Set<pid_t> = []
    var recording: [AudioProcess] = []
    var voiceProcessed: Set<pid_t> = []
    var input: (uid: String, channels: Int, isBuiltIn: Bool)?
    /// The microphones each recording process records from (their unique IDs; output devices, which a voice
    /// processing app lists too, left out).
    var microphones: [pid_t: [String]] = [:]
    /// The microphone to record when no other app's is followed: the built-in one while the default input is a
    /// Bluetooth headset's (recording from that would drop it into its low-quality call mode); nil, the default.
    var preferredMicrophone: String?
    /// The app each playing process belongs to (its bundle ID): a helper's (Chrome's, Safari's WebKit audio process) is
    /// the app it works for.
    var playingApps: [pid_t: String] = [:]
    /// The same for each recording process.
    var recordingApps: [pid_t: String] = [:]
    /// A Bluetooth microphone (AirPods') is running, which puts the headset in its call mode: the apps recording from
    /// it (bundle IDs; empty if none is known to). nil: none is running.
    var bluetoothMicUsers: [String]?
  }

  static func snapshot(system: Bool, meeting: Bool) -> Snapshot {
    let recording = meeting ? recordingProcesses() : []
    let playing = system ? processes(where: kAudioProcessPropertyIsRunningOutput) : []
    return Snapshot(playing: Set(playing.map(\.pid)), recording: recording,
                    voiceProcessed: Set(recording.filter(usesVoiceProcessing).map(\.pid)),
                    input: meeting ? defaultInput() : nil,
                    microphones: Dictionary(recording.map { ($0.pid, microphones(of: $0)) }, uniquingKeysWith: { a, _ in a }),
                    preferredMicrophone: meeting ? preferredMicrophone() : nil,
                    playingApps: Dictionary(playing.compactMap { p in app(of: p).map { (p.pid, $0) } }, uniquingKeysWith: { a, _ in a }),
                    recordingApps: Dictionary(recording.compactMap { p in app(of: p).map { (p.pid, $0) } }, uniquingKeysWith: { a, _ in a }),
                    bluetoothMicUsers: meeting ? bluetoothMicUsers(recording) : nil)
  }

  /// The apps recording from a running Bluetooth microphone (empty if none is known to), or nil if none is running.
  static func bluetoothMicUsers(_ recording: [AudioProcess]) -> [String]? {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return nil }
    var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devices) == noErr else { return nil }
    let running = devices.filter { d in
      guard [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(transport(of: d)),
        inputChannels(of: d) > 0
      else { return false }
      var on: UInt32 = 0
      var s = UInt32(MemoryLayout<UInt32>.size)
      var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere, mScope: kAudioObjectPropertyScopeGlobal,
                                         mElement: kAudioObjectPropertyElementMain)
      return AudioObjectGetPropertyData(d, &a, 0, nil, &s, &on) == noErr && on != 0
    }.compactMap(uid(of:))
    guard !running.isEmpty else { return nil }
    return Array(Set(recording.filter { !Set(microphones(of: $0)).isDisjoint(with: running) }.map { app(of: $0) ?? "pid \($0.pid)" })).sorted()
  }

  private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t
  /// The process responsible for another (the app that launched a helper or XPC service): what Activity Monitor
  /// and the privacy prompts go by. A private call, looked up once; nil if it's gone.
  private static let responsible: ResponsibleFn? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
    .map { unsafeBitCast($0, to: ResponsibleFn.self) }

  /// The bundle ID of the app a process plays for: the responsible app's, if it's a running app; else the process's
  /// own, as Core Audio has it (a daemon's, say). Nil if neither is known.
  static func app(of process: AudioProcess) -> String? {
    if let owner = responsible?(process.pid), owner > 0,
      let id = NSRunningApplication(processIdentifier: owner)?.bundleIdentifier
    { return id }
    var id: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(process.object, &addr, 0, nil, &size, &id) == noErr,
      let id = id?.takeRetainedValue()
    else { return nil }
    let s = id as String
    return s.isEmpty ? nil : s
  }

  /// The microphone recorded when none is chosen or followed (its unique ID): the Mac's input, or the built-in one
  /// while that's a Bluetooth headset's. Nil if there's none.
  static func automaticMicrophone() -> String? { preferredMicrophone() ?? defaultInput()?.uid }

  /// The built-in microphone while the default input is a Bluetooth one (AirPods), else nil (the default itself).
  static func preferredMicrophone() -> String? {
    var dev = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr,
      dev != kAudioObjectUnknown, [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(transport(of: dev))
    else { return nil }
    addr.mSelector = kAudioHardwarePropertyDevices
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return nil }
    var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devices) == noErr else { return nil }
    return devices.first { transport(of: $0) == kAudioDeviceTransportTypeBuiltIn && inputChannels(of: $0) > 0 }.flatMap(uid(of:))
  }

  /// The connected microphones (unique ID, name), for choosing one in Settings: those with input channels, Opticon's
  /// own and other hidden aggregate devices left out.
  static func microphoneList() -> [(uid: String, name: String, isBuiltIn: Bool)] {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
    var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devices) == noErr else { return [] }
    return devices.filter { inputChannels(of: $0) > 0 && !isHidden($0) }.compactMap { d in
      uid(of: d).map { ($0, name(of: d) ?? $0, transport(of: d) == kAudioDeviceTransportTypeBuiltIn) }
    }
  }

  /// A connected device's name, by its unique ID.
  static func name(uid: String) -> String? { device(uid: uid).flatMap(name(of:)) }

  private static func name(of device: AudioObjectID) -> String? {
    var name: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &name) == noErr, let name = name?.takeRetainedValue() else { return nil }
    return name as String
  }

  private static func isHidden(_ device: AudioObjectID) -> Bool {
    var hidden: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyIsHidden, mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    return AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &hidden) == noErr && hidden != 0
  }

  /// The built-in microphone's unique ID, whatever the default; nil on a Mac without one.
  static func builtInMicrophone() -> String? {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return nil }
    var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devices) == noErr else { return nil }
    return devices.first { transport(of: $0) == kAudioDeviceTransportTypeBuiltIn && inputChannels(of: $0) > 0 }.flatMap(uid(of:))
  }

  private static func transport(of device: AudioObjectID) -> UInt32 {
    var transport: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    _ = AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &transport)
    return transport
  }

  /// The microphones a process records from (unique IDs), not the default one necessarily: a dictation app can be
  /// set to the built-in microphone with headphones as the default.
  static func microphones(of process: AudioProcess) -> [String] {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyDevices, mScope: kAudioObjectPropertyScopeInput,
                                          mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(process.object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
    var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(process.object, &addr, 0, nil, &size, &devices) == noErr else { return [] }
    return devices.filter { inputChannels(of: $0) > 0 }.compactMap(uid(of:))
  }

  static func uid(of device: AudioObjectID) -> String? {
    var uid: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &uid) == noErr,
      let uid = uid?.takeRetainedValue()
    else { return nil }
    return uid as String
  }

  /// The device with this unique ID, if it's connected.
  static func device(uid: String) -> AudioObjectID? {
    var id = AudioObjectID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    var cfUID = uid as CFString
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    let status = withUnsafeMutablePointer(to: &cfUID) { p in
      AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, UInt32(MemoryLayout<CFString>.size), p, &size, &id)
    }
    return status == noErr && id != kAudioObjectUnknown ? id : nil
  }

  /// PIDs of processes currently sending audio to an output device.
  static func playingPIDs() -> Set<pid_t> { Set(processes(where: kAudioProcessPropertyIsRunningOutput).map(\.pid)) }

  /// A process as Core Audio knows it.
  struct AudioProcess: Sendable {
    var pid: pid_t
    var object: AudioObjectID
  }

  /// Processes currently recording from an input device.
  static func recordingProcesses() -> [AudioProcess] { processes(where: kAudioProcessPropertyIsRunningInput) }

  /// Whether a recording process captures with Apple's voice processing (FaceTime, WhatsApp…): such a
  /// process lists an output device among the devices it records from (voice processing listens to
  /// what's played, to cancel it), which an ordinary recorder never does. Observed behaviour, not a
  /// documented API.
  static func usesVoiceProcessing(_ process: AudioProcess) -> Bool {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyDevices, mScope: kAudioObjectPropertyScopeInput,
                                          mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(process.object, &addr, 0, nil, &size) == noErr, size > 0 else { return false }
    var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(process.object, &addr, 0, nil, &size, &devices) == noErr else { return false }
    return devices.contains { inputChannels(of: $0) == 0 }
  }

  /// The default microphone: its ID, how many channels it has right now, and whether it's built in.
  static func defaultInput() -> (uid: String, channels: Int, isBuiltIn: Bool)? {
    var dev = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr,
      dev != kAudioObjectUnknown
    else { return nil }
    var uid: Unmanaged<CFString>?
    size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    addr.mSelector = kAudioDevicePropertyDeviceUID
    guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &uid) == noErr,
      let uid = uid?.takeRetainedValue()
    else { return nil }
    var transport: UInt32 = 0
    size = UInt32(MemoryLayout<UInt32>.size)
    addr.mSelector = kAudioDevicePropertyTransportType
    _ = AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &transport)
    return (uid as String, inputChannels(of: dev), transport == kAudioDeviceTransportTypeBuiltIn)
  }

  private static func inputChannels(of device: AudioObjectID) -> Int {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                          mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(device, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
    let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { raw.deallocate() }
    guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, raw) == noErr else { return 0 }
    return UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
      .reduce(0) { $0 + Int($1.mNumberChannels) }
  }

  /// The name of a process's executable (works for system services, which aren't "running applications").
  static func executableName(_ pid: pid_t) -> String? {
    var buffer = [CChar](repeating: 0, count: 4096)
    guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
    return (String(cString: buffer) as NSString).lastPathComponent
  }

  private static func processes(where flag: AudioObjectPropertySelector) -> [AudioProcess] {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
    var procs = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &procs) == noErr else { return [] }
    var out: [AudioProcess] = []
    for p in procs {
      var running: UInt32 = 0
      var s = UInt32(MemoryLayout<UInt32>.size)
      var a = AudioObjectPropertyAddress(mSelector: flag,
                                         mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
      guard AudioObjectGetPropertyData(p, &a, 0, nil, &s, &running) == noErr, running != 0 else { continue }
      var pid: pid_t = 0
      s = UInt32(MemoryLayout<pid_t>.size)
      a.mSelector = kAudioProcessPropertyPID
      if AudioObjectGetPropertyData(p, &a, 0, nil, &s, &pid) == noErr { out.append(AudioProcess(pid: pid, object: p)) }
    }
    return out
  }
}

/// Core Audio queries may wait on coreaudiod. Never queue another poll behind a stuck one.
final class AudioActivityReader {
  private let worker = BoundedWorker(label: "opticon.audio.activity", qos: .utility)
  private let query: (Bool, Bool) -> AudioActivity.Snapshot

  init(query: @escaping (Bool, Bool) -> AudioActivity.Snapshot = AudioActivity.snapshot) { self.query = query }

  func read(system: Bool, meeting: Bool, timeout: TimeInterval = 1) async -> AudioActivity.Snapshot? {
    await worker.run(timeout: timeout, ifBusy: nil, ifLate: nil) { [query] in query(system, meeting) }
  }
}
