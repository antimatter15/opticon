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
  private let queue = DispatchQueue(label: "opticon.audio.capture", qos: .userInitiated)

  var isRunning: Bool { procID != nil }

  enum CaptureError: Error { case tap(OSStatus), aggregate(OSStatus), format, start(OSStatus) }

  /// Starts capturing everything except the processes with these PIDs (Opticon is always left out).
  func start(excludingPIDs: Set<pid_t>) throws {
    guard !isRunning else { return }
    var exclude = excludingPIDs
    exclude.insert(ProcessInfo.processInfo.processIdentifier)
    let excluded = exclude.compactMap(Self.audioObject(forPID:))

    let desc = CATapDescription(monoGlobalTapButExcludeProcesses: excluded)
    desc.uuid = UUID()
    desc.isPrivate = true
    desc.muteBehavior = .unmuted
    var tap = AudioObjectID(kAudioObjectUnknown)
    var err = AudioHardwareCreateProcessTap(desc, &tap)
    guard err == noErr else { throw CaptureError.tap(err) }
    tapID = tap

    // A private aggregate device with the tap as its input; its IO proc receives the audio.
    let outputUID = Self.defaultOutputUID() ?? ""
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
    guard AudioObjectGetPropertyData(tap, &addr, 0, nil, &size, &asbd) == noErr,
      let fmt = AVAudioFormat(streamDescription: &asbd)
    else {
      stop()
      throw CaptureError.format
    }
    format = fmt

    var proc: AudioDeviceIOProcID?
    err = AudioDeviceCreateIOProcIDWithBlock(&proc, agg, queue) { [weak self] _, input, inputTime, _, _ in
      guard let self, let format = self.format,
        let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input, deallocator: nil)
      else { return }
      // Host time of the first sample → wall clock.
      let host = inputTime.pointee.mHostTime
      let ageSeconds = host > 0
        ? Double(Int64(mach_absolute_time()) - Int64(host)) * Self.hostTicksToSeconds : 0
      guard let copy = Self.copy(buffer) else { return }
      self.onBuffer?(copy, Date().addingTimeInterval(-ageSeconds))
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
    format = nil
  }

  deinit { stop() }

  // MARK: Helpers

  private static let hostTicksToSeconds: Double = {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return Double(info.numer) / Double(info.denom) / 1e9
  }()

  /// The buffer's memory belongs to Core Audio and is reused: copy it before handing it off.
  private static func copy(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    guard let out = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength) else { return nil }
    out.frameLength = b.frameLength
    let src = b.audioBufferList, dst = out.mutableAudioBufferList
    let n = Int(src.pointee.mNumberBuffers)
    let s = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: src))
    let d = UnsafeMutableAudioBufferListPointer(dst)
    for i in 0..<min(n, d.count) {
      guard let from = s[i].mData, let to = d[i].mData else { continue }
      memcpy(to, from, Int(min(s[i].mDataByteSize, d[i].mDataByteSize)))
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
    var uid: CFString = "" as CFString
    size = UInt32(MemoryLayout<CFString>.size)
    addr.mSelector = kAudioDevicePropertyDeviceUID
    guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &uid) == noErr else { return nil }
    return uid as String
  }
}

/// Which apps are playing audio right now (Core Audio's per-process state, macOS 14+). No
/// permission needed: nothing is captured to read it.
enum AudioActivity {
  /// PIDs of processes currently sending audio to an output device.
  static func playingPIDs() -> Set<pid_t> { pids(where: kAudioProcessPropertyIsRunningOutput) }

  /// PIDs of processes currently recording from an input device (e.g. a call app using the microphone).
  static func recordingPIDs() -> Set<pid_t> { pids(where: kAudioProcessPropertyIsRunningInput) }

  private static func pids(where flag: AudioObjectPropertySelector) -> Set<pid_t> {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
    var procs = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &procs) == noErr else { return [] }
    var out = Set<pid_t>()
    for p in procs {
      var running: UInt32 = 0
      var s = UInt32(MemoryLayout<UInt32>.size)
      var a = AudioObjectPropertyAddress(mSelector: flag,
                                         mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
      guard AudioObjectGetPropertyData(p, &a, 0, nil, &s, &running) == noErr, running != 0 else { continue }
      var pid: pid_t = 0
      s = UInt32(MemoryLayout<pid_t>.size)
      a.mSelector = kAudioProcessPropertyPID
      if AudioObjectGetPropertyData(p, &a, 0, nil, &s, &pid) == noErr { out.insert(pid) }
    }
    return out
  }
}
