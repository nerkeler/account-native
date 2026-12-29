import Foundation
import CryptoKit
import Darwin

public enum Site {
    public static func url(_ input: String) -> URL? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let string = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let u = URL(string: string), ["https", "http"].contains(u.scheme?.lowercased() ?? ""), let host = u.host, !host.isEmpty, u.user == nil, u.password == nil else { return nil }
        return u
    }
    public static func matches(_ saved: String, _ page: String) -> Bool {
        guard let a = url(saved), let b = url(page), a.scheme?.lowercased() == "https", b.scheme?.lowercased() == "https" else { return false }
        return a.host?.lowercased() == b.host?.lowercased() && (a.port ?? 443) == (b.port ?? 443)
    }
    public static func publicHTTPS(_ url: URL) throws {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, let host = url.host, !host.hasSuffix(".local"), host != "localhost", url.port == nil || url.port == 443 else { throw VaultError.invalid("图标只允许公开 HTTPS 网站。") }
        var addresses: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, nil, &addresses) == 0, let first = addresses else { throw VaultError.invalid("网站域名无法解析。") }
        defer { freeaddrinfo(first) }
        var current: UnsafeMutablePointer<addrinfo>? = first
        while let p = current {
            let family = p.pointee.ai_family
            if family == AF_INET {
                let addr = p.pointee.ai_addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
                let a = addr >> 24, b = (addr >> 16) & 255
                guard !(a == 0 || a == 10 || a == 127 || a >= 224 || (a == 169 && b == 254) || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168) || (a == 100 && (64...127).contains(b))) else { throw VaultError.invalid("不能从内网或本机地址获取图标。") }
            } else if family == AF_INET6 {
                let bytes = p.pointee.ai_addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { withUnsafeBytes(of: $0.pointee.sin6_addr) { Array($0) } }
                // Restrict IPv6 to globally routed 2000::/3; rejects mapped IPv4 and link-local.
                guard bytes[0] & 0xe0 == 0x20 else { throw VaultError.invalid("不能从非公开 IPv6 地址获取图标。") }
            } else { throw VaultError.invalid("不支持的网站地址。") }
            current = p.pointee.ai_next
        }
    }
}
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
public enum HTTP {
    public static func request(_ request: URLRequest, limit: Int, timeout: TimeInterval = 20) async throws -> (Data, HTTPURLResponse) {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil; config.urlCache = nil; config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = timeout; config.timeoutIntervalForResource = max(timeout * 2, 30)
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (stream, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw VaultError.invalid("无效的服务器响应。") }
        guard response.expectedContentLength <= Int64(limit) else { throw VaultError.invalid("服务器响应超过大小限制。") }
        var data = Data()
        for try await b in stream { guard data.count < limit else { throw VaultError.invalid("服务器响应超过大小限制。") }; data.append(b) }
        return (data, http)
    }
    public static func getWithSafeRedirects(_ url: URL, limit: Int, maxHops: Int = 4, accept: String = "*/*") async throws -> (Data, HTTPURLResponse, URL) {
        var current = url
        for _ in 0...maxHops {
            try Site.publicHTTPS(current)
            var req = URLRequest(url: current)
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
            req.setValue(accept, forHTTPHeaderField: "Accept")
            let (data, res) = try await request(req, limit: limit, timeout: 10)
            if [301, 302, 303, 307, 308].contains(res.statusCode),
               let location = res.value(forHTTPHeaderField: "Location"),
               let next = URL(string: location, relativeTo: current)?.absoluteURL {
                current = next
                continue
            }
            return (data, res, current)
        }
        throw VaultError.invalid("网站重定向次数过多。")
    }
}

public enum IconDiscovery {
    public struct Candidate: Equatable {
        public let url: URL
        public let priority: Int
        public init(url: URL, priority: Int) { self.url = url; self.priority = priority }
    }
    public static func rootDomain(of host: String) -> String? {
        let lower = host.lowercased()
        let parts = lower.split(separator: ".").map(String.init)
        guard parts.count >= 3 else { return nil }
        let multiTLD = Set(["co.uk", "com.cn", "net.cn", "org.cn", "gov.cn", "com.hk", "com.tw", "co.jp", "com.au", "com.sg"])
        let tail2 = parts.suffix(2).joined(separator: ".")
        let keep = multiTLD.contains(tail2) ? 3 : 2
        guard parts.count > keep else { return nil }
        return parts.suffix(keep).joined(separator: ".")
    }
    public static func extractHTMLCandidates(html: String, base: URL) -> [URL] {
        var items: [Candidate] = []
        let linkPattern = try? NSRegularExpression(pattern: "<link\\b[^>]*>", options: .caseInsensitive)
        let metaPattern = try? NSRegularExpression(pattern: "<meta\\b[^>]*>", options: .caseInsensitive)
        func attr(_ name: String, in tag: String) -> String? {
            guard let regex = try? NSRegularExpression(pattern: "\\b\(name)\\s*=\\s*(?:\"([^\"]+)\"|'([^']+)'|([^\\s\"'=<>`]+))", options: .caseInsensitive),
                  let m = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)) else { return nil }
            for idx in 1...3 {
                if let r = Range(m.range(at: idx), in: tag) { return String(tag[r]) }
            }
            return nil
        }
        if let linkPattern {
            for match in linkPattern.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                guard let range = Range(match.range, in: html) else { continue }
                let tag = String(html[range])
                guard let rel = attr("rel", in: tag)?.lowercased(), rel.contains("icon"),
                      let href = attr("href", in: tag),
                      let url = URL(string: href, relativeTo: base)?.absoluteURL,
                      url.scheme?.lowercased() == "https" else { continue }
                let path = url.path.lowercased()
                let isSVG = path.hasSuffix(".svg") || (attr("type", in: tag)?.lowercased().contains("svg") == true)
                var priority = 50
                if rel.contains("apple-touch-icon") { priority = 100 }
                else if path.hasSuffix(".png") || path.hasSuffix(".webp") { priority = 80 }
                else if path.hasSuffix(".ico") { priority = 65 }
                if isSVG { priority = 10 } // macOS CGImageSource prefers raster icons
                items.append(Candidate(url: url, priority: priority))
            }
        }
        if let metaPattern {
            for match in metaPattern.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                guard let range = Range(match.range, in: html) else { continue }
                let tag = String(html[range])
                let prop = (attr("property", in: tag) ?? attr("name", in: tag) ?? "").lowercased()
                guard prop == "og:image" || prop == "twitter:image",
                      let content = attr("content", in: tag),
                      let url = URL(string: content, relativeTo: base)?.absoluteURL,
                      url.scheme?.lowercased() == "https" else { continue }
                items.append(Candidate(url: url, priority: 25))
            }
        }
        var seen = Set<String>()
        return items.sorted { $0.priority > $1.priority }.map(\.url).filter { seen.insert($0.absoluteString).inserted }
    }
    public static func wellKnownCandidates(for origin: URL) -> [URL] {
        ["apple-touch-icon.png", "apple-touch-icon-precomposed.png", "favicon.png", "favicon.ico"]
            .map { origin.appendingPathComponent($0) }
    }
    public static func fallbackServiceCandidates(for host: String) -> [URL] {
        guard let encoded = host.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return [] }
        return [
            URL(string: "https://icons.duckduckgo.com/ip3/\(encoded).ico"),
            URL(string: "https://www.google.com/s2/favicons?domain=\(encoded)&sz=128")
        ].compactMap { $0 }
    }
}
public enum BackupFrequency: String, Codable, CaseIterable, Identifiable {
    case off = "off"
    case daily = "daily"
    case weekly = "weekly"
    case monthly = "monthly"
    case custom = "custom"
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .off: return "关闭"
        case .daily: return "每天"
        case .weekly: return "每周"
        case .monthly: return "每月"
        case .custom: return "自定义"
        }
    }
}

public struct AutoBackupConfig: Codable, Equatable {
    public var frequency: BackupFrequency = .off
    public var customDays: Int = 3
    public var hour: Int = 21
    public var minute: Int = 0
    public var enableCloud: Bool = false
    public var enableLocal: Bool = false
    public var localFolder: String = ""
    public var localKeep: Int = 5
    public var lastAutoBackupDate: Date? = nil
    public var lastLocalBackupDigest: String? = nil
    public var lastLocalBackupDate: Date? = nil
    public var lastAutoStatus: String = ""

    public init() {}
    enum CodingKeys: String, CodingKey {
        case frequency, customDays, hour, minute, enableCloud, enableLocal, localFolder, localKeep, lastAutoBackupDate, lastLocalBackupDigest, lastLocalBackupDate, lastAutoStatus
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        frequency = try c.decodeIfPresent(BackupFrequency.self, forKey: .frequency) ?? .off
        customDays = max(1, min(365, try c.decodeIfPresent(Int.self, forKey: .customDays) ?? 3))
        hour = max(0, min(23, try c.decodeIfPresent(Int.self, forKey: .hour) ?? 21))
        minute = max(0, min(59, try c.decodeIfPresent(Int.self, forKey: .minute) ?? 0))
        enableCloud = try c.decodeIfPresent(Bool.self, forKey: .enableCloud) ?? false
        enableLocal = try c.decodeIfPresent(Bool.self, forKey: .enableLocal) ?? false
        localFolder = try c.decodeIfPresent(String.self, forKey: .localFolder) ?? ""
        localKeep = max(1, min(100, try c.decodeIfPresent(Int.self, forKey: .localKeep) ?? 5))
        lastAutoBackupDate = try c.decodeIfPresent(Date.self, forKey: .lastAutoBackupDate)
        lastLocalBackupDigest = try c.decodeIfPresent(String.self, forKey: .lastLocalBackupDigest)
        lastLocalBackupDate = try c.decodeIfPresent(Date.self, forKey: .lastLocalBackupDate)
        lastAutoStatus = try c.decodeIfPresent(String.self, forKey: .lastAutoStatus) ?? ""
    }

    public var hasEnabledTarget: Bool {
        enableCloud || (enableLocal && !localFolder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    public func nextScheduledDate(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard frequency != .off else { return nil }
        let h = max(0, min(23, hour))
        let m = max(0, min(59, minute))
        let days = max(1, min(365, customDays))
        guard let last = lastAutoBackupDate else {
            return calendar.date(bySettingHour: h, minute: m, second: 0, of: now)
        }
        guard let sameDaySlot = calendar.date(bySettingHour: h, minute: m, second: 0, of: last) else { return nil }
        switch frequency {
        case .off:
            return nil
        case .daily:
            if sameDaySlot > last { return sameDaySlot }
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: last) else { return nil }
            return calendar.date(bySettingHour: h, minute: m, second: 0, of: nextDay)
        case .weekly:
            guard let nextWeek = calendar.date(byAdding: .day, value: 7, to: last) else { return nil }
            return calendar.date(bySettingHour: h, minute: m, second: 0, of: nextWeek)
        case .monthly:
            guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: last) else { return nil }
            return calendar.date(bySettingHour: h, minute: m, second: 0, of: nextMonth)
        case .custom:
            guard let nextCustom = calendar.date(byAdding: .day, value: days, to: last) else { return nil }
            return calendar.date(bySettingHour: h, minute: m, second: 0, of: nextCustom)
        }
    }

    public func isDue(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard frequency != .off, hasEnabledTarget, let next = nextScheduledDate(now: now, calendar: calendar) else { return false }
        return now >= next
    }
}

public enum LocalBackupStore {
    public static func iCloudDriveRoot() -> URL? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return nil }
        return url
    }

    public static func iCloudDriveDefaultFolder() -> URL? {
        iCloudDriveRoot()?.appendingPathComponent("AccountNativeBackups", isDirectory: true)
    }

    public static func isInsideICloudDrive(_ path: String) -> Bool {
        guard let root = iCloudDriveRoot()?.standardizedFileURL.path else { return false }
        let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
        return normalized == root || normalized.hasPrefix(root + "/")
    }

    public static func saveSnapshot(_ data: Data, to directory: URL, prefix: String, keep: Int) throws -> (file: URL, pruned: Int) {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "\(prefix)\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8)).accountbackup"
        let target = directory.appendingPathComponent(name)
        try Vault.atomicWrite(data, to: target)
        // Verify written file integrity before pruning older copies.
        let readBack = try Data(contentsOf: target)
        guard SHA256.hash(data: readBack) == SHA256.hash(data: data) else {
            throw VaultError.io("本地备份回读校验失败，未清理旧版本。")
        }
        let others = ((try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter {
                $0.standardizedFileURL != target.standardizedFileURL &&
                $0.lastPathComponent.hasPrefix(prefix) &&
                $0.pathExtension == "accountbackup"
            }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da != db ? da > db : a.lastPathComponent > b.lastPathComponent
            }
        var pruned = 0
        for old in others.dropFirst(max(0, max(1, keep) - 1)) {
            if (try? fm.removeItem(at: old)) != nil { pruned += 1 }
        }
        return (target, pruned)
    }
}

public struct DAVConfig: Codable {
    public var endpoint = "https://dav.jianguoyun.com/dav/"
    public var username = ""
    public var folder = "AccountNative"
    public var keep = 5
    public var autoPrune = true
    public var lastBackupDigest: String? = nil
    public var lastBackupDate: Date? = nil
    public var auto = AutoBackupConfig()
    public init() {}
    enum CodingKeys: String, CodingKey { case endpoint, username, folder, keep, autoPrune, lastBackupDigest, lastBackupDate, auto }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        endpoint = try c.decodeIfPresent(String.self, forKey: .endpoint) ?? "https://dav.jianguoyun.com/dav/"
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        folder = try c.decodeIfPresent(String.self, forKey: .folder) ?? "AccountNative"
        keep = try c.decodeIfPresent(Int.self, forKey: .keep) ?? 5
        autoPrune = try c.decodeIfPresent(Bool.self, forKey: .autoPrune) ?? true
        lastBackupDigest = try c.decodeIfPresent(String.self, forKey: .lastBackupDigest)
        lastBackupDate = try c.decodeIfPresent(Date.self, forKey: .lastBackupDate)
        auto = try c.decodeIfPresent(AutoBackupConfig.self, forKey: .auto) ?? AutoBackupConfig()
    }
    public func directory() throws -> URL {
        let ep = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let dirName = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = URL(string: ep), base.scheme?.lowercased() == "https", base.host != nil, base.user == nil, base.password == nil, base.query == nil, base.fragment == nil else { throw VaultError.invalid("WebDAV 地址必须是无内嵌凭据的 HTTPS 地址。") }
        guard !dirName.isEmpty, !dirName.contains("/"), dirName != ".", dirName != ".." else { throw VaultError.invalid("备份目录应为单个文件夹名称。") }
        return base.appendingPathComponent(dirName, isDirectory: true)
    }
}
public struct RemoteBackup: Identifiable {
    public var id: String { name }
    public var name: String
    public var timestamp: Date? {
        // Format: account-<vaultUUID>-<unixSeconds>-<uuid>.accountbackup
        let trimmed = name.replacingOccurrences(of: ".accountbackup", with: "")
        let parts = trimmed.split(separator: "-")
        for part in parts where part.count == 10 && part.allSatisfy(\.isNumber) {
            if let seconds = TimeInterval(part) { return Date(timeIntervalSince1970: seconds) }
        }
        return nil
    }
    public var displayTitle: String {
        if let date = timestamp {
            return date.formatted(date: .numeric, time: .shortened)
        }
        return name
    }
}
public struct WebDAV {
    public let config: DAVConfig
    public let password: String
    public typealias Transport = (URLRequest, Int) async throws -> (Data, HTTPURLResponse)
    private let transport: Transport
    public init(config: DAVConfig, password: String, transport: @escaping Transport = { try await HTTP.request($0, limit: $1) }) { self.config = config; self.password = password; self.transport = transport }
    private func request(_ method: String, url: URL, body: Data? = nil) -> URLRequest {
        var req = URLRequest(url: url); req.httpMethod = method; req.httpBody = body
        let user = config.username.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = password.trimmingCharacters(in: .whitespacesAndNewlines)
        req.setValue("Basic " + Data("\(user):\(pass)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        return req
    }
    private static func statusMessage(_ action: String, code: Int) -> String {
        switch code {
        case 401: return "\(action)失败（HTTP 401）：认证未通过，请检查账号与第三方应用密码（注意不是网页登录密码）。"
        case 403: return "\(action)失败（HTTP 403）：无权访问该目录，请检查第三方应用权限或更换专用目录名。"
        default: return "\(action)失败（HTTP \(code)）。请检查服务器地址、应用密码及网络连接。"
        }
    }
    public func test() async throws {
        var req = request("PROPFIND", url: try config.directory())
        req.setValue("0", forHTTPHeaderField: "Depth")
        req.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        let (_, response) = try await transport(req, 1024 * 1024)
        guard [200, 207, 404].contains(response.statusCode) else {
            throw VaultError.invalid(Self.statusMessage("WebDAV 连接", code: response.statusCode))
        }
    }
    public func upload(_ data: Data, name: String) async throws {
        guard Self.validName(name) else { throw VaultError.invalid("备份文件名无效。") }
        let dir = try config.directory()
        let (_, mk) = try await transport(request("MKCOL", url: dir), 1024 * 1024)
        guard [200, 201, 204, 405].contains(mk.statusCode) else {
            throw VaultError.invalid(Self.statusMessage("创建备份目录", code: mk.statusCode))
        }
        var req = request("PUT", url: dir.appendingPathComponent(name), body: data)
        req.setValue("*", forHTTPHeaderField: "If-None-Match")
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        var (_, result) = try await transport(req, 1024 * 1024)
        if [412, 501].contains(result.statusCode) {
            var retry = request("PUT", url: dir.appendingPathComponent(name), body: data)
            retry.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            (_, result) = try await transport(retry, 1024 * 1024)
        }
        guard [200, 201, 204].contains(result.statusCode) else {
            throw VaultError.invalid(Self.statusMessage("上传备份", code: result.statusCode))
        }
        let downloaded = try await download(name)
        guard SHA256.hash(data: downloaded) == SHA256.hash(data: data) else { throw VaultError.invalid("远程备份校验失败；未清理旧版本。") }
    }
    public func download(_ name: String) async throws -> Data {
        guard Self.validName(name) else { throw VaultError.invalid("备份文件名无效。") }
        let (data, response) = try await transport(request("GET", url: try config.directory().appendingPathComponent(name)), 64 * 1024 * 1024)
        guard response.statusCode == 200 else { throw VaultError.invalid(Self.statusMessage("下载备份", code: response.statusCode)) }
        return data
    }
    public func list() async throws -> [RemoteBackup] {
        var req = request("PROPFIND", url: try config.directory())
        req.setValue("1", forHTTPHeaderField: "Depth")
        req.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await transport(req, 2 * 1024 * 1024)
        if response.statusCode == 404 { return [] }
        guard [200, 207].contains(response.statusCode) else {
            throw VaultError.invalid(Self.statusMessage("列出远程备份", code: response.statusCode))
        }
        let delegate = DAVParser(); let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true; parser.shouldResolveExternalEntities = false; parser.delegate = delegate
        guard parser.parse() else { throw VaultError.invalid("备份列表格式无效。") }
        return Array(Set(delegate.names.filter(Self.validName))).sorted(by: >).map { RemoteBackup(name: $0) }
    }
    public func delete(_ name: String) async throws {
        guard Self.validName(name) else { throw VaultError.invalid("备份文件名无效。") }
        let (_, response) = try await transport(request("DELETE", url: try config.directory().appendingPathComponent(name)), 1024 * 1024)
        guard [200, 204, 404].contains(response.statusCode) else {
            throw VaultError.invalid(Self.statusMessage("删除远程备份", code: response.statusCode))
        }
    }
    public func prune(prefix: String) async throws {
        let backups = try await list().filter { $0.name.hasPrefix(prefix) }
        for item in backups.dropFirst(max(1, config.keep)) {
            let (_, response) = try await transport(request("DELETE", url: try config.directory().appendingPathComponent(item.name)),  1024 * 1024)
            guard [200,204,404].contains(response.statusCode) else { throw VaultError.invalid("备份已完成，但旧版本清理失败。") }
        }
    }
    public static func validName(_ name: String) -> Bool {
        name.hasPrefix("account-") && name.hasSuffix(".accountbackup") && name.count < 180 && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) }
    }
}
private final class DAVParser: NSObject, XMLParserDelegate {
    var names: [String] = [], href = "", inside = false
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String]) {
        if elementName.lowercased() == "href" || (qName?.lowercased().hasSuffix(":href") == true) { inside = true; href = "" }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if inside { href += string } }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName.lowercased() == "href" || (qName?.lowercased().hasSuffix(":href") == true) {
            inside = false
            let cleaned = (href.removingPercentEncoding ?? href).trimmingCharacters(in: .whitespacesAndNewlines)
            if let last = cleaned.split(separator: "/").last {
                names.append(String(last))
            }
        }
    }
}
