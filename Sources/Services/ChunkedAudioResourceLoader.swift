import AVFoundation
import Foundation

/// AVAssetResourceLoaderDelegate that serves YouTube `audio/mp4` (fMP4/DASH) to AVPlayer
/// using fast 256 KB HTTP Range chunks with an in-memory block cache and proper cancellation.
/// Designed specifically for 1 GB RAM iOS 12 devices (iPhone 6, iPad Air) through iOS 18+.
final class ChunkedAudioResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let customScheme = "bitchordyt"

    private let realURL: URL
    private let headers: [String: String]
    private var totalContentLength: Int64
    private let session: URLSession
    private let queue = DispatchQueue(label: "app.bitchord.legacy.resourceloader")
    private let blockSize: Int64 = 128 * 1024 // 128 KB blocks (~8s audio): ultra-fast startup on iOS 12, zero 1MB YouTube resets
    private var blockCache: [Int64: Data] = [:]
    private let maxCachedBlocks = 32 // ~4 MB max RAM per track (safe for 1 GB iPhone 6 / iPad Air)
    private var tasksByRequest: [ObjectIdentifier: URLSessionDataTask] = [:]
    private var isCancelled = false

    init(realURL: URL, headers: [String: String], contentLength: Int64?) {
        self.realURL = realURL
        self.headers = headers
        self.totalContentLength = contentLength ?? 0
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 45
        config.httpMaximumConnectionsPerHost = 2
        self.session = URLSession(configuration: config)
        super.init()
    }

    func makeAsset() -> AVURLAsset {
        var comps = URLComponents(url: realURL, resolvingAgainstBaseURL: false) ?? URLComponents()
        comps.scheme = ChunkedAudioResourceLoader.customScheme
        let proxyURL = comps.url ?? URL(string: "\(ChunkedAudioResourceLoader.customScheme)://stream.mp4")!
        let asset = AVURLAsset(url: proxyURL)
        asset.resourceLoader.setDelegate(self, queue: queue)
        return asset
    }

    func cancelAll() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.isCancelled = true
            for (_, task) in self.tasksByRequest { task.cancel() }
            self.tasksByRequest.removeAll()
            self.blockCache.removeAll()
            self.session.invalidateAndCancel()
        }
    }

    // MARK: - AVAssetResourceLoaderDelegate

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard !isCancelled else { return false }

        if let infoReq = loadingRequest.contentInformationRequest, totalContentLength > 0 {
            fillContentInfo(infoReq, length: totalContentLength)
            if loadingRequest.dataRequest == nil {
                loadingRequest.finishLoading()
                return true
            }
        }

        guard let dataReq = loadingRequest.dataRequest else {
            probeContentLength(for: loadingRequest)
            return true
        }

        let startOffset = dataReq.currentOffset
        let requestedLen = Int64(dataReq.requestedLength)
        let remaining: Int64
        if dataReq.requestsAllDataToEndOfResource {
            remaining = totalContentLength > startOffset ? (totalContentLength - startOffset) : Int64.max
        } else {
            remaining = requestedLen
        }

        serveNextSlice(
            loadingRequest: loadingRequest,
            dataRequest: dataReq,
            offset: startOffset,
            remaining: remaining,
            retries: 0
        )
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        let key = ObjectIdentifier(loadingRequest)
        if let task = tasksByRequest.removeValue(forKey: key) {
            task.cancel()
        }
    }

    // MARK: - Block-Cached Range Streaming

    private func probeContentLength(for loadingRequest: AVAssetResourceLoadingRequest) {
        var req = URLRequest(url: realURL)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("bytes=0-1", forHTTPHeaderField: "Range")

        let key = ObjectIdentifier(loadingRequest)
        let task = session.dataTask(with: req) { [weak self] _, response, error in
            guard let self = self else { return }
            self.queue.async {
                self.tasksByRequest.removeValue(forKey: key)
                guard !self.isCancelled, !loadingRequest.isCancelled else { return }
                if let http = response as? HTTPURLResponse,
                   let total = self.parseTotalLength(from: http), total > 0 {
                    self.totalContentLength = total
                    if let infoReq = loadingRequest.contentInformationRequest {
                        self.fillContentInfo(infoReq, length: total)
                    }
                    loadingRequest.finishLoading()
                } else {
                    loadingRequest.finishLoading(with: error ?? NSError(domain: "ChunkedLoader", code: -1, userInfo: nil))
                }
            }
        }
        tasksByRequest[key] = task
        task.resume()
    }

    private func serveNextSlice(
        loadingRequest: AVAssetResourceLoadingRequest,
        dataRequest: AVAssetResourceLoadingDataRequest,
        offset: Int64,
        remaining: Int64,
        retries: Int
    ) {
        guard !isCancelled, !loadingRequest.isCancelled else { return }
        if remaining <= 0 {
            loadingRequest.finishLoading()
            return
        }
        if totalContentLength > 0 && offset >= totalContentLength {
            loadingRequest.finishLoading()
            return
        }

        let blockIndex = offset / blockSize
        let blockStart = blockIndex * blockSize
        let offsetInBlock = Int(offset - blockStart)

        // Serve instantly from RAM cache if this 256 KB block was already fetched
        if let cached = blockCache[blockIndex], offsetInBlock < cached.count {
            let available = cached.count - offsetInBlock
            let toSend = Int(min(Int64(available), remaining))
            let subdata = cached.subdata(in: offsetInBlock..<(offsetInBlock + toSend))
            dataRequest.respond(with: subdata)

            let nextOffset = offset + Int64(toSend)
            let nextRemaining = (remaining == Int64.max) ? Int64.max : (remaining - Int64(toSend))
            if nextRemaining <= 0 || (totalContentLength > 0 && nextOffset >= totalContentLength) {
                loadingRequest.finishLoading()
            } else {
                queue.async { [weak self] in
                    self?.serveNextSlice(
                        loadingRequest: loadingRequest,
                        dataRequest: dataRequest,
                        offset: nextOffset,
                        remaining: nextRemaining,
                        retries: 0
                    )
                }
            }
            return
        }

        var blockEnd = blockStart + blockSize - 1
        if totalContentLength > 0 {
            blockEnd = min(blockEnd, totalContentLength - 1)
        }

        var req = URLRequest(url: realURL)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("bytes=\(blockStart)-\(blockEnd)", forHTTPHeaderField: "Range")

        let key = ObjectIdentifier(loadingRequest)
        let task = session.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else { return }
            self.queue.async {
                self.tasksByRequest.removeValue(forKey: key)
                guard !self.isCancelled, !loadingRequest.isCancelled else { return }

                let http = response as? HTTPURLResponse
                let code = http?.statusCode ?? 0

                if let http = http, let total = self.parseTotalLength(from: http), total > 0 {
                    self.totalContentLength = total
                    if let infoReq = loadingRequest.contentInformationRequest {
                        self.fillContentInfo(infoReq, length: total)
                    }
                }

                if let data = data, !data.isEmpty, (code == 206 || code == 200) {
                    if code == 206 {
                        if self.blockCache.count >= self.maxCachedBlocks, let oldestKey = self.blockCache.keys.first {
                            self.blockCache.removeValue(forKey: oldestKey)
                        }
                        self.blockCache[blockIndex] = data
                    }

                    let localStart = (code == 206) ? offsetInBlock : Int(offset)
                    guard localStart < data.count else {
                        loadingRequest.finishLoading()
                        return
                    }
                    let available = data.count - localStart
                    let toSend = Int(min(Int64(available), remaining))
                    let subdata = data.subdata(in: localStart..<(localStart + toSend))
                    dataRequest.respond(with: subdata)

                    let nextOffset = offset + Int64(toSend)
                    let nextRemaining = (remaining == Int64.max) ? Int64.max : (remaining - Int64(toSend))

                    if nextRemaining <= 0 || code == 200 || (self.totalContentLength > 0 && nextOffset >= self.totalContentLength) || (code == 206 && Int64(data.count) < (blockEnd - blockStart + 1)) {
                        loadingRequest.finishLoading()
                    } else {
                        self.serveNextSlice(
                            loadingRequest: loadingRequest,
                            dataRequest: dataRequest,
                            offset: nextOffset,
                            remaining: nextRemaining,
                            retries: 0
                        )
                    }
                } else if code == 416 {
                    loadingRequest.finishLoading()
                } else if retries < 3 {
                    self.queue.asyncAfter(deadline: .now() + 0.35) {
                        self.serveNextSlice(
                            loadingRequest: loadingRequest,
                            dataRequest: dataRequest,
                            offset: offset,
                            remaining: remaining,
                            retries: retries + 1
                        )
                    }
                } else {
                    loadingRequest.finishLoading(with: error ?? NSError(domain: "ChunkedLoader", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code)"]))
                }
            }
        }
        tasksByRequest[key] = task
        task.resume()
    }

    private func fillContentInfo(_ infoReq: AVAssetResourceLoadingContentInformationRequest, length: Int64) {
        // AVFileType.mp4.rawValue ("public.mpeg-4") is the official Apple UTI for ISO Base Media / fMP4 audio on iOS 12+
        infoReq.contentType = AVFileType.mp4.rawValue
        infoReq.contentLength = length
        infoReq.isByteRangeAccessSupported = true
    }

    private func parseTotalLength(from http: HTTPURLResponse) -> Int64? {
        if let cr = (http.allHeaderFields["Content-Range"] as? String) ?? (http.allHeaderFields["content-range"] as? String),
           let slash = cr.lastIndex(of: "/"),
           let total = Int64(cr[cr.index(after: slash)...].trimmingCharacters(in: .whitespaces)) {
            return total
        }
        if http.expectedContentLength > 0 && http.statusCode == 200 {
            return http.expectedContentLength
        }
        return nil
    }
}
