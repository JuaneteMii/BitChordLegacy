import CommonCrypto
import Foundation

extension Notification.Name {
    static let authStateDidChange = Notification.Name("BitChordLegacy.authStateDidChange")
}

struct YouTubeProfile: Codable, Equatable {
    let id: String
    let name: String
    let handle: String?
    let avatarURLString: String?
    let pageId: String?
    let dataSyncId: String?
    let isBrandAccount: Bool

    var avatarURL: URL? {
        return ArtworkURLUpgrader.upgrade(avatarURLString, size: 200)
    }
}

struct YouTubeSession: Codable, Equatable {
    var cookie: String
    var sapisid: String?
    var dataSyncId: String?
    var pageId: String?
    var authUser: String?
    var visitorData: String?
    var clientVersion: String?
    var accountName: String?
    var accountHandle: String?
    var accountAvatarURL: String?
}

final class AuthStore {
    static let shared = AuthStore()

    private let fileURL: URL
    private(set) var session: YouTubeSession?

    var isSignedIn: Bool {
        guard let s = session else { return false }
        return !s.cookie.isEmpty && (s.sapisid != nil || s.cookie.contains("SAPISID="))
    }

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("BitChordLegacy", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("yt_session.json")
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(YouTubeSession.self, from: data) else {
            return
        }
        session = decoded
    }

    func saveSession(_ newSession: YouTubeSession) {
        var s = newSession
        if s.sapisid == nil {
            s.sapisid = AuthStore.extractCookieValue(named: "SAPISID", from: s.cookie)
                ?? AuthStore.extractCookieValue(named: "__Secure-3PAPISID", from: s.cookie)
                ?? AuthStore.extractCookieValue(named: "__Secure-1PAPISID", from: s.cookie)
        }
        session = s
        if let data = try? JSONEncoder().encode(s) {
            try? data.write(to: fileURL, options: .atomic)
        }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .authStateDidChange, object: nil)
        }
    }

    func switchProfile(_ profile: YouTubeProfile) {
        guard var s = session else { return }
        s.pageId = profile.pageId
        s.dataSyncId = profile.dataSyncId
        s.accountName = profile.name
        s.accountHandle = profile.handle
        s.accountAvatarURL = profile.avatarURLString
        saveSession(s)
    }

    func updateActiveAvatarIfNeeded(from profiles: [YouTubeProfile]) {
        guard var s = session, !profiles.isEmpty else { return }
        let matched = profiles.first(where: { p in
            if let pid = s.pageId, !pid.isEmpty, p.pageId == pid { return true }
            if let dsid = s.dataSyncId, !dsid.isEmpty, p.dataSyncId == dsid { return true }
            return false
        }) ?? profiles.first
        guard let active = matched else { return }
        if s.accountAvatarURL != active.avatarURLString || s.accountName != active.name {
            s.accountName = active.name
            s.accountHandle = active.handle
            s.accountAvatarURL = active.avatarURLString
            session = s
            if let data = try? JSONEncoder().encode(s) {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }

    func signOut() {
        session = nil
        try? FileManager.default.removeItem(at: fileURL)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .authStateDidChange, object: nil)
        }
    }

    /// Computes Google's SAPISIDHASH authorization header (identical to BitChord's Innertube.kt).
    func authorizationHeader(origin: String = "https://music.youtube.com") -> String? {
        guard let s = session,
              let sapisid = s.sapisid ?? AuthStore.extractCookieValue(named: "SAPISID", from: s.cookie) else {
            return nil
        }
        let timestamp = Int(Date().timeIntervalSince1970)
        let input = "\(timestamp) \(sapisid) \(origin)"
        let hash = sha1Hex(input)
        return "SAPISIDHASH \(timestamp)_\(hash)"
    }

    func applyAuthHeaders(to headers: inout [String: String], origin: String = "https://music.youtube.com") {
        guard let s = session else { return }
        if !s.cookie.isEmpty {
            headers["Cookie"] = s.cookie
        }
        if let auth = authorizationHeader(origin: origin) {
            headers["Authorization"] = auth
            headers["X-Origin"] = origin
        }
        if let authUser = s.authUser, !authUser.isEmpty {
            headers["X-Goog-AuthUser"] = authUser
        }
        if let pageId = s.pageId, !pageId.isEmpty {
            headers["X-Goog-PageId"] = pageId
        }
        if let visitor = s.visitorData, !visitor.isEmpty {
            headers["X-Goog-Visitor-Id"] = visitor
        }
    }

    static func extractCookieValue(named name: String, from cookieHeader: String) -> String? {
        for part in cookieHeader.components(separatedBy: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("\(name)=") {
                return String(trimmed.dropFirst(name.count + 1))
            }
        }
        return nil
    }

    static func normalizeDataSyncId(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        if let range = value.range(of: "||") {
            let after = String(value[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !after.isEmpty { return after }
            let before = String(value[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            return before.isEmpty ? nil : before
        }
        return value
    }

    private func sha1Hex(_ string: String) -> String {
        let data = Data(string.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        data.withUnsafeBytes { ptr in
            _ = CC_SHA1(ptr.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
