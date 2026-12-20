import Foundation

/// Downloads YouTube `audio/mp4` streams in fast 512 KB HTTP Range chunks into a local cache `.m4a` file.
/// Why: YouTube's googlevideo CDN resets single long TCP connections after ~1 MB (~1 minute of audio).
/// Modern iOS 16+ AVPlayer reconnects automatically, but iOS 12 AVPlayer goes silent at ~1 minute.
/// Downloading via chunked Range requests completes in ~1-2 seconds and hands AVPlayer a local `.m4a`
/// that plays 100% reliably from start to finish on iOS 12 (iPad Air, iPhone 6) through iOS 18+.
final class StreamCacheManager {
    static let shared = StreamCacheManager()

    private let cacheDir: URL
    private let session: URLSession
    private let chunkSize: Int64 = 512 * 1024 // 512 KB chunks avoid YouTube single-stream throttle & 1MB reset
    private let maxCacheBytes: Int64 = 150 * 1024 * 1024 // 150 MB rolling cache

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        cacheDir = caches.appendingPathComponent("StreamCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 60
        session = URLSession(configuration: config)
    }

    func cachedFileURL(for trackId: String) -> URL? {
        let file = destinationURL(for: trackId)
        if let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
           let size = attrs[.size] as? Int64, size > 32 * 1024 {
            return file
        }
        return nil
    }

    func fetchToLocalFile(
        trackId: String,
        streamURL: URL,
        headers: [String: String],
        expectedContentLength: Int64?,
        completion: @escaping (URL?) -> Void
    ) {
        if let existing = cachedFileURL(for: trackId) {
            DispatchQueue.main.async { completion(existing) }
            return
        }

        let dest = destinationURL(for: trackId)
        let temp = cacheDir.appendingPathComponent("\(safeName(trackId))_\(UUID().uuidString).tmp")
        FileManager.default.createFile(atPath: temp.path, contents: nil, attributes: nil)
        guard let handle = try? FileHandle(forWritingTo: temp) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }

        downloadNextChunk(
            url: streamURL,
            headers: headers,
            offset: 0,
            totalLength: expectedContentLength,
            handle: handle,
            tempURL: temp,
            destURL: dest,
            retries: 0,
            completion: completion
        )
    }

    private func downloadNextChunk(
        url: URL,
        headers: [String: String],
        offset: Int64,
        totalLength: Int64?,
        handle: FileHandle,
        tempURL: URL,
        destURL: URL,
        retries: Int,
        completion: @escaping (URL?) -> Void
    ) {
        let endByte: Int64
        if let total = totalLength, total > 0 {
            if offset >= total {
                finish(handle: handle, tempURL: tempURL, destURL: destURL, success: true, completion: completion)
                return
            }
            endByte = min(offset + chunkSize - 1, total - 1)
        } else {
            endByte = offset + chunkSize - 1
        }

        var req = URLRequest(url: url)
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        req.setValue("bytes=\(offset)-\(endByte)", forHTTPHeaderField: "Range")

        session.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else { return }

            let http = response as? HTTPURLResponse
            let code = http?.statusCode ?? 0

            if let data = data, !data.isEmpty, (code == 206 || code == 200) {
                handle.write(data)
                let newOffset = offset + Int64(data.count)

                var knownTotal = totalLength
                if knownTotal == nil, let contentRange = http?.allHeaderFields["Content-Range"] as? String ?? http?.allHeaderFields["content-range"] as? String {
                    // Format: bytes 0-524287/3449447
                    if let slash = contentRange.lastIndex(of: "/"),
                       let total = Int64(contentRange[contentRange.index(after: slash)...].trimmingCharacters(in: .whitespaces)) {
                        knownTotal = total
                    }
                }

                if code == 200 {
                    // Server returned the full file in one response
                    self.finish(handle: handle, tempURL: tempURL, destURL: destURL, success: true, completion: completion)
                    return
                }

                if let total = knownTotal, newOffset >= total {
                    self.finish(handle: handle, tempURL: tempURL, destURL: destURL, success: true, completion: completion)
                    return
                }

                if Int64(data.count) < self.chunkSize && knownTotal == nil {
                    self.finish(handle: handle, tempURL: tempURL, destURL: destURL, success: true, completion: completion)
                    return
                }

                self.downloadNextChunk(
                    url: url,
                    headers: headers,
                    offset: newOffset,
                    totalLength: knownTotal,
                    handle: handle,
                    tempURL: tempURL,
                    destURL: destURL,
                    retries: 0,
                    completion: completion
                )
            } else if code == 416 && offset > 0 {
                // Range Not Satisfiable after reading bytes means we reached EOF cleanly
                self.finish(handle: handle, tempURL: tempURL, destURL: destURL, success: true, completion: completion)
            } else if retries < 2 && error != nil {
                self.downloadNextChunk(
                    url: url,
                    headers: headers,
                    offset: offset,
                    totalLength: totalLength,
                    handle: handle,
                    tempURL: tempURL,
                    destURL: destURL,
                    retries: retries + 1,
                    completion: completion
                )
            } else {
                self.finish(handle: handle, tempURL: tempURL, destURL: destURL, success: false, completion: completion)
            }
        }.resume()
    }

    private func finish(handle: FileHandle, tempURL: URL, destURL: URL, success: Bool, completion: @escaping (URL?) -> Void) {
        handle.closeFile()
        if success {
            try? FileManager.default.removeItem(at: destURL)
            do {
                try FileManager.default.moveItem(at: tempURL, to: destURL)
                evictIfNeeded()
                DispatchQueue.main.async { completion(destURL) }
                return
            } catch {
                try? FileManager.default.removeItem(at: tempURL)
            }
        } else {
            try? FileManager.default.removeItem(at: tempURL)
        }
        DispatchQueue.main.async { completion(nil) }
    }

    private func evictIfNeeded() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }
        var entries: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0
        for u in urls where u.pathExtension == "m4a" {
            let vals = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let sz = Int64(vals?.fileSize ?? 0)
            let dt = vals?.contentModificationDate ?? Date.distantPast
            entries.append((u, sz, dt))
            total += sz
        }
        guard total > maxCacheBytes else { return }
        for e in entries.sorted(by: { $0.date < $1.date }) {
            try? fm.removeItem(at: e.url)
            total -= e.size
            if total <= maxCacheBytes / 2 { break }
        }
    }

    private func destinationURL(for trackId: String) -> URL {
        return cacheDir.appendingPathComponent("\(safeName(trackId)).m4a")
    }

    private func safeName(_ raw: String) -> String {
        return raw.replacingOccurrences(of: ":", with: "_").replacingOccurrences(of: "/", with: "_")
    }
}
