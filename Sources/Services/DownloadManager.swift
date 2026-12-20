import Foundation

final class DownloadManager {
    static let shared = DownloadManager()

    private let session: URLSession
    private var activeTrackIDs = Set<String>()

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForResource = 300
        session = URLSession(configuration: config)
    }

    func isDownloading(_ trackId: String) -> Bool {
        return activeTrackIDs.contains(trackId)
    }

    func download(track: Track, completion: @escaping (Bool, String) -> Void) {
        if LibraryStore.shared.localFileURL(for: track.id) != nil {
            completion(true, "Ya está descargada")
            return
        }
        guard !activeTrackIDs.contains(track.id) else {
            completion(false, "Descarga ya en curso")
            return
        }
        activeTrackIDs.insert(track.id)
        NotificationCenter.default.post(name: .downloadsDidChange, object: nil)

        let finish: (Bool, String) -> Void = { [weak self] ok, msg in
            DispatchQueue.main.async {
                self?.activeTrackIDs.remove(track.id)
                NotificationCenter.default.post(name: .downloadsDidChange, object: nil)
                completion(ok, msg)
            }
        }

        // 1. Try external lossless/addon source first if configured
        ExternalSourceService.shared.resolveStream(for: track) { [weak self] addonStream in
            if let stream = addonStream {
                self?.downloadStream(stream, for: track, completion: finish)
                return
            }
            // 2. Fallback to YouTube Music high quality
            InnerTubeClient.shared.resolveStream(videoId: track.id, quality: LibraryStore.shared.audioQuality, preferDirectFile: true) { ytStream, _, error in
                guard let stream = ytStream else {
                    finish(false, error?.localizedDescription ?? "No se pudo obtener el audio")
                    return
                }
                if stream.fileExtension == "m3u8" {
                    finish(false, "Este tema solo devolvió HLS y no se puede guardar como archivo directo.")
                    return
                }
                self?.downloadStream(stream, for: track, completion: finish)
            }
        }
    }

    private func downloadStream(_ stream: ResolvedStream, for track: Track, completion: @escaping (Bool, String) -> Void) {
        var request = URLRequest(url: stream.url)
        for (k, v) in stream.headers {
            request.setValue(v, forHTTPHeaderField: k)
        }

        session.downloadTask(with: request) { tempURL, response, error in
            if let error = error {
                completion(false, error.localizedDescription)
                return
            }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 200
            guard code >= 200, code < 300, let tempURL = tempURL else {
                completion(false, "Error descargando archivo (HTTP \(code))")
                return
            }

            let safeId = track.id.replacingOccurrences(of: ":", with: "_").replacingOccurrences(of: "/", with: "_")
            let fileName = "\(safeId).\(stream.fileExtension)"
            let destURL = LibraryStore.shared.downloadsDirectoryURL.appendingPathComponent(fileName)

            do {
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.moveItem(at: tempURL, to: destURL)
                LibraryStore.shared.registerDownload(track: track, fileName: fileName, qualityLabel: stream.qualityLabel)
                completion(true, "Descargada (\(stream.qualityLabel))")
            } catch {
                completion(false, "No se pudo guardar: \(error.localizedDescription)")
            }
        }.resume()
    }
}
