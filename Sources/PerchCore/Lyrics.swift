import Foundation

/// Lyrics with a time for each line, in the common LRC format: "[01:23.45] words".
public struct Lyrics: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public var time: TimeInterval
        public var text: String
    }

    public let lines: [Line]

    public init?(lrc: String) {
        var found: [Line] = []
        for row in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(row)
            var times: [TimeInterval] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                if let time = Self.time(rest[rest.index(after: rest.startIndex)..<close]) { times.append(time) }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            found += times.map { Line(time: $0, text: text) }
        }
        guard !found.isEmpty else { return nil }
        lines = found.sorted { $0.time < $1.time }
    }

    public func line(at position: TimeInterval) -> String? {
        lines.last { $0.time <= position }?.text
    }

    private static func time(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) else { return nil }
        return minutes * 60 + seconds
    }

    /// Asks lrclib.net, a free lyrics service that needs no account.
    public static func searchURL(for track: NowPlaying) -> URL? {
        var parts = URLComponents(string: "https://lrclib.net/api/get")
        parts?.queryItems = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "album_name", value: track.album),
            URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))),
        ]
        return parts?.url
    }

    public static func decode(_ data: Data) -> Lyrics? {
        struct Response: Decodable { var syncedLyrics: String? }
        return (try? JSONDecoder().decode(Response.self, from: data))?.syncedLyrics.flatMap(Lyrics.init(lrc:))
    }
}
