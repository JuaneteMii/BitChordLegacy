import UIKit

/// Memory-first artwork loader that ONLY persists artwork on disk for offline-downloaded tracks.
/// Browsed covers are kept solely in a bounded RAM cache (`NSCache`) so storage never balloons on 16/32 GB devices.
final class ImageLoader {
    static let shared = ImageLoader()

    private let memoryCache = NSCache<NSString, UIImage>()
    private let diskCacheDir: URL
    private let session: URLSession
    private let ioQueue = DispatchQueue(label: "app.bitchord.legacy.imageloader", qos: .utility)

    private init() {
        memoryCache.countLimit = 120
        memoryCache.totalCostLimit = 24 * 1024 * 1024

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        diskCacheDir = caches.appendingPathComponent("ArtworkCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskCacheDir, withIntermediateDirectories: true)

        // Remove legacy 100 MB disk URLCache from older versions so storage is immediately reclaimed
        let legacyURLCache = caches.appendingPathComponent("artwork_urlcache", isDirectory: true)
        ioQueue.async {
            try? FileManager.default.removeItem(at: legacyURLCache)
        }

        let config = URLSessionConfiguration.default
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 15
        session = URLSession(configuration: config)
    }

    @discardableResult
    func load(_ url: URL?, completion: @escaping (UIImage?) -> Void) -> URLSessionDataTask? {
        guard let url = url else {
            DispatchQueue.main.async { completion(nil) }
            return nil
        }

        let key = url.absoluteString as NSString
        if let cached = memoryCache.object(forKey: key) {
            DispatchQueue.main.async { completion(cached) }
            return nil
        }

        // Check disk cache (only populated for offline-downloaded tracks)
        let fileURL = diskURL(for: url.absoluteString)
        if let data = try? Data(contentsOf: fileURL), let img = UIImage(data: data) {
            memoryCache.setObject(img, forKey: key, cost: data.count)
            DispatchQueue.main.async { completion(img) }
            return nil
        }

        // Fetch from network and keep in RAM only (never write browsed covers to disk)
        let task = session.dataTask(with: url) { [weak self] data, _, _ in
            guard let self = self, let data = data, let img = UIImage(data: data) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self.memoryCache.setObject(img, forKey: key, cost: data.count)
            DispatchQueue.main.async { completion(img) }
        }
        task.resume()
        return task
    }

    /// Saves artwork to disk exclusively for an offline-downloaded track.
    func cacheArtworkForDownload(track: Track) {
        let urls = [track.artworkURL, track.highResArtworkURL].compactMap { $0 }
        var seen = Set<String>()
        for url in urls {
            guard seen.insert(url.absoluteString).inserted else { continue }
            let dest = diskURL(for: url.absoluteString)
            if FileManager.default.fileExists(atPath: dest.path) { continue }
            session.dataTask(with: url) { [weak self] data, _, _ in
                guard let self = self, let data = data, let img = UIImage(data: data) else { return }
                self.memoryCache.setObject(img, forKey: url.absoluteString as NSString, cost: data.count)
                self.ioQueue.async {
                    try? data.write(to: dest, options: .atomic)
                }
            }.resume()
        }
    }

    /// Removes disk-cached artwork when an offline-downloaded track is deleted.
    func removeCachedArtwork(for track: Track) {
        let urls = [track.artworkURL, track.highResArtworkURL].compactMap { $0 }
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            for url in urls {
                try? FileManager.default.removeItem(at: self.diskURL(for: url.absoluteString))
            }
        }
    }

    /// Removes any leftover disk-cached covers that do not belong to currently downloaded tracks.
    func pruneNonDownloadedArtwork(keeping downloadedTracks: [Track]) {
        var allowedFileNames = Set<String>()
        for track in downloadedTracks {
            for url in [track.artworkURL, track.highResArtworkURL].compactMap({ $0 }) {
                allowedFileNames.insert(diskURL(for: url.absoluteString).lastPathComponent)
            }
        }
        ioQueue.async { [diskCacheDir] in
            let fm = FileManager.default
            guard let files = try? fm.contentsOfDirectory(at: diskCacheDir, includingPropertiesForKeys: nil, options: []) else { return }
            for file in files where !allowedFileNames.contains(file.lastPathComponent) {
                try? fm.removeItem(at: file)
            }
        }
    }

    func clearCache() {
        memoryCache.removeAllObjects()
        ioQueue.async { [diskCacheDir] in
            try? FileManager.default.removeItem(at: diskCacheDir)
            try? FileManager.default.createDirectory(at: diskCacheDir, withIntermediateDirectories: true)
        }
    }

    func diskCacheSizeFormatted() -> String {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: diskCacheDir, includingPropertiesForKeys: [.fileSizeKey], options: []) else {
            return "0.0 MB"
        }
        var totalBytes: Int64 = 0
        for f in files {
            if let size = (try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                totalBytes += Int64(size)
            }
        }
        let mb = Double(totalBytes) / (1024.0 * 1024.0)
        return String(format: "%.1f MB", mb)
    }

    private func diskURL(for string: String) -> URL {
        let safe = Data(string.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
            .prefix(80)
        return diskCacheDir.appendingPathComponent(String(safe) + ".img")
    }
}
