import Foundation

enum InnerTubeSearchFilter: String, CaseIterable {
    case all = "All"
    case songs = "Songs"
    case albums = "Albums"
    case artists = "Artists"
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

    private let webUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36"
    private let visionOSUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    private var cachedVisitorData: String?
    private var anonymousVisitorData: String?
    private var anonymousVisitorDate: Date?

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        session = URLSession(configuration: config)
    }

    // MARK: - Anonymous Visitor Minting (Exact port of BitChord's Innertube.mintAnonymousVisitor)

    private func getAnonymousVisitor(completion: @escaping (String?) -> Void) {
        if let v = anonymousVisitorData, let d = anonymousVisitorDate, Date().timeIntervalSince(d) < 6 * 3600 {
            completion(v)
            return
        }
        guard let url = URL(string: "https://www.youtube.com/sw.js_data") else {
            completion(nil)
            return
        }
        var req = URLRequest(url: url)
        req.setValue(webUserAgent, forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self, let data = data, let text = String(data: data, encoding: .utf8) else {
                completion(nil)
                return
            }
            let regex = try? NSRegularExpression(pattern: "Cg[A-Za-z0-9_%-]{20,}", options: [])
            let nsText = text as NSString
            if let match = regex?.firstMatch(in: text, options: [], range: NSRange(location: 0, length: nsText.length)) {
                let visitor = nsText.substring(with: match.range)
                self.anonymousVisitorData = visitor
                self.anonymousVisitorDate = Date()
                completion(visitor)
                return
            }
            completion(nil)
        }.resume()
    }

    func warmUpAnonymousVisitor() {
        getAnonymousVisitor { _ in }
    }

    func forgetAnonymousVisitor() {
        anonymousVisitorData = nil
        anonymousVisitorDate = nil
    }

    // MARK: - Context Builders

    private func webRemixContext(anonymous: Bool = false) -> [String: Any] {
        let version = (!anonymous ? AuthStore.shared.session?.clientVersion : nil) ?? "1.20260115.01.00"
        var client: [String: Any] = [
            "clientName": "WEB_REMIX",
            "clientVersion": version,
            "hl": "en",
            "gl": Locale.current.regionCode ?? "US"
        ]
        if let visitor = (!anonymous ? AuthStore.shared.session?.visitorData : nil) ?? cachedVisitorData {
            client["visitorData"] = visitor
        }
        var user: [String: Any] = ["lockedSafetyMode": false]
        if !anonymous, let dataSyncId = AuthStore.shared.session?.dataSyncId, !dataSyncId.isEmpty {
            user["onBehalfOfUser"] = dataSyncId
        }
        return [
            "client": client,
            "user": user,
            "request": ["useSsl": true]
        ]
    }

    private func webRemixHeaders(anonymous: Bool = false) -> [String: String] {
        let version = (!anonymous ? AuthStore.shared.session?.clientVersion : nil) ?? "1.20260115.01.00"
        var headers: [String: String] = [
            "Content-Type": "application/json",
            "User-Agent": webUserAgent,
            "Origin": "https://music.youtube.com",
            "X-Origin": "https://music.youtube.com",
            "Referer": "https://music.youtube.com/",
            "X-YouTube-Client-Name": "67",
            "X-YouTube-Client-Version": version
        ]
        if !anonymous {
            AuthStore.shared.applyAuthHeaders(to: &headers, origin: "https://music.youtube.com")
        }
        if headers["X-Goog-Visitor-Id"] == nil, let v = cachedVisitorData {
            headers["X-Goog-Visitor-Id"] = v
        }
        return headers
    }

    /// Posts to music.youtube.com with auth if signed in, automatically retrying anonymously
    /// if Google rejects the cookie/session (so Search, Home, and Autoplay never break!).
    private func postMusicWithFallback(
        endpoint: String,
        bodyBuilder: @escaping (_ anonymous: Bool) -> [String: Any],
        completion: @escaping ([String: Any]?, Error?) -> Void
    ) {
        let urlString = "\(musicBaseURL)/\(endpoint)?prettyPrint=false"
        let signedIn = AuthStore.shared.isSignedIn
        postJSON(urlString: urlString, body: bodyBuilder(!signedIn), headers: webRemixHeaders(anonymous: !signedIn)) { json, error in
            if let json = json {
                completion(json, nil)
                return
            }
            if signedIn {
                self.postJSON(urlString: urlString, body: bodyBuilder(true), headers: self.webRemixHeaders(anonymous: true), completion: completion)
            } else {
                completion(nil, error)
            }
        }
    }

    // MARK: - Home / Explore / Signed-In Library

    func fetchHome(completion: @escaping ([HomeShelf], Error?) -> Void) {
        postMusicWithFallback(endpoint: "browse", bodyBuilder: { anon in
            ["context": self.webRemixContext(anonymous: anon), "browseId": "FEmusic_home"]
        }) { json, error in
            if let json = json {
                self.captureVisitorData(from: json)
                let shelves = self.parseHomeShelves(from: json)
                if !shelves.isEmpty {
                    DispatchQueue.main.async { completion(shelves, nil) }
                    return
                }
            }
            self.fetchExplore(completion: completion)
        }
    }

    /// Global, unpersonalized Explore feed (explicitly anonymous, never uses account cookies).
    func fetchExplore(completion: @escaping ([HomeShelf], Error?) -> Void) {
        let urlString = "\(musicBaseURL)/browse?prettyPrint=false"
        let body: [String: Any] = ["context": webRemixContext(anonymous: true), "browseId": "FEmusic_explore"]
        postJSON(urlString: urlString, body: body, headers: webRemixHeaders(anonymous: true)) { json, error in
            if let json = json {
                let shelves = self.parseHomeShelves(from: json)
                if !shelves.isEmpty {
                    DispatchQueue.main.async { completion(shelves, nil) }
                    return
                }
            }
            let homeBody: [String: Any] = ["context": self.webRemixContext(anonymous: true), "browseId": "FEmusic_home"]
            self.postJSON(urlString: urlString, body: homeBody, headers: self.webRemixHeaders(anonymous: true)) { json2, err2 in
                let shelves2 = json2.map { self.parseHomeShelves(from: $0) } ?? []
                DispatchQueue.main.async { completion(shelves2, shelves2.isEmpty ? (error ?? err2) : nil) }
            }
        }
    }

    /// Exact port of BitChord's `Innertube.accountsList()` + `parseAccountsList()`:
    /// Lists every YouTube identity (personal channel + all Brand Accounts) under the signed-in Google account.
    func fetchYouTubeProfiles(completion: @escaping ([YouTubeProfile]) -> Void) {
        guard AuthStore.shared.isSignedIn, let sess = AuthStore.shared.session else {
            DispatchQueue.main.async { completion([]) }
            return
        }

        let urlString = "\(mainBaseURL)/account/accounts_list?prettyPrint=false"
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20260708.00.00",
                    "hl": "en",
                    "gl": Locale.current.regionCode ?? "US"
                ],
                "request": ["useSsl": true]
            ],
            "requestType": "ACCOUNTS_LIST_REQUEST_TYPE_CHANNEL_SWITCHER",
            "callCircumstance": "SWITCHING_USERS_FULL"
        ]

        var headers: [String: String] = [
            "Content-Type": "application/json",
            "User-Agent": webUserAgent,
            "Origin": "https://www.youtube.com",
            "X-Origin": "https://www.youtube.com",
            "Referer": "https://www.youtube.com/",
            "X-YouTube-Client-Name": "1",
            "X-YouTube-Client-Version": "2.20260708.00.00",
            "Cookie": sess.cookie
        ]
        if let auth = AuthStore.shared.authorizationHeader(origin: "https://www.youtube.com") {
            headers["Authorization"] = auth
        }
        if let authUser = sess.authUser, !authUser.isEmpty {
            headers["X-Goog-AuthUser"] = authUser
        }

        postJSON(urlString: urlString, body: body, headers: headers) { json, _ in
            guard let json = json else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            var items: [[String: Any]] = []
            self.collectDictionaries(in: json, matchingKey: "accountItem", into: &items)
            self.collectDictionaries(in: json, matchingKey: "accountItemRenderer", into: &items)

            var seen = Set<String>()
            var profiles: [YouTubeProfile] = []

            for item in items {
                guard let name = self.extractText(from: item["accountName"]), !name.isEmpty else { continue }
                let handle = self.extractText(from: item["channelHandle"])
                let avatar = self.extractBestThumbnail(from: item["accountPhoto"])

                var pageId: String?
                var dataSyncId: String?
                if let ep = item["serviceEndpoint"] as? [String: Any],
                   let sel = ep["selectActiveIdentityEndpoint"] as? [String: Any],
                   let tokens = sel["supportedTokens"] as? [[String: Any]] {
                    for tok in tokens {
                        if let pidObj = tok["pageIdToken"] as? [String: Any],
                           let pid = pidObj["pageId"] as? String, !pid.isEmpty {
                            pageId = pid
                        }
                        if let dsObj = tok["datasyncIdToken"] as? [String: Any],
                           let dsid = dsObj["datasyncIdToken"] as? String, !dsid.isEmpty {
                            dataSyncId = AuthStore.normalizeDataSyncId(dsid)
                        }
                    }
                }

                let profileId = pageId ?? dataSyncId ?? name.lowercased()
                guard seen.insert(profileId).inserted else { continue }
                profiles.append(YouTubeProfile(
                    id: profileId,
                    name: name,
                    handle: handle,
                    avatarURLString: avatar,
                    pageId: pageId,
                    dataSyncId: dataSyncId,
                    isBrandAccount: pageId != nil
                ))
            }

            AuthStore.shared.updateActiveAvatarIfNeeded(from: profiles)
            DispatchQueue.main.async { completion(profiles) }
        }
    }

    /// Syncs liking / adding a song to the user's YouTube Music Library (exact port of BitChord's `like/like`).
    func setTrackLiked(videoId: String, liked: Bool, completion: ((Bool) -> Void)? = nil) {
        guard AuthStore.shared.isSignedIn else {
            DispatchQueue.main.async { completion?(false) }
            return
        }
        let endpoint = liked ? "like/like" : "like/removelike"
        let urlString = "\(musicBaseURL)/\(endpoint)?prettyPrint=false"
        let body: [String: Any] = [
            "context": webRemixContext(anonymous: false),
            "target": ["videoId": videoId]
        ]
        postJSON(urlString: urlString, body: body, headers: webRemixHeaders(anonymous: false)) { json, _ in
            let ok = (json != nil && json?["error"] == nil)
            DispatchQueue.main.async { completion?(ok) }
        }
    }

    /// Saves or removes an album/playlist in the user's YouTube Music Library (`like/like` on playlistId).
    func setCollectionSaved(playlistId: String, saved: Bool, completion: ((Bool) -> Void)? = nil) {
        guard AuthStore.shared.isSignedIn else {
            DispatchQueue.main.async { completion?(false) }
            return
        }
        let cleanId = playlistId.hasPrefix("VL") ? String(playlistId.dropFirst(2)) : playlistId
        let endpoint = saved ? "like/like" : "like/removelike"
        let urlString = "\(musicBaseURL)/\(endpoint)?prettyPrint=false"
        let body: [String: Any] = [
            "context": webRemixContext(anonymous: false),
            "target": ["playlistId": cleanId]
        ]
        postJSON(urlString: urlString, body: body, headers: webRemixHeaders(anonymous: false)) { json, _ in
            let ok = (json != nil && json?["error"] == nil)
            DispatchQueue.main.async { completion?(ok) }
        }
    }

    func fetchAccountPlaylists(completion: @escaping ([MusicCollection]) -> Void) {
        guard AuthStore.shared.isSignedIn else {
            DispatchQueue.main.async { completion([]) }
            return
        }
        fetchBrowseCollections(browseId: "FEmusic_liked_playlists", completion: completion)
    }

    /// Fetches the complete signed-in YouTube Music library (Playlists, Albums, Artists, Liked Songs, History).
    func fetchAccountLibrary(completion: @escaping (AccountLibraryData) -> Void) {
        guard AuthStore.shared.isSignedIn else {
            DispatchQueue.main.async {
                completion(AccountLibraryData(playlists: [], albums: [], artists: [], likedSongs: [], history: []))
            }
            return
        }

        let group = DispatchGroup()
        var playlists: [MusicCollection] = []
        var albums: [MusicCollection] = []
        var artists: [MusicCollection] = []
        var likedSongs: [Track] = []
        var history: [Track] = []

        group.enter()
        fetchBrowseCollections(browseId: "FEmusic_liked_playlists") { cols in
            playlists = cols
            group.leave()
        }

        group.enter()
        fetchBrowseCollections(browseId: "FEmusic_liked_albums") { cols in
            albums = cols
            group.leave()
        }

        group.enter()
        fetchBrowseCollections(browseId: "FEmusic_library_corpus_track_artists") { cols in
            artists = cols
            group.leave()
        }

        group.enter()
        fetchCollection(browseId: "FEmusic_liked_videos") { _, _, _, tracks, _ in
            likedSongs = tracks
            group.leave()
        }

        group.enter()
        fetchCollection(browseId: "FEmusic_history") { _, _, _, tracks, _ in
            history = tracks
            group.leave()
        }

        group.notify(queue: .main) {
            completion(AccountLibraryData(
                playlists: playlists,
                albums: albums,
                artists: artists,
                likedSongs: likedSongs,
                history: history
            ))
        }
    }

    private func fetchBrowseCollections(browseId: String, completion: @escaping ([MusicCollection]) -> Void) {
        let body: [String: Any] = [
            "context": webRemixContext(),
            "browseId": browseId
        ]
        postJSON(urlString: "\(musicBaseURL)/browse?prettyPrint=false", body: body, headers: webRemixHeaders()) { json, _ in
            guard let json = json else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            var cols: [MusicCollection] = []
            var seen = Set<String>()

            var twoRows: [[String: Any]] = []
            self.collectDictionaries(in: json, matchingKey: "musicTwoRowItemRenderer", into: &twoRows)
            for item in twoRows {
                if let col = self.parseCollectionFromTwoRowItem(item), !seen.contains(col.id) {
                    seen.insert(col.id)
                    cols.append(col)
                }
            }

            var listItems: [[String: Any]] = []
            self.collectDictionaries(in: json, matchingKey: "musicResponsiveListItemRenderer", into: &listItems)
            for item in listItems {
                if let col = self.parseCollectionFromResponsiveItem(item), !seen.contains(col.id) {
                    seen.insert(col.id)
                    cols.append(col)
                }
            }

            DispatchQueue.main.async { completion(cols) }
        }
    }

    // MARK: - Artist Profile (Top Songs, Albums, Singles, Videos, Related Artists)

    func fetchArtistProfile(browseId: String, completion: @escaping (ArtistProfile?, Error?) -> Void) {
        postMusicWithFallback(endpoint: "browse", bodyBuilder: { anon in
            ["context": self.webRemixContext(anonymous: anon), "browseId": browseId]
        }) { json, error in
            guard let json = json else {
                DispatchQueue.main.async { completion(nil, error) }
                return
            }

            var headers: [[String: Any]] = []
            self.collectDictionaries(in: json, matchingKey: "musicImmersiveHeaderRenderer", into: &headers)
            self.collectDictionaries(in: json, matchingKey: "musicVisualHeaderRenderer", into: &headers)
            self.collectDictionaries(in: json, matchingKey: "musicResponsiveHeaderRenderer", into: &headers)

            let header = headers.first
            let name = self.extractText(from: header?["title"]) ?? "Artist"
            let desc = self.extractText(from: header?["description"])
            let subs = self.extractText(from: header?["subscriptionButton"])
            let artwork = self.extractBestThumbnail(from: header?["thumbnail"]) ?? self.extractBestThumbnail(from: header?["foregroundThumbnail"])

            // Top songs from musicShelfRenderer
            var topSongs: [Track] = []
            var seenSongIDs = Set<String>()
            var listShelves: [[String: Any]] = []
            self.collectDictionaries(in: json, matchingKey: "musicShelfRenderer", into: &listShelves)
            for shelf in listShelves {
                guard let contents = shelf["contents"] as? [[String: Any]] else { continue }
                for item in contents {
                    if let listItem = item["musicResponsiveListItemRenderer"] as? [String: Any],
                       let track = self.parseTrackFromResponsiveItem(listItem, fallbackArtist: name, fallbackArtwork: artwork),
                       !seenSongIDs.contains(track.id) {
                        seenSongIDs.insert(track.id)
                        topSongs.append(track)
                    }
                }
            }

            // Albums, Singles & EPs, Videos, Fans Might Also Like from musicCarouselShelfRenderer
            var shelves: [HomeShelf] = []
            var carousels: [[String: Any]] = []
            self.collectDictionaries(in: json, matchingKey: "musicCarouselShelfRenderer", into: &carousels)
            for carousel in carousels {
                let title = self.extractText(from: carousel["header"]) ?? "Releases"
                guard let contents = carousel["contents"] as? [[String: Any]] else { continue }
                var cols: [MusicCollection] = []
                for item in contents {
                    if let twoRow = item["musicTwoRowItemRenderer"] as? [String: Any],
                       let col = self.parseCollectionFromTwoRowItem(twoRow) {
                        cols.append(col)
                    }
                }
                if !cols.isEmpty {
                    shelves.append(HomeShelf(title: title, tracks: [], collections: cols))
                }
            }

            let profile = ArtistProfile(
                id: browseId,
                name: name,
                description: desc,
                subscribers: subs,
                artworkURLString: artwork,
                topSongs: topSongs,
                shelves: shelves
            )
            DispatchQueue.main.async { completion(profile, nil) }
        }
    }

    // MARK: - Search

    func search(query: String, filter: InnerTubeSearchFilter = .all, completion: @escaping (SearchResults, Error?) -> Void) {
        postMusicWithFallback(endpoint: "search", bodyBuilder: { anon in
            var b: [String: Any] = ["context": self.webRemixContext(anonymous: anon), "query": query]
            if let params = filter.params { b["params"] = params }
            return b
        }) { json, error in
            guard let json = json else {
                DispatchQueue.main.async { completion(SearchResults(tracks: [], collections: []), error) }
                return
            }
            self.captureVisitorData(from: json)
            let results = self.parseSearchResults(from: json)
            DispatchQueue.main.async { completion(results, nil) }
        }
    }

    // MARK: - Collection Detail

    func fetchCollection(browseId: String, completion: @escaping (String?, String?, String?, [Track], Error?) -> Void) {
        postMusicWithFallback(endpoint: "browse", bodyBuilder: { anon in
            ["context": self.webRemixContext(anonymous: anon), "browseId": browseId]
        }) { json, error in
            guard let json = json else {
                DispatchQueue.main.async { completion(nil, nil, nil, [], error) }
                return
            }
            let parsed = self.parseCollectionDetail(from: json)
            DispatchQueue.main.async { completion(parsed.title, parsed.subtitle, parsed.artwork, parsed.tracks, nil) }
        }
    }

    // MARK: - Up Next / Radio

    func fetchUpNext(videoId: String, completion: @escaping ([Track]) -> Void) {
        // RDAMVM<videoId> is YouTube Music's radio playlist ID (returns ~50 similar tracks for infinite autoplay!)
        postMusicWithFallback(endpoint: "next", bodyBuilder: { anon in
            [
                "context": self.webRemixContext(anonymous: anon),
                "videoId": videoId,
                "playlistId": "RDAMVM\(videoId)",
                "isAudioOnly": true,
                "enablePersistentPlaylistPanel": true
            ]
        }) { json, _ in
            guard let json = json else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let tracks = self.parseUpNextTracks(from: json, excluding: videoId)
            DispatchQueue.main.async { completion(tracks) }
        }
    }

    // MARK: - Prefer Music-Only (Official Studio ATV) Lookup

    func findOfficialAudioVideoId(for track: Track, completion: @escaping (String?) -> Void) {
        var cleanTitle = track.title
        let patterns = [
            "\\([^)]*(official|music\\s*video|video\\s*oficial|lyric|audio|mv|hd|4k|live)[^)]*\\)",
            "\\[[^\\]]*(official|music\\s*video|video\\s*oficial|lyric|audio|mv|hd|4k|live)[^\\]]*\\]"
        ]
        for pat in patterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: .caseInsensitive) {
                cleanTitle = rx.stringByReplacingMatches(
                    in: cleanTitle,
                    options: [],
                    range: NSRange(cleanTitle.startIndex..., in: cleanTitle),
                    withTemplate: ""
                )
            }
        }
        cleanTitle = cleanTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else {
            DispatchQueue.main.async { completion(nil) }
            return
        }

        let query = track.artist.isEmpty ? cleanTitle : "\(cleanTitle) \(track.artist)"
        search(query: query, filter: .songs) { results, _ in
            let want = cleanTitle.lowercased()
            let match = results.tracks.first { cand in
                let ct = cand.title.lowercased()
                return ct.contains(want) || want.contains(ct)
            } ?? results.tracks.first
            completion(match?.id)
        }
    }

    // MARK: - Stream Resolution (BitChord CleanVisionClient + IOS HLS fallback)

    func resolveStream(
        videoId: String,
        quality: AudioQualityPreference,
        startProfileIndex: Int = 0,
        preferDirectFile: Bool = false,
        completion: @escaping (ResolvedStream?, Int, Error?) -> Void
    ) {
        if startProfileIndex == 0 {
            resolveWithCleanVision(videoId: videoId, quality: quality) { [weak self] stream, err in
                if let stream = stream {
                    DispatchQueue.main.async { completion(stream, 0, nil) }
                    return
                }
                self?.forgetAnonymousVisitor()
                self?.resolveWithIOSHLS(videoId: videoId, quality: quality, preferDirectFile: preferDirectFile) { iosStream, iosErr in
                    if let iosStream = iosStream {
                        DispatchQueue.main.async { completion(iosStream, 1, nil) }
                    } else {
                        DispatchQueue.main.async { completion(nil, 2, err ?? iosErr) }
                    }
                }
            }
        } else if startProfileIndex == 1 {
            resolveWithIOSHLS(videoId: videoId, quality: quality, preferDirectFile: preferDirectFile) { iosStream, iosErr in
                DispatchQueue.main.async { completion(iosStream, 1, iosErr) }
            }
        } else {
            let err = NSError(
                domain: "InnerTubeClient",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Could not resolve a playable audio stream for this track."]
            )
            DispatchQueue.main.async { completion(nil, startProfileIndex, err) }
        }
    }

    /// Exact Swift port of BitChord's CleanVisionClient.kt (VISIONOS 1.02 + anonymous sw.js_data visitorData).
    /// Returns direct, unthrottled audio/mp4 URLs with zero signature/n-param/po_token requirements.
    private func resolveWithCleanVision(
        videoId: String,
        quality: AudioQualityPreference,
        completion: @escaping (ResolvedStream?, Error?) -> Void
    ) {
        getAnonymousVisitor { [weak self] visitor in
            guard let self = self, let visitor = visitor, !visitor.isEmpty else {
                completion(nil, NSError(domain: "CleanVision", code: -1, userInfo: [NSLocalizedDescriptionKey: "Could not obtain YouTube visitor token."]))
                return
            }

            let body: [String: Any] = [
                "context": [
                    "client": [
                        "clientName": "VISIONOS",
                        "clientVersion": "1.02",
                        "deviceMake": "Apple",
                        "deviceModel": "RealityDevice17,1",
                        "userAgent": self.visionOSUserAgent,
                        "osName": "visionOS",
                        "osVersion": "26.5.23O471",
                        "hl": "en",
                        "gl": "US",
                        "visitorData": visitor
                    ]
                ],
                "videoId": videoId,
                "contentCheckOk": true,
                "racyCheckOk": true
            ]

            let headers: [String: String] = [
                "Content-Type": "application/json",
                "User-Agent": self.visionOSUserAgent,
                "X-YouTube-Client-Name": "101",
                "X-YouTube-Client-Version": "1.02",
                "X-Goog-Visitor-Id": visitor,
                "Origin": "https://www.youtube.com"
            ]

            self.postJSON(urlString: "\(self.mainBaseURL)/player?prettyPrint=false", body: body, headers: headers) { json, error in
                guard let json = json else {
                    completion(nil, error)
                    return
                }
                let ps = json["playabilityStatus"] as? [String: Any]
                let status = ps?["status"] as? String ?? "UNKNOWN"
                guard status == "OK",
                      let streamingData = json["streamingData"] as? [String: Any] else {
                    let reason = (ps?["reason"] as? String) ?? status
                    completion(nil, NSError(domain: "CleanVision", code: -2, userInfo: [NSLocalizedDescriptionKey: "VISIONOS: \(reason)"]))
                    return
                }

                let details = json["videoDetails"] as? [String: Any]
                let videoLenStr = details?["lengthSeconds"] as? String
                let videoLen = videoLenStr.flatMap { TimeInterval($0) }

                if let stream = self.extractDirectM4A(from: streamingData, quality: quality, headers: [:], fallbackDuration: videoLen) {
                    completion(stream, nil)
                } else {
                    completion(nil, NSError(domain: "CleanVision", code: -3, userInfo: [NSLocalizedDescriptionKey: "VISIONOS returned no ready audio/mp4 URL."]))
                }
            }
        }
    }

    /// Secondary fallback: IOS 21.29.1 Audio-Only HLS (.m3u8) for music videos.
    private func resolveWithIOSHLS(
        videoId: String,
        quality: AudioQualityPreference,
        preferDirectFile: Bool,
        completion: @escaping (ResolvedStream?, Error?) -> Void
    ) {
        let ua = "com.google.ios.youtube/21.29.1 (iPhone16,2; U; CPU iOS 18_5 like Mac OS X;)"
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "IOS",
                    "clientVersion": "21.29.1",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iPhone",
                    "osVersion": "18.5.22F70",
                    "hl": "en",
                    "gl": "US"
                ]
            ],
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        let headers: [String: String] = [
            "Content-Type": "application/json",
            "User-Agent": ua,
            "X-YouTube-Client-Name": "5",
            "X-YouTube-Client-Version": "21.29.1"
        ]

        postJSON(urlString: "\(mainBaseURL)/player?prettyPrint=false", body: body, headers: headers) { json, error in
            guard let json = json,
                  let streamingData = json["streamingData"] as? [String: Any] else {
                completion(nil, error)
                return
            }

            let details = json["videoDetails"] as? [String: Any]
            let videoLen = (details?["lengthSeconds"] as? String).flatMap { TimeInterval($0) }

            if !preferDirectFile,
               let hlsStr = streamingData["hlsManifestUrl"] as? String,
               let hlsURL = URL(string: hlsStr) {
                self.extractAudioOnlyHLS(from: hlsURL, quality: quality, userAgent: ua, durationSeconds: videoLen) { resolved in
                    completion(resolved, resolved == nil ? error : nil)
                }
                return
            }

            if let direct = self.extractDirectM4A(from: streamingData, quality: quality, headers: ["User-Agent": ua], fallbackDuration: videoLen) {
                completion(direct, nil)
            } else {
                completion(nil, NSError(domain: "IOSClient", code: -3, userInfo: [NSLocalizedDescriptionKey: "No playable audio stream found."]))
            }
        }
    }

    private func extractAudioOnlyHLS(
        from masterURL: URL,
        quality: AudioQualityPreference,
        userAgent: String,
        durationSeconds: TimeInterval? = nil,
        completion: @escaping (ResolvedStream?) -> Void
    ) {
        var req = URLRequest(url: masterURL)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { data, _, _ in
            guard let data = data, let text = String(data: data, encoding: .utf8) else {
                completion(ResolvedStream(url: masterURL, headers: [:], qualityLabel: "AAC · HLS", sourceName: "YouTube Music", isLossless: false, fileExtension: "m3u8", durationSeconds: durationSeconds))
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
                if uriStr.contains("/itag/234/") || line.contains("GROUP-ID=\"234\"") { itag = 234 }
                else if uriStr.contains("/itag/235/") || line.contains("GROUP-ID=\"235\"") { itag = 235 }
                audioPlaylists.append((itag: itag, url: url))
            }

            let sorted = audioPlaylists.sorted { $0.itag > $1.itag }
            let chosen = (quality == .normal) ? (sorted.last ?? sorted.first) : sorted.first
            let targetURL = chosen?.url ?? masterURL
            let label = (chosen?.itag ?? 233) >= 234 ? "HIGH · AAC HLS" : "AAC · HLS"
            completion(ResolvedStream(url: targetURL, headers: [:], qualityLabel: label, sourceName: "YouTube Music", isLossless: false, fileExtension: "m3u8", durationSeconds: durationSeconds))
        }.resume()
    }

    private func extractDirectM4A(
        from streamingData: [String: Any],
        quality: AudioQualityPreference,
        headers: [String: String],
        fallbackDuration: TimeInterval? = nil
    ) -> ResolvedStream? {
        guard let adaptiveFormats = streamingData["adaptiveFormats"] as? [[String: Any]] else { return nil }
        let m4aStreams = adaptiveFormats.filter { fmt in
            guard let mime = fmt["mimeType"] as? String,
                  let urlStr = fmt["url"] as? String, !urlStr.isEmpty else { return false }
            return mime.lowercased().contains("audio/mp4")
        }

        let sorted = m4aStreams.sorted { a, b in
            let ba = max((a["bitrate"] as? Int) ?? 0, (a["averageBitrate"] as? Int) ?? 0)
            let bb = max((b["bitrate"] as? Int) ?? 0, (b["averageBitrate"] as? Int) ?? 0)
            return ba > bb
        }

        let chosen = (quality == .normal) ? (sorted.last ?? sorted.first) : sorted.first
        guard let fmt = chosen, let urlStr = fmt["url"] as? String, let url = URL(string: urlStr) else {
            return nil
        }

        let bitrate = max((fmt["bitrate"] as? Int) ?? 0, (fmt["averageBitrate"] as? Int) ?? 128000)
        let kbps = max(48, bitrate / 1000)
        let label = kbps >= 200 ? "HIGH · \(kbps) kbps AAC" : "AAC · \(kbps) kbps"

        var trueDuration = fallbackDuration
        if let msStr = fmt["approxDurationMs"] as? String, let ms = Double(msStr), ms > 1000 {
            trueDuration = ms / 1000.0
        }
        let contentLen = (fmt["contentLength"] as? String).flatMap { Int64($0) }
        var initRangeTuple: (Int64, Int64)?
        if let ir = fmt["initRange"] as? [String: Any],
           let s = (ir["start"] as? String).flatMap({ Int64($0) }),
           let e = (ir["end"] as? String).flatMap({ Int64($0) }), e > s {
            initRangeTuple = (s, e)
        }
        var indexRangeTuple: (Int64, Int64)?
        if let xr = fmt["indexRange"] as? [String: Any],
           let s = (xr["start"] as? String).flatMap({ Int64($0) }),
           let e = (xr["end"] as? String).flatMap({ Int64($0) }), e > s {
            indexRangeTuple = (s, e)
        }

        return ResolvedStream(
            url: url,
            headers: headers,
            qualityLabel: label,
            sourceName: "YouTube Music",
            isLossless: false,
            fileExtension: "m4a",
            durationSeconds: trueDuration,
            contentLength: contentLen,
            initRange: initRangeTuple,
            indexRange: indexRangeTuple
        )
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
            completion(nil, NSError(domain: "InnerTubeClient", code: -2, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"]))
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
                completion(nil, NSError(domain: "InnerTubeClient", code: code, userInfo: [NSLocalizedDescriptionKey: "YouTube HTTP \(code)"]))
                return
            }
            completion(json, nil)
        }.resume()
    }

    // MARK: - JSON Parsing Helpers

    private func parseHomeShelves(from json: [String: Any]) -> [HomeShelf] {
        var shelves: [HomeShelf] = []
        var seenTitles = Set<String>()

        var carousels: [[String: Any]] = []
        collectDictionaries(in: json, matchingKey: "musicCarouselShelfRenderer", into: &carousels)

        for carousel in carousels {
            let title = extractText(from: carousel["header"]) ?? L10n.t("Recommended", "Recomendado")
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
                seenTitles.insert(title)
                shelves.append(HomeShelf(title: title, tracks: tracks, collections: collections))
            }
        }

        // Also parse musicShelfRenderer (used by signed-in Quick Picks / Listen Again / History shelves)
        var listShelves: [[String: Any]] = []
        collectDictionaries(in: json, matchingKey: "musicShelfRenderer", into: &listShelves)
        for shelf in listShelves {
            let title = extractText(from: shelf["title"]) ?? L10n.t("Quick Picks", "Selección rápida")
            guard !seenTitles.contains(title),
                  let contents = shelf["contents"] as? [[String: Any]] else { continue }
            var tracks: [Track] = []
            for item in contents {
                if let listItem = item["musicResponsiveListItemRenderer"] as? [String: Any],
                   let track = parseTrackFromResponsiveItem(listItem) {
                    tracks.append(track)
                }
            }
            if !tracks.isEmpty {
                seenTitles.insert(title)
                shelves.append(HomeShelf(title: title, tracks: tracks, collections: []))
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
                let title = extractText(from: card["title"]) ?? "Untitled"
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
            let title = extractText(from: panel["title"]) ?? "Untitled"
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
        let title = columns.first.flatMap { extractText(from: $0) } ?? "Untitled"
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
        let title = extractText(from: item["title"]) ?? "Untitled"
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
        let title = extractText(from: item["title"]) ?? "Collection"
        let subtitle = extractText(from: item["subtitle"]) ?? ""
        let thumb = extractBestThumbnail(from: item["thumbnailRenderer"])
        let kind = inferCollectionKind(browseId: browseId, subtitle: subtitle)
        return MusicCollection(id: browseId, title: title, subtitle: subtitle, artworkURLString: thumb, kind: kind)
    }

    private func parseCollectionFromResponsiveItem(_ item: [String: Any]) -> MusicCollection? {
        guard let browseId = findFirstString(in: item["navigationEndpoint"], key: "browseId") else { return nil }
        let columns = (item["flexColumns"] as? [[String: Any]]) ?? []
        let title = columns.first.flatMap { extractText(from: $0) } ?? "Collection"
        let subtitle = columns.count > 1 ? (extractText(from: columns[1]) ?? "") : ""
        let thumb = extractBestThumbnail(from: item["thumbnail"])
        let kind = inferCollectionKind(browseId: browseId, subtitle: subtitle)
        return MusicCollection(id: browseId, title: title, subtitle: subtitle, artworkURLString: thumb, kind: kind)
    }

    private func inferCollectionKind(browseId: String, subtitle: String) -> CollectionKind {
        if browseId.hasPrefix("MPRE") || browseId.hasPrefix("OLAK") { return .album }
        if browseId.hasPrefix("UC") { return .artist }
        if subtitle.lowercased().contains("album") { return .album }
        if subtitle.lowercased().contains("artist") { return .artist }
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
            if lower == "song" || lower == "video" { return false }
            if parseDuration(part) > 0 && part.contains(":") { return false }
            if lower.contains("views") || lower.contains("plays") { return false }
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
