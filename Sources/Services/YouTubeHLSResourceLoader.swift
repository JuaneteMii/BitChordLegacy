import AVFoundation
import Foundation

/// Converts a YouTube DASH fragmented `audio/mp4` stream (using its `initRange` and ~300-byte `sidx` index box)
/// into a native Apple fMP4 HLS playlist (`#EXT-X-VERSION:7`, `.m3u8`) in memory.
///
/// Why this is dramatically faster and more reliable on iOS 12–14:
/// - Only the ~1 KB `.m3u8` text playlist is served via `AVAssetResourceLoaderDelegate`.
/// - Every audio segment URI points directly to `https://...googlevideo.com/...&range=START-END` (~10s / ~150 KB).
/// - Apple's native CoreMedia HLS engine downloads only the 700-byte init header + first 10s segment and starts
///   playing immediately (~1–2 seconds), with zero 1-minute TCP cutoff, zero Swift byte-proxying, exact duration,
///   and instant seeking.
final class YouTubeHLSResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let customScheme = "bitchordhls"

    private let realURL: URL
    private let initRange: (Int64, Int64)
    private let indexRange: (Int64, Int64)
    private let session: URLSession
    private let queue = DispatchQueue(label: "app.bitchord.legacy.hlsloader")

    private var m3u8Data: Data?
    private var loadError: Error?
    private var pendingRequests: [AVAssetResourceLoadingRequest] = []
    private var sidxTask: URLSessionDataTask?
    private var isCancelled = false

    init(realURL: URL, initRange: (Int64, Int64), indexRange: (Int64, Int64)) {
        self.realURL = realURL
        self.initRange = initRange
        self.indexRange = indexRange
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        self.session = URLSession(configuration: config)
        super.init()

        // Immediately start fetching the ~300-byte sidx box
        fetchSidxAndBuildPlaylist()
    }

    func makeAsset() -> AVURLAsset {
        let proxyURL = URL(string: "\(YouTubeHLSResourceLoader.customScheme)://stream/index.m3u8")!
        let asset = AVURLAsset(url: proxyURL)
        asset.resourceLoader.setDelegate(self, queue: queue)
        return asset
    }

    func cancelAll() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.isCancelled = true
            self.sidxTask?.cancel()
            self.sidxTask = nil
            self.pendingRequests.removeAll()
            self.session.invalidateAndCancel()
        }
    }

    // MARK: - AVAssetResourceLoaderDelegate

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard !isCancelled else { return false }

        if let data = m3u8Data {
            respond(loadingRequest, with: data)
            return true
        }
        if let err = loadError {
            loadingRequest.finishLoading(with: err)
            return true
        }
        pendingRequests.append(loadingRequest)
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        pendingRequests.removeAll { $0 === loadingRequest }
    }

    // MARK: - sidx Fetch & HLS Playlist Generation

    private func fetchSidxAndBuildPlaylist() {
        let baseStr = realURL.absoluteString
        let sep = baseStr.contains("?") ? "&" : "?"
        guard let sidxURL = URL(string: "\(baseStr)\(sep)range=\(indexRange.0)-\(indexRange.1)") else {
            finishAllWithError(NSError(domain: "YouTubeHLS", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid sidx URL"]))
            return
        }

        let task = session.dataTask(with: sidxURL) { [weak self] data, _, error in
            guard let self = self else { return }
            self.queue.async {
                guard !self.isCancelled else { return }
                guard let data = data,
                      let playlist = self.buildM3U8(fromSidx: data),
                      let playlistData = playlist.data(using: .utf8) else {
                    self.finishAllWithError(error ?? NSError(domain: "YouTubeHLS", code: -2, userInfo: [NSLocalizedDescriptionKey: "Failed to parse sidx box"]))
                    return
                }
                self.m3u8Data = playlistData
                let waiting = self.pendingRequests
                self.pendingRequests.removeAll()
                for req in waiting where !req.isCancelled {
                    self.respond(req, with: playlistData)
                }
            }
        }
        sidxTask = task
        task.resume()
    }

    private func respond(_ loadingRequest: AVAssetResourceLoadingRequest, with data: Data) {
        if let info = loadingRequest.contentInformationRequest {
            info.contentType = "com.apple.mpegurl"
            info.contentLength = Int64(data.count)
            info.isByteRangeAccessSupported = false
        }
        loadingRequest.dataRequest?.respond(with: data)
        loadingRequest.finishLoading()
    }

    private func finishAllWithError(_ error: Error) {
        loadError = error
        let waiting = pendingRequests
        pendingRequests.removeAll()
        for req in waiting where !req.isCancelled {
            req.finishLoading(with: error)
        }
    }

    /// Parses an ISO BMFF `sidx` (Segment Index) box and builds a valid `#EXT-X-VERSION:7` fMP4 HLS playlist.
    private func buildM3U8(fromSidx data: Data) -> String? {
        guard data.count >= 32 else { return nil }
        // Verify 'sidx' FourCC at offset 4..7
        if data[4] != 0x73 || data[5] != 0x69 || data[6] != 0x64 || data[7] != 0x78 {
            return nil
        }

        let version = data[8]
        let timescale = Double(readUInt32(data, at: 16))
        guard timescale > 0 else { return nil }

        let firstOffset: Int64
        var pos: Int
        if version == 0 {
            guard data.count >= 32 else { return nil }
            firstOffset = Int64(readUInt32(data, at: 24))
            pos = 28
        } else {
            guard data.count >= 40 else { return nil }
            firstOffset = Int64(readUInt64(data, at: 28))
            pos = 36
        }

        guard pos + 4 <= data.count else { return nil }
        let refCount = Int(readUInt16(data, at: pos + 2))
        pos += 4
        guard refCount > 0, pos + refCount * 12 <= data.count else { return nil }

        let baseStr = realURL.absoluteString
        let sep = baseStr.contains("?") ? "&" : "?"

        var segments: [(start: Int64, end: Int64, duration: Double)] = []
        segments.reserveCapacity(refCount)
        var curOffset = indexRange.1 + 1 + firstOffset
        var maxDur: Double = 1.0

        for _ in 0..<refCount {
            let w1 = readUInt32(data, at: pos)
            let dur = readUInt32(data, at: pos + 4)
            pos += 12
            let size = Int64(w1 & 0x7FFFFFFF)
            let sec = Double(dur) / timescale
            guard size > 0, sec > 0 else { continue }
            segments.append((start: curOffset, end: curOffset + size - 1, duration: sec))
            curOffset += size
            if sec > maxDur { maxDur = sec }
        }

        guard !segments.isEmpty else { return nil }
        let targetDuration = max(1, Int(ceil(maxDur)))

        var lines: [String] = [
            "#EXTM3U",
            "#EXT-X-VERSION:7",
            "#EXT-X-TARGETDURATION:\(targetDuration)",
            "#EXT-X-MEDIA-SEQUENCE:0",
            "#EXT-X-PLAYLIST-TYPE:VOD",
            "#EXT-X-MAP:URI=\"\(baseStr)\(sep)range=\(initRange.0)-\(initRange.1)\""
        ]
        for seg in segments {
            lines.append(String(format: "#EXTINF:%.3f,", seg.duration))
            lines.append("\(baseStr)\(sep)range=\(seg.start)-\(seg.end)")
        }
        lines.append("#EXT-X-ENDLIST")
        return lines.joined(separator: "\n")
    }

    private func readUInt16(_ d: Data, at o: Int) -> UInt16 {
        return (UInt16(d[o]) << 8) | UInt16(d[o + 1])
    }

    private func readUInt32(_ d: Data, at o: Int) -> UInt32 {
        return (UInt32(d[o]) << 24) | (UInt32(d[o + 1]) << 16) | (UInt32(d[o + 2]) << 8) | UInt32(d[o + 3])
    }

    private func readUInt64(_ d: Data, at o: Int) -> UInt64 {
        let hi = UInt64(readUInt32(d, at: o))
        let lo = UInt64(readUInt32(d, at: o + 4))
        return (hi << 32) | lo
    }
}
