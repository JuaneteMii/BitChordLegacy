import Foundation

/// Built-in JioSaavn 320 kbps AAC addon service (BitChord-style high-quality source),
/// with smart title/artist/duration matching and dual endpoint fallback.
final class JioSaavnService {
    static let shared = JioSaavnService()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 3.0
        config.timeoutIntervalForResource = 4.0
        session = URLSession(configuration: config)
    }

    func resolveStream(for track: Track, quality: AudioQualityPreference, completion: @escaping (ResolvedStream?) -> Void) {
        let query = "\(track.title) \(track.artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed), !encoded.isEmpty else {
            completion(nil)
            return
        }

        let primaryURL = URL(string: "https://saavn.sumit.co/api/search/songs?query=\(encoded)&limit=6")!
        let fallbackURL = URL(string: "https://jiosaavn-api-privatecvc2.vercel.app/search/songs?query=\(encoded)&limit=6")!

        queryEndpoint(url: primaryURL, for: track, quality: quality) { [weak self] stream, reachedServer in
            if let stream = stream {
                DispatchQueue.main.async { completion(stream) }
                return
            }
            // Only query the backup mirror if the primary server failed/timed out (not if the song simply isn't on JioSaavn!)
            if reachedServer {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self?.queryEndpoint(url: fallbackURL, for: track, quality: quality) { fallbackStream, _ in
                DispatchQueue.main.async { completion(fallbackStream) }
            }
        }
    }

    func search(query: String, completion: @escaping ([Track]) -> Void) {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed), !encoded.isEmpty,
              let url = URL(string: "https://jiosaavn-api-privatecvc2.vercel.app/search/songs?query=\(encoded)&limit=12") else {
            DispatchQueue.main.async { completion([]) }
            return
        }

        session.dataTask(with: url) { [weak self] data, _, _ in
            guard let self = self,
                  let data = data,
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let dataObj = json["data"] as? [String: Any],
                  let results = dataObj["results"] as? [[String: Any]] else {
                DispatchQueue.main.async { completion([]) }
                return
            }

            let tracks: [Track] = results.compactMap { item in
                guard let id = item["id"] as? String,
                      let rawName = item["name"] as? String,
                      let streamInfo = self.pickBestDownloadURL(from: item, quality: LibraryStore.shared.audioQuality) else {
                    return nil
                }
                let title = self.decodeHTMLEntities(rawName)
                let artist = self.decodeHTMLEntities(self.extractArtist(from: item))
                let dur = self.extractDuration(from: item)
                let art = self.extractBestArtwork(from: item)
                return Track(
                    id: "jiosaavn:\(id)",
                    title: title,
                    artist: artist.isEmpty ? "JioSaavn" : artist,
                    durationSeconds: dur,
                    artworkURLString: art,
                    source: .jioSaavn,
                    directStreamURLString: streamInfo.url.absoluteString,
                    qualityLabel: streamInfo.label
                )
            }
            DispatchQueue.main.async { completion(tracks) }
        }.resume()
    }

    private func queryEndpoint(url: URL, for track: Track, quality: AudioQualityPreference, completion: @escaping (ResolvedStream?, Bool) -> Void) {
        session.dataTask(with: url) { [weak self] data, response, _ in
            let httpOK = (response as? HTTPURLResponse)?.statusCode == 200
            guard let self = self,
                  let data = data,
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let dataObj = json["data"] as? [String: Any],
                  let results = dataObj["results"] as? [[String: Any]] else {
                completion(nil, httpOK)
                return
            }
            guard !results.isEmpty else {
                completion(nil, true)
                return
            }

            let targetTitle = self.normalize(track.title)
            let targetArtist = self.normalize(track.artist)

            var bestItem: [String: Any]?
            var bestScore = -1000

            for item in results {
                guard let rawName = item["name"] as? String else { continue }
                let candTitle = self.normalize(self.decodeHTMLEntities(rawName))
                let candArtist = self.normalize(self.decodeHTMLEntities(self.extractArtist(from: item)))
                let candDur = self.extractDuration(from: item)

                var score = 0
                if candTitle == targetTitle {
                    score += 100
                } else if candTitle.contains(targetTitle) || targetTitle.contains(candTitle) {
                    score += 65
                } else {
                    continue
                }

                // Penalize unwanted remix/nightcore/instrumental mismatches unless requested
                for badWord in ["nightcore", "8d", "slowed", "reverb", "techno", "karaoke", "instrumental", "ringtone", "lofi"] {
                    if candTitle.contains(badWord) && !targetTitle.contains(badWord) {
                        score -= 90
                    }
                }

                if !targetArtist.isEmpty {
                    let firstArtistWord = targetArtist.split(separator: " ").first.map(String.init) ?? targetArtist
                    if candArtist.contains(targetArtist) || targetArtist.contains(candArtist) {
                        score += 50
                    } else if candArtist.contains(firstArtistWord) {
                        score += 25
                    } else {
                        score -= 30
                    }
                }

                if track.durationSeconds > 10 && candDur > 10 {
                    let diff = abs(track.durationSeconds - candDur)
                    if diff <= 5 { score += 30 }
                    else if diff <= 15 { score += 10 }
                    else if diff > 35 { score -= 50 }
                }

                if score > bestScore {
                    bestScore = score
                    bestItem = item
                }
            }

            // Require a confident match so we don't play wrong songs
            guard bestScore >= 60,
                  let chosen = bestItem,
                  let picked = self.pickBestDownloadURL(from: chosen, quality: quality) else {
                completion(nil, true)
                return
            }

            let dur = self.extractDuration(from: chosen)
            completion(ResolvedStream(
                url: picked.url,
                headers: [:],
                qualityLabel: picked.label,
                sourceName: "JioSaavn",
                isLossless: false,
                fileExtension: "m4a",
                durationSeconds: dur > 0 ? dur : nil
            ), true)
        }.resume()
    }

    private func pickBestDownloadURL(from item: [String: Any], quality: AudioQualityPreference) -> (url: URL, label: String)? {
        guard let downloads = item["downloadUrl"] as? [[String: Any]], !downloads.isEmpty else { return nil }

        let parsed: [(kbps: Int, url: URL)] = downloads.compactMap { entry in
            let urlStr = (entry["link"] as? String) ?? (entry["url"] as? String)
            guard let s = urlStr, let u = URL(string: s) else { return nil }
            let qStr = (entry["quality"] as? String) ?? "160kbps"
            let digits = qStr.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
            let kbps = Int(digits) ?? 160
            return (kbps: kbps, url: u)
        }.sorted { $0.kbps > $1.kbps }

        let chosen: (kbps: Int, url: URL)?
        switch quality {
        case .max:
            chosen = parsed.first
        case .high:
            chosen = parsed.first(where: { $0.kbps <= 160 }) ?? parsed.first
        case .normal:
            chosen = parsed.first(where: { $0.kbps <= 96 }) ?? parsed.last
        }

        guard let pick = chosen else { return nil }
        let label = pick.kbps >= 300 ? "JIOSAAVN · \(pick.kbps) kbps AAC" : "JIOSAAVN · \(pick.kbps)k"
        return (pick.url, label)
    }

    private func extractArtist(from item: [String: Any]) -> String {
        if let primary = item["primaryArtists"] as? String, !primary.isEmpty {
            return primary
        }
        if let artistsObj = item["artists"] as? [String: Any],
           let primary = artistsObj["primary"] as? [[String: Any]] {
            let names = primary.compactMap { $0["name"] as? String }
            if !names.isEmpty { return names.joined(separator: ", ") }
        }
        return ""
    }

    private func extractDuration(from item: [String: Any]) -> TimeInterval {
        if let d = item["duration"] as? TimeInterval { return d }
        if let d = item["duration"] as? Int { return TimeInterval(d) }
        if let s = item["duration"] as? String, let d = TimeInterval(s) { return d }
        return 0
    }

    private func extractBestArtwork(from item: [String: Any]) -> String? {
        guard let images = item["image"] as? [[String: Any]], let last = images.last else { return nil }
        return (last["link"] as? String) ?? (last["url"] as? String)
    }

    private func normalize(_ str: String) -> String {
        let lower = str.lowercased()
            .replacingOccurrences(of: "(official video)", with: "")
            .replacingOccurrences(of: "(official audio)", with: "")
            .replacingOccurrences(of: "(lyrics)", with: "")
            .replacingOccurrences(of: "[official audio]", with: "")
        let allowed = lower.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        return String(String.UnicodeScalarView(allowed))
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func decodeHTMLEntities(_ str: String) -> String {
        return str
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
    }
}
