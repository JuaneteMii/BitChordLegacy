import Foundation

enum ArtworkURLUpgrader {
    static func upgrade(_ raw: String?, size: Int = 1000) -> URL? {
        guard var str = raw, !str.isEmpty else { return nil }
        // Upgrade any Google / YouTube Music =wNNN-hNNN thumbnail to crisp HD
        if let regex = try? NSRegularExpression(pattern: "w\\d+-h\\d+", options: []) {
            str = regex.stringByReplacingMatches(
                in: str,
                options: [],
                range: NSRange(location: 0, length: (str as NSString).length),
                withTemplate: "w\(size)-h\(size)"
            )
        }
        if let sRegex = try? NSRegularExpression(pattern: "=s\\d+", options: []) {
            str = sRegex.stringByReplacingMatches(
                in: str,
                options: [],
                range: NSRange(location: 0, length: (str as NSString).length),
                withTemplate: "=s\(size)"
            )
        }
        // Upgrade JioSaavn & Apple Music / YouTube thumbnails
        str = str
            .replacingOccurrences(of: "_50x50", with: "_500x500")
            .replacingOccurrences(of: "_150x150", with: "_500x500")
            .replacingOccurrences(of: "/default.jpg", with: "/sddefault.jpg")
            .replacingOccurrences(of: "/mqdefault.jpg", with: "/sddefault.jpg")
            .replacingOccurrences(of: "/hqdefault.jpg", with: "/sddefault.jpg")
            .replacingOccurrences(of: "100x100bb", with: "\(size)x\(size)bb")
        return URL(string: str) ?? URL(string: raw ?? "")
    }
}

enum AudioSourceKind: String, Codable {
    case youtubeMusic = "YouTube Music"
    case jioSaavn = "JioSaavn"
    case addon = "Addon"
    case subsonic = "Subsonic"
    case local = "Local"
}

enum AudioQualityPreference: String, Codable, CaseIterable {
    case max = "Maximum (Lossless / High AAC)"
    case high = "High (AAC)"
    case normal = "Normal (Data Saver)"
}

struct Track: Codable, Equatable, Hashable {
    let id: String              // YouTube videoId or external track id
    let title: String
    let artist: String
    let album: String?
    let durationSeconds: TimeInterval
    let artworkURLString: String?
    let source: AudioSourceKind
    let directStreamURLString: String?
    let qualityLabel: String?

    init(
        id: String,
        title: String,
        artist: String,
        album: String? = nil,
        durationSeconds: TimeInterval = 0,
        artworkURLString: String? = nil,
        source: AudioSourceKind = .youtubeMusic,
        directStreamURLString: String? = nil,
        qualityLabel: String? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.artworkURLString = artworkURLString
        self.source = source
        self.directStreamURLString = directStreamURLString
        self.qualityLabel = qualityLabel
    }

    var artworkURL: URL? {
        return ArtworkURLUpgrader.upgrade(artworkURLString, size: 600)
    }

    var highResArtworkURL: URL? {
        return ArtworkURLUpgrader.upgrade(artworkURLString, size: 1000)
    }

    var formattedDuration: String {
        guard durationSeconds > 0 else { return "" }
        let total = Int(durationSeconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

struct ResolvedStream {
    let url: URL
    let headers: [String: String]
    let qualityLabel: String
    let sourceName: String
    let isLossless: Bool
    let fileExtension: String
    let durationSeconds: TimeInterval?
    let contentLength: Int64?
    let initRange: (Int64, Int64)?
    let indexRange: (Int64, Int64)?

    init(
        url: URL,
        headers: [String: String],
        qualityLabel: String,
        sourceName: String,
        isLossless: Bool,
        fileExtension: String,
        durationSeconds: TimeInterval? = nil,
        contentLength: Int64? = nil,
        initRange: (Int64, Int64)? = nil,
        indexRange: (Int64, Int64)? = nil
    ) {
        self.url = url
        self.headers = headers
        self.qualityLabel = qualityLabel
        self.sourceName = sourceName
        self.isLossless = isLossless
        self.fileExtension = fileExtension
        self.durationSeconds = durationSeconds
        self.contentLength = contentLength
        self.initRange = initRange
        self.indexRange = indexRange
    }
}

enum CollectionKind: String, Codable {
    case album
    case playlist
    case artist
}

struct MusicCollection: Codable, Equatable {
    let id: String      // browseId
    let title: String
    let subtitle: String
    let artworkURLString: String?
    let kind: CollectionKind

    var artworkURL: URL? {
        return ArtworkURLUpgrader.upgrade(artworkURLString, size: 1000)
    }
}

struct HomeShelf {
    let title: String
    let tracks: [Track]
    let collections: [MusicCollection]
}

struct ArtistProfile {
    let id: String
    let name: String
    let description: String?
    let subscribers: String?
    let artworkURLString: String?
    let topSongs: [Track]
    let shelves: [HomeShelf]

    var artworkURL: URL? {
        return ArtworkURLUpgrader.upgrade(artworkURLString, size: 1000)
    }
}

struct AccountLibraryData {
    let playlists: [MusicCollection]
    let albums: [MusicCollection]
    let artists: [MusicCollection]
    let likedSongs: [Track]
    let history: [Track]
}

enum AppAppearanceMode: String, Codable, CaseIterable {
    case dark = "dark"
    case light = "light"
    case system = "system"

    var displayName: String {
        switch self {
        case .dark: return L10n.t("Dark", "Oscuro")
        case .light: return L10n.t("Light", "Claro")
        case .system: return L10n.t("Automatic (System)", "Automático (Sistema)")
        }
    }
}

struct UserPlaylist: Codable, Equatable {
    let id: String
    var name: String
    var tracks: [Track]
    let createdAt: Date
}

enum ExternalServerType: String, Codable, CaseIterable {
    case bitChordAddon = "BitChord Addon (manifest.json)"
    case subsonic = "Subsonic / Navidrome"
    case customJSON = "Custom JSON / HTTP Server"
}

struct ExternalSourceConfig: Codable, Equatable {
    let id: String
    var name: String
    var type: ExternalServerType
    var baseURL: String
    var username: String?
    var passwordOrToken: String?
    var isEnabled: Bool
    var priority: Int
}

struct LyricLine: Equatable {
    let time: TimeInterval?   // nil for unsynced plain lyrics
    let text: String
}

struct LyricsResult {
    let lines: [LyricLine]
    let isSynced: Bool
    let provider: String
}
