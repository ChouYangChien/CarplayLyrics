import AVFoundation
import Foundation

/// Keeps the app process alive while the phone is locked or another app
/// is in front, by looping a silent audio file in the background.
/// Without this iOS suspends the app within seconds, the lyric clock
/// stops, and the Live Activity freezes after a few lines.
/// The session mixes with Spotify's audio and makes no sound; it does
/// cost some battery, so it can be turned off in settings.
final class BackgroundKeepAlive {
    private var player: AVAudioPlayer?
    private var observer: NSObjectProtocol?
    var isPlaying: Bool { player?.isPlaying ?? false }

    func start() {
        guard player == nil else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, options: [.mixWithOthers])
            try session.setActive(true)
            let player = try AVAudioPlayer(data: Self.silentWAV())
            player.numberOfLoops = -1
            player.volume = 1
            player.prepareToPlay()
            player.play()
            self.player = player
            // Restart after interruptions (calls, Siri, route changes)
            // that deactivate the session and would let iOS suspend us.
            if observer == nil {
                observer = NotificationCenter.default.addObserver(
                    forName: AVAudioSession.interruptionNotification,
                    object: nil, queue: .main
                ) { [weak self] note in
                    guard let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                          AVAudioSession.InterruptionType(rawValue: type) == .ended
                    else { return }
                    guard !UserDefaults.standard.bool(forKey: "syncStopped") else { return }
                    self?.player = nil
                    self?.start()
                }
            }
        } catch {
            player = nil
        }
    }

    /// Called regularly; revives playback if the system stopped it.
    func ensurePlaying() {
        if player?.isPlaying != true {
            player = nil
            start()
        }
    }

    func stop() {
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// One second of 8 kHz 16-bit mono silence as a WAV file.
    private static func silentWAV() -> Data {
        let sampleRate = 8000
        let dataSize = sampleRate * 2
        var data = Data()
        func append(_ string: String) { data.append(string.data(using: .ascii)!) }
        func append32(_ value: UInt32) { var v = value.littleEndian; data.append(Data(bytes: &v, count: 4)) }
        func append16(_ value: UInt16) { var v = value.littleEndian; data.append(Data(bytes: &v, count: 2)) }
        append("RIFF"); append32(UInt32(36 + dataSize)); append("WAVE")
        append("fmt "); append32(16); append16(1); append16(1)
        append32(UInt32(sampleRate)); append32(UInt32(sampleRate * 2)); append16(2); append16(16)
        append("data"); append32(UInt32(dataSize))
        // Near-silent 30 Hz tone (about -66 dB): inaudible, but a real
        // signal. Pure digital silence at volume 0 can be treated by
        // iOS as not actually playing audio, letting it suspend the app.
        for i in 0..<sampleRate {
            let sample = Int16(16 * sin(2 * Double.pi * 30 * Double(i) / Double(sampleRate)))
            var v = sample.littleEndian
            data.append(Data(bytes: &v, count: 2))
        }
        return data
    }
}
