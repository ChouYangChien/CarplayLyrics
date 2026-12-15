import Foundation

struct LyricLine: Identifiable, Equatable, Sendable {
    var id: Double { startTime }
    /// Seconds from the start of the track.
    let startTime: Double
    let text: String
}

enum LRCParser {
    /// Parses LRC text such as `[01:23.45] lyric` or `[01:23] lyric`.
    /// A line may carry several timestamps; each becomes its own entry.
    static func parse(_ lrc: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        // [mm:ss], [mm:ss.xx] or [mm:ss.xxx]
        let pattern = #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        for rawLine in lrc.components(separatedBy: .newlines) {
            let nsLine = rawLine as NSString
            let matches = regex.matches(in: rawLine, range: NSRange(location: 0, length: nsLine.length))
            guard let last = matches.last else { continue }

            let text = nsLine.substring(from: last.range.location + last.range.length)
                .trimmingCharacters(in: .whitespaces)

            for match in matches {
                guard match.numberOfRanges >= 3,
                      let minutes = Double(nsLine.substring(with: match.range(at: 1))),
                      let seconds = Double(nsLine.substring(with: match.range(at: 2)))
                else { continue }

                var fraction = 0.0
                if match.numberOfRanges >= 4, match.range(at: 3).location != NSNotFound {
                    let digits = nsLine.substring(with: match.range(at: 3))
                    if let value = Double(digits) {
                        fraction = value / pow(10.0, Double(digits.count))
                    }
                }
                lines.append(LyricLine(startTime: minutes * 60 + seconds + fraction, text: text))
            }
        }
        return lines.sorted { $0.startTime < $1.startTime }
    }

    /// Index of the line that should be on screen at `time`, or nil before the first line.
    static func currentIndex(in lines: [LyricLine], at time: Double) -> Int? {
        guard !lines.isEmpty, time >= lines[0].startTime else { return nil }
        var low = 0
        var high = lines.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if lines[mid].startTime <= time {
                low = mid
            } else {
                high = mid - 1
            }
        }
        return low
    }
}
