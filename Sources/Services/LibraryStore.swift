import Foundation

extension Notification.Name {
    static let libraryDidChange = Notification.Name("BitChordLegacy.libraryDidChange")
    static let downloadsDidChange = Notification.Name("BitChordLegacy.downloadsDidChange")
    static let languageDidChange = Notification.Name("BitChordLegacy.languageDidChange")
    static let themeDidChange = Notification.Name("BitChordLegacy.themeDidChange")
}

enum PlayerStyleMode: String, Codable, CaseIterable {
    case modern
    case ios13
    case ios12

    var displayName: String {
        switch self {
        case .modern: return L10n.t("Modern (iOS 14+)", "Moderno (iOS 14+)")
        case .ios13: return L10n.t("Legacy (iOS 13)", "Heredado (iOS 13)")
        case .ios12: return L10n.t("Classic (iOS 12)", "Clásico (iOS 12)")
        }
    }

    var shortName: String {
        switch self {
        case .modern: return L10n.t("Modern", "Moderno")
        case .ios13: return "iOS 13"
        case .ios12: return "iOS 12"
        }
    }

    var subtitle: String {
        switch self {
        case .modern: return L10n.t("Full-screen animated color backdrop", "Fondo de color animado a pantalla completa")
        case .ios13: return L10n.t("Card sheet; color backdrop only in Lyrics", "Ventana clásica; fondo de color solo en Letras")
        case .ios12: return L10n.t("Authentic iOS 12 card with scroll-down queue & iOS 12 icons", "Ventana clásica de iOS 12 con cola al deslizar e iconos iOS 12")
        }
    }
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
        var preferMusicOnlyVersion: Bool?
        var appLanguage: AppLanguage?
        var originalAudioTrackIDs: [String]?
        var appearanceMode: AppAppearanceMode?
        var autoplayEnabled: Bool?
        var animatedCoversEnabled: Bool?
        var showTechnicalSpecs: Bool?
        var hideVolumeBar: Bool?
        var reduceAnimations: Bool?
        var dimInactiveLyrics: Bool?
        var swipeToPlayNext: Bool?
        var noRepeatInSession: Bool?
        var showQueueHistory: Bool?
        var legacyPlayerStyle: Bool?
        var playerStyle: PlayerStyleMode?
        var wordByWordLyricsEnabled: Bool?
        var classicIOS12Icons: Bool?
        var hasCompletedOnboarding: Bool?
        var lastQueue: [Track]?
        var lastQueueIndex: Int?
        var playCounts: [String: Int]?
        var artistPlayCounts: [String: Int]?
        var playedTracksCache: [String: Track]?
        var totalListeningSeconds: TimeInterval?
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
    var preferMusicOnlyVersion: Bool = true {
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
    var showTechnicalSpecs: Bool = true {
        didSet { save() }
    }
    var hideVolumeBar: Bool = false {
        didSet { save() }
    }
    var reduceAnimations: Bool = false {
        didSet { save() }
    }
    var dimInactiveLyrics: Bool = true {
        didSet { save() }
    }
    var swipeToPlayNext: Bool = true {
        didSet { save() }
    }
    var noRepeatInSession: Bool = true {
        didSet { save() }
    }
    var showQueueHistory: Bool = false {
        didSet { save() }
    }
    var playerStyle: PlayerStyleMode = .modern {
        didSet {
            save()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .themeDidChange, object: nil)
            }
        }
    }
    var legacyPlayerStyle: Bool {
        get { return playerStyle == .ios13 }
        set { playerStyle = newValue ? .ios13 : .modern }
    }
    var wordByWordLyricsEnabled: Bool = true {
        didSet { save() }
    }
    var classicIOS12Icons: Bool = false {
        didSet {
            save()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .themeDidChange, object: nil)
            }
        }
    }
    var hasCompletedOnboarding: Bool {
        get { return UserDefaults.standard.bool(forKey: "bitchord.hasCompletedOnboarding") }
        set {
            UserDefaults.standard.set(newValue, forKey: "bitchord.hasCompletedOnboarding")
            save()
        }
    }
    private(set) var lastQueue: [Track] = []
    private(set) var lastQueueIndex: Int = -1

    func saveLastPlaybackState(queue: [Track], currentIndex: Int) {
        lastQueue = Array(queue.prefix(30))
        lastQueueIndex = (currentIndex >= 0 && currentIndex < lastQueue.count) ? currentIndex : (lastQueue.isEmpty ? -1 : 0)
        save()
    }
    private(set) var originalAudioTrackIDs = Set<String>()
    private(set) var playCounts: [String: Int] = [:]
    private(set) var artistPlayCounts: [String: Int] = [:]
    private(set) var playedTracksCache: [String: Track] = [:]
    private(set) var totalListeningSeconds: TimeInterval = 0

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
        preferMusicOnlyVersion = state.preferMusicOnlyVersion ?? true
        appLanguage = state.appLanguage ?? .system
        originalAudioTrackIDs = Set(state.originalAudioTrackIDs ?? [])
        appearanceMode = state.appearanceMode ?? .dark
        autoplayEnabled = state.autoplayEnabled ?? true
        animatedCoversEnabled = state.animatedCoversEnabled ?? true
        showTechnicalSpecs = state.showTechnicalSpecs ?? true
        hideVolumeBar = state.hideVolumeBar ?? false
        reduceAnimations = state.reduceAnimations ?? false
        dimInactiveLyrics = state.dimInactiveLyrics ?? true
        swipeToPlayNext = state.swipeToPlayNext ?? true
        noRepeatInSession = state.noRepeatInSession ?? true
        showQueueHistory = state.showQueueHistory ?? false
        if let style = state.playerStyle {
            playerStyle = style
        } else if state.legacyPlayerStyle == true {
            playerStyle = .ios13
        } else {
            playerStyle = .modern
        }
        wordByWordLyricsEnabled = state.wordByWordLyricsEnabled ?? true
        classicIOS12Icons = state.classicIOS12Icons ?? false
        if state.hasCompletedOnboarding == true {
            UserDefaults.standard.set(true, forKey: "bitchord.hasCompletedOnboarding")
        }
        lastQueue = state.lastQueue ?? []
        lastQueueIndex = state.lastQueueIndex ?? -1
        playCounts = state.playCounts ?? [:]
        artistPlayCounts = state.artistPlayCounts ?? [:]
        playedTracksCache = state.playedTracksCache ?? [:]
        totalListeningSeconds = state.totalListeningSeconds ?? 0
        ImageLoader.shared.pruneNonDownloadedArtwork(keeping: downloads.map { $0.track })
    }

    private func buildPersistedState() -> PersistedState {
        return PersistedState(
            favorites: favorites,
            recentlyPlayed: recentlyPlayed,
            playlists: playlists,
            downloads: downloads,
            externalSources: externalSources,
            audioQuality: audioQuality,
            jioSaavnEnabled: jioSaavnEnabled,
            preferMusicOnlyVersion: preferMusicOnlyVersion,
            appLanguage: appLanguage,
            originalAudioTrackIDs: Array(originalAudioTrackIDs),
            appearanceMode: appearanceMode,
            autoplayEnabled: autoplayEnabled,
            animatedCoversEnabled: animatedCoversEnabled,
            showTechnicalSpecs: showTechnicalSpecs,
            hideVolumeBar: hideVolumeBar,
            reduceAnimations: reduceAnimations,
            dimInactiveLyrics: dimInactiveLyrics,
            swipeToPlayNext: swipeToPlayNext,
            noRepeatInSession: noRepeatInSession,
            showQueueHistory: showQueueHistory,
            legacyPlayerStyle: playerStyle == .ios13,
            playerStyle: playerStyle,
            wordByWordLyricsEnabled: wordByWordLyricsEnabled,
            classicIOS12Icons: classicIOS12Icons,
            hasCompletedOnboarding: hasCompletedOnboarding,
            lastQueue: lastQueue,
            lastQueueIndex: lastQueueIndex,
            playCounts: playCounts,
            artistPlayCounts: artistPlayCounts,
            playedTracksCache: playedTracksCache,
            totalListeningSeconds: totalListeningSeconds
        )
    }

    private func save() {
        let state = buildPersistedState()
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
        let nowLiked: Bool
        if let idx = favorites.firstIndex(where: { $0.id == track.id }) {
            favorites.remove(at: idx)
            nowLiked = false
        } else {
            favorites.insert(track, at: 0)
            nowLiked = true
        }
        save()
        if track.source == .youtubeMusic && AuthStore.shared.isSignedIn {
            InnerTubeClient.shared.setTrackLiked(videoId: track.id, liked: nowLiked)
        }
    }

    // MARK: - Recently Played

    func recordPlayed(_ track: Track) {
        recentlyPlayed.removeAll { $0.id == track.id }
        recentlyPlayed.insert(track, at: 0)
        if recentlyPlayed.count > 50 {
            recentlyPlayed = Array(recentlyPlayed.prefix(50))
        }
        playCounts[track.id, default: 0] += 1
        playedTracksCache[track.id] = track
        let artistKey = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if !artistKey.isEmpty {
            artistPlayCounts[artistKey, default: 0] += 1
        }
        totalListeningSeconds += (track.durationSeconds > 15 ? track.durationSeconds : 180)
        save()
    }

    // MARK: - Listening Stats (Resumen anual / Replay)

    var totalPlayCount: Int {
        return playCounts.values.reduce(0, +)
    }

    func topPlayedTracks(limit: Int = 25) -> [(track: Track, count: Int)] {
        return playCounts
            .sorted { $0.value > $1.value }
            .prefix(limit)
            .compactMap { id, count in
                guard let t = playedTracksCache[id] ?? recentlyPlayed.first(where: { $0.id == id }) ?? favorites.first(where: { $0.id == id }) else {
                    return nil
                }
                return (track: t, count: count)
            }
    }

    func topPlayedArtists(limit: Int = 15) -> [(artist: String, count: Int)] {
        return artistPlayCounts
            .sorted { $0.value > $1.value }
            .prefix(limit)
            .map { (artist: $0.key, count: $0.value) }
    }

    // MARK: - JSON Backup Export & Import

    func exportBackupData() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        return try? encoder.encode(buildPersistedState())
    }

    func importBackupData(_ data: Data) -> Bool {
        guard let state = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return false
        }
        favorites = state.favorites
        recentlyPlayed = state.recentlyPlayed
        playlists = state.playlists
        externalSources = state.externalSources
        audioQuality = state.audioQuality
        jioSaavnEnabled = state.jioSaavnEnabled ?? true
        preferMusicOnlyVersion = state.preferMusicOnlyVersion ?? true
        appLanguage = state.appLanguage ?? .system
        originalAudioTrackIDs = Set(state.originalAudioTrackIDs ?? [])
        appearanceMode = state.appearanceMode ?? .dark
        autoplayEnabled = state.autoplayEnabled ?? true
        animatedCoversEnabled = state.animatedCoversEnabled ?? true
        showTechnicalSpecs = state.showTechnicalSpecs ?? true
        hideVolumeBar = state.hideVolumeBar ?? false
        reduceAnimations = state.reduceAnimations ?? false
        dimInactiveLyrics = state.dimInactiveLyrics ?? true
        swipeToPlayNext = state.swipeToPlayNext ?? true
        noRepeatInSession = state.noRepeatInSession ?? true
        showQueueHistory = state.showQueueHistory ?? false
        if let style = state.playerStyle {
            playerStyle = style
        } else if state.legacyPlayerStyle == true {
            playerStyle = .ios13
        } else {
            playerStyle = .modern
        }
        wordByWordLyricsEnabled = state.wordByWordLyricsEnabled ?? true
        classicIOS12Icons = state.classicIOS12Icons ?? false
        if state.hasCompletedOnboarding == true {
            UserDefaults.standard.set(true, forKey: "bitchord.hasCompletedOnboarding")
        }
        lastQueue = state.lastQueue ?? []
        lastQueueIndex = state.lastQueueIndex ?? -1
        playCounts = state.playCounts ?? [:]
        artistPlayCounts = state.artistPlayCounts ?? [:]
        playedTracksCache = state.playedTracksCache ?? [:]
        totalListeningSeconds = state.totalListeningSeconds ?? 0
        save()
        return true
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
        ImageLoader.shared.cacheArtworkForDownload(track: track)
        save()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .downloadsDidChange, object: nil)
        }
    }

    func removeDownload(trackId: String) {
        if let rec = downloads.first(where: { $0.track.id == trackId }) {
            let url = downloadsDirectoryURL.appendingPathComponent(rec.fileName)
            try? FileManager.default.removeItem(at: url)
            ImageLoader.shared.removeCachedArtwork(for: rec.track)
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
