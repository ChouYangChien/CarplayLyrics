import Foundation

struct NowPlaying: Equatable, Sendable {
    let trackID: String
    let title: String
    let artist: String
    let album: String
    let durationMs: Int
    let progressMs: Int
    let isPlaying: Bool
    /// When this sample was received, used to interpolate progress locally.
    let sampledAt: Date
}
