import AVFoundation
import Foundation

/// AVAssetResourceLoaderDelegate that transparently serves YouTube `audio/mp4` (fragmented MP4/DASH)
/// to AVPlayer using fast 512 KB HTTP Range requests via URLSession.
/// - Works 100% natively on iOS 12 (iPad Air, iPhone 6) through iOS 18+.
/// - Starts playback immediately (no full-file wait).
/// - Completely eliminates YouTube's ~1 MB (~1 minute) single-connection cutoff on iOS 12.
final class ChunkedAudioResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let customScheme = "bitchordyt"

    private let realURL: URL
    private let headers: [String: String]
    private var totalContentLength: Int64
    private let session: URLSession
    private let queue = DispatchQueue(label: "app.bitchord.legacy.resourceloader")
    private let maxChunkSize: Int64 = 512 * 1024
    private var activeTasks: [URLSessionDataTask] = []
    private var isCancelled = false

    init(realURL: URL, headers: [String: String], contentLength: Int64?) {
        self.realURL = realURL
        self.headers = headers
        self.totalContentLength = contentLength ?? 0
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 45
        self.session = URLSession(configuration: config)
        super.init()
    }

    func makeAsset() -> AVURLAsset {
        var comps = URLComponents(url: realURL, resolvingAgainstBaseURL: false) ?? URLComponents()
        comps.scheme = ChunkedAudioResourceLoader.customScheme
        let proxyURL = comps.url ?? URL(string: "\(ChunkedAudioResourceLoader.customScheme)://stream.m4a")!
        let asset = AVURLAsset(url: proxyURL)
        asset.resourceLoader.setDelegate(self, queue: queue)
        return asset
    }

    func cancelAll() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.isCancelled = true
            for t in self.activeTasks { t.cancel() }
            self.activeTasks.removeAll()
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
            // Probe first 2 bytes to discover Content-Range total length
            probeContentLength(for: loadingRequest)
            return true
        }

        let startOffset = dataReq.currentOffset
        let requestedLen = Int64(dataReq.requestedLength)
        let remaining: Int64
        if dataReq.requestsAllDataToEndOfResource {
            remaining = totalContentLength > startOffset ? (totalContentLength - startOffset) : maxChunkSize
        } else {
            remaining = requestedLen
        }

        fetchRange(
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
        // Individual sub-requests may be cancelled on seek; keep session alive for new requests
    }

    // MARK: - Chunked Range Fetching

    private func probeContentLength(for loadingRequest: AVAssetResourceLoadingRequest) {
        var req = URLRequest(url: realURL)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("bytes=0-1", forHTTPHeaderField: "Range")

        let task = session.dataTask(with: req) { [weak self] _, response, error in
            guard let self = self else { return }
            self.queue.async {
                guard !self.isCancelled else { return }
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
        activeTasks.append(task)
        task.resume()
    }

    private func fetchRange(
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

        let slice = min(remaining, maxChunkSize)
        var endByte = offset + slice - 1
        if totalContentLength > 0 {
            if offset >= totalContentLength {
                loadingRequest.finishLoading()
                return
            }
            endByte = min(endByte, totalContentLength - 1)
        }

        var req = URLRequest(url: realURL)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("bytes=\(offset)-\(endByte)", forHTTPHeaderField: "Range")

        let task = session.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else { return }
            self.queue.async {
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
                    dataRequest.respond(with: data)
                    let nextOffset = offset + Int64(data.count)
                    let nextRemaining: Int64
                    if dataRequest.requestsAllDataToEndOfResource {
                        if self.totalContentLength > 0 {
                            nextRemaining = max(0, self.totalContentLength - nextOffset)
                        } else {
                            nextRemaining = Int64(data.count) < slice ? 0 : self.maxChunkSize
                        }
                    } else {
                        nextRemaining = remaining - Int64(data.count)
                    }

                    if nextRemaining <= 0 || code == 200 {
                        loadingRequest.finishLoading()
                    } else {
                        self.fetchRange(
                            loadingRequest: loadingRequest,
                            dataRequest: dataRequest,
                            offset: nextOffset,
                            remaining: nextRemaining,
                            retries: 0
                        )
                    }
                } else if code == 416 {
                    loadingRequest.finishLoading()
                } else if retries < 2 {
                    self.fetchRange(
                        loadingRequest: loadingRequest,
                        dataRequest: dataRequest,
                        offset: offset,
                        remaining: remaining,
                        retries: retries + 1
                    )
                } else {
                    loadingRequest.finishLoading(with: error ?? NSError(domain: "ChunkedLoader", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code)"]))
                }
            }
        }
        activeTasks.append(task)
        task.resume()
    }

    private func fillContentInfo(_ infoReq: AVAssetResourceLoadingContentInformationRequest, length: Int64) {
        infoReq.contentType = "public.mpeg-4-audio"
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
