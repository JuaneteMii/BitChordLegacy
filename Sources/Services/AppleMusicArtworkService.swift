import Foundation

/// Swift port of BitChord's AppleMusicCanvas.kt — fetches Apple Music motion artwork (.m3u8)
/// for animated album sleeves in Now Playing (toggleable in Settings, compatible with iOS 12+).
final class AppleMusicArtworkService {
    static let shared = AppleMusicArtworkService()

    private let session: URLSession
    private var cachedToken: String?
    private var tokenRetryAfter: Date?
    private var urlCache: [String: URL] = [:]
    private var missCache = Set<String>()

    private let webUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15"

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        session = URLSession(configuration: config)
    }

    func fetchAnimatedCoverURL(for track: Track, completion: @escaping (URL?) -> Void) {
        guard LibraryStore.shared.animatedCoversEnabled else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        let cacheKey = "\(track.title.lowercased())|\(track.artist.lowercased())"
        if let hit = urlCache[cacheKey] {
            DispatchQueue.main.async { completion(hit) }
            return
        }
        if missCache.contains(cacheKey) {
            DispatchQueue.main.async { completion(nil) }
            return
        }

        obtainBearerToken { [weak self] token in
            guard let self = self, let token = token else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self.searchCatalog(track: track, token: token) { url in
                if let url = url {
                    self.urlCache[cacheKey] = url
                } else {
                    self.missCache.insert(cacheKey)
                }
                DispatchQueue.main.async { completion(url) }
            }
        }
    }

    private func obtainBearerToken(completion: @escaping (String?) -> Void) {
        if let token = cachedToken {
            completion(token)
            return
        }
        if let retry = tokenRetryAfter, Date() < retry {
            completion(nil)
            return
        }
        guard let browseURL = URL(string: "https://music.apple.com/us/browse") else {
            completion(nil)
            return
        }

        var req = URLRequest(url: browseURL)
        req.setValue(webUA, forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self, let data = data, let html = String(data: data, encoding: .utf8) else {
                self?.tokenRetryAfter = Date().addingTimeInterval(30)
                completion(nil)
                return
            }
            let scriptRegex = try? NSRegularExpression(pattern: "/assets/index(?:-legacy)?[~-][A-Za-z0-9_-]+\\.js", options: [])
            let nsHtml = html as NSString
            let matches = scriptRegex?.matches(in: html, options: [], range: NSRange(location: 0, length: nsHtml.length)) ?? []
            let paths = matches.map { nsHtml.substring(with: $0.range) }
            self.scanScripts(paths: paths, index: 0, completion: completion)
        }.resume()
    }

    private func scanScripts(paths: [String], index: Int, completion: @escaping (String?) -> Void) {
        guard index < paths.count else {
            tokenRetryAfter = Date().addingTimeInterval(30)
            completion(nil)
            return
        }
        guard let url = URL(string: "https://music.apple.com\(paths[index])") else {
            scanScripts(paths: paths, index: index + 1, completion: completion)
            return
        }
        var req = URLRequest(url: url)
        req.setValue(webUA, forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self else { return }
            if let data = data, let js = String(data: data, encoding: .utf8) {
                let jwtRegex = try? NSRegularExpression(pattern: "ey[A-Za-z0-9_-]+\\.ey[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+", options: [])
                let nsJs = js as NSString
                if let match = jwtRegex?.firstMatch(in: js, options: [], range: NSRange(location: 0, length: nsJs.length)) {
                    let jwt = nsJs.substring(with: match.range)
                    self.cachedToken = jwt
                    completion(jwt)
                    return
                }
            }
            self.scanScripts(paths: paths, index: index + 1, completion: completion)
        }.resume()
    }

    private func searchCatalog(track: Track, token: String, completion: @escaping (URL?) -> Void) {
        let term = "\(track.artist) \(track.title)"
        var comps = URLComponents(string: "https://amp-api.music.apple.com/v1/catalog/us/search")!
        comps.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "types", value: "songs,albums"),
            URLQueryItem(name: "limit", value: "5"),
            URLQueryItem(name: "extend", value: "editorialVideo"),
            URLQueryItem(name: "include", value: "albums")
        ]
        guard let url = comps.url else { completion(nil); return }

        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
        req.setValue("https://music.apple.com/", forHTTPHeaderField: "Referer")
        req.setValue(webUA, forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { [weak self] data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 {
                self?.cachedToken = nil
                completion(nil)
                return
            }
            guard let self = self,
                  let data = data,
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let results = json["results"] as? [String: Any] else {
                completion(nil)
                return
            }

            // 1. Check song hits for inline editorialVideo or album relationship
            if let songsObj = results["songs"] as? [String: Any],
               let songData = songsObj["data"] as? [[String: Any]] {
                for song in songData {
                    guard self.isPlausibleMatch(song, title: track.title, artist: track.artist) else { continue }
                    if let attrs = song["attributes"] as? [String: Any],
                       let ev = attrs["editorialVideo"] as? [String: Any],
                       let motionURL = self.extractSquareMotionURL(from: ev) {
                        completion(motionURL)
                        return
                    }
                    if let rels = song["relationships"] as? [String: Any],
                       let albumsRel = rels["albums"] as? [String: Any],
                       let albumArr = albumsRel["data"] as? [[String: Any]],
                       let firstAlbum = albumArr.first {
                        // If we know the track's album name, verify this Apple Music album matches it
                        if let expectedAlbum = track.album, !expectedAlbum.isEmpty,
                           let hitAlbumName = (firstAlbum["attributes"] as? [String: Any])?["name"] as? String,
                           !self.albumNamesMatch(expectedAlbum, hitAlbumName) {
                            continue
                        }
                        if let attrs = firstAlbum["attributes"] as? [String: Any],
                           let ev = attrs["editorialVideo"] as? [String: Any],
                           let motionURL = self.extractSquareMotionURL(from: ev) {
                            completion(motionURL)
                            return
                        }
                        if let albumId = firstAlbum["id"] as? String, !albumId.hasPrefix("pl.") {
                            self.fetchAlbumMotion(albumId: albumId, token: token, completion: completion)
                            return
                        }
                    }
                }
            }

            // 2. Check album hits ONLY if the album name strictly matches track.album (or track.title) AND artist matches!
            if let albumsObj = results["albums"] as? [String: Any],
               let albumData = albumsObj["data"] as? [[String: Any]] {
                let targetAlbum = (track.album?.isEmpty == false) ? track.album! : track.title
                for alb in albumData {
                    guard self.isPlausibleAlbumMatch(alb, albumName: targetAlbum, artist: track.artist) else { continue }
                    if let attrs = alb["attributes"] as? [String: Any],
                       let ev = attrs["editorialVideo"] as? [String: Any],
                       let motionURL = self.extractSquareMotionURL(from: ev) {
                        completion(motionURL)
                        return
                    }
                }
            }

            completion(nil)
        }.resume()
    }

    private func fetchAlbumMotion(albumId: String, token: String, completion: @escaping (URL?) -> Void) {
        guard let url = URL(string: "https://amp-api.music.apple.com/v1/catalog/us/albums/\(albumId)?extend=editorialVideo") else {
            completion(nil)
            return
        }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
        req.setValue(webUA, forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self,
                  let data = data,
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let arr = json["data"] as? [[String: Any]],
                  let first = arr.first,
                  let attrs = first["attributes"] as? [String: Any],
                  let ev = attrs["editorialVideo"] as? [String: Any],
                  let motionURL = self.extractSquareMotionURL(from: ev) else {
                completion(nil)
                return
            }
            completion(motionURL)
        }.resume()
    }

    private func extractSquareMotionURL(from video: [String: Any]) -> URL? {
        let keys = ["motionDetailSquare", "motionSquareVideo1x1", "motionDetailRaw", "motionDetailTall", "motionTallVideo3x4"]
        for key in keys {
            if let asset = video[key] as? [String: Any] {
                let candidate = (asset["video"] as? String)
                    ?? (asset["videoUrl"] as? String)
                    ?? (asset["hlsUrl"] as? String)
                    ?? (asset["url"] as? String)
                if let s = candidate, let url = URL(string: s) {
                    return url
                }
            }
        }
        return nil
    }

    private func normalizeText(_ s: String) -> String {
        let lower = s.lowercased()
            .replacingOccurrences(of: "(deluxe)", with: "")
            .replacingOccurrences(of: "(deluxe edition)", with: "")
            .replacingOccurrences(of: "(explicit)", with: "")
            .replacingOccurrences(of: "(official audio)", with: "")
            .replacingOccurrences(of: "(official video)", with: "")
            .replacingOccurrences(of: "- single", with: "")
            .replacingOccurrences(of: "- ep", with: "")
        let allowed = lower.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        return String(String.UnicodeScalarView(allowed))
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func albumNamesMatch(_ a: String, _ b: String) -> Bool {
        let na = normalizeText(a)
        let nb = normalizeText(b)
        guard !na.isEmpty, !nb.isEmpty else { return false }
        return na == nb || na.contains(nb) || nb.contains(na)
    }

    private func isPlausibleAlbumMatch(_ item: [String: Any], albumName: String, artist: String) -> Bool {
        guard let attrs = item["attributes"] as? [String: Any],
              let hitName = attrs["name"] as? String,
              let hitArtist = (attrs["artistName"] as? String)?.lowercased() else {
            return false
        }
        let wantArtist = artist.lowercased().split(separator: " ").first.map(String.init) ?? artist.lowercased()
        let artistOk = wantArtist.isEmpty || hitArtist.contains(wantArtist) || wantArtist.contains(hitArtist)
        return artistOk && albumNamesMatch(albumName, hitName)
    }

    private func isPlausibleMatch(_ item: [String: Any], title: String, artist: String) -> Bool {
        guard let attrs = item["attributes"] as? [String: Any],
              let hitName = attrs["name"] as? String,
              let hitArtist = (attrs["artistName"] as? String)?.lowercased() else {
            return false
        }
        let na = normalizeText(hitName)
        let nb = normalizeText(title)
        guard !na.isEmpty, !nb.isEmpty else { return false }
        let wantArtist = artist.lowercased().split(separator: " ").first.map(String.init) ?? artist.lowercased()
        let titleOk = (na == nb) || na.contains(nb) || nb.contains(na)
        let artistOk = wantArtist.isEmpty || hitArtist.contains(wantArtist) || wantArtist.contains(hitArtist)
        return titleOk && artistOk
    }
}
