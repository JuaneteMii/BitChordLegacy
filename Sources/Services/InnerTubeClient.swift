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

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        session = URLSession(configuration: config)
    }

    // MARK: - Context Builders

    private func webRemixContext() -> [String: Any] {
        let lang = Locale.preferredLanguages.first?.prefix(2) ?? "es"
        let region = Locale.current.regionCode ?? "ES"
        return [
            "client": [
                "clientName": "WEB_REMIX",
                "clientVersion": "1.20250115.01.00",
                "hl": String(lang),
                "gl": region
            ]
        ]
    }

    private struct PlayerClientProfile {
        let name: String
        let clientName: String
        let clientVersion: String
        let userAgent: String
        let extraClientFields: [String: Any]
        let extraBodyFields: [String: Any]
        let useMusicHost: Bool
    }

    private func playerProfiles() -> [PlayerClientProfile] {
        return [
            PlayerClientProfile(
                name: "iOS",
                clientName: "IOS",
                clientVersion: "20.10.4",
                userAgent: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
                extraClientFields: [
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iPhone",
                    "osVersion": "18.3.2.22D82"
                ],
                extraBodyFields: [:],
                useMusicHost: false
            ),
            PlayerClientProfile(
                name: "Android Music",
                clientName: "ANDROID_MUSIC",
                clientVersion: "7.29.52",
                userAgent: "com.google.android.apps.youtube.music/7.29.52 (Linux; U; Android 14) gzip",
                extraClientFields: [
                    "androidSdkVersion": 34,
                    "osName": "Android",
                    "osVersion": "14"
                ],
                extraBodyFields: [:],
                useMusicHost: true
            ),
            PlayerClientProfile(
                name: "Android VR",
                clientName: "ANDROID_VR",
                clientVersion: "1.61.48",
                userAgent: "com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
                extraClientFields: [
                    "deviceMake": "Oculus",
                    "deviceModel": "Quest 3",
                    "osName": "Android",
                    "osVersion": "12L",
                    "androidSdkVersion": 32
                ],
                extraBodyFields: [:],
                useMusicHost: false
            ),
            PlayerClientProfile(
                name: "TV Embedded",
                clientName: "TVHTML5_SIMPLY_EMBEDDED_PLAYER",
                clientVersion: "2.0",
                userAgent: "Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version",
                extraClientFields: [:],
                extraBodyFields: [
                    "thirdParty": ["embedUrl": "https://music.youtube.com/"]
                ],
                useMusicHost: false
            )
        ]
    }

    // MARK: - Home / Explore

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
            let shelves = self.parseHomeShelves(from: json)
            if shelves.isEmpty {
                // Fallback to explore feed if home requires sign-in/cookies in a region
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
            let results = self.parseSearchResults(from: json)
            DispatchQueue.main.async { completion(results, nil) }
        }
    }

    // MARK: - Album / Playlist / Artist Detail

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

    // MARK: - Stream Resolution (Multi-Client High Quality)

    func resolveStream(videoId: String, quality: AudioQualityPreference, completion: @escaping (ResolvedStream?, Error?) -> Void) {
        let profiles = playerProfiles()
        tryProfile(index: 0, profiles: profiles, videoId: videoId, quality: quality, lastError: nil, completion: completion)
    }

    private func tryProfile(
        index: Int,
        profiles: [PlayerClientProfile],
        videoId: String,
        quality: AudioQualityPreference,
        lastError: Error?,
        completion: @escaping (ResolvedStream?, Error?) -> Void
    ) {
        guard index < profiles.count else {
            let err = lastError ?? NSError(domain: "InnerTubeClient", code: -1, userInfo: [NSLocalizedDescriptionKey: "No se pudo obtener un flujo de audio reproducible para esta canción."])
            DispatchQueue.main.async { completion(nil, err) }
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

        var body: [String: Any] = [
            "context": ["client": clientDict],
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        for (k, v) in profile.extraBodyFields {
            body[k] = v
        }

        let host = profile.useMusicHost ? musicBaseURL : mainBaseURL
        let headers: [String: String] = [
            "Content-Type": "application/json",
            "User-Agent": profile.userAgent,
            "Origin": profile.useMusicHost ? "https://music.youtube.com" : "https://www.youtube.com"
        ]

        postJSON(urlString: "\(host)/player?prettyPrint=false", body: body, headers: headers) { json, error in
            if let json = json, let resolved = self.extractBestAudioStream(from: json, quality: quality, userAgent: profile.userAgent) {
                DispatchQueue.main.async { completion(resolved, nil) }
                return
            }
            self.tryProfile(index: index + 1, profiles: profiles, videoId: videoId, quality: quality, lastError: error, completion: completion)
        }
    }

    private func extractBestAudioStream(from json: [String: Any], quality: AudioQualityPreference, userAgent: String) -> ResolvedStream? {
        guard let streamingData = json["streamingData"] as? [String: Any] else { return nil }

        // 1. Prefer adaptive audio/mp4 (AAC/M4A) formats — natively decoded in hardware on iOS 12+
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

            let chosen: [String: Any]?
            switch quality {
            case .max, .high:
                chosen = sorted.first
            case .normal:
                chosen = sorted.last ?? sorted.first
            }

            if let fmt = chosen, let urlStr = fmt["url"] as? String, let url = URL(string: urlStr) {
                let bitrate = (fmt["bitrate"] as? Int) ?? 128000
                let kbps = max(48, bitrate / 1000)
                let label = kbps >= 200 ? "HIGH · \(kbps) kbps AAC" : "AAC · \(kbps) kbps"
                return ResolvedStream(
                    url: url,
                    headers: ["User-Agent": userAgent],
                    qualityLabel: label,
                    sourceName: "YouTube Music",
                    isLossless: false,
                    fileExtension: "m4a"
                )
            }
        }

        // 2. Fallback to HLS manifest (also natively supported by AVPlayer on iOS 12+)
        if let hls = streamingData["hlsManifestUrl"] as? String, let url = URL(string: hls) {
            return ResolvedStream(
                url: url,
                headers: ["User-Agent": userAgent],
                qualityLabel: "HLS · Alta calidad",
                sourceName: "YouTube Music",
                isLossless: false,
                fileExtension: "m3u8"
            )
        }

        // 3. Fallback to muxed mp4 formats
        if let formats = streamingData["formats"] as? [[String: Any]] {
            for fmt in formats {
                if let urlStr = fmt["url"] as? String, let url = URL(string: urlStr) {
                    return ResolvedStream(
                        url: url,
                        headers: ["User-Agent": userAgent],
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

    // MARK: - Networking Helper

    private func webRemixHeaders() -> [String: String] {
        return [
            "Content-Type": "application/json",
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
            "Origin": "https://music.youtube.com",
            "Referer": "https://music.youtube.com/",
            "X-YouTube-Client-Name": "67",
            "X-YouTube-Client-Version": "1.20250115.01.00"
        ]
    }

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

        session.dataTask(with: request) { data, _, error in
            if let error = error {
                completion(nil, error)
                return
            }
            guard let data = data,
                  let json = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] else {
                completion(nil, NSError(domain: "InnerTubeClient", code: -3, userInfo: [NSLocalizedDescriptionKey: "Respuesta inválida de YouTube Music"]))
                return
            }
            completion(json, nil)
        }.resume()
    }

    // MARK: - JSON Parsing Helpers (Resilient recursive extractors)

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

        // Also check card shelf (Top Result)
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
