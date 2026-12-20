import Foundation

extension Notification.Name {
    static let libraryDidChange = Notification.Name("BitChordLegacy.libraryDidChange")
    static let downloadsDidChange = Notification.Name("BitChordLegacy.downloadsDidChange")
    static let languageDidChange = Notification.Name("BitChordLegacy.languageDidChange")
    static let themeDidChange = Notification.Name("BitChordLegacy.themeDidChange")
}

struct DownloadedTrackRecord: Codable, Equatable {
    let track: Track
    let fileName: String
    let qualityLabel: String
    let downloadedAt: Date
}

final class LibraryStore {
    static let shared = LibraryStore()

    private struct PersistedState: Codable {
        var favorites: [Track]
        var recentlyPlayed: [Track]
        var playlists: [UserPlaylist]
        var downloads: [DownloadedTrackRecord]
        var externalSources: [ExternalSourceConfig]
        var audioQuality: AudioQualityPreference
        var jioSaavnEnabled: Bool?
        var appLanguage: AppLanguage?
        var originalAudioTrackIDs: [String]?
        var appearanceMode: AppAppearanceMode?
        var autoplayEnabled: Bool?
        var animatedCoversEnabled: Bool?
    }

    private let stateFileURL: URL
    let downloadsDirectoryURL: URL
    private let ioQueue = DispatchQueue(label: "app.bitchord.legacy.library", qos: .utility)

    private(set) var favorites: [Track] = []
    private(set) var recentlyPlayed: [Track] = []
    private(set) var playlists: [UserPlaylist] = []
    private(set) var downloads: [DownloadedTrackRecord] = []
    private(set) var externalSources: [ExternalSourceConfig] = []
    var audioQuality: AudioQualityPreference = .max {
        didSet { save() }
    }
    var jioSaavnEnabled: Bool = true {
        didSet { save() }
    }
    var appLanguage: AppLanguage = .system {
        didSet {
            save()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .languageDidChange, object: nil)
            }
        }
    }
    var appearanceMode: AppAppearanceMode = .dark {
        didSet {
            save()
            DispatchQueue.main.async {
                Theme.applyGlobalAppearance()
                NotificationCenter.default.post(name: .themeDidChange, object: nil)
            }
        }
    }
    var autoplayEnabled: Bool = true {
        didSet { save() }
    }
    var animatedCoversEnabled: Bool = true {
        didSet { save() }
    }
    private(set) var originalAudioTrackIDs = Set<String>()

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let appDir = docs.appendingPathComponent("BitChordLegacy", isDirectory: true)
        downloadsDirectoryURL = appDir.appendingPathComponent("Downloads", isDirectory: true)
        stateFileURL = appDir.appendingPathComponent("library_state.json")

        try? FileManager.default.createDirectory(at: downloadsDirectoryURL, withIntermediateDirectories: true)
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: stateFileURL),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return
        }
        favorites = state.favorites
        recentlyPlayed = state.recentlyPlayed
        playlists = state.playlists
        downloads = state.downloads.filter { FileManager.default.fileExists(atPath: downloadsDirectoryURL.appendingPathComponent($0.fileName).path) }
        externalSources = state.externalSources
        audioQuality = state.audioQuality
        jioSaavnEnabled = state.jioSaavnEnabled ?? true
        appLanguage = state.appLanguage ?? .system
        originalAudioTrackIDs = Set(state.originalAudioTrackIDs ?? [])
        appearanceMode = state.appearanceMode ?? .dark
        autoplayEnabled = state.autoplayEnabled ?? true
        animatedCoversEnabled = state.animatedCoversEnabled ?? true
    }

    private func save() {
        let state = PersistedState(
            favorites: favorites,
            recentlyPlayed: recentlyPlayed,
            playlists: playlists,
            downloads: downloads,
            externalSources: externalSources,
            audioQuality: audioQuality,
            jioSaavnEnabled: jioSaavnEnabled,
            appLanguage: appLanguage,
            originalAudioTrackIDs: Array(originalAudioTrackIDs),
            appearanceMode: appearanceMode,
            autoplayEnabled: autoplayEnabled,
            animatedCoversEnabled: animatedCoversEnabled
        )
        ioQueue.async { [stateFileURL] in
            if let data = try? JSONEncoder().encode(state) {
                try? data.write(to: stateFileURL, options: .atomic)
            }
        }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        }
    }

    // MARK: - Favorites

    func isFavorite(_ track: Track) -> Bool {
        return favorites.contains { $0.id == track.id }
    }

    func toggleFavorite(_ track: Track) {
        if let idx = favorites.firstIndex(where: { $0.id == track.id }) {
            favorites.remove(at: idx)
        } else {
            favorites.insert(track, at: 0)
        }
        save()
    }

    // MARK: - Recently Played

    func recordPlayed(_ track: Track) {
        recentlyPlayed.removeAll { $0.id == track.id }
        recentlyPlayed.insert(track, at: 0)
        if recentlyPlayed.count > 50 {
            recentlyPlayed = Array(recentlyPlayed.prefix(50))
        }
        save()
    }

    // MARK: - Playlists

    func createPlaylist(name: String, initialTrack: Track? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let playlist = UserPlaylist(
            id: UUID().uuidString,
            name: trimmed,
            tracks: initialTrack.map { [$0] } ?? [],
            createdAt: Date()
        )
        playlists.insert(playlist, at: 0)
        save()
    }

    func addTrack(_ track: Track, toPlaylistId id: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        if !playlists[idx].tracks.contains(where: { $0.id == track.id }) {
            playlists[idx].tracks.append(track)
            save()
        }
    }

    func removeTrack(at trackIndex: Int, fromPlaylistId id: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }),
              trackIndex < playlists[idx].tracks.count else { return }
        playlists[idx].tracks.remove(at: trackIndex)
        save()
    }

    func deletePlaylist(id: String) {
        playlists.removeAll { $0.id == id }
        save()
    }

    // MARK: - Downloads

    func localFileURL(for trackId: String) -> URL? {
        guard let rec = downloads.first(where: { $0.track.id == trackId }) else { return nil }
        let url = downloadsDirectoryURL.appendingPathComponent(rec.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func downloadRecord(for trackId: String) -> DownloadedTrackRecord? {
        return downloads.first { $0.track.id == trackId }
    }

    func registerDownload(track: Track, fileName: String, qualityLabel: String) {
        downloads.removeAll { $0.track.id == track.id }
        downloads.insert(DownloadedTrackRecord(track: track, fileName: fileName, qualityLabel: qualityLabel, downloadedAt: Date()), at: 0)
        save()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .downloadsDidChange, object: nil)
        }
    }

    func removeDownload(trackId: String) {
        if let rec = downloads.first(where: { $0.track.id == trackId }) {
            let url = downloadsDirectoryURL.appendingPathComponent(rec.fileName)
            try? FileManager.default.removeItem(at: url)
        }
        downloads.removeAll { $0.track.id == trackId }
        save()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .downloadsDidChange, object: nil)
        }
    }

    // MARK: - External Sources (Addons / Subsonic / Custom Servers)

    func upsertExternalSource(_ source: ExternalSourceConfig) {
        if let idx = externalSources.firstIndex(where: { $0.id == source.id }) {
            externalSources[idx] = source
        } else {
            externalSources.append(source)
        }
        save()
    }

    func deleteExternalSource(id: String) {
        externalSources.removeAll { $0.id == id }
        save()
    }

    func toggleExternalSource(id: String, enabled: Bool) {
        guard let idx = externalSources.firstIndex(where: { $0.id == id }) else { return }
        externalSources[idx].isEnabled = enabled
        save()
    }

    // MARK: - Per-Track Original YouTube Audio Override

    func prefersOriginalAudio(for trackId: String) -> Bool {
        return originalAudioTrackIDs.contains(trackId)
    }

    func setPrefersOriginalAudio(_ preferOriginal: Bool, for trackId: String) {
        if preferOriginal {
            originalAudioTrackIDs.insert(trackId)
        } else {
            originalAudioTrackIDs.remove(trackId)
        }
        save()
    }
}
