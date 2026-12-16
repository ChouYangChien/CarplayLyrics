import Foundation

/// Spotify's Web API has no lyrics endpoint, so synced lyrics come from
/// LRCLIB (https://lrclib.net), a free, keyless, community lyrics database.
/// Coverage is not guaranteed for every track.
actor LyricsService {
    private var cache: [String: [LyricLine]] = [:]

    func clearCache(for trackID: String) { cache[trackID] = nil }

    func lyrics(for track: NowPlaying) async -> [LyricLine] {
        if let cached = cache[track.trackID] { return cached }

        // Priority: LRCLIB exact, then NetEase, then relaxed LRCLIB search.
        var lines = await fetchExact(track) ?? []
        if lines.isEmpty {
            lines = await fetchNetEase(track) ?? []
        }
        if lines.isEmpty {
            lines = await fetchSearch(track) ?? []
        }
        // Only cache hits: a transient network failure must not be
        // remembered as "no lyrics" for this track.
        if !lines.isEmpty { cache[track.trackID] = lines }
        return lines
    }

    private struct Record: Decodable {
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let instrumental: Bool?
        let syncedLyrics: String?
    }

    private func fetchExact(_ track: NowPlaying) async -> [LyricLine]? {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        components.queryItems = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist.components(separatedBy: ", ").first ?? track.artist),
            URLQueryItem(name: "album_name", value: track.album),
            URLQueryItem(name: "duration", value: String(track.durationMs / 1000)),
        ]
        guard let url = components.url,
              let record = await get(url, as: Record.self),
              let synced = record.syncedLyrics
        else { return nil }
        let lines = LRCParser.parse(synced)
        return lines.isEmpty ? nil : lines
    }

    private func fetchSearch(_ track: NowPlaying) async -> [LyricLine]? {
        var components = URLComponents(string: "https://lrclib.net/api/search")!
        components.queryItems = [
            // Relaxed: title only, best duration match wins.
            URLQueryItem(name: "track_name", value: track.title),
        ]
        guard let url = components.url,
              let records = await get(url, as: [Record].self)
        else { return nil }

        let targetDuration = Double(track.durationMs) / 1000
        let best = records
            .filter { !($0.syncedLyrics ?? "").isEmpty }
            .min { lhs, rhs in
                abs((lhs.duration ?? 0) - targetDuration) < abs((rhs.duration ?? 0) - targetDuration)
            }
        guard let synced = best?.syncedLyrics else { return nil }
        let lines = LRCParser.parse(synced)
        return lines.isEmpty ? nil : lines
    }

    // MARK: NetEase (backup source, unofficial endpoint)

    private struct NetEaseSearch: Decodable {
        struct Result: Decodable { let songs: [Song]? }
        struct Song: Decodable {
            let id: Int
            let name: String
            let duration: Int
        }
        let result: Result?
    }

    private struct NetEaseLyric: Decodable {
        struct LRC: Decodable { let lyric: String? }
        let lrc: LRC?
    }

    private func fetchNetEase(_ track: NowPlaying) async -> [LyricLine]? {
        var components = URLComponents(string: "https://music.163.com/api/search/get")!
        components.queryItems = [
            URLQueryItem(name: "s", value: "\(track.title) \(track.artist.components(separatedBy: ", ").first ?? track.artist)"),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "5"),
        ]
        guard let url = components.url,
              let search = await getNetEase(url, as: NetEaseSearch.self),
              let songs = search.result?.songs, !songs.isEmpty
        else { return nil }
        let best = songs.min { abs($0.duration - track.durationMs) < abs($1.duration - track.durationMs) }!
        guard abs(best.duration - track.durationMs) < 15000 else { return nil }

        var lyricComponents = URLComponents(string: "https://music.163.com/api/song/lyric")!
        lyricComponents.queryItems = [
            URLQueryItem(name: "id", value: String(best.id)),
            URLQueryItem(name: "lv", value: "1"),
            URLQueryItem(name: "kv", value: "1"),
            URLQueryItem(name: "tv", value: "-1"),
        ]
        guard let lyricURL = lyricComponents.url,
              let lyric = await getNetEase(lyricURL, as: NetEaseLyric.self),
              let text = lyric.lrc?.lyric
        else { return nil }
        let lines = LRCParser.parse(text)
        return lines.isEmpty ? nil : lines
    }

    private func getNetEase<T: Decodable>(_ url: URL, as type: T.Type) async -> T? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        request.setValue("https://music.163.com", forHTTPHeaderField: "Referer")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func get<T: Decodable>(_ url: URL, as type: T.Type) async -> T? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        // LRCLIB asks clients to identify themselves.
        request.setValue("SpotifyLyrics/1.0 (personal iOS app)", forHTTPHeaderField: "Lrclib-Client")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
