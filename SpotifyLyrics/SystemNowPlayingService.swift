import Foundation

/// Reads the system-wide Now Playing info (whatever app is playing,
/// e.g. Spotify) through the private MediaRemote framework, loaded at
/// runtime. This needs no Spotify account, no Premium and no Client ID.
/// It is not App Store-safe, which is fine for SideStore distribution.
/// Whether iOS still returns data to an unentitled app is verified on
/// device: `lastDiagnostic` describes what the system handed back.
final class SystemNowPlayingService {
    private typealias GetInfoFunction = @convention(c) (
        DispatchQueue, @escaping ([String: Any]?) -> Void
    ) -> Void

    private var getInfo: GetInfoFunction?
    private(set) var lastDiagnostic = "尚未讀取系統 Now Playing"

    init() {
        let path = "/System/Library/PrivateFrameworks/MediaRemote.framework"
        guard let bundle = CFBundleCreate(
            kCFAllocatorDefault, URL(fileURLWithPath: path) as CFURL
        ) else {
            lastDiagnostic = "找不到 MediaRemote framework"
            return
        }
        guard let pointer = CFBundleGetFunctionPointerForName(
            bundle, "MRMediaRemoteGetNowPlayingInfo" as CFString
        ) else {
            lastDiagnostic = "MediaRemote 沒有 MRMediaRemoteGetNowPlayingInfo"
            return
        }
        getInfo = unsafeBitCast(pointer, to: GetInfoFunction.self)
    }

    /// Returns the current track, or nil when nothing is playing or the
    /// system withholds the info from this app.
    func currentlyPlaying() async -> NowPlaying? {
        guard let getInfo else { return nil }
        let info: [String: Any]? = await withCheckedContinuation { continuation in
            getInfo(DispatchQueue.main) { dict in
                continuation.resume(returning: dict)
            }
        }
        guard let info, !info.isEmpty else {
            lastDiagnostic = "系統沒有回傳 Now Playing 資訊（可能被 iOS 擋下，或目前沒有播放）"
            return nil
        }
        func string(_ key: String) -> String? {
            info["kMRMediaRemoteNowPlayingInfo\(key)"] as? String
        }
        func number(_ key: String) -> Double? {
            (info["kMRMediaRemoteNowPlayingInfo\(key)"] as? NSNumber)?.doubleValue
        }
        guard let title = string("Title"), !title.isEmpty else {
            lastDiagnostic = "系統有回傳資料（\(info.count) 個欄位）但沒有歌名"
            return nil
        }
        let artist = string("Artist") ?? ""
        let album = string("Album") ?? ""
        let duration = number("Duration") ?? 0
        let rate = number("PlaybackRate") ?? 0
        var elapsed = number("ElapsedTime") ?? 0
        if let timestamp = info["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date, rate > 0 {
            elapsed += Date().timeIntervalSince(timestamp) * rate
        }
        lastDiagnostic = "已讀到系統 Now Playing"
        return NowPlaying(
            trackID: "system:\(title)|\(artist)|\(album)",
            title: title,
            artist: artist,
            album: album,
            durationMs: Int(duration * 1000),
            progressMs: Int(max(elapsed, 0) * 1000),
            isPlaying: rate > 0,
            sampledAt: Date()
        )
    }
}
