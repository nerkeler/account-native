import SwiftUI
import VaultCore

struct BackupView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    enum Tab: String, CaseIterable, Identifiable {
        case cloud = "坚果云备份"
        case local = "本地备份"
        var id: String { rawValue }
    }

    @State private var tab: Tab = .cloud
    @State private var editingConfig = false
    @State private var appPass = ""
    @State private var useCustomPass = false
    @State private var backupPass = ""
    @State private var confirm = ""
    @State private var showAdvanced = false

    @State private var working = false
    @State private var progressText = ""
    @State private var message = ""
    @State private var isError = false
    @State private var skippedDuplicate = false
    @State private var remote: [RemoteBackup] = []
    @State private var deleteTarget: RemoteBackup?

    private let keepOptions = [3, 5, 10, 20]

    private var isConfigured: Bool {
        !model.dav.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !appPass.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.accent.opacity(0.14))
                        .frame(width: 36, height: 36)
                    Image(systemName: "externaldrive.badge.timemachine")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("备份中心").font(.title3.bold())
                    Text(lastBackupSubtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("备份方式", selection: $tab) {
                    ForEach(Tab.allCases) { item in Text(item.rawValue).tag(item) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 210)

                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(IconActionButtonStyle())
                .keyboardShortcut(.cancelAction)
                .disabled(working)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 15)
            .background(Theme.surfaceSubtle)

            Divider()

            // Pinned live status / progress banner (ALWAYS visible outside ScrollView)
            if working || !message.isEmpty {
                HStack(spacing: 10) {
                    if working {
                        ProgressView().controlSize(.small)
                        Text(progressText.isEmpty ? "正在处理，请稍候…" : progressText)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.primary)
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
                    if !working && skippedDuplicate {
                        Button("仍要上传") { uploadCloud(force: true) }
                            .buttonStyle(SecondaryPillButtonStyle(compact: true))
                    }
                    if !working && !message.isEmpty {
                        Button { message = ""; skippedDuplicate = false } label: {
                            Image(systemName: "xmark").font(.caption2)
                        }.buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 11)
                .background((working ? Theme.accent : (isError ? Color.orange : Theme.accent)).opacity(0.10))
                Divider()
            }

            // Tab Content
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if tab == .cloud {
                        cloudTab
                    } else {
                        localTab
                    }
                }
                .padding(22)
            }
            .scrollIndicators(.automatic)
            .background(Theme.canvas)
        }
        .frame(width: 620, height: 610)
        .interactiveDismissDisabled(working)
        .onAppear {
            if appPass.isEmpty, let saved = model.profile.davPassword, !saved.isEmpty {
                appPass = saved
            }
            editingConfig = !isConfigured
        }
        .onDisappear { backupPass = ""; confirm = ""; appPass = "" }
        .confirmationDialog("确定删除这个远程备份？", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
            if let item = deleteTarget {
                Button("删除 \(item.displayTitle)", role: .destructive) { deleteRemote(item) }
            }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("该文件将从坚果云备份目录移除（坚果云回收站仍可找回）。")
        }
    }

    private var lastBackupSubtitle: String {
        if let date = model.dav.lastBackupDate ?? model.lastBackup {
            return "上次备份：\(date.formatted(date: .abbreviated, time: .shortened)) · 全程本机加密"
        }
        return "一次配置，日常一键加密备份 · 仅主动操作时联网"
    }

    // MARK: - Cloud Tab
    @ViewBuilder private var cloudTab: some View {
        if editingConfig || !isConfigured {
            cloudConfigCard
        } else {
            // Compact connected summary + 1-click backup card
            ElevatedCard(padding: 18) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Circle().fill(Theme.accent).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("坚果云 WebDAV 已配置").font(.callout.weight(.semibold))
                            Text("\(model.dav.username) · 目录：\(model.dav.folder)")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Button("修改配置") { editingConfig = true }
                            .buttonStyle(SecondaryPillButtonStyle(compact: true))
                            .disabled(working)
                    }

                    Divider()

                    HStack(spacing: 10) {
                        Button { uploadCloud(force: false) } label: {
                            Label("立即加密并上传备份", systemImage: "icloud.and.arrow.up.fill")
                        }
                        .buttonStyle(PrimaryPillButtonStyle(fullWidth: true))
                        .disabled(working)

                        Button { refreshRemote(silent: false) } label: {
                            Label("刷新列表", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(SecondaryPillButtonStyle(compact: true))
                        .disabled(working)
                    }

                    Text(model.dav.autoPrune
                         ? "默认使用当前密码库主密码加密，上传校验通过后自动保留最近 \(model.dav.keep) 个版本。"
                         : "默认使用当前密码库主密码加密，上传后将回读校验完整性。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Remote versions list
            ElevatedCard(padding: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("云端历史版本", systemImage: "clock.arrow.circlepath").font(.headline)
                        Spacer()
                        Text("\(remote.count) 个").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }

                    if remote.isEmpty {
                        Text("尚未加载云端列表或目录暂无备份。点击上方「刷新列表」查看已有备份，或直接点击「立即加密并上传备份」。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 8)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(remote) { item in
                                HStack(spacing: 10) {
                                    Image(systemName: "doc.zipper").foregroundStyle(Theme.accent)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.displayTitle).font(.callout.weight(.medium))
                                        Text(item.name).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer()
                                    Button("恢复") { downloadAndRestore(item) }
                                        .buttonStyle(SecondaryPillButtonStyle(compact: true))
                                        .disabled(working)
                                    Button { deleteTarget = item } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(IconActionButtonStyle())
                                    .help("删除此历史备份")
                                    .disabled(working)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 8)
                                .background(Theme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                        }
                    }
                }
            }

            // Collapsible Advanced Options
            ElevatedCard(padding: 16) {
                DisclosureGroup("高级选项（版本保留策略 / 独立备份口令）", isExpanded: $showAdvanced) {
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle("上传校验成功后自动清理旧版本", isOn: $model.dav.autoPrune)
                            .toggleStyle(.switch)
                            .onChange(of: model.dav.autoPrune) { _, _ in try? model.saveConfigThrowing() }

                        if model.dav.autoPrune {
                            HStack {
                                Text("保留最近版本数").font(.callout)
                                Spacer()
                                Picker("保留版本数", selection: $model.dav.keep) {
                                    ForEach(keepOptions, id: \.self) { n in Text("\(n) 个").tag(n) }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .frame(width: 220)
                                .onChange(of: model.dav.keep) { _, _ in try? model.saveConfigThrowing() }
                            }
                        }

                        Divider()

                        Toggle("本次使用独立备份口令（默认沿用当前主密码）", isOn: $useCustomPass)
                        if useCustomPass {
                            HStack(spacing: 12) {
                                PeekSecureField(title: "独立备份口令", hint: "至少 8 位含字母数字", placeholder: "输入口令", text: $backupPass)
                                PeekSecureField(title: "确认口令", placeholder: "再次输入", text: $confirm)
                            }
                            if !backupPass.isEmpty { StrengthMeterView(password: backupPass) }
                        }
                    }
                    .padding(.top, 12)
                }
                .font(.callout.weight(.medium))
            }
        }
    }

    private var cloudConfigCard: some View {
        ElevatedCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Label("配置坚果云 WebDAV", systemImage: "icloud.fill").font(.headline)
                Text("在坚果云网页「账户信息 → 安全选项 → 第三方应用管理」添加应用密码后填入下方，保存后应用密码会加密存于当前密码库。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                LabeledField(title: "WebDAV 服务器地址") {
                    TextField("https://dav.jianguoyun.com/dav/", text: $model.dav.endpoint)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(Theme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                }

                HStack(spacing: 12) {
                    LabeledField(title: "坚果云账号") {
                        TextField("邮箱账号", text: $model.dav.username)
                            .textFieldStyle(.plain)
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(Theme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                    }
                    PeekSecureField(title: "第三方应用密码", hint: "加密保存在当前密码库", placeholder: "粘贴应用密码", text: $appPass)
                }

                LabeledField(title: "专用备份目录", hint: "每个身份建议独立，首次上传自动创建") {
                    TextField("AccountNative", text: $model.dav.folder)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(Theme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                }

                HStack(spacing: 10) {
                    if isConfigured {
                        Button("取消") { editingConfig = false }
                            .buttonStyle(SecondaryPillButtonStyle(compact: true))
                            .disabled(working)
                    }
                    Spacer()
                    Button { testAndSaveConfig() } label: {
                        Label("测试连接并保存配置", systemImage: "checkmark.shield.fill")
                    }
                    .buttonStyle(PrimaryPillButtonStyle(compact: true))
                    .disabled(working)
                }
            }
        }
    }

    // MARK: - Local Tab
    @ViewBuilder private var localTab: some View {
        ElevatedCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Label("本地加密备份与恢复", systemImage: "internaldrive.fill").font(.headline)
                Text("导出完整的加密 `.accountbackup` 文件到本机或 U 盘。默认使用当前密码库主密码加密，恢复时会创建独立新库，不会覆盖现有数据。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                Toggle("使用独立备份口令（默认沿用当前主密码）", isOn: $useCustomPass)
                if useCustomPass {
                    HStack(spacing: 12) {
                        PeekSecureField(title: "独立备份口令", hint: "至少 8 位含字母数字", placeholder: "输入口令", text: $backupPass)
                        PeekSecureField(title: "确认口令", placeholder: "再次输入", text: $confirm)
                    }
                    if !backupPass.isEmpty { StrengthMeterView(password: backupPass) }
                }

                HStack(spacing: 10) {
                    Button { localBackup() } label: { Label("导出加密备份到本地…", systemImage: "square.and.arrow.down") }
                        .buttonStyle(PrimaryPillButtonStyle(compact: true))
                        .disabled(working)
                    Button { model.restore() } label: { Label("从本地备份恢复…", systemImage: "arrow.counterclockwise") }
                        .buttonStyle(SecondaryPillButtonStyle(compact: true))
                        .disabled(working)
                }
            }
        }
    }

    // MARK: - Actions
    private var client: WebDAV { WebDAV(config: model.dav, password: appPass) }
    private var prefix: String { "account-\(model.vault?.envelope.id.uuidString ?? "unknown")-" }
    private func makeBackupName() -> String { "\(prefix)\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString).accountbackup" }

    private func validateCustomPassIfNeeded() throws {
        guard useCustomPass else { return }
        if let issue = Vault.passphraseIssue(backupPass) {
            throw VaultError.invalid("独立备份口令不符合要求：\(issue)")
        }
        guard backupPass == confirm else {
            throw VaultError.invalid("两次输入的独立备份口令不一致。")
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

    private func testAndSaveConfig() {
        runTask(initial: "正在测试坚果云 WebDAV 连接…") {
            try validateDAVCredentials()
            try await client.test()
            try model.saveConfigThrowing(appPassword: appPass)
            let items = (try? await client.list()) ?? []
            remote = items
            editingConfig = false
            isError = false
            message = "坚果云连接成功，配置与应用密码已加密保存！"
        }
    }

    private func refreshRemote(silent: Bool) {
        runTask(initial: "正在获取坚果云历史版本…") {
            try validateDAVCredentials()
            let items = try await client.list()
            remote = items
            if !silent {
                isError = false
                message = items.isEmpty ? "远程目录暂无备份。" : "已刷新，共 \(items.count) 个远程备份。"
            }
        }
    }

    private func uploadCloud(force: Bool) {
        runTask(initial: "1/3 正在本地加密打包密码库…") {
            try validateCustomPassIfNeeded()
            try validateDAVCredentials()
            guard let vault = model.vault else { throw VaultError.locked }

            try model.saveConfigThrowing(appPassword: appPass)
            let digest = try vault.contentDigest()
            if !force && !useCustomPass && model.dav.lastBackupDigest == digest {
                isError = false
                skippedDuplicate = true
                message = "密码库自上次备份以来无变化，已跳过重复上传。"
                return
            }

            let custom = useCustomPass
            let pass = backupPass
            let data = try await Task.detached {
                custom ? try vault.backup(password: pass) : try vault.snapshot()
            }.value

            progressText = "2/3 正在上传加密快照至坚果云…"
            let service = client
            let backupPrefix = prefix
            let fileName = makeBackupName()
            try await service.upload(data, name: fileName)

            progressText = model.dav.autoPrune ? "3/3 校验通过，正在清理超出保留数的旧版本…" : "3/3 校验通过，正在刷新远程列表…"
            if model.dav.autoPrune {
                try await service.prune(prefix: backupPrefix)
            }
            remote = try await service.list()

            let now = Date()
            model.dav.lastBackupDigest = try vault.contentDigest()
            model.dav.lastBackupDate = now
            model.lastBackup = now
            try model.saveConfigThrowing()

            isError = false
            skippedDuplicate = false
            message = "备份并校验成功！已存入坚果云目录「\(model.dav.folder)」" + (model.dav.autoPrune ? "（保留最近 \(model.dav.keep) 个版本）。" : "。")
        }
    }

    private func downloadAndRestore(_ item: RemoteBackup) {
        runTask(initial: "正在从坚果云下载备份…") {
            let data = try await client.download(item.name)
            let dir = model.root.appendingPathComponent("Downloads")
            let file = dir.appendingPathComponent(item.name)
            try Vault.atomicWrite(data, to: file)
            isError = false
            message = "已下载备份，请在弹出的窗口中输入口令完成恢复。"
            model.restore(file)
        }
    }

    private func deleteRemote(_ item: RemoteBackup) {
        deleteTarget = nil
        runTask(initial: "正在删除远程备份…") {
            try await client.delete(item.name)
            remote.removeAll { $0.id == item.id }
            isError = false
            message = "已从坚果云移除备份「\(item.displayTitle)」。"
        }
    }

    private func localBackup() {
        do { try validateCustomPassIfNeeded() } catch { isError = true; message = error.localizedDescription; return }
        let p = NSSavePanel(); p.nameFieldStringValue = makeBackupName()
        guard p.runModal() == .OK, let url = p.url, let vault = model.vault else { return }
        let custom = useCustomPass, pass = backupPass
        runTask(initial: "正在加密并写入本地备份…") {
            let data = try await Task.detached {
                custom ? try vault.backup(password: pass) : try vault.snapshot()
            }.value
            try Vault.atomicWrite(data, to: url)
            model.lastBackup = Date()
            isError = false
            message = "本地加密备份已保存（\(url.lastPathComponent)）。"
        }
    }

    private func runTask(initial: String, _ operation: @escaping () async throws -> Void) {
        guard !working else { return }
        working = true
        progressText = initial
        message = ""
        isError = false
        skippedDuplicate = false
        Task {
            defer { working = false; progressText = "" }
            do { try await operation() }
            catch { isError = true; message = error.localizedDescription }
        }
    }
}
