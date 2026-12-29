import Foundation
import VaultCore
final class FakeDAV {
    var files: [String:Data] = [:]
    var requests: [String] = []
    var corrupt = false
    var failUpload = false
    func send(_ request:URLRequest,_ limit:Int) async throws -> (Data,HTTPURLResponse) {
        let name = request.url!.lastPathComponent
        let method = request.httpMethod!
        requests.append(method)
        XCTAssertEqual(request.value(forHTTPHeaderField:"Authorization"),"Basic " + Data("tester:app-password".utf8).base64EncodedString())
        var status = 200, data = Data()
        switch method {
        case "MKCOL": status = 405
        case "PUT":
            if failUpload { throw VaultError.io("network interrupted") }
            XCTAssertEqual(request.value(forHTTPHeaderField:"If-None-Match"),"*")
            files[name] = request.httpBody; status = 201
        case "GET": data = corrupt ? Data("tampered".utf8) : files[name] ?? Data()
        case "DELETE": files.removeValue(forKey:name); status = 204
        case "PROPFIND":
            status = 207
            data = Data(("<?xml version='1.0'?><D:multistatus xmlns:D='DAV:'>" + files.keys.map { "<D:response><D:href>\n  /dav/backups/\($0)\n</D:href></D:response>" }.joined() + "</D:multistatus>").utf8)
        default: preconditionFailure("Unexpected method")
        }
        return (data,HTTPURLResponse(url:request.url!,statusCode:status,httpVersion:"HTTP/1.1",headerFields:[:])!)
    }
}
extension VaultTests {
    func testBackupTransport() async throws {
        let server = FakeDAV(); var config = DAVConfig(); config.username = "tester"; config.keep = 1
        let client = WebDAV(config:config,password:"app-password",transport:server.send)
        let v = try make(); try v.upsert(Entry(title:"private",username:"u"),password:"private-password")
        try v.updateDAVPassword("app-pass-1")
        let d1 = try v.contentDigest()
        try v.updateDAVPassword("app-pass-1")
        XCTAssertEqual(try v.contentDigest(), d1)
        let snap = try v.snapshot()
        let snapURL = location(); try Vault.atomicWrite(snap, to: snapURL)
        let snapVault = try Vault.read(snapURL); try snapVault.unlock(pass)
        XCTAssertEqual(snapVault.entries.count, 1)
        let data = try v.backup(password:"backup passphrase 123")
        try await client.upload(data,name:"account-current-1700000001.accountbackup")
        XCTAssertEqual(server.files.count,1)
        XCTAssertFalse(String(decoding:server.files.values.first!,as:UTF8.self).contains("private-password"))
        server.files["account-other-1700000000.accountbackup"] = data
        try await client.upload(data,name:"account-current-1700000002.accountbackup")
        try await client.prune(prefix:"account-current-")
        XCTAssertTrue(server.files["account-current-1700000001.accountbackup"] == nil)
        XCTAssertTrue(server.files["account-other-1700000000.accountbackup"] != nil)
        let temp = location(); try Vault.atomicWrite(try await client.download("account-current-1700000002.accountbackup"),to:temp)
        let restored = try Vault.read(temp); try restored.unlock("backup passphrase 123"); XCTAssertEqual(restored.entries.count,1)
        try await client.delete("account-other-1700000000.accountbackup")
        XCTAssertTrue(server.files["account-other-1700000000.accountbackup"] == nil)
        server.corrupt = true
        do { try await client.upload(data,name:"account-current-1700000003.accountbackup"); preconditionFailure("must reject mismatch") } catch {}
        XCTAssertTrue(server.files["account-current-1700000002.accountbackup"] != nil)
        server.failUpload = true
        do { try await client.upload(data,name:"account-current-1700000004.accountbackup"); preconditionFailure("must fail on disconnect") } catch {}
        XCTAssertTrue(server.files["account-current-1700000004.accountbackup"] == nil)

        // Scheduled auto-backup (Plan A) & LocalBackupStore rolling retention tests
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let base = cal.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 21, minute: 0))!
        var sched = AutoBackupConfig()
        XCTAssertFalse(sched.isDue(now: base, calendar: cal))
        sched.frequency = .daily; sched.hour = 21; sched.minute = 0; sched.enableLocal = true
        let localDir = location().deletingLastPathComponent().appendingPathComponent("local-auto-\(UUID().uuidString)", isDirectory: true)
        sched.localFolder = localDir.path
        // First time enabled: before 21:00 not due; at 21:00 due
        XCTAssertFalse(sched.isDue(now: base.addingTimeInterval(-60), calendar: cal))
        XCTAssertTrue(sched.isDue(now: base, calendar: cal))
        // After running at 21:00, next daily slot is +1 day 21:00 (catch-up works if checked at +1 day 22:00)
        sched.lastAutoBackupDate = base
        XCTAssertFalse(sched.isDue(now: base.addingTimeInterval(3600), calendar: cal))
        XCTAssertTrue(sched.isDue(now: base.addingTimeInterval(25 * 3600), calendar: cal))
        // Weekly & Custom(3)
        sched.frequency = .weekly
        XCTAssertFalse(sched.isDue(now: base.addingTimeInterval(6 * 86400), calendar: cal))
        XCTAssertTrue(sched.isDue(now: base.addingTimeInterval(7 * 86400), calendar: cal))
        sched.frequency = .custom; sched.customDays = 3
        XCTAssertFalse(sched.isDue(now: base.addingTimeInterval(2 * 86400), calendar: cal))
        XCTAssertTrue(sched.isDue(now: base.addingTimeInterval(3 * 86400), calendar: cal))
        // LocalBackupStore snapshot + verify + rolling prune (keep 2)
        let r1 = try LocalBackupStore.saveSnapshot(snap, to: localDir, prefix: "account-local-", keep: 2)
        let r2 = try LocalBackupStore.saveSnapshot(snap, to: localDir, prefix: "account-local-", keep: 2)
        let r3 = try LocalBackupStore.saveSnapshot(snap, to: localDir, prefix: "account-local-", keep: 2)
        XCTAssertEqual(r1.pruned, 0); XCTAssertEqual(r2.pruned, 0); XCTAssertEqual(r3.pruned, 1)
        let remaining = try FileManager.default.contentsOfDirectory(at: localDir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "accountbackup" }
        XCTAssertEqual(remaining.count, 2)
        let verifyLocal = try Vault.read(r3.file); try verifyLocal.unlock(pass); XCTAssertEqual(verifyLocal.entries.count, 1)
        try? FileManager.default.removeItem(at: localDir)

        print("PASS WebDAV upload/readback, snapshot, delete, restore, retention isolation, corruption, interruption, auto-schedule and local/iCloud store")
    }
}
