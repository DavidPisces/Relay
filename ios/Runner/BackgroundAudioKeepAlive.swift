import AVFoundation
import UIKit

/// Keeps the process scheduled while a photo batch is running.
///
/// A background `URLSession` keeps *transferring* after the app is suspended,
/// but this process is the session's delegate: saving to Photos, starting the
/// next photo and updating the Live Activity all need CPU. iOS only grants that
/// to a suspended app in short wake-ups, so a long import used to stall between
/// them.
///
/// An active `.playback` audio session is the one background mode that keeps a
/// process running indefinitely, so this plays an inaudible stream while a
/// batch has work and stops as soon as it does not. `mixWithOthers` keeps the
/// user's own audio untouched and no Now Playing info is published, so nothing
/// shows up as a playing track.
///
/// App Store review can object to using background audio for anything but audio
/// playback (Guideline 2.5.4); this build is for direct installs.
final class BackgroundAudioKeepAlive {
  static let shared = BackgroundAudioKeepAlive()

  private var player: AVAudioPlayer?
  private var active = false
  private var interruptionObserver: NSObjectProtocol?
  private var resetObserver: NSObjectProtocol?

  private init() {
    let center = NotificationCenter.default
    interruptionObserver = center.addObserver(
      forName: AVAudioSession.interruptionNotification,
      object: nil,
      queue: .main
    ) { [weak self] note in
      self?.handleInterruption(note)
    }
    resetObserver = center.addObserver(
      forName: AVAudioSession.mediaServicesWereResetNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      guard let self, self.active else { return }
      self.player = nil
      self.startPlayback()
    }
  }

  deinit {
    let center = NotificationCenter.default
    if let interruptionObserver { center.removeObserver(interruptionObserver) }
    if let resetObserver { center.removeObserver(resetObserver) }
  }

  var isRunning: Bool { active }

  /// Starts (or transparently resumes) the silent loop. Safe to call often:
  /// every pump and every background wake does.
  func begin() {
    guard !active else { return }
    active = true
    startPlayback()
  }

  func end() {
    guard active else { return }
    active = false
    player?.stop()
    player = nil
    try? AVAudioSession.sharedInstance().setActive(
      false,
      options: [.notifyOthersOnDeactivation]
    )
  }

  // MARK: - Playback

  private func startPlayback() {
    let session = AVAudioSession.sharedInstance()
    do {
      // `.mixWithOthers` means the user can keep their music playing; it also
      // stops this from stealing the audio route from another app.
      try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
      try session.setActive(true)
    } catch {
      // Without the session there is no keep-alive; the batch still runs on
      // the background URLSession's own wake-ups.
      active = false
      return
    }

    if player == nil {
      guard let data = Self.keepAliveWAV() else {
        active = false
        return
      }
      player = try? AVAudioPlayer(data: data)
      player?.numberOfLoops = -1
      player?.volume = 1.0
    }
    player?.prepareToPlay()
    player?.play()
  }

  private func handleInterruption(_ note: Notification) {
    guard active, let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
      let type = AVAudioSession.InterruptionType(rawValue: raw)
    else { return }
    switch type {
    case .began:
      // A call or alarm owns the session; the batch waits for it to end.
      player?.pause()
    case .ended:
      startPlayback()
    @unknown default:
      break
    }
  }

  // MARK: - Inaudible stream

  /// One second of mono 16-bit samples that toggle between +1 and −1 LSB.
  ///
  /// That is a 22 kHz square at about −90 dBFS: below the noise floor of any
  /// playback chain, and a *non-zero* stream, which matters because some iOS
  /// versions deactivate an audio session whose samples are all digital zero
  /// and stop scheduling the app again. Generating it in memory keeps the
  /// bundle free of an audio file that would look like a sound asset.
  private static func keepAliveWAV(seconds: Int = 1, sampleRate: Int = 44_100) -> Data? {
    let channels = 1
    let bitsPerSample = 16
    let byteRate = sampleRate * channels * bitsPerSample / 8
    let blockAlign = channels * bitsPerSample / 8
    let dataSize = byteRate * seconds

    var data = Data()
    func append(_ text: String) { data.append(contentsOf: Array(text.utf8)) }
    func append32(_ value: Int) {
      var little = UInt32(value).littleEndian
      withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }
    func append16(_ value: Int) {
      var little = UInt16(value).littleEndian
      withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }

    append("RIFF")
    append32(36 + dataSize)
    append("WAVE")
    append("fmt ")
    append32(16)          // PCM header size
    append16(1)           // PCM
    append16(channels)
    append32(sampleRate)
    append32(byteRate)
    append16(blockAlign)
    append16(bitsPerSample)
    append("data")
    append32(dataSize)
    var frame = Data(capacity: dataSize)
    for index in 0..<(dataSize / 2) {
      let sample = Int16(index.isMultiple(of: 2) ? 1 : -1)
      withUnsafeBytes(of: sample.littleEndian) { frame.append(contentsOf: $0) }
    }
    data.append(frame)
    return data
  }
}
