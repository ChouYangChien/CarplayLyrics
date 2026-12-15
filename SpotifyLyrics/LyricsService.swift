import Foundation

/// Spotify's Web API has no lyrics endpoint, so synced lyrics come from
/// LRCLIB (https://lrclib.net), a free, keyless, community lyrics database.
/// Coverage is not guaranteed for every track.
actor LyricsService {
    private var cache: [String: [LyricLine]] = [:]

    func clearCache(for trackID: String) { cache[trackID] = nil }

    func lyrics(for track: NowPlaying) async -> [LyricLine] {
        if let cached = cache[track.trackID] { return cached }

        var lines = await fetchExact(track) ?? []
        if lines.isEmpty {
            lines = await fetchSearch(track) ?? []
        }
        // Cache misses too, so a track without lyrics is not re-queried every poll.
        cache[track.trackID] = lines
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
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist.components(separatedBy: ", ").first ?? track.artist),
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
