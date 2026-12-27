import SwiftUI
import VaultCore

struct BackupView: View {
    @EnvironmentObject var model: AppModel
    @State var backupPass = ""
    @State var confirm = ""
    @State var appPass = ""
    @State var working = false
    @State var message = ""
    @State var isError = false
    @State var remote: [RemoteBackup] = []
    @State var clean = false

    var body: some View {
        SheetFrame(title: "手动加密备份", icon: "externaldrive.badge.timemachine", subtitle: "先设置备份加密口令，再保存到本地或上传至坚果云", width: 640, idealHeight: 750) {
            if working || !message.isEmpty {
                HStack(spacing: 10) {
                    if working {
                        ProgressView().controlSize(.small)
                        Text("正在加密并与服务器通信，请稍候…").font(.callout.weight(.medium))
                    } else {
                        Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(isError ? Color.orange : Theme.accent)
                        Text(message)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(isError ? Color.orange : Theme.accent)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background((isError ? Color.orange : Theme.accent).opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder((isError ? Color.orange : Theme.accent).opacity(0.30), lineWidth: 1))
            }

            ElevatedCard(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Label("第一步：备份加密口令（本地与坚果云共用）", systemImage: "lock.fill").font(.headline)
                    HStack(spacing: 12) {
                        PeekSecureField(title: "备份口令", hint: "至少 8 位，含字母和数字", placeholder: "输入备份口令", text: $backupPass)
                        PeekSecureField(title: "确认备份口令", placeholder: "再次输入口令", text: $confirm)
                    }
                    if !backupPass.isEmpty { StrengthMeterView(password: backupPass) }
                    HStack(spacing: 10) {
                        Button { localBackup() } label: { Label("保存到本地…", systemImage: "square.and.arrow.down") }
                            .buttonStyle(SecondaryPillButtonStyle(compact: true))
                            .disabled(working)
                        Button { model.restore() } label: { Label("从本地恢复…", systemImage: "arrow.counterclockwise") }
                            .buttonStyle(SecondaryPillButtonStyle(compact: true))
                            .disabled(working)
                    }
                }
            }

            ElevatedCard(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Label("第二步：坚果云 / WebDAV 云端备份", systemImage: "icloud.and.arrow.up.fill").font(.headline)

                    LabeledField(title: "WebDAV 服务器地址") {
                        TextField("https://dav.jianguoyun.com/dav/", text: $model.dav.endpoint)
                            .textFieldStyle(.plain)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(Theme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                    }

                    HStack(spacing: 12) {
                        LabeledField(title: "坚果云账号") {
                            TextField("邮箱账号", text: $model.dav.username)
                                .textFieldStyle(.plain)
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(Theme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                        }
                        PeekSecureField(title: "第三方应用密码", hint: "加密保存在当前密码库", placeholder: "粘贴坚果云应用密码", text: $appPass)
                    }

                    HStack(spacing: 12) {
                        LabeledField(title: "专用备份目录", hint: "上传时自动创建") {
                            TextField("AccountNative", text: $model.dav.folder)
                                .textFieldStyle(.plain)
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(Theme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                        }
                        LabeledField(title: "历史版本保留数") {
                            Stepper("保留最近 \(model.dav.keep) 个版本", value: $model.dav.keep, in: 1...100)
                                .padding(.vertical, 5)
                        }
                    }

                    Toggle("上传校验成功后，清理此目录超出保留数的旧备份", isOn: $clean)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        Button("保存配置") {
                            model.saveConfig(appPassword: appPass)
                            isError = false
                            message = "坚果云配置与应用密码已保存（应用密码已加密存入当前密码库）。"
                        }.buttonStyle(SecondaryPillButtonStyle(compact: true))

                        Button("测试连接") {
                            task {
                                try validateDAVCredentials()
                                try await client.test()
                                model.saveConfig(appPassword: appPass)
                                isError = false
                                message = "坚果云 WebDAV 连接成功！配置与应用密码已自动加密保存。"
                            }
                        }.buttonStyle(SecondaryPillButtonStyle(compact: true))

                        Button("查看版本") {
                            task {
                                try validateDAVCredentials()
                                remote = try await client.list()
                                isError = false
                                message = remote.isEmpty ? "远程目录暂无备份（点击「加密并上传」时会自动创建目录）。" : "找到 \(remote.count) 个远程加密备份。"
                            }
                        }.buttonStyle(SecondaryPillButtonStyle(compact: true))

                        Spacer()

                        Button { upload() } label: { Label("加密并上传", systemImage: "icloud.and.arrow.up") }
                            .buttonStyle(PrimaryPillButtonStyle(compact: true))
                            .disabled(working)
                    }

                    if !remote.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            Text("远程加密备份（\(remote.count) 个）").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            ScrollView {
                                VStack(spacing: 6) {
                                    ForEach(remote) { item in
                                        HStack {
                                            Text(item.name).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                                            Spacer()
                                            Button("下载恢复") {
                                                task {
                                                    let data = try await client.download(item.name)
                                                    let dir = model.root.appendingPathComponent("Downloads")
                                                    let file = dir.appendingPathComponent(item.name)
                                                    try Vault.atomicWrite(data, to: file)
                                                    model.restore(file)
                                                }
                                            }.buttonStyle(SecondaryPillButtonStyle(compact: true))
                                        }
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(Theme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                }
                            }
                            .frame(maxHeight: 130)
                        }
                    }
                }
            }
        }
        .disabled(working)
        .interactiveDismissDisabled(working)
        .onAppear {
            if appPass.isEmpty, let saved = model.profile.davPassword, !saved.isEmpty {
                appPass = saved
            }
        }
        .onDisappear { backupPass = ""; confirm = ""; appPass = "" }
    }

    var client: WebDAV { WebDAV(config: model.dav, password: appPass) }
    func name() -> String { "\(prefix)\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString).accountbackup" }
    var prefix: String { "account-\(model.vault?.envelope.id.uuidString ?? "unknown")-" }

    private func validateBackupPassphrase() throws {
        if let issue = Vault.passphraseIssue(backupPass) {
            throw VaultError.invalid("请先在「第一步」设置备份加密口令：\(issue)")
        }
        guard backupPass == confirm else {
            throw VaultError.invalid("「第一步」两次输入的备份口令不一致，请核对。")
        }
    }

    private func validateDAVCredentials() throws {
        _ = try model.dav.directory()
        guard !model.dav.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw VaultError.invalid("请先填写坚果云账号（邮箱）。")
        }
        guard !appPass.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw VaultError.invalid("请先填写坚果云第三方应用密码。")
        }
    }

    func localBackup() {
        do { try validateBackupPassphrase() } catch { isError = true; message = error.localizedDescription; return }
        let p = NSSavePanel(); p.nameFieldStringValue = name()
        guard p.runModal() == .OK, let url = p.url, let vault = model.vault else { return }
        let pass = backupPass
        model.run({ try vault.backup(password: pass) }, done: { data in
            model.perform { try Vault.atomicWrite(data, to: url); model.lastBackup = Date() }
            isError = false
            message = "加密备份已保存到本地。请妥善保管备份口令。"
        })
    }

    func upload() {
        task {
            try validateBackupPassphrase()
            try validateDAVCredentials()
            guard let vault = model.vault else { throw VaultError.locked }
            model.saveConfig(appPassword: appPass)
            let pass = backupPass
            let data = try await Task.detached { try vault.backup(password: pass) }.value
            let service = client
            let backupPrefix = prefix
            let fileName = name()
            try await service.upload(data, name: fileName)
            model.lastBackup = Date()
            isError = false
            message = "上传并下载校验成功！文件已存入坚果云目录「\(model.dav.folder)」。"
            if clean {
                try await service.prune(prefix: backupPrefix)
                message += "已按配置清理旧版本。"
            }
            remote = try await service.list()
        }
    }

    func task(_ operation: @escaping () async throws -> Void) {
        guard !working else { return }
        working = true
        message = ""
        isError = false
        Task {
            defer { working = false }
            do { try await operation() }
            catch { isError = true; message = error.localizedDescription }
        }
    }
}
