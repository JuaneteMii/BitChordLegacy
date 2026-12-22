import UIKit

final class ImageLoader {
    static let shared = ImageLoader()

    private let memoryCache = NSCache<NSString, UIImage>()
    private let diskCacheDir: URL
    private let session: URLSession
    private let ioQueue = DispatchQueue(label: "app.bitchord.legacy.imageloader", qos: .utility)

    private init() {
        memoryCache.countLimit = 250
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        diskCacheDir = caches.appendingPathComponent("ArtworkCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskCacheDir, withIntermediateDirectories: true)

        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 20 * 1024 * 1024, diskCapacity: 100 * 1024 * 1024, diskPath: "artwork_urlcache")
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

        let fileURL = diskURL(for: url.absoluteString)
        if let data = try? Data(contentsOf: fileURL), let img = UIImage(data: data) {
            memoryCache.setObject(img, forKey: key)
            DispatchQueue.main.async { completion(img) }
            return nil
        }

        let task = session.dataTask(with: url) { [weak self] data, _, _ in
            guard let self = self, let data = data, let img = UIImage(data: data) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self.memoryCache.setObject(img, forKey: key)
            self.ioQueue.async {
                try? data.write(to: fileURL, options: .atomic)
            }
            DispatchQueue.main.async { completion(img) }
        }
        task.resume()
        return task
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
            return "0 MB"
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
