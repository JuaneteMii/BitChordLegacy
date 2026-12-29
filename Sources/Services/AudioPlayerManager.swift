import AVFoundation
import MediaPlayer
import UIKit

extension Notification.Name {
    static let playerStateDidChange = Notification.Name("BitChordLegacy.playerStateDidChange")
    static let playerTimeDidUpdate = Notification.Name("BitChordLegacy.playerTimeDidUpdate")
    static let playerErrorDidOccur = Notification.Name("BitChordLegacy.playerErrorDidOccur")
}

enum RepeatMode: Int {
    case off = 0
    case all = 1
    case one = 2

    var next: RepeatMode {
        return RepeatMode(rawValue: (rawValue + 1) % 3) ?? .off
    }
}

final class AudioPlayerManager {
    static let shared = AudioPlayerManager()

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var stallObserver: NSObjectProtocol?
    private var itemStatusObservation: NSKeyValueObservation?
    private var activeHLSLoader: YouTubeHLSResourceLoader?
    private var currentResolutionToken = UUID()
    private var currentProfileIndex: Int = 0
    private var currentArtworkImage: UIImage?
    private var isFetchingAutoplay = false
    private var sessionPlayedIDs = Set<String>()
    private var sleepTimer: Timer?
    private(set) var sleepTimerEndDate: Date?
    private(set) var sleepTimerAtEndOfTrack: Bool = false

    var isSleepTimerActive: Bool {
        return sleepTimerAtEndOfTrack || (sleepTimerEndDate != nil)
    }

    var sleepTimerSummary: String? {
        if sleepTimerAtEndOfTrack {
            return L10n.t("End of track", "Al terminar la canción")
        }
        if let end = sleepTimerEndDate {
            let mins = max(1, Int(ceil(end.timeIntervalSinceNow / 60.0)))
            return "\(mins) min"
        }
        return nil
    }

    func setSleepTimer(minutes: Int) {
        cancelSleepTimer()
        let seconds = TimeInterval(minutes * 60)
        sleepTimerEndDate = Date().addingTimeInterval(seconds)
        sleepTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.sleepTimerEndDate = nil
            self?.sleepTimer = nil
            self?.pause()
        }
        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
    }

    func setSleepTimerAtEndOfTrack() {
        cancelSleepTimer()
        sleepTimerAtEndOfTrack = true
        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
    }

    func cancelSleepTimer() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepTimerEndDate = nil
        sleepTimerAtEndOfTrack = false
        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
    }

    private(set) var queue: [Track] = []
    private(set) var currentIndex: Int = -1
    private(set) var isPlaying: Bool = false
    private(set) var isLoading: Bool = false
    private(set) var isShuffleEnabled: Bool = false
    private(set) var repeatMode: RepeatMode = .off

    private var currentTimeValue: TimeInterval = 0
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private var expectedDuration: TimeInterval = 0
    private var didTriggerEndForToken: UUID?
    private(set) var activeQualityLabel: String = ""
    private(set) var activeSourceName: String = ""
    private(set) var isLosslessActive: Bool = false
    private(set) var isUsingExternalAudio: Bool = false

    var currentTrack: Track? {
        guard currentIndex >= 0, currentIndex < queue.count else { return nil }
        return queue[currentIndex]
    }

    private init() {
        configureAudioSession()
        configureRemoteCommands()
        observeTime()
        observeInterruptions()
        restoreLastPlaybackState()
        InnerTubeClient.shared.warmUpAnonymousVisitor()
    }

    private func restoreLastPlaybackState() {
        let savedQueue = LibraryStore.shared.lastQueue
        if !savedQueue.isEmpty {
            queue = savedQueue
            let idx = LibraryStore.shared.lastQueueIndex
            currentIndex = (idx >= 0 && idx < savedQueue.count) ? idx : 0
        } else if let recent = LibraryStore.shared.recentlyPlayed.first {
            queue = [recent]
            currentIndex = 0
        }
        if let track = currentTrack {
            duration = track.durationSeconds
            expectedDuration = track.durationSeconds
            activeSourceName = track.source.rawValue
        }
    }

    // MARK: - Audio Session & Remote Controls

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            print("AVAudioSession error: \(error)")
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            self?.play()
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.togglePlayPause()
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.nextTrack()
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.previousTrack()
            return .success
        }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(to: posEvent.positionTime)
            return .success
        }
    }

    private func observeInterruptions() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let info = note.userInfo,
                  let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
            if type == .began {
                self?.pause()
            } else if type == .ended {
                let optRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                if AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume) {
                    self?.play()
                }
            }
        }
    }

    private func observeTime() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self else { return }
            let sec = CMTimeGetSeconds(time)
            if sec.isFinite && sec >= 0 {
                self.currentTime = sec
            }
            if let itemDuration = self.player.currentItem?.duration {
                let dur = CMTimeGetSeconds(itemDuration)
                if dur.isFinite && dur > 0 {
                    // Guard against iOS 12-14 AVPlayer inflated fMP4 duration (which causes silent tail after song ends)
                    if self.expectedDuration > 10 && dur > self.expectedDuration * 1.12 {
                        self.duration = self.expectedDuration
                    } else {
                        self.duration = dur
                    }
                }
            }
            NotificationCenter.default.post(name: .playerTimeDidUpdate, object: nil)

            // Auto-advance when reaching the true song duration so there is never an empty silent tail
            if self.isPlaying,
               self.expectedDuration > 10,
               self.currentTime >= self.expectedDuration - 0.35,
               self.didTriggerEndForToken != self.currentResolutionToken {
                self.didTriggerEndForToken = self.currentResolutionToken
                self.handleTrackFinished()
            }
        }
    }

    private func handleTrackFinished() {
        if sleepTimerAtEndOfTrack {
            sleepTimerAtEndOfTrack = false
            pause()
            return
        }
        if repeatMode == .one {
            didTriggerEndForToken = nil
            seek(to: 0)
            play()
        } else {
            nextTrack()
        }
    }

    /// Forces reloading the current song with its original YouTube Music audio (e.g. if JioSaavn/Addon matched the wrong track).
    func reloadCurrentTrackWithOriginalAudio() {
        guard let track = currentTrack else { return }
        LibraryStore.shared.setPrefersOriginalAudio(true, for: track.id)
        startCurrentTrack(forceOriginalYouTube: true)
    }

    /// Re-enables Addon / JioSaavn matching for the current song and reloads it.
    func reloadCurrentTrackWithAddonAudio() {
        guard let track = currentTrack else { return }
        LibraryStore.shared.setPrefersOriginalAudio(false, for: track.id)
        startCurrentTrack(forceOriginalYouTube: false)
    }

    // MARK: - Queue & Playback Control

    func play(track: Track, queue newQueue: [Track]? = nil, startIndex: Int? = nil) {
        if let q = newQueue, !q.isEmpty {
            queue = q
            if let idx = startIndex, idx >= 0, idx < q.count {
                currentIndex = idx
            } else if let found = q.firstIndex(where: { $0.id == track.id }) {
                currentIndex = found
            } else {
                queue.insert(track, at: 0)
                currentIndex = 0
            }
        } else {
            queue = [track]
            currentIndex = 0
            // Automatically fetch Up Next radio recommendations from YouTube Music
            if track.source == .youtubeMusic {
                InnerTubeClient.shared.fetchUpNext(videoId: track.id) { [weak self] related in
                    guard let self = self, self.currentTrack?.id == track.id else { return }
                    let existing = Set(self.queue.map { $0.id })
                    let fresh = related.filter { !existing.contains($0.id) }
                    if !fresh.isEmpty {
                        self.queue.append(contentsOf: fresh)
                        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
                    }
                }
            }
        }
        startCurrentTrack()
    }

    func playNext(_ track: Track) {
        if queue.isEmpty || currentIndex < 0 {
            play(track: track)
            return
        }
        let insertIdx = min(currentIndex + 1, queue.count)
        queue.insert(track, at: insertIdx)
        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
    }

    func addToQueue(_ track: Track) {
        if queue.isEmpty || currentIndex < 0 {
            play(track: track)
            return
        }
        queue.append(track)
        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
    }

    func jumpToQueueIndex(_ index: Int) {
        guard index >= 0, index < queue.count else { return }
        currentIndex = index
        startCurrentTrack()
    }

    func removeFromQueue(at index: Int) {
        guard index >= 0, index < queue.count, index != currentIndex else { return }
        queue.remove(at: index)
        if index < currentIndex {
            currentIndex -= 1
        }
        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func play() {
        guard currentTrack != nil else { return }
        if player.currentItem == nil && !isLoading {
            startCurrentTrack()
            return
        }
        configureAudioSession()
        player.play()
        isPlaying = true
        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
    }

    func pause() {
        player.pause()
        isPlaying = false
        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
    }

    func seek(to seconds: TimeInterval) {
        let clamped = max(0, min(seconds, max(duration, 1)))
        let cm = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cm) { [weak self] _ in
            self?.currentTime = clamped
            self?.updateNowPlayingInfo()
            NotificationCenter.default.post(name: .playerTimeDidUpdate, object: nil)
        }
    }

    func nextTrack() {
        guard !queue.isEmpty else { return }
        if isShuffleEnabled && queue.count > 1 {
            var nextIdx = Int.random(in: 0..<queue.count)
            while nextIdx == currentIndex {
                nextIdx = Int.random(in: 0..<queue.count)
            }
            currentIndex = nextIdx
            startCurrentTrack()
            return
        }
        if currentIndex + 1 < queue.count {
            currentIndex += 1
            startCurrentTrack()
            fetchInfiniteAutoplayIfNeeded()
        } else if repeatMode == .all {
            currentIndex = 0
            startCurrentTrack()
        } else if LibraryStore.shared.autoplayEnabled, let last = currentTrack {
            // Queue reached the end — fetch similar tracks immediately for infinite playback
            isLoading = true
            NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
            InnerTubeClient.shared.fetchUpNext(videoId: last.id) { [weak self] related in
                guard let self = self else { return }
                var excluded = Set(self.queue.map { $0.id })
                if LibraryStore.shared.noRepeatInSession {
                    excluded.formUnion(self.sessionPlayedIDs)
                }
                let fresh = related.filter { !excluded.contains($0.id) }
                if !fresh.isEmpty {
                    self.queue.append(contentsOf: fresh)
                    self.currentIndex += 1
                    self.startCurrentTrack()
                } else {
                    self.isLoading = false
                    self.pause()
                }
            }
        } else {
            pause()
        }
    }

    /// BitChord-style infinite autoplay: when approaching the last 2 songs of any queue,
    /// seamlessly append similar tracks from YouTube Music's radio endpoint.
    private func fetchInfiniteAutoplayIfNeeded() {
        guard LibraryStore.shared.autoplayEnabled,
              !isFetchingAutoplay,
              let track = currentTrack,
              track.source == .youtubeMusic,
              queue.count - currentIndex <= 2 else { return }

        isFetchingAutoplay = true
        InnerTubeClient.shared.fetchUpNext(videoId: track.id) { [weak self] related in
            guard let self = self else { return }
            self.isFetchingAutoplay = false
            var excluded = Set(self.queue.map { $0.id })
            if LibraryStore.shared.noRepeatInSession {
                excluded.formUnion(self.sessionPlayedIDs)
            }
            let fresh = related.filter { !excluded.contains($0.id) }
            if !fresh.isEmpty {
                self.queue.append(contentsOf: fresh)
                NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
            }
        }
    }

    func previousTrack() {
        guard !queue.isEmpty else { return }
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        if currentIndex > 0 {
            currentIndex -= 1
            startCurrentTrack()
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
            startCurrentTrack()
        } else {
            seek(to: 0)
        }
    }

    func toggleShuffle() {
        isShuffleEnabled.toggle()
        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
    }

    func cycleRepeatMode() {
        repeatMode = repeatMode.next
        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
    }

    // MARK: - Stream Resolution & Playback Start

    private func startCurrentTrack(forceOriginalYouTube: Bool = false) {
        guard let track = currentTrack else { return }

        let token = UUID()
        currentResolutionToken = token
        didTriggerEndForToken = nil
        isLoading = true
        isPlaying = false
        currentTime = 0
        duration = track.durationSeconds
        expectedDuration = track.durationSeconds
        activeQualityLabel = L10n.t("Loading...", "Cargando...")
        activeSourceName = track.source.rawValue
        isLosslessActive = false
        isUsingExternalAudio = false
        currentArtworkImage = nil

        player.pause()
        sessionPlayedIDs.insert(track.id)
        LibraryStore.shared.recordPlayed(track)
        LibraryStore.shared.saveLastPlaybackState(queue: queue, currentIndex: currentIndex)
        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
        fetchInfiniteAutoplayIfNeeded()

        ImageLoader.shared.load(track.highResArtworkURL ?? track.artworkURL) { [weak self] img in
            guard let self = self, self.currentResolutionToken == token else { return }
            self.currentArtworkImage = img
            self.updateNowPlayingInfo()
        }

        let useOriginalOnly = forceOriginalYouTube || LibraryStore.shared.prefersOriginalAudio(for: track.id)

        // 1. Offline local download takes top priority (unless explicitly forcing original YouTube)
        if !forceOriginalYouTube, let localURL = LibraryStore.shared.localFileURL(for: track.id) {
            let rec = LibraryStore.shared.downloadRecord(for: track.id)
            let label = rec?.qualityLabel ?? "OFFLINE"
            let stream = ResolvedStream(
                url: localURL,
                headers: [:],
                qualityLabel: "\(label) · Offline",
                sourceName: L10n.t("Offline Download", "Descarga local"),
                isLossless: label.uppercased().contains("LOSSLESS") || label.uppercased().contains("FLAC"),
                fileExtension: localURL.pathExtension,
                durationSeconds: track.durationSeconds > 0 ? track.durationSeconds : nil
            )
            beginPlayback(stream: stream, for: track, token: token)
            return
        }

        if useOriginalOnly && track.source == .youtubeMusic {
            resolveYouTubeAndPlay(track: track, token: token, startProfileIndex: 0)
            return
        }

        // 2. Try configured external lossless/addon server first if enabled
        ExternalSourceService.shared.resolveStream(for: track) { [weak self] externalStream in
            guard let self = self, self.currentResolutionToken == token else { return }
            if let stream = externalStream {
                self.isUsingExternalAudio = true
                self.beginPlayback(stream: stream, for: track, token: token)
                return
            }

            // 3. Race JioSaavn 320 kbps AND YouTube Music resolution IN PARALLEL so YouTube AAC starts with 0 extra wait if JioSaavn misses!
            if LibraryStore.shared.jioSaavnEnabled && track.source == .youtubeMusic {
                var jioDone = false
                var ytDone = false
                var didStartPlayback = false
                var cachedYTStream: ResolvedStream?
                var cachedYTProfile = 0
                var cachedYTError: Error?

                let tryFallbackToYouTube: () -> Void = { [weak self] in
                    guard let self = self, !didStartPlayback, self.currentResolutionToken == token else { return }
                    guard jioDone && ytDone else { return }
                    didStartPlayback = true
                    if let stream = cachedYTStream {
                        self.currentProfileIndex = cachedYTProfile
                        self.beginPlayback(stream: stream, for: track, token: token, canRetryYouTube: true)
                    } else {
                        self.isLoading = false
                        self.activeQualityLabel = "Error"
                        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
                        NotificationCenter.default.post(
                            name: .playerErrorDidOccur,
                            object: cachedYTError?.localizedDescription ?? "Could not play this track."
                        )
                    }
                }

                // Start YouTube resolution immediately in parallel
                resolveEffectiveYouTubeVideoId(for: track) { [weak self] effectiveId in
                    guard let self = self, self.currentResolutionToken == token else { return }
                    InnerTubeClient.shared.resolveStream(
                        videoId: effectiveId,
                        quality: LibraryStore.shared.audioQuality,
                        startProfileIndex: 0
                    ) { [weak self] ytStream, usedIndex, error in
                        guard let self = self, self.currentResolutionToken == token else { return }
                        ytDone = true
                        cachedYTStream = ytStream
                        cachedYTProfile = usedIndex
                        cachedYTError = error
                        tryFallbackToYouTube()
                    }
                }

                // Start JioSaavn lookup in parallel (capped at 2.2s so slow JioSaavn never stalls AAC startup)
                JioSaavnService.shared.resolveStream(for: track, quality: LibraryStore.shared.audioQuality) { [weak self] saavnStream in
                    guard let self = self, !didStartPlayback, self.currentResolutionToken == token else { return }
                    jioDone = true
                    if let stream = saavnStream {
                        didStartPlayback = true
                        self.isUsingExternalAudio = true
                        self.beginPlayback(stream: stream, for: track, token: token)
                    } else {
                        tryFallbackToYouTube()
                    }
                }

                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
                    guard let self = self, !didStartPlayback, self.currentResolutionToken == token else { return }
                    if !jioDone {
                        jioDone = true
                        tryFallbackToYouTube()
                    }
                }
                return
            }

            // 4. Fallback to YouTube Music high quality
            self.resolveYouTubeAndPlay(track: track, token: token, startProfileIndex: 0)
        }
    }

    private func trackLooksLikeMusicVideo(_ track: Track) -> Bool {
        let titleLow = track.title.lowercased()
        let markers = ["official video", "music video", "video oficial", "lyric video", "(mv)", "[mv]", "official mv"]
        if markers.contains(where: { titleLow.contains($0) }) { return true }
        if let artStr = track.artworkURL?.absoluteString.lowercased(),
           artStr.contains("i.ytimg.com") || artStr.contains("ytimg.com/vi/") {
            return true
        }
        return false
    }

    private func resolveEffectiveYouTubeVideoId(for track: Track, completion: @escaping (String) -> Void) {
        if LibraryStore.shared.preferMusicOnlyVersion && trackLooksLikeMusicVideo(track) {
            InnerTubeClient.shared.findOfficialAudioVideoId(for: track) { atvId in
                completion((atvId?.isEmpty == false) ? atvId! : track.id)
            }
        } else {
            completion(track.id)
        }
    }

    private func resolveYouTubeAndPlay(track: Track, token: UUID, startProfileIndex: Int) {
        let startResolve: (String) -> Void = { [weak self] vid in
            guard let self = self, self.currentResolutionToken == token else { return }
            InnerTubeClient.shared.resolveStream(
                videoId: vid,
                quality: LibraryStore.shared.audioQuality,
                startProfileIndex: startProfileIndex
            ) { [weak self] ytStream, usedIndex, error in
                guard let self = self, self.currentResolutionToken == token else { return }
                if let stream = ytStream {
                    self.currentProfileIndex = usedIndex
                    self.beginPlayback(stream: stream, for: track, token: token, canRetryYouTube: true)
                } else if vid != track.id {
                    InnerTubeClient.shared.resolveStream(
                        videoId: track.id,
                        quality: LibraryStore.shared.audioQuality,
                        startProfileIndex: startProfileIndex
                    ) { [weak self] fbStream, fbUsed, fbErr in
                        guard let self = self, self.currentResolutionToken == token else { return }
                        if let stream = fbStream {
                            self.currentProfileIndex = fbUsed
                            self.beginPlayback(stream: stream, for: track, token: token, canRetryYouTube: true)
                        } else {
                            self.isLoading = false
                            self.activeQualityLabel = "Error"
                            NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
                            NotificationCenter.default.post(
                                name: .playerErrorDidOccur,
                                object: fbErr?.localizedDescription ?? "Could not play this track."
                            )
                        }
                    }
                } else {
                    self.isLoading = false
                    self.activeQualityLabel = "Error"
                    NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
                    NotificationCenter.default.post(
                        name: .playerErrorDidOccur,
                        object: error?.localizedDescription ?? "Could not play this track."
                    )
                }
            }
        }
        if startProfileIndex == 0 {
            resolveEffectiveYouTubeVideoId(for: track, completion: startResolve)
        } else {
            startResolve(track.id)
        }
    }

    private func beginPlayback(stream: ResolvedStream, for track: Track, token: UUID, canRetryYouTube: Bool = false) {
        guard currentResolutionToken == token else { return }

        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
            endObserver = nil
        }
        if let stallObs = stallObserver {
            NotificationCenter.default.removeObserver(stallObs)
            stallObserver = nil
        }
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        activeHLSLoader?.cancelAll()
        activeHLSLoader = nil

        let asset: AVURLAsset
        let isYouTubeFMP4 = !stream.url.isFileURL && stream.fileExtension == "m4a" && stream.url.host?.contains("googlevideo.com") == true
        if isYouTubeFMP4 {
            if #available(iOS 15.0, *) {
                // iOS 15+ AVPlayer natively reconnects googlevideo.com with instant startup
                if !stream.headers.isEmpty {
                    asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": stream.headers])
                } else {
                    asset = AVURLAsset(url: stream.url)
                }
            } else if let initRange = stream.initRange, let indexRange = stream.indexRange {
                // iOS 12-14: convert YouTube fMP4 DASH into a native Apple fMP4 HLS (.m3u8) playlist via its 300-byte sidx box!
                // CoreMedia downloads only the first 10s segment (~150 KB) and starts playing immediately with zero 1-min cutoff.
                let loader = YouTubeHLSResourceLoader(realURL: stream.url, initRange: initRange, indexRange: indexRange)
                activeHLSLoader = loader
                asset = loader.makeAsset()
            } else {
                asset = AVURLAsset(url: stream.url)
            }
        } else if !stream.headers.isEmpty && !stream.url.isFileURL {
            asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": stream.headers])
        } else {
            asset = AVURLAsset(url: stream.url)
        }

        let item = AVPlayerItem(asset: asset)
        // Buffer only ~5 seconds ahead so iOS 12 HLS starts playing after the very first 10s segment!
        item.preferredForwardBufferDuration = 5.0

        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            guard let self = self, self.currentResolutionToken == token else { return }
            if observedItem.status == .readyToPlay {
                DispatchQueue.main.async {
                    if self.isPlaying && self.currentResolutionToken == token {
                        self.player.playImmediately(atRate: 1.0)
                    }
                }
            } else if observedItem.status == .failed {
                DispatchQueue.main.async {
                    if canRetryYouTube {
                        self.resolveYouTubeAndPlay(track: track, token: token, startProfileIndex: self.currentProfileIndex + 1)
                    } else {
                        self.isLoading = false
                        self.isPlaying = false
                        self.activeQualityLabel = "Error"
                        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
                        NotificationCenter.default.post(
                            name: .playerErrorDidOccur,
                            object: observedItem.error?.localizedDescription ?? "Audio playback failed."
                        )
                    }
                }
            }
        }

        player.replaceCurrentItem(with: item)

        if let streamDur = stream.durationSeconds, streamDur > 5 {
            expectedDuration = streamDur
            duration = streamDur
        } else if track.durationSeconds > 5 {
            expectedDuration = track.durationSeconds
            duration = track.durationSeconds
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, self.didTriggerEndForToken != token else { return }
            self.didTriggerEndForToken = token
            self.handleTrackFinished()
        }

        // Auto-resume if iOS 12 AVPlayer briefly stalls waiting for the next 128 KB Range chunk
        stallObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, self.isPlaying, self.currentResolutionToken == token else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                if self.isPlaying && self.currentResolutionToken == token {
                    self.player.playImmediately(atRate: 1.0)
                }
            }
        }

        configureAudioSession()
        player.automaticallyWaitsToMinimizeStalling = true
        player.play()
        isLoading = false
        isPlaying = true
        activeQualityLabel = stream.qualityLabel
        activeSourceName = stream.sourceName
        isLosslessActive = stream.isLossless
        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let album = track.album {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let img = currentArtworkImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
