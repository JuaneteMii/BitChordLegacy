import Foundation

enum InnerTubeSearchFilter: String, CaseIterable {
    case all = "Todo"
    case songs = "Canciones"
    case albums = "Álbumes"
    case artists = "Artistas"
    case playlists = "Playlists"

    var params: String? {
        switch self {
        case .all: return nil
        case .songs: return "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"
        case .albums: return "EgWKAQIYAWoKEAkQBRAKEAMQBA%3D%3D"
        case .artists: return "EgWKAQIgAWoKEAkQBRAKEAMQBA%3D%3D"
        case .playlists: return "EgeKAQQoAEABagoQAxAEEAoQCRAF"
        }
    }
}

struct SearchResults {
    let tracks: [Track]
    let collections: [MusicCollection]
}

final class InnerTubeClient {
    static let shared = InnerTubeClient()

    private let session: URLSession
    private let musicBaseURL = "https://music.youtube.com/youtubei/v1"
    private let mainBaseURL = "https://www.youtube.com/youtubei/v1"
    private var cachedVisitorData: String?

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        session = URLSession(configuration: config)
    }

    // MARK: - Client Identities (Synced from BitChord's PlayerClient.kt)

    private struct PlayerClientProfile {
        let name: String
        let clientName: String
        let clientVersion: String
        let clientId: String
        let userAgent: String
        let extraClientFields: [String: Any]
        let extraBodyFields: [String: Any]
        let origin: String?
        let attachCookies: Bool
    }

    private func playerProfiles() -> [PlayerClientProfile] {
        return [
            // 1. IOS 21.29.1 — Verified live HTTP 200 without login; provides native Apple HLS audio-only manifests (itag 234/233)
            PlayerClientProfile(
                name: "IOS_RECENT",
                clientName: "IOS",
                clientVersion: "21.29.1",
                clientId: "5",
                userAgent: "com.google.ios.youtube/21.29.1 (iPhone16,2; U; CPU iOS 18_5 like Mac OS X;)",
                extraClientFields: [
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iPhone",
                    "osVersion": "18.5.22F70"
                ],
                extraBodyFields: [:],
                origin: nil,
                attachCookies: false
            ),
            // 2. IOS 21.26.4 — secondary iOS build
            PlayerClientProfile(
                name: "IOS",
                clientName: "IOS",
                clientVersion: "21.26.4",
                clientId: "5",
                userAgent: "com.google.ios.youtube/21.26.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
                extraClientFields: [
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iPhone",
                    "osVersion": "18.3.2.22D82"
                ],
                extraBodyFields: [:],
                origin: nil,
                attachCookies: false
            ),
            // 3. ANDROID_MUSIC 8.39.42 — works best when signed in
            PlayerClientProfile(
                name: "ANDROID_MUSIC",
                clientName: "ANDROID_MUSIC",
                clientVersion: "8.39.42",
                clientId: "21",
                userAgent: "com.google.android.apps.youtube.music/8.39.42 (Linux; U; Android 15; en_US; Pixel 9 Pro; Build/AP4A.250205.002) gzip",
                extraClientFields: [
                    "osName": "Android",
                    "osVersion": "15",
                    "deviceMake": "Google",
                    "deviceModel": "Pixel 9 Pro",
                    "androidSdkVersion": 35
                ],
                extraBodyFields: [:],
                origin: nil,
                attachCookies: true
            ),
            // 4. ANDROID_VR 1.65.10 — last resort
            PlayerClientProfile(
                name: "ANDROID_VR",
                clientName: "ANDROID_VR",
                clientVersion: "1.65.10",
                clientId: "28",
                userAgent: "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
                extraClientFields: [
                    "deviceMake": "Oculus",
                    "deviceModel": "Quest 3",
                    "osName": "Android",
                    "osVersion": "12L",
                    "androidSdkVersion": 32
                ],
                extraBodyFields: [:],
                origin: nil,
                attachCookies: false
            )
        ]
    }

    private func webRemixContext() -> [String: Any] {
        let lang = Locale.preferredLanguages.first?.prefix(2) ?? "es"
        let region = Locale.current.regionCode ?? "ES"
        let version = AuthStore.shared.session?.clientVersion ?? "1.20260115.01.00"
        var client: [String: Any] = [
            "clientName": "WEB_REMIX",
            "clientVersion": version,
            "hl": String(lang),
            "gl": region
        ]
        if let visitor = AuthStore.shared.session?.visitorData ?? cachedVisitorData {
            client["visitorData"] = visitor
        }
        var ctx: [String: Any] = ["client": client]
        if let dataSyncId = AuthStore.shared.session?.dataSyncId, !dataSyncId.isEmpty {
            ctx["user"] = ["onBehalfOfUser": dataSyncId]
        }
        return ctx
    }

    private func webRemixHeaders() -> [String: String] {
        let version = AuthStore.shared.session?.clientVersion ?? "1.20260115.01.00"
        var headers: [String: String] = [
            "Content-Type": "application/json",
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36",
            "Origin": "https://music.youtube.com",
            "Referer": "https://music.youtube.com/",
            "X-YouTube-Client-Name": "67",
            "X-YouTube-Client-Version": version
        ]
        AuthStore.shared.applyAuthHeaders(to: &headers, origin: "https://music.youtube.com")
        if headers["X-Goog-Visitor-Id"] == nil, let v = cachedVisitorData {
            headers["X-Goog-Visitor-Id"] = v
        }
        return headers
    }

    // MARK: - Home / Explore / Signed-In Library

    func fetchHome(completion: @escaping ([HomeShelf], Error?) -> Void) {
        let body: [String: Any] = [
            "context": webRemixContext(),
            "browseId": "FEmusic_home"
        ]
        postJSON(urlString: "\(musicBaseURL)/browse?prettyPrint=false", body: body, headers: webRemixHeaders()) { json, error in
            if let error = error {
                DispatchQueue.main.async { completion([], error) }
                return
            }
            guard let json = json else {
                DispatchQueue.main.async { completion([], nil) }
                return
            }
            self.captureVisitorData(from: json)
            let shelves = self.parseHomeShelves(from: json)
            if shelves.isEmpty {
                let exploreBody: [String: Any] = [
                    "context": self.webRemixContext(),
                    "browseId": "FEmusic_explore"
                ]
                self.postJSON(urlString: "\(self.musicBaseURL)/browse?prettyPrint=false", body: exploreBody, headers: self.webRemixHeaders()) { exploreJSON, exploreErr in
                    let exploreShelves = exploreJSON.map { self.parseHomeShelves(from: $0) } ?? []
                    DispatchQueue.main.async { completion(exploreShelves, exploreErr) }
                }
            } else {
                DispatchQueue.main.async { completion(shelves, nil) }
            }
        }
    }

    func fetchAccountPlaylists(completion: @escaping ([MusicCollection]) -> Void) {
        guard AuthStore.shared.isSignedIn else {
            DispatchQueue.main.async { completion([]) }
            return
        }
        let body: [String: Any] = [
            "context": webRemixContext(),
            "browseId": "FEmusic_liked_playlists"
        ]
        postJSON(urlString: "\(musicBaseURL)/browse?prettyPrint=false", body: body, headers: webRemixHeaders()) { json, _ in
            guard let json = json else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            var twoRows: [[String: Any]] = []
            self.collectDictionaries(in: json, matchingKey: "musicTwoRowItemRenderer", into: &twoRows)
            let cols = twoRows.compactMap { self.parseCollectionFromTwoRowItem($0) }
            DispatchQueue.main.async { completion(cols) }
        }
    }

    // MARK: - Search

    func search(query: String, filter: InnerTubeSearchFilter = .all, completion: @escaping (SearchResults, Error?) -> Void) {
        var body: [String: Any] = [
            "context": webRemixContext(),
            "query": query
        ]
        if let params = filter.params {
            body["params"] = params
        }

        postJSON(urlString: "\(musicBaseURL)/search?prettyPrint=false", body: body, headers: webRemixHeaders()) { json, error in
            if let error = error {
                DispatchQueue.main.async { completion(SearchResults(tracks: [], collections: []), error) }
                return
            }
            guard let json = json else {
                DispatchQueue.main.async { completion(SearchResults(tracks: [], collections: []), nil) }
                return
            }
            self.captureVisitorData(from: json)
            let results = self.parseSearchResults(from: json)
            DispatchQueue.main.async { completion(results, nil) }
        }
    }

    // MARK: - Collection Detail

    func fetchCollection(browseId: String, completion: @escaping (String?, String?, String?, [Track], Error?) -> Void) {
        let body: [String: Any] = [
            "context": webRemixContext(),
            "browseId": browseId
        ]
        postJSON(urlString: "\(musicBaseURL)/browse?prettyPrint=false", body: body, headers: webRemixHeaders()) { json, error in
            if let error = error {
                DispatchQueue.main.async { completion(nil, nil, nil, [], error) }
                return
            }
            guard let json = json else {
                DispatchQueue.main.async { completion(nil, nil, nil, [], nil) }
                return
            }
            let parsed = self.parseCollectionDetail(from: json)
            DispatchQueue.main.async { completion(parsed.title, parsed.subtitle, parsed.artwork, parsed.tracks, nil) }
        }
    }

    // MARK: - Up Next / Radio

    func fetchUpNext(videoId: String, completion: @escaping ([Track]) -> Void) {
        let body: [String: Any] = [
            "context": webRemixContext(),
            "videoId": videoId,
            "isAudioOnly": true,
            "enablePersistentPlaylistPanel": true
        ]
        postJSON(urlString: "\(musicBaseURL)/next?prettyPrint=false", body: body, headers: webRemixHeaders()) { json, _ in
            guard let json = json else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let tracks = self.parseUpNextTracks(from: json, excluding: videoId)
            DispatchQueue.main.async { completion(tracks) }
        }
    }

    // MARK: - Stream Resolution (BitChord Multi-Client Walk with Fallback Index)

    func resolveStream(
        videoId: String,
        quality: AudioQualityPreference,
        startProfileIndex: Int = 0,
        preferDirectFile: Bool = false,
        completion: @escaping (ResolvedStream?, Int, Error?) -> Void
    ) {
        let profiles = playerProfiles()
        tryProfile(index: startProfileIndex, profiles: profiles, videoId: videoId, quality: quality, preferDirectFile: preferDirectFile, lastError: nil, completion: completion)
    }

    private func tryProfile(
        index: Int,
        profiles: [PlayerClientProfile],
        videoId: String,
        quality: AudioQualityPreference,
        preferDirectFile: Bool,
        lastError: Error?,
        completion: @escaping (ResolvedStream?, Int, Error?) -> Void
    ) {
        guard index < profiles.count else {
            let err = lastError ?? NSError(
                domain: "InnerTubeClient",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "YouTube no devolvió un audio reproducible. Inicia sesión en Ajustes o prueba otra canción."]
            )
            DispatchQueue.main.async { completion(nil, index, err) }
            return
        }

        let profile = profiles[index]
        let lang = Locale.preferredLanguages.first?.prefix(2) ?? "es"
        let region = Locale.current.regionCode ?? "ES"

        var clientDict: [String: Any] = [
            "clientName": profile.clientName,
            "clientVersion": profile.clientVersion,
            "hl": String(lang),
            "gl": region
        ]
        for (k, v) in profile.extraClientFields {
            clientDict[k] = v
        }
        if let visitor = AuthStore.shared.session?.visitorData ?? cachedVisitorData {
            clientDict["visitorData"] = visitor
        }

        var body: [String: Any] = [
            "context": ["client": clientDict],
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        for (k, v) in profile.extraBodyFields {
            body[k] = v
        }

        let host = (profile.origin == "https://music.youtube.com") ? musicBaseURL : mainBaseURL
        var headers: [String: String] = [
            "Content-Type": "application/json",
            "User-Agent": profile.userAgent,
            "X-YouTube-Client-Name": profile.clientId,
            "X-YouTube-Client-Version": profile.clientVersion
        ]
        if let visitor = AuthStore.shared.session?.visitorData ?? cachedVisitorData {
            headers["X-Goog-Visitor-Id"] = visitor
        }
        if profile.attachCookies && AuthStore.shared.isSignedIn {
            AuthStore.shared.applyAuthHeaders(to: &headers, origin: "https://www.youtube.com")
        }

        postJSON(urlString: "\(host)/player?prettyPrint=false", body: body, headers: headers) { json, error in
            if let json = json {
                self.captureVisitorData(from: json)
                let status = (json["playabilityStatus"] as? [String: Any])?["status"] as? String
                if status == "OK" || status == nil,
                   let streamingData = json["streamingData"] as? [String: Any] {
                    // For live streaming on iOS 12-18 AVPlayer, prefer dedicated Audio-Only HLS (.m3u8)
                    // extracted from hlsManifestUrl — AVPlayer plays it 100% natively without fMP4 parse failures!
                    if !preferDirectFile,
                       let hlsStr = streamingData["hlsManifestUrl"] as? String,
                       let hlsURL = URL(string: hlsStr) {
                        self.extractAudioOnlyHLS(from: hlsURL, quality: quality, profile: profile) { resolvedHLS in
                            if let resolved = resolvedHLS {
                                DispatchQueue.main.async { completion(resolved, index, nil) }
                            } else if let fallback = self.extractDirectAudioStream(from: streamingData, quality: quality, profile: profile) {
                                DispatchQueue.main.async { completion(fallback, index, nil) }
                            } else {
                                self.tryProfile(index: index + 1, profiles: profiles, videoId: videoId, quality: quality, preferDirectFile: preferDirectFile, lastError: error, completion: completion)
                            }
                        }
                        return
                    }

                    if let resolved = self.extractDirectAudioStream(from: streamingData, quality: quality, profile: profile) {
                        DispatchQueue.main.async { completion(resolved, index, nil) }
                        return
                    }
                }
            }
            self.tryProfile(index: index + 1, profiles: profiles, videoId: videoId, quality: quality, preferDirectFile: preferDirectFile, lastError: error, completion: completion)
        }
    }

    /// Parses YouTube's HLS master manifest and selects the highest-quality TYPE=AUDIO playlist (itag 234 > 233).
    private func extractAudioOnlyHLS(
        from masterURL: URL,
        quality: AudioQualityPreference,
        profile: PlayerClientProfile,
        completion: @escaping (ResolvedStream?) -> Void
    ) {
        var mediaHeaders: [String: String] = ["User-Agent": profile.userAgent]
        if let origin = profile.origin {
            mediaHeaders["Origin"] = origin
            mediaHeaders["Referer"] = "\(origin)/"
        }

        var req = URLRequest(url: masterURL)
        req.setValue(profile.userAgent, forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { data, _, _ in
            guard let data = data, let text = String(data: data, encoding: .utf8) else {
                // Fallback to master HLS URL directly
                completion(ResolvedStream(
                    url: masterURL,
                    headers: mediaHeaders,
                    qualityLabel: "AAC · HLS",
                    sourceName: "YouTube Music",
                    isLossless: false,
                    fileExtension: "m3u8"
                ))
                return
            }

            var audioPlaylists: [(itag: Int, url: URL)] = []
            for line in text.components(separatedBy: .newlines) {
                guard line.hasPrefix("#EXT-X-MEDIA:"), line.contains("TYPE=AUDIO") else { continue }
                guard let uriStart = line.range(of: "URI=\"") else { continue }
                let rest = line[uriStart.upperBound...]
                guard let uriEnd = rest.firstIndex(of: "\"") else { continue }
                let uriStr = String(rest[..<uriEnd])
                guard let url = URL(string: uriStr) else { continue }

                var itag = 233
                if uriStr.contains("/itag/234/") || line.contains("GROUP-ID=\"234\"") {
                    itag = 234
                } else if uriStr.contains("/itag/235/") || line.contains("GROUP-ID=\"235\"") {
                    itag = 235
                }
                audioPlaylists.append((itag: itag, url: url))
            }

            let sorted = audioPlaylists.sorted { $0.itag > $1.itag }
            let chosen = (quality == .normal) ? (sorted.last ?? sorted.first) : sorted.first

            if let pick = chosen {
                let label = pick.itag >= 234 ? "HIGH · AAC HLS" : "AAC · HLS"
                completion(ResolvedStream(
                    url: pick.url,
                    headers: mediaHeaders,
                    qualityLabel: label,
                    sourceName: "YouTube Music",
                    isLossless: false,
                    fileExtension: "m3u8"
                ))
            } else {
                completion(ResolvedStream(
                    url: masterURL,
                    headers: mediaHeaders,
                    qualityLabel: "AAC · HLS",
                    sourceName: "YouTube Music",
                    isLossless: false,
                    fileExtension: "m3u8"
                ))
            }
        }.resume()
    }

    private func extractDirectAudioStream(from streamingData: [String: Any], quality: AudioQualityPreference, profile: PlayerClientProfile) -> ResolvedStream? {
        var mediaHeaders: [String: String] = ["User-Agent": profile.userAgent]
        if let origin = profile.origin {
            mediaHeaders["Origin"] = origin
            mediaHeaders["Referer"] = "\(origin)/"
        }

        if let adaptiveFormats = streamingData["adaptiveFormats"] as? [[String: Any]] {
            let m4aStreams = adaptiveFormats.filter { fmt in
                guard let mime = fmt["mimeType"] as? String,
                      let urlStr = fmt["url"] as? String, !urlStr.isEmpty else { return false }
                return mime.lowercased().contains("audio/mp4")
            }

            let sorted = m4aStreams.sorted { a, b in
                let ba = (a["bitrate"] as? Int) ?? 0
                let bb = (b["bitrate"] as? Int) ?? 0
                return ba > bb
            }

            let chosen = (quality == .normal) ? (sorted.last ?? sorted.first) : sorted.first
            if let fmt = chosen, let urlStr = fmt["url"] as? String, let url = URL(string: urlStr) {
                let bitrate = (fmt["bitrate"] as? Int) ?? 128000
                let kbps = max(48, bitrate / 1000)
                let label = kbps >= 200 ? "HIGH · \(kbps) kbps AAC" : "AAC · \(kbps) kbps"
                return ResolvedStream(
                    url: url,
                    headers: mediaHeaders,
                    qualityLabel: label,
                    sourceName: "YouTube Music",
                    isLossless: false,
                    fileExtension: "m4a"
                )
            }
        }

        if let formats = streamingData["formats"] as? [[String: Any]] {
            for fmt in formats {
                if let urlStr = fmt["url"] as? String, let url = URL(string: urlStr) {
                    return ResolvedStream(
                        url: url,
                        headers: mediaHeaders,
                        qualityLabel: "MP4 · Estándar",
                        sourceName: "YouTube Music",
                        isLossless: false,
                        fileExtension: "mp4"
                    )
                }
            }
        }

        return nil
    }

    private func captureVisitorData(from json: [String: Any]) {
        if let ctx = json["responseContext"] as? [String: Any],
           let v = ctx["visitorData"] as? String, !v.isEmpty {
            cachedVisitorData = v
        }
    }

    // MARK: - Networking Helper

    private func postJSON(urlString: String, body: [String: Any], headers: [String: String], completion: @escaping ([String: Any]?, Error?) -> Void) {
        guard let url = URL(string: urlString) else {
            completion(nil, NSError(domain: "InnerTubeClient", code: -2, userInfo: [NSLocalizedDescriptionKey: "URL inválida"]))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        for (k, v) in headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])

        session.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(nil, error)
                return
            }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard code >= 200, code < 300,
                  let data = data,
                  let json = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] else {
                completion(nil, NSError(domain: "InnerTubeClient", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code) de YouTube"]))
                return
            }
            completion(json, nil)
        }.resume()
    }

    // MARK: - JSON Parsing Helpers

    private func parseHomeShelves(from json: [String: Any]) -> [HomeShelf] {
        var shelves: [HomeShelf] = []
        var carousels: [[String: Any]] = []
        collectDictionaries(in: json, matchingKey: "musicCarouselShelfRenderer", into: &carousels)

        for carousel in carousels {
            let title = extractText(from: carousel["header"]) ?? "Recomendado"
            guard let contents = carousel["contents"] as? [[String: Any]] else { continue }
            var tracks: [Track] = []
            var collections: [MusicCollection] = []

            for item in contents {
                if let listItem = item["musicResponsiveListItemRenderer"] as? [String: Any],
                   let track = parseTrackFromResponsiveItem(listItem) {
                    tracks.append(track)
                } else if let twoRow = item["musicTwoRowItemRenderer"] as? [String: Any] {
                    if let track = parseTrackFromTwoRowItem(twoRow) {
                        tracks.append(track)
                    } else if let col = parseCollectionFromTwoRowItem(twoRow) {
                        collections.append(col)
                    }
                }
            }

            if !tracks.isEmpty || !collections.isEmpty {
                shelves.append(HomeShelf(title: title, tracks: tracks, collections: collections))
            }
        }
        return shelves
    }

    private func parseSearchResults(from json: [String: Any]) -> SearchResults {
        var tracks: [Track] = []
        var collections: [MusicCollection] = []
        var seenTrackIDs = Set<String>()
        var seenColIDs = Set<String>()

        var items: [[String: Any]] = []
        collectDictionaries(in: json, matchingKey: "musicResponsiveListItemRenderer", into: &items)

        for item in items {
            if let track = parseTrackFromResponsiveItem(item), !seenTrackIDs.contains(track.id) {
                seenTrackIDs.insert(track.id)
                tracks.append(track)
            } else if let col = parseCollectionFromResponsiveItem(item), !seenColIDs.contains(col.id) {
                seenColIDs.insert(col.id)
                collections.append(col)
            }
        }

        var cardShelves: [[String: Any]] = []
        collectDictionaries(in: json, matchingKey: "musicCardShelfRenderer", into: &cardShelves)
        for card in cardShelves {
            if let videoId = findFirstString(in: card["onTap"], key: "videoId"), !seenTrackIDs.contains(videoId) {
                let title = extractText(from: card["title"]) ?? "Sin título"
                let subtitle = extractText(from: card["subtitle"]) ?? "YouTube Music"
                let thumb = extractBestThumbnail(from: card["thumbnail"])
                seenTrackIDs.insert(videoId)
                tracks.insert(Track(id: videoId, title: title, artist: cleanArtist(subtitle), artworkURLString: thumb), at: 0)
            }
        }

        return SearchResults(tracks: tracks, collections: collections)
    }

    private func parseCollectionDetail(from json: [String: Any]) -> (title: String?, subtitle: String?, artwork: String?, tracks: [Track]) {
        var headerTitle: String?
        var headerSubtitle: String?
        var headerArtwork: String?

        var headers: [[String: Any]] = []
        collectDictionaries(in: json, matchingKey: "musicResponsiveHeaderRenderer", into: &headers)
        collectDictionaries(in: json, matchingKey: "musicDetailHeaderRenderer", into: &headers)
        collectDictionaries(in: json, matchingKey: "musicImmersiveHeaderRenderer", into: &headers)

        if let header = headers.first {
            headerTitle = extractText(from: header["title"])
            headerSubtitle = extractText(from: header["subtitle"]) ?? extractText(from: header["straplineTextOne"])
            headerArtwork = extractBestThumbnail(from: header["thumbnail"])
        }

        var items: [[String: Any]] = []
        collectDictionaries(in: json, matchingKey: "musicResponsiveListItemRenderer", into: &items)

        var tracks: [Track] = []
        var seen = Set<String>()
        for item in items {
            if let track = parseTrackFromResponsiveItem(item, fallbackArtist: headerTitle, fallbackArtwork: headerArtwork),
               !seen.contains(track.id) {
                seen.insert(track.id)
                tracks.append(track)
            }
        }
        return (headerTitle, headerSubtitle, headerArtwork, tracks)
    }

    private func parseUpNextTracks(from json: [String: Any], excluding currentVideoId: String) -> [Track] {
        var panels: [[String: Any]] = []
        collectDictionaries(in: json, matchingKey: "playlistPanelVideoRenderer", into: &panels)

        var tracks: [Track] = []
        var seen = Set<String>([currentVideoId])
        for panel in panels {
            guard let videoId = panel["videoId"] as? String, !seen.contains(videoId) else { continue }
            seen.insert(videoId)
            let title = extractText(from: panel["title"]) ?? "Sin título"
            let artist = cleanArtist(extractText(from: panel["shortBylineText"]) ?? extractText(from: panel["longBylineText"]) ?? "")
            let durationText = extractText(from: panel["lengthText"]) ?? ""
            let thumb = extractBestThumbnail(from: panel["thumbnail"])
            tracks.append(Track(
                id: videoId,
                title: title,
                artist: artist.isEmpty ? "YouTube Music" : artist,
                durationSeconds: parseDuration(durationText),
                artworkURLString: thumb
            ))
        }
        return tracks
    }

    private func parseTrackFromResponsiveItem(_ item: [String: Any], fallbackArtist: String? = nil, fallbackArtwork: String? = nil) -> Track? {
        guard let videoId = findFirstString(in: item["playlistItemData"], key: "videoId")
            ?? findFirstString(in: item["overlay"], key: "videoId")
            ?? findFirstString(in: item["flexColumns"], key: "videoId") else {
            return nil
        }

        let columns = (item["flexColumns"] as? [[String: Any]]) ?? []
        let title = columns.first.flatMap { extractText(from: $0) } ?? "Sin título"
        let secondary = columns.count > 1 ? (extractText(from: columns[1]) ?? "") : ""
        let fixedCols = (item["fixedColumns"] as? [[String: Any]]) ?? []
        let fixedText = fixedCols.first.flatMap { extractText(from: $0) } ?? ""

        let duration = parseDuration(fixedText) > 0 ? parseDuration(fixedText) : parseDuration(secondary)
        let artist = cleanArtist(secondary)
        let thumb = extractBestThumbnail(from: item["thumbnail"]) ?? fallbackArtwork

        return Track(
            id: videoId,
            title: title,
            artist: artist.isEmpty ? (fallbackArtist ?? "YouTube Music") : artist,
            durationSeconds: duration,
            artworkURLString: thumb
        )
    }

    private func parseTrackFromTwoRowItem(_ item: [String: Any]) -> Track? {
        guard let videoId = findFirstString(in: item["navigationEndpoint"], key: "videoId") else { return nil }
        let title = extractText(from: item["title"]) ?? "Sin título"
        let subtitle = cleanArtist(extractText(from: item["subtitle"]) ?? "")
        let thumb = extractBestThumbnail(from: item["thumbnailRenderer"])
        return Track(
            id: videoId,
            title: title,
            artist: subtitle.isEmpty ? "YouTube Music" : subtitle,
            artworkURLString: thumb
        )
    }

    private func parseCollectionFromTwoRowItem(_ item: [String: Any]) -> MusicCollection? {
        guard let browseId = findFirstString(in: item["navigationEndpoint"], key: "browseId") else { return nil }
        let title = extractText(from: item["title"]) ?? "Colección"
        let subtitle = extractText(from: item["subtitle"]) ?? ""
        let thumb = extractBestThumbnail(from: item["thumbnailRenderer"])
        let kind = inferCollectionKind(browseId: browseId, subtitle: subtitle)
        return MusicCollection(id: browseId, title: title, subtitle: subtitle, artworkURLString: thumb, kind: kind)
    }

    private func parseCollectionFromResponsiveItem(_ item: [String: Any]) -> MusicCollection? {
        guard let browseId = findFirstString(in: item["navigationEndpoint"], key: "browseId") else { return nil }
        let columns = (item["flexColumns"] as? [[String: Any]]) ?? []
        let title = columns.first.flatMap { extractText(from: $0) } ?? "Colección"
        let subtitle = columns.count > 1 ? (extractText(from: columns[1]) ?? "") : ""
        let thumb = extractBestThumbnail(from: item["thumbnail"])
        let kind = inferCollectionKind(browseId: browseId, subtitle: subtitle)
        return MusicCollection(id: browseId, title: title, subtitle: subtitle, artworkURLString: thumb, kind: kind)
    }

    private func inferCollectionKind(browseId: String, subtitle: String) -> CollectionKind {
        if browseId.hasPrefix("MPRE") || browseId.hasPrefix("OLAK") { return .album }
        if browseId.hasPrefix("UC") { return .artist }
        if subtitle.lowercased().contains("álbum") || subtitle.lowercased().contains("album") { return .album }
        if subtitle.lowercased().contains("artista") || subtitle.lowercased().contains("artist") { return .artist }
        return .playlist
    }

    private func collectDictionaries(in value: Any, matchingKey: String, into result: inout [[String: Any]]) {
        if let dict = value as? [String: Any] {
            if let match = dict[matchingKey] as? [String: Any] {
                result.append(match)
            }
            for (_, v) in dict {
                collectDictionaries(in: v, matchingKey: matchingKey, into: &result)
            }
        } else if let arr = value as? [Any] {
            for elem in arr {
                collectDictionaries(in: elem, matchingKey: matchingKey, into: &result)
            }
        }
    }

    private func findFirstString(in value: Any?, key: String) -> String? {
        guard let value = value else { return nil }
        if let dict = value as? [String: Any] {
            if let str = dict[key] as? String, !str.isEmpty {
                return str
            }
            for (_, v) in dict {
                if let found = findFirstString(in: v, key: key) {
                    return found
                }
            }
        } else if let arr = value as? [Any] {
            for elem in arr {
                if let found = findFirstString(in: elem, key: key) {
                    return found
                }
            }
        }
        return nil
    }

    private func extractText(from value: Any?) -> String? {
        guard let value = value else { return nil }
        if let dict = value as? [String: Any] {
            if let runs = dict["runs"] as? [[String: Any]] {
                let joined = runs.compactMap { $0["text"] as? String }.joined()
                if !joined.isEmpty { return joined }
            }
            if let simple = dict["simpleText"] as? String, !simple.isEmpty {
                return simple
            }
            for (_, v) in dict {
                if let found = extractText(from: v) { return found }
            }
        } else if let arr = value as? [Any] {
            for elem in arr {
                if let found = extractText(from: elem) { return found }
            }
        }
        return nil
    }

    private func extractBestThumbnail(from value: Any?) -> String? {
        var thumbs: [[String: Any]] = []
        collectThumbnails(in: value, into: &thumbs)
        let sorted = thumbs.sorted { a, b in
            let wa = (a["width"] as? Int) ?? 0
            let wb = (b["width"] as? Int) ?? 0
            return wa > wb
        }
        return sorted.first?["url"] as? String
    }

    private func collectThumbnails(in value: Any?, into result: inout [[String: Any]]) {
        guard let value = value else { return }
        if let dict = value as? [String: Any] {
            if let arr = dict["thumbnails"] as? [[String: Any]] {
                result.append(contentsOf: arr)
            }
            for (_, v) in dict {
                collectThumbnails(in: v, into: &result)
            }
        } else if let arr = value as? [Any] {
            for elem in arr {
                collectThumbnails(in: elem, into: &result)
            }
        }
    }

    private func cleanArtist(_ raw: String) -> String {
        let parts = raw.components(separatedBy: " • ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let filtered = parts.filter { part in
            let lower = part.lowercased()
            if lower == "song" || lower == "canción" || lower == "video" || lower == "vídeo" { return false }
            if parseDuration(part) > 0 && part.contains(":") { return false }
            if lower.contains("views") || lower.contains("reproducciones") || lower.contains("plays") { return false }
            return !part.isEmpty
        }
        return filtered.first ?? raw
    }

    private func parseDuration(_ text: String) -> TimeInterval {
        let parts = text.components(separatedBy: " • ")
        for part in parts {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            let comps = trimmed.split(separator: ":").compactMap { Int($0) }
            if comps.count == 2 {
                return TimeInterval(comps[0] * 60 + comps[1])
            } else if comps.count == 3 {
                return TimeInterval(comps[0] * 3600 + comps[1] * 60 + comps[2])
            }
        }
        return 0
    }
}
