import AVFoundation
import Foundation

// The microphone with Apple's voice processing on, as a separate process, for calls in apps that
// use voice processing themselves (FaceTime, WhatsApp…). While such an app holds the built-in
// microphone, macOS gives everyone capturing it the ordinary way near-silence; capturing with voice
// processing too gets the voice. It can't be done inside Opticon: voice processing there silences
// its own system audio tap. Opticon starts this only when the calling app already uses voice
// processing (turning it on beside an app that doesn't can break that app's microphone).
//
// Writes frames to stdout (see `MicHelperStream` in Opticon, which reads them):
//   UInt32 sample count · Float64 sample rate · Float64 Unix time of the first sample · Float32 samples (mono)
// Exits when stdin closes, i.e. when Opticon stops it or is gone.

let engine = AVAudioEngine()
let input = engine.inputNode
do {
  try input.setVoiceProcessingEnabled(true)
} catch {
  FileHandle.standardError.write("voice processing unavailable: \(error)\n".data(using: .utf8)!)
  exit(2)
}
// Other audio (the call itself) is turned down as little as macOS allows.
input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)

let format = input.outputFormat(forBus: 0)
guard format.sampleRate > 0, format.channelCount > 0 else {
  FileHandle.standardError.write("invalid microphone format: \(format.sampleRate) Hz, \(format.channelCount) ch\n".data(using: .utf8)!)
  exit(3)
}
let out = FileHandle.standardOutput
let writing = DispatchQueue(label: "opticon.michelper.write")

// With voice processing the format has several channels (input and output together); the voice is the first.
input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, when in
  guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return }
  let age = when.isHostTimeValid
    ? AVAudioTime.seconds(forHostTime: mach_absolute_time()) - AVAudioTime.seconds(forHostTime: when.hostTime) : 0
  var count = UInt32(buffer.frameLength)
  var rate = Float64(buffer.format.sampleRate)
  var time = Float64(Date().timeIntervalSince1970 - max(0, age))
  var frame = Data(capacity: 20 + Int(count) * 4)
  withUnsafeBytes(of: &count) { frame.append(contentsOf: $0) }
  withUnsafeBytes(of: &rate) { frame.append(contentsOf: $0) }
  withUnsafeBytes(of: &time) { frame.append(contentsOf: $0) }
  if buffer.format.isInterleaved && buffer.format.channelCount > 1 {
    let stride = Int(buffer.format.channelCount)
    let src = channels[0]
    var mono = [Float](repeating: 0, count: Int(count))
    for i in 0..<Int(count) { mono[i] = src[i * stride] }
    mono.withUnsafeBufferPointer { frame.append($0) }
  } else {
    frame.append(UnsafeBufferPointer(start: channels[0], count: Int(count)))
  }
  writing.async {
    // Opticon went away mid-write: nothing left to do.
    do { try out.write(contentsOf: frame) } catch { exit(0) }
  }
}

signal(SIGPIPE, SIG_IGN)
do {
  engine.prepare()
  try engine.start()
} catch {
  FileHandle.standardError.write("couldn't start the microphone: \(error)\n".data(using: .utf8)!)
  exit(3)
}

// Wait for stdin to close.
while !FileHandle.standardInput.availableData.isEmpty {}
input.removeTap(onBus: 0)
engine.stop()
exit(0)
