import Foundation

/// Supports BitChord-compatible Addon servers (manifest.json), Subsonic/Navidrome servers,
/// and custom HTTP JSON audio servers so the user can stream Lossless/Hi-Res FLAC or custom catalogs on iOS 12+.
final class ExternalSourceService {
    static let shared = ExternalSourceService()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        session = URLSession(configuration: config)
    }

    // MARK: - Test Connection

    func testConnection(source: ExternalSourceConfig, completion: @escaping (Bool, String) -> Void) {
        let trimmed = source.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        switch source.type {
        case .bitChordAddon:
            let manifestURLStr = trimmed.hasSuffix("manifest.json") ? trimmed : "\(trimmed)/manifest.json"
            guard let url = URL(string: manifestURLStr) else {
                completion(false, "URL de addon inválida")
                return
            }
            session.dataTask(with: url) { data, response, error in
                DispatchQueue.main.async {
                    if let error = error {
                        completion(false, error.localizedDescription)
                        return
                    }
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard code >= 200, code < 300, let data = data,
                          let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                        completion(false, "No se encontró un manifest.json válido (HTTP \(code))")
                        return
                    }
                    let name = (json["name"] as? String) ?? source.name
                    let version = (json["version"] as? String) ?? ""
                    completion(true, "Conectado a \(name) \(version)")
                }
            }.resume()

        case .subsonic:
            guard let url = subsonicURL(source: source, endpoint: "ping.view", extraParams: [:]) else {
                completion(false, "URL o credenciales de Subsonic inválidas")
                return
            }
            session.dataTask(with: url) { data, _, error in
                DispatchQueue.main.async {
                    if let error = error {
                        completion(false, error.localizedDescription)
                        return
                    }
                    guard let data = data,
                          let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                          let resp = json["subsonic-response"] as? [String: Any],
                          (resp["status"] as? String) == "ok" else {
                        completion(false, "Error de autenticación o servidor Subsonic no responde")
                        return
                    }
                    let ver = (resp["version"] as? String) ?? ""
                    completion(true, "Subsonic/Navidrome conectado (API \(ver))")
                }
            }.resume()

        case .customJSON:
            guard let url = URL(string: trimmed) else {
                completion(false, "URL inválida")
                return
            }
            session.dataTask(with: url) { _, response, error in
                DispatchQueue.main.async {
                    if let error = error {
                        completion(false, error.localizedDescription)
                        return
                    }
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if code >= 200 && code < 400 {
                        completion(true, "Servidor accesible (HTTP \(code))")
                    } else {
                        completion(false, "El servidor respondió con HTTP \(code)")
                    }
                }
            }.resume()
        }
    }

    // MARK: - Search Across Enabled External Sources

    func searchEnabledSources(query: String, completion: @escaping ([Track]) -> Void) {
        let sources = LibraryStore.shared.externalSources.filter { $0.isEnabled }.sorted { $0.priority < $1.priority }
        guard !sources.isEmpty else {
            DispatchQueue.main.async { completion([]) }
            return
        }

        let group = DispatchGroup()
        var collected: [Track] = []
        let lock = NSLock()

        for source in sources {
            group.enter()
            search(source: source, query: query) { tracks in
                lock.lock()
                collected.append(contentsOf: tracks)
                lock.unlock()
                group.leave()
            }
        }

        group.notify(queue: .main) {
            completion(collected)
        }
    }

    private func search(source: ExternalSourceConfig, query: String, completion: @escaping ([Track]) -> Void) {
        let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let base = normalizedBase(source.baseURL)

        switch source.type {
        case .bitChordAddon:
            let urlStr = "\(base)/catalog/track/search/search=\(encodedQuery).json"
            guard let url = URL(string: urlStr) else { completion([]); return }
            session.dataTask(with: url) { data, _, _ in
                guard let data = data,
                      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let metas = (json["metas"] as? [[String: Any]]) ?? (json["tracks"] as? [[String: Any]]) else {
                    completion([])
                    return
                }
                let tracks: [Track] = metas.compactMap { item in
                    guard let id = item["id"] as? String,
                          let title = (item["name"] as? String) ?? (item["title"] as? String) else { return nil }
                    let artist = (item["artist"] as? String) ?? (item["description"] as? String) ?? source.name
                    let artwork = (item["poster"] as? String) ?? (item["artwork"] as? String)
                    let direct = item["url"] as? String
                    return Track(
                        id: "addon:\(source.id):\(id)",
                        title: title,
                        artist: artist,
                        artworkURLString: artwork,
                        source: .addon,
                        directStreamURLString: direct,
                        qualityLabel: "LOSSLESS · \(source.name)"
                    )
                }
                completion(tracks)
            }.resume()

        case .subsonic:
            guard let url = subsonicURL(source: source, endpoint: "search3.view", extraParams: ["query": query, "songCount": "25", "albumCount": "0", "artistCount": "0"]) else {
                completion([])
                return
            }
            session.dataTask(with: url) { data, _, _ in
                guard let data = data,
                      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let resp = json["subsonic-response"] as? [String: Any],
                      let searchResult = resp["searchResult3"] as? [String: Any],
                      let songs = searchResult["song"] as? [[String: Any]] else {
                    completion([])
                    return
                }
                let tracks: [Track] = songs.compactMap { s in
                    guard let id = s["id"] as? String, let title = s["title"] as? String else { return nil }
                    let artist = (s["artist"] as? String) ?? source.name
                    let album = s["album"] as? String
                    let duration = TimeInterval((s["duration"] as? Int) ?? 0)
                    let suffix = (s["suffix"] as? String)?.uppercased() ?? "FLAC"
                    let bitRate = (s["bitRate"] as? Int) ?? 0
                    let quality = suffix == "FLAC" ? "LOSSLESS · FLAC" : "\(suffix) · \(bitRate) kbps"
                    let streamURL = self.subsonicURL(source: source, endpoint: "stream.view", extraParams: ["id": id])?.absoluteString
                    let coverArtId = s["coverArt"] as? String
                    let coverURL = coverArtId.flatMap { self.subsonicURL(source: source, endpoint: "getCoverArt.view", extraParams: ["id": $0, "size": "600"])?.absoluteString }
                    return Track(
                        id: "subsonic:\(source.id):\(id)",
                        title: title,
                        artist: artist,
                        album: album,
                        durationSeconds: duration,
                        artworkURLString: coverURL,
                        source: .subsonic,
                        directStreamURLString: streamURL,
                        qualityLabel: quality
                    )
                }
                completion(tracks)
            }.resume()

        case .customJSON:
            let urlStr = "\(base)/search?q=\(encodedQuery)"
            guard let url = URL(string: urlStr) else { completion([]); return }
            session.dataTask(with: url) { data, _, _ in
                guard let data = data,
                      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let list = (json["results"] as? [[String: Any]]) ?? (json["tracks"] as? [[String: Any]]) else {
                    completion([])
                    return
                }
                let tracks: [Track] = list.compactMap { item in
                    guard let title = item["title"] as? String,
                          let streamURL = (item["streamUrl"] as? String) ?? (item["url"] as? String) else { return nil }
                    let id = (item["id"] as? String) ?? UUID().uuidString
                    let artist = (item["artist"] as? String) ?? source.name
                    let artwork = (item["artwork"] as? String) ?? (item["cover"] as? String)
                    let quality = (item["quality"] as? String) ?? "Hi-Res · \(source.name)"
                    return Track(
                        id: "custom:\(source.id):\(id)",
                        title: title,
                        artist: artist,
                        artworkURLString: artwork,
                        source: .addon,
                        directStreamURLString: streamURL,
                        qualityLabel: quality
                    )
                }
                completion(tracks)
            }.resume()
        }
    }

    // MARK: - Resolve Lossless / Addon Stream for Any Track

    func resolveStream(for track: Track, completion: @escaping (ResolvedStream?) -> Void) {
        if let directStr = track.directStreamURLString, let url = URL(string: directStr) {
            let label = track.qualityLabel ?? "LOSSLESS"
            let isLossless = label.uppercased().contains("FLAC") || label.uppercased().contains("LOSSLESS")
            let ext = isLossless ? "flac" : "m4a"
            completion(ResolvedStream(url: url, headers: [:], qualityLabel: label, sourceName: track.source.rawValue, isLossless: isLossless, fileExtension: ext))
            return
        }

        let enabledAddons = LibraryStore.shared.externalSources.filter { $0.isEnabled }.sorted { $0.priority < $1.priority }
        guard !enabledAddons.isEmpty else {
            completion(nil)
            return
        }

        tryAddonResolution(index: 0, sources: enabledAddons, track: track, completion: completion)
    }

    private func tryAddonResolution(index: Int, sources: [ExternalSourceConfig], track: Track, completion: @escaping (ResolvedStream?) -> Void) {
        guard index < sources.count else {
            completion(nil)
            return
        }
        let source = sources[index]
        let base = normalizedBase(source.baseURL)

        switch source.type {
        case .bitChordAddon:
            let rawId: String
            if track.id.hasPrefix("addon:\(source.id):") {
                rawId = String(track.id.dropFirst("addon:\(source.id):".count))
            } else {
                rawId = track.id
            }
            let encodedId = rawId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? rawId
            let encodedQuery = "\(track.title) \(track.artist)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let urlStr = "\(base)/stream/track/\(encodedId).json?q=\(encodedQuery)"
            guard let url = URL(string: urlStr) else {
                tryAddonResolution(index: index + 1, sources: sources, track: track, completion: completion)
                return
            }
            session.dataTask(with: url) { data, _, _ in
                if let data = data,
                   let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                   let streams = json["streams"] as? [[String: Any]],
                   let first = streams.first,
                   let streamURLStr = first["url"] as? String,
                   let streamURL = URL(string: streamURLStr) {
                    let title = (first["title"] as? String) ?? (first["name"] as? String) ?? "LOSSLESS"
                    let isLossless = title.uppercased().contains("FLAC") || title.uppercased().contains("LOSSLESS") || title.uppercased().contains("HI-RES") || streamURLStr.lowercased().contains(".flac")
                    let headers = (first["behaviorHints"] as? [String: Any])?["proxyHeaders"] as? [String: String] ?? [:]
                    DispatchQueue.main.async {
                        completion(ResolvedStream(
                            url: streamURL,
                            headers: headers,
                            qualityLabel: isLossless ? "LOSSLESS · \(title)" : title,
                            sourceName: source.name,
                            isLossless: isLossless,
                            fileExtension: isLossless ? "flac" : "m4a"
                        ))
                    }
                    return
                }
                self.tryAddonResolution(index: index + 1, sources: sources, track: track, completion: completion)
            }.resume()

        case .subsonic, .customJSON:
            // Try matching by title + artist on Subsonic/Custom server for automatic lossless upgrade
            search(source: source, query: "\(track.title) \(track.artist)") { matches in
                if let best = matches.first,
                   let urlStr = best.directStreamURLString,
                   let url = URL(string: urlStr) {
                    let label = best.qualityLabel ?? "LOSSLESS · \(source.name)"
                    let isLossless = label.uppercased().contains("FLAC") || label.uppercased().contains("LOSSLESS")
                    DispatchQueue.main.async {
                        completion(ResolvedStream(
                            url: url,
                            headers: [:],
                            qualityLabel: label,
                            sourceName: source.name,
                            isLossless: isLossless,
                            fileExtension: isLossless ? "flac" : "m4a"
                        ))
                    }
                    return
                }
                self.tryAddonResolution(index: index + 1, sources: sources, track: track, completion: completion)
            }
        }
    }

    private func normalizedBase(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix("/manifest.json") {
            s = String(s.dropLast("/manifest.json".count))
        }
        return s.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func subsonicURL(source: ExternalSourceConfig, endpoint: String, extraParams: [String: String]) -> URL? {
        let base = normalizedBase(source.baseURL)
        guard var comps = URLComponents(string: "\(base)/rest/\(endpoint)") else { return nil }
        var items: [URLQueryItem] = [
            URLQueryItem(name: "u", value: source.username ?? ""),
            URLQueryItem(name: "p", value: source.passwordOrToken ?? ""),
            URLQueryItem(name: "v", value: "1.16.1"),
            URLQueryItem(name: "c", value: "BitChordLegacy"),
            URLQueryItem(name: "f", value: "json")
        ]
        for (k, v) in extraParams {
            items.append(URLQueryItem(name: k, value: v))
        }
        comps.queryItems = items
        return comps.url
    }
}
