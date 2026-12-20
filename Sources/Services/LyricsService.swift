import Foundation

final class LyricsService {
    static let shared = LyricsService()

    private let session: URLSession
    private var cache: [String: LyricsResult] = [:]

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        session = URLSession(configuration: config)
    }

    func fetchLyrics(for track: Track, completion: @escaping (LyricsResult?) -> Void) {
        if let cached = cache[track.id] {
            DispatchQueue.main.async { completion(cached) }
            return
        }

        var comps = URLComponents(string: "https://lrclib.net/api/get")!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist)
        ]
        if track.durationSeconds > 0 {
            items.append(URLQueryItem(name: "duration", value: "\(Int(track.durationSeconds))"))
        }
        comps.queryItems = items

        guard let url = comps.url else {
            DispatchQueue.main.async { completion(nil) }
            return
        }

        var req = URLRequest(url: url)
        req.setValue("BitChordLegacy/1.0 (iOS 12+)", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self else { return }
            if let data = data,
               let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let result = self.parseLRCLibObject(json) {
                self.cache[track.id] = result
                DispatchQueue.main.async { completion(result) }
                return
            }
            self.searchFallback(for: track, completion: completion)
        }.resume()
    }

    private func searchFallback(for track: Track, completion: @escaping (LyricsResult?) -> Void) {
        var comps = URLComponents(string: "https://lrclib.net/api/search")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: "\(track.title) \(track.artist)")
        ]
        guard let url = comps.url else {
            DispatchQueue.main.async { completion(nil) }
            return
        }

        var req = URLRequest(url: url)
        req.setValue("BitChordLegacy/1.0 (iOS 12+)", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self,
                  let data = data,
                  let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]],
                  let first = arr.first,
                  let result = self.parseLRCLibObject(first) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self.cache[track.id] = result
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    private func parseLRCLibObject(_ json: [String: Any]) -> LyricsResult? {
        if let synced = json["syncedLyrics"] as? String, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = parseLRC(synced)
            if !lines.isEmpty {
                return LyricsResult(lines: lines, isSynced: true, provider: "LRCLIB")
            }
        }
        if let plain = json["plainLyrics"] as? String, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = plain.components(separatedBy: .newlines)
                .map { LyricLine(time: nil, text: $0.trimmingCharacters(in: .whitespaces)) }
                .filter { !$0.text.isEmpty }
            if !lines.isEmpty {
                return LyricsResult(lines: lines, isSynced: false, provider: "LRCLIB")
            }
        }
        return nil
    }

    private func parseLRC(_ raw: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        let regex = try? NSRegularExpression(pattern: "\\[(\\d{1,2}):(\\d{2})(?:\\.(\\d{1,3}))?\\]", options: [])
        for row in raw.components(separatedBy: .newlines) {
            let nsRow = row as NSString
            guard let regex = regex else { continue }
            let matches = regex.matches(in: row, options: [], range: NSRange(location: 0, length: nsRow.length))
            guard let lastMatch = matches.last else { continue }
            let textStart = lastMatch.range.location + lastMatch.range.length
            let text = nsRow.substring(from: textStart).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }

            for m in matches {
                let minStr = nsRow.substring(with: m.range(at: 1))
                let secStr = nsRow.substring(with: m.range(at: 2))
                var frac: Double = 0
                if m.range(at: 3).location != NSNotFound {
                    let fStr = nsRow.substring(with: m.range(at: 3))
                    if fStr.count == 2 {
                        frac = (Double(fStr) ?? 0) / 100.0
                    } else if fStr.count == 3 {
                        frac = (Double(fStr) ?? 0) / 1000.0
                    } else {
                        frac = (Double(fStr) ?? 0) / 10.0
                    }
                }
                let time = (Double(minStr) ?? 0) * 60.0 + (Double(secStr) ?? 0) + frac
                lines.append(LyricLine(time: time, text: text))
            }
        }
        return lines.sorted { ($0.time ?? 0) < ($1.time ?? 0) }
    }
}
