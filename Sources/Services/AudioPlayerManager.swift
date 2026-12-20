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
    private var itemStatusObservation: NSKeyValueObservation?
    private var currentResolutionToken = UUID()
    private var currentProfileIndex: Int = 0
    private var currentArtworkImage: UIImage?

    private(set) var queue: [Track] = []
    private(set) var currentIndex: Int = -1
    private(set) var isPlaying: Bool = false
    private(set) var isLoading: Bool = false
    private(set) var isShuffleEnabled: Bool = false
    private(set) var repeatMode: RepeatMode = .off

    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var activeQualityLabel: String = ""
    private(set) var activeSourceName: String = ""
    private(set) var isLosslessActive: Bool = false

    var currentTrack: Track? {
        guard currentIndex >= 0, currentIndex < queue.count else { return nil }
        return queue[currentIndex]
    }

    private init() {
        configureAudioSession()
        configureRemoteCommands()
        observeTime()
        observeInterruptions()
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
                    self.duration = dur
                }
            }
            NotificationCenter.default.post(name: .playerTimeDidUpdate, object: nil)
        }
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
        } else if repeatMode == .all {
            currentIndex = 0
            startCurrentTrack()
        } else {
            pause()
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

    private func startCurrentTrack() {
        guard let track = currentTrack else { return }

        let token = UUID()
        currentResolutionToken = token
        isLoading = true
        isPlaying = false
        currentTime = 0
        duration = track.durationSeconds
        activeQualityLabel = "Cargando..."
        activeSourceName = track.source.rawValue
        isLosslessActive = false
        currentArtworkImage = nil

        player.pause()
        LibraryStore.shared.recordPlayed(track)
        NotificationCenter.default.post(name: .playerStateDidChange, object: nil)

        ImageLoader.shared.load(track.highResArtworkURL ?? track.artworkURL) { [weak self] img in
            guard let self = self, self.currentResolutionToken == token else { return }
            self.currentArtworkImage = img
            self.updateNowPlayingInfo()
        }

        // 1. Offline local download takes top priority
        if let localURL = LibraryStore.shared.localFileURL(for: track.id) {
            let rec = LibraryStore.shared.downloadRecord(for: track.id)
            let label = rec?.qualityLabel ?? "OFFLINE"
            let stream = ResolvedStream(
                url: localURL,
                headers: [:],
                qualityLabel: "\(label) · Offline",
                sourceName: "Descarga local",
                isLossless: label.uppercased().contains("LOSSLESS") || label.uppercased().contains("FLAC"),
                fileExtension: localURL.pathExtension
            )
            beginPlayback(stream: stream, for: track, token: token)
            return
        }

        // 2. Try configured external lossless/addon server first if enabled
        ExternalSourceService.shared.resolveStream(for: track) { [weak self] externalStream in
            guard let self = self, self.currentResolutionToken == token else { return }
            if let stream = externalStream {
                self.beginPlayback(stream: stream, for: track, token: token)
                return
            }

            // 3. Fallback to YouTube Music high quality (with automatic client retry if AVPlayer rejects a URL)
            self.resolveYouTubeAndPlay(track: track, token: token, startProfileIndex: 0)
        }
    }

    private func resolveYouTubeAndPlay(track: Track, token: UUID, startProfileIndex: Int) {
        InnerTubeClient.shared.resolveStream(
            videoId: track.id,
            quality: LibraryStore.shared.audioQuality,
            startProfileIndex: startProfileIndex
        ) { [weak self] ytStream, usedIndex, error in
            guard let self = self, self.currentResolutionToken == token else { return }
            if let stream = ytStream {
                self.currentProfileIndex = usedIndex
                self.beginPlayback(stream: stream, for: track, token: token, canRetryYouTube: true)
            } else {
                self.isLoading = false
                self.activeQualityLabel = "Error"
                NotificationCenter.default.post(name: .playerStateDidChange, object: nil)
                NotificationCenter.default.post(
                    name: .playerErrorDidOccur,
                    object: error?.localizedDescription ?? "No se pudo reproducir la canción."
                )
            }
        }
    }

    private func beginPlayback(stream: ResolvedStream, for track: Track, token: UUID, canRetryYouTube: Bool = false) {
        guard currentResolutionToken == token else { return }

        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
            endObserver = nil
        }
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil

        let asset: AVURLAsset
        if !stream.headers.isEmpty && !stream.url.isFileURL {
            asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": stream.headers])
        } else {
            asset = AVURLAsset(url: stream.url)
        }

        let item = AVPlayerItem(asset: asset)

        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            guard let self = self, self.currentResolutionToken == token else { return }
            if observedItem.status == .failed {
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
                            object: observedItem.error?.localizedDescription ?? "No se pudo reproducir el flujo de audio."
                        )
                    }
                }
            }
        }

        player.replaceCurrentItem(with: item)

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            if self.repeatMode == .one {
                self.seek(to: 0)
                self.play()
            } else {
                self.nextTrack()
            }
        }

        configureAudioSession()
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
