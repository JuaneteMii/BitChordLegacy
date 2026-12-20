import AVFoundation
import Foundation

/// High-speed AVAssetResourceLoaderDelegate for YouTube `audio/mp4` (fMP4/DASH) on iOS 12–14.
/// Uses YouTube's native `&range=START-END` query parameter with 512 KB blocks (which downloads
/// ~4x faster than small HTTP Range headers, avoids YouTube's ~1 MB TCP reset, and deduplicates
/// concurrent requests via an in-flight block cache + eager block-0 prefetch).
final class ChunkedAudioResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let customScheme = "bitchordyt"

    private let realURL: URL
    private let headers: [String: String]
    private var totalContentLength: Int64
    private let session: URLSession
    private let queue = DispatchQueue(label: "app.bitchord.legacy.resourceloader")
    private let blockSize: Int64 = 512 * 1024 // 512 KB (~32s of 128 kbps AAC): 1 fast request, well under 1 MB reset
    private var blockCache: [Int64: Data] = [:]
    private var blockCacheOrder: [Int64] = []
    private let maxCachedBlocks = 8 // ~4 MB max RAM per track (safe for 1 GB iPhone 6 / iPad Air)
    private var inFlightCallbacks: [Int64: [(Data?, Int, Error?) -> Void]] = [:]
    private var inFlightTasks: [Int64: URLSessionDataTask] = [:]
    private var isCancelled = false

    init(realURL: URL, headers: [String: String], contentLength: Int64?) {
        self.realURL = realURL
        self.headers = headers

        var knownLen = contentLength ?? 0
        if knownLen <= 0,
           let comps = URLComponents(url: realURL, resolvingAgainstBaseURL: false),
           let clenStr = comps.queryItems?.first(where: { $0.name == "clen" })?.value,
           let parsed = Int64(clenStr), parsed > 0 {
            knownLen = parsed
        }
        self.totalContentLength = knownLen

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 30
        config.httpMaximumConnectionsPerHost = 2
        self.session = URLSession(configuration: config)
        super.init()

        // Eagerly prefetch block 0 (ftyp + moov + sidx + first ~32s of audio) immediately!
        queue.async { [weak self] in
            self?.fetchBlock(0, retries: 0, completion: nil)
        }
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
            for (_, task) in self.inFlightTasks { task.cancel() }
            self.inFlightTasks.removeAll()
            self.inFlightCallbacks.removeAll()
            self.blockCache.removeAll()
            self.blockCacheOrder.removeAll()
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
            remaining: remaining
        )
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        // loadingRequest.isCancelled is checked in every callback before responding
    }

    // MARK: - Block-Cached &range= Streaming

    private func probeContentLength(for loadingRequest: AVAssetResourceLoadingRequest) {
        var req = URLRequest(url: realURL)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("bytes=0-1", forHTTPHeaderField: "Range")

        let task = session.dataTask(with: req) { [weak self] _, response, error in
            guard let self = self else { return }
            self.queue.async {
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
        task.resume()
    }

    private func serveNextSlice(
        loadingRequest: AVAssetResourceLoadingRequest,
        dataRequest: AVAssetResourceLoadingDataRequest,
        offset: Int64,
        remaining: Int64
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

        if let cached = blockCache[blockIndex] {
            deliver(
                blockData: cached,
                blockIndex: blockIndex,
                offsetInBlock: offsetInBlock,
                offset: offset,
                remaining: remaining,
                loadingRequest: loadingRequest,
                dataRequest: dataRequest
            )
            return
        }

        fetchBlock(blockIndex, retries: 0) { [weak self] data, statusCode, error in
            guard let self = self, !self.isCancelled, !loadingRequest.isCancelled else { return }
            if let data = data, !data.isEmpty {
                if let infoReq = loadingRequest.contentInformationRequest, self.totalContentLength > 0 {
                    self.fillContentInfo(infoReq, length: self.totalContentLength)
                }
                self.deliver(
                    blockData: data,
                    blockIndex: blockIndex,
                    offsetInBlock: offsetInBlock,
                    offset: offset,
                    remaining: remaining,
                    loadingRequest: loadingRequest,
                    dataRequest: dataRequest
                )
            } else if statusCode == 416 {
                loadingRequest.finishLoading()
            } else {
                loadingRequest.finishLoading(
                    with: error ?? NSError(domain: "ChunkedLoader", code: statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(statusCode)"])
                )
            }
        }
    }

    private func deliver(
        blockData: Data,
        blockIndex: Int64,
        offsetInBlock: Int,
        offset: Int64,
        remaining: Int64,
        loadingRequest: AVAssetResourceLoadingRequest,
        dataRequest: AVAssetResourceLoadingDataRequest
    ) {
        guard offsetInBlock < blockData.count else {
            loadingRequest.finishLoading()
            return
        }
        let available = blockData.count - offsetInBlock
        let toSend = Int(min(Int64(available), remaining))
        let subdata = blockData.subdata(in: offsetInBlock..<(offsetInBlock + toSend))
        dataRequest.respond(with: subdata)

        let nextOffset = offset + Int64(toSend)
        let nextRemaining = (remaining == Int64.max) ? Int64.max : (remaining - Int64(toSend))

        // Prefetch the very next 512 KB block in background so playback never stalls
        let nextBlock = blockIndex + 1
        if (totalContentLength == 0 || nextBlock * blockSize < totalContentLength),
           blockCache[nextBlock] == nil,
           inFlightTasks[nextBlock] == nil,
           nextRemaining > 0 {
            fetchBlock(nextBlock, retries: 0, completion: nil)
        }

        if nextRemaining <= 0 || (totalContentLength > 0 && nextOffset >= totalContentLength) || Int64(blockData.count) < blockSize {
            loadingRequest.finishLoading()
        } else {
            queue.async { [weak self] in
                self?.serveNextSlice(
                    loadingRequest: loadingRequest,
                    dataRequest: dataRequest,
                    offset: nextOffset,
                    remaining: nextRemaining
                )
            }
        }
    }

    /// Downloads a single 512 KB block using YouTube's fast `&range=START-END` query parameter,
    /// deduplicating concurrent requests for the same block index.
    private func fetchBlock(_ blockIndex: Int64, retries: Int, completion: ((Data?, Int, Error?) -> Void)?) {
        guard !isCancelled else { return }

        if let cached = blockCache[blockIndex] {
            completion?(cached, 200, nil)
            return
        }

        if let cb = completion {
            inFlightCallbacks[blockIndex, default: []].append(cb)
        }
        if inFlightTasks[blockIndex] != nil {
            return
        }

        let blockStart = blockIndex * blockSize
        var blockEnd = blockStart + blockSize - 1
        if totalContentLength > 0 {
            if blockStart >= totalContentLength {
                let callbacks = inFlightCallbacks.removeValue(forKey: blockIndex) ?? []
                for cb in callbacks { cb(nil, 416, nil) }
                return
            }
            blockEnd = min(blockEnd, totalContentLength - 1)
        }

        let req = makeBlockRequest(start: blockStart, end: blockEnd)
        let task = session.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else { return }
            self.queue.async {
                self.inFlightTasks.removeValue(forKey: blockIndex)
                guard !self.isCancelled else {
                    self.inFlightCallbacks.removeValue(forKey: blockIndex)
                    return
                }

                let http = response as? HTTPURLResponse
                let code = http?.statusCode ?? 0

                if let http = http, self.totalContentLength <= 0, let total = self.parseTotalLength(from: http), total > 0 {
                    self.totalContentLength = total
                }

                if let data = data, !data.isEmpty, (code == 200 || code == 206) {
                    self.storeInCache(blockIndex: blockIndex, data: data)
                    let callbacks = self.inFlightCallbacks.removeValue(forKey: blockIndex) ?? []
                    for cb in callbacks { cb(data, code, nil) }
                } else if code == 416 {
                    let callbacks = self.inFlightCallbacks.removeValue(forKey: blockIndex) ?? []
                    for cb in callbacks { cb(nil, 416, nil) }
                } else if retries < 2 {
                    self.queue.asyncAfter(deadline: .now() + 0.3) {
                        self.fetchBlock(blockIndex, retries: retries + 1, completion: nil)
                    }
                } else {
                    let callbacks = self.inFlightCallbacks.removeValue(forKey: blockIndex) ?? []
                    for cb in callbacks { cb(nil, code, error) }
                }
            }
        }
        inFlightTasks[blockIndex] = task
        task.resume()
    }

    private func makeBlockRequest(start: Int64, end: Int64) -> URLRequest {
        // YouTube googlevideo.com streams ~4x faster with &range=START-END query param than Range header
        let baseStr = realURL.absoluteString
        let sep = baseStr.contains("?") ? "&" : "?"
        let rangedURL = URL(string: "\(baseStr)\(sep)range=\(start)-\(end)") ?? realURL
        var req = URLRequest(url: rangedURL)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        return req
    }

    private func storeInCache(blockIndex: Int64, data: Data) {
        if blockCache[blockIndex] == nil {
            blockCacheOrder.append(blockIndex)
            if blockCacheOrder.count > maxCachedBlocks {
                let oldest = blockCacheOrder.removeFirst()
                blockCache.removeValue(forKey: oldest)
            }
        }
        blockCache[blockIndex] = data
    }

    private func fillContentInfo(_ infoReq: AVAssetResourceLoadingContentInformationRequest, length: Int64) {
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
        return nil
    }
}
