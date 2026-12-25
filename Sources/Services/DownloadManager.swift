import Foundation

struct ActiveDownloadItem {
    let track: Track
    var progress: Float
    var statusText: String
    var qualityLabel: String
}

final class DownloadManager: NSObject, URLSessionDownloadDelegate {
    static let shared = DownloadManager()

    private var session: URLSession!
    private var itemsByTrackID: [String: ActiveDownloadItem] = [:]
    private var orderedTrackIDs: [String] = []
    private var tasksByTrackID: [String: URLSessionDownloadTask] = [:]
    private var trackIDByTaskID: [Int: String] = [:]
    private var streamByTrackID: [String: ResolvedStream] = [:]
    private var completionByTrackID: [String: (Bool, String) -> Void] = [:]
    private var lastNotifyTime: [String: TimeInterval] = [:]

    var activeDownloads: [ActiveDownloadItem] {
        return orderedTrackIDs.compactMap { itemsByTrackID[$0] }
    }

    var overallProgress: Float {
        let items = activeDownloads
        guard !items.isEmpty else { return 0 }
        let sum = items.reduce(Float(0)) { $0 + $1.progress }
        return sum / Float(items.count)
    }

    private override init() {
        super.init()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForResource = 300
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }

    func isDownloading(_ trackId: String) -> Bool {
        return itemsByTrackID[trackId] != nil
    }

    func cancelDownload(trackId: String) {
        if let task = tasksByTrackID[trackId] {
            task.cancel()
        }
        finishDownload(trackId: trackId, ok: false, message: L10n.t("Cancelled", "Cancelada"))
    }

    func download(track: Track, completion: @escaping (Bool, String) -> Void) {
        if LibraryStore.shared.localFileURL(for: track.id) != nil {
            completion(true, L10n.t("Already downloaded", "Ya descargada"))
            return
        }
        guard itemsByTrackID[track.id] == nil else {
            completion(false, L10n.t("Download already in progress", "Descarga ya en curso"))
            return
        }

        let item = ActiveDownloadItem(
            track: track,
            progress: 0,
            statusText: L10n.t("Preparing...", "Preparando..."),
            qualityLabel: ""
        )
        itemsByTrackID[track.id] = item
        orderedTrackIDs.append(track.id)
        completionByTrackID[track.id] = completion
        NotificationCenter.default.post(name: .downloadsDidChange, object: nil)

        // 1. Try external lossless/addon source first if configured
        ExternalSourceService.shared.resolveStream(for: track) { [weak self] addonStream in
            DispatchQueue.main.async {
                guard let self = self, self.itemsByTrackID[track.id] != nil else { return }
                if let stream = addonStream {
                    self.startDownloadTask(stream, for: track)
                    return
                }
                // 2. Fallback to YouTube Music high quality
                InnerTubeClient.shared.resolveStream(videoId: track.id, quality: LibraryStore.shared.audioQuality, preferDirectFile: true) { [weak self] ytStream, _, error in
                    DispatchQueue.main.async {
                        guard let self = self, self.itemsByTrackID[track.id] != nil else { return }
                        guard let stream = ytStream else {
                            self.finishDownload(trackId: track.id, ok: false, message: error?.localizedDescription ?? L10n.t("Could not resolve audio stream", "No se pudo obtener el audio"))
                            return
                        }
                        if stream.fileExtension == "m3u8" {
                            self.finishDownload(trackId: track.id, ok: false, message: L10n.t("This track only returned HLS and cannot be saved as a single file.", "Esta canción solo devolvió HLS y no se puede guardar como archivo."))
                            return
                        }
                        self.startDownloadTask(stream, for: track)
                    }
                }
            }
        }
    }

    private func startDownloadTask(_ stream: ResolvedStream, for track: Track) {
        var request = URLRequest(url: stream.url)
        for (k, v) in stream.headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        streamByTrackID[track.id] = stream
        itemsByTrackID[track.id]?.qualityLabel = stream.qualityLabel
        itemsByTrackID[track.id]?.statusText = "0%"
        NotificationCenter.default.post(name: .downloadsDidChange, object: nil)

        let task = session.downloadTask(with: request)
        tasksByTrackID[track.id] = task
        trackIDByTaskID[task.taskIdentifier] = track.id
        task.resume()
    }

    private func finishDownload(trackId: String, ok: Bool, message: String) {
        if let task = tasksByTrackID.removeValue(forKey: trackId) {
            trackIDByTaskID.removeValue(forKey: task.taskIdentifier)
        }
        streamByTrackID.removeValue(forKey: trackId)
        itemsByTrackID.removeValue(forKey: trackId)
        orderedTrackIDs.removeAll { $0 == trackId }
        lastNotifyTime.removeValue(forKey: trackId)
        let cb = completionByTrackID.removeValue(forKey: trackId)
        NotificationCenter.default.post(name: .downloadsDidChange, object: nil)
        cb?(ok, message)
    }

    // MARK: - URLSessionDownloadDelegate

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let trackId = trackIDByTaskID[downloadTask.taskIdentifier] else { return }
        let progress: Float
        if totalBytesExpectedToWrite > 0 {
            progress = min(max(Float(totalBytesWritten) / Float(totalBytesExpectedToWrite), 0), 1)
        } else {
            progress = 0.25
        }
        let pct = Int((progress * 100).rounded())
        itemsByTrackID[trackId]?.progress = progress
        itemsByTrackID[trackId]?.statusText = "\(pct)%"

        let now = Date().timeIntervalSinceReferenceDate
        if now - (lastNotifyTime[trackId] ?? 0) >= 0.15 || pct >= 100 {
            lastNotifyTime[trackId] = now
            NotificationCenter.default.post(name: .downloadsDidChange, object: nil)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let trackId = trackIDByTaskID[downloadTask.taskIdentifier],
              let item = itemsByTrackID[trackId],
              let stream = streamByTrackID[trackId] else { return }

        let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        guard code >= 200, code < 300 else {
            finishDownload(trackId: trackId, ok: false, message: "Download failed (HTTP \(code))")
            return
        }

        let safeId = trackId.replacingOccurrences(of: ":", with: "_").replacingOccurrences(of: "/", with: "_")
        let fileName = "\(safeId).\(stream.fileExtension)"
        let destURL = LibraryStore.shared.downloadsDirectoryURL.appendingPathComponent(fileName)

        do {
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.moveItem(at: location, to: destURL)
            LibraryStore.shared.registerDownload(track: item.track, fileName: fileName, qualityLabel: stream.qualityLabel)
            finishDownload(trackId: trackId, ok: true, message: L10n.t("Downloaded (\(stream.qualityLabel))", "Descargada (\(stream.qualityLabel))"))
        } catch {
            finishDownload(trackId: trackId, ok: false, message: "Could not save file: \(error.localizedDescription)")
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error,
              let trackId = trackIDByTaskID[task.taskIdentifier],
              itemsByTrackID[trackId] != nil else { return }
        finishDownload(trackId: trackId, ok: false, message: error.localizedDescription)
    }
}
