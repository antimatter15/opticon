import AVFoundation
import CoreAudio
import XCTest

@testable import Opticon

final class MicrophoneCaptureTests: XCTestCase {
  private func asbd(channels: UInt32, interleaved: Bool) -> AudioStreamBasicDescription {
    AudioStreamBasicDescription(
      mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM,
      mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | (interleaved ? 0 : kAudioFormatFlagIsNonInterleaved),
      mBytesPerPacket: 4 * (interleaved ? channels : 1), mFramesPerPacket: 1, mBytesPerFrame: 4 * (interleaved ? channels : 1),
      mChannelsPerFrame: channels, mBitsPerChannel: 32, mReserved: 0)
  }

  /// A device's interleaved stream comes out as separate channels, in order.
  func testInterleavedStreamIsSplitIntoChannels() throws {
    var samples: [Float] = [1, -1, 2, -2, 3, -3]  // 3 frames, 2 channels
    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
    let out = try samples.withUnsafeMutableBytes { raw -> AVAudioPCMBuffer in
      var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(raw.count), mData: raw.baseAddress))
      return try XCTUnwrap(MicrophoneCapture.deinterleaved(&list, from: asbd(channels: 2, interleaved: true), to: format))
    }
    XCTAssertEqual(out.frameLength, 3)
    let data = try XCTUnwrap(out.floatChannelData)
    XCTAssertEqual((0..<3).map { data[0][$0] }, [1, 2, 3])
    XCTAssertEqual((0..<3).map { data[1][$0] }, [-1, -2, -3])
  }

  /// A mono microphone (the built-in one) comes through as it is.
  func testMonoStreamComesThrough() throws {
    var samples: [Float] = [0.5, 0.25, -0.5, 0]
    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1))
    let out = try samples.withUnsafeMutableBytes { raw -> AVAudioPCMBuffer in
      var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(raw.count), mData: raw.baseAddress))
      return try XCTUnwrap(MicrophoneCapture.deinterleaved(&list, from: asbd(channels: 1, interleaved: false), to: format))
    }
    XCTAssertEqual(out.frameLength, 4)
    XCTAssertEqual((0..<4).map { out.floatChannelData![0][$0] }, [0.5, 0.25, -0.5, 0])
  }

  /// The built-in microphone's format is one the capture reads (32-bit float), so it can be recorded directly.
  func testBuiltInMicrophoneFormatIsReadable() throws {
    guard let uid = AudioActivity.builtInMicrophoneForTesting(), let device = AudioActivity.device(uid: uid) else {
      throw XCTSkip("no built-in microphone")
    }
    let f = try XCTUnwrap(MicrophoneCapture.inputFormat(of: device))
    XCTAssertEqual(f.mFormatID, kAudioFormatLinearPCM)
    XCTAssertNotEqual(f.mFormatFlags & kAudioFormatFlagIsFloat, 0)
    XCTAssertEqual(f.mBitsPerChannel, 32)
  }

  /// Tooltips, hover cards and other popups don't count as browser windows to check for private ones.
  func testSmallBrowserWindowsArentChecked() {
    XCTAssertFalse(IncognitoMonitor.couldBeBrowsingWindow(CGSize(width: 617, height: 22)), "a tooltip")
    XCTAssertFalse(IncognitoMonitor.couldBeBrowsingWindow(CGSize(width: 1920, height: 38)), "a strip")
    XCTAssertFalse(IncognitoMonitor.couldBeBrowsingWindow(CGSize(width: 64, height: 64)))
    XCTAssertTrue(IncognitoMonitor.couldBeBrowsingWindow(CGSize(width: 500, height: 500)))
    XCTAssertTrue(IncognitoMonitor.couldBeBrowsingWindow(CGSize(width: 1920, height: 1205)))
  }
}
