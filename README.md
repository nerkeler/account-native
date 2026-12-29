# Account Native

<p align="center">
  <img src="docs/icon.png" width="112" height="112" alt="Account Native Icon" />
</p>

<p align="center">
  <strong>Native, offline-first password manager for Apple Silicon macOS (SwiftUI + Argon2id + AES-256-GCM).</strong><br/>
  面向 Apple Silicon 的原生离线密码管理器：独立加密密码库、拖拽排序、零遥测、支持 Chrome/Edge 填充与加密 WebDAV 备份。
</p>

<p align="center">
  <strong>简体中文</strong> · <a href="README.en.md">English</a> · <a href="docs/SECURITY.md">安全设计</a> · <a href="docs/RELEASE.md">构建与发布</a>
</p>

一个面向 Apple Silicon 的原生离线密码管理器。保留账号表整理、拖拽排序与浏览器 CSV 迁移，把个人、工作等身份放进独立加密密码库。联网只发生在你主动获取官网图标、测试 WebDAV 或操作远程备份时。

> 纯原生 SwiftUI + CryptoKit + Argon2id 实现，零第三方云服务依赖、零遥测。当前发布为本机临时签名构建，尚未进行 Apple Developer ID 公证或独立第三方安全审计。

![主窗口，使用合成演示数据](docs/screenshots/main.png)

## 安装与启动

要求 **Apple Silicon Mac、macOS 14 或更新版本**。运行不需要 Python、Node、Homebrew 或额外数据库。

### 方式一：Homebrew 一键安装（推荐）

```bash
brew tap nerkeler/tap
brew install --cask account-native
```

后续更新：

```bash
brew upgrade --cask account-native
```

> 注：新版 Homebrew 已移除 `--no-quarantine` 参数，本 Tap 会在安装后自动移除隔离属性；如首次打开仍提示未验证开发者，执行一次 `xattr -cr "/Applications/Account Native.app"` 即可。

### 方式二：下载 DMG 安装包

1. 前往 [GitHub Releases](https://github.com/nerkeler/account-native/releases/latest) 下载 **`Account-Native-arm64.dmg`**。
2. 双击打开 DMG，将 **`Account Native.app`** 拖入 **`Applications`（应用程序）** 文件夹。
3. **首次打开说明（开源免费构建）**：由于本项目为免费开源、尚未使用付费 Apple Developer ID 证书公证，从浏览器下载后 macOS Gatekeeper 会拦截首次启动。你可以选择以下任一方式放行：
   - **终端一键放行（推荐）**：
     ```bash
     xattr -cr "/Applications/Account Native.app"
     ```
   - **系统设置放行**：先双击打开一次，再前往 **系统设置 → 隐私与安全性**，在页面底部点击 **「仍要打开」**。
   - **本地源码编译（零拦截）**：克隆仓库后执行 `./scripts/build.sh release`，将生成的 `dist/Account Native.app` 拖入应用程序即可。
4. 打开应用，创建独立密码库并设置至少 8 位、包含字母和数字的主密码（没有默认密码）。已有数据可在解锁后点击列表右上角 **「导入」** 图标选择 CSV 或旧版数据库。

![锁定与新建入口](docs/screenshots/locked.png)

## 功能

| 能力 | 使用方式 |
|---|---|
| 原生三栏与表格 | 三栏浏览详情、可折叠侧边栏，全宽表格集中整理网站、账号、网址、标签和备注 |
| 独立身份与自定义资料 | 每个密码库拥有独立主密码与数据密钥，支持自定义身份名称、简介与头像/图标 |
| 账号管理 | 添加、编辑、搜索、收藏、标签、备注、拖拽自由排序 |
| 回收站与历史 | 恢复删除的账号；最多保存 5 次旧密码；可永久删除当前记录 |
| 密码生成 | 系统安全随机源、4–128 字符（默认 18 位）、手动输入/步进器/常用预设、排除易混淆字符、实时强度条 |
| 离线检查 | 检查短密码与重复密码，不联网查询泄露数据库 |
| 浏览器数据迁移 | Chrome／Edge 表头、通用中文 CSV；预览、去重、错误报告、一次性提交 |
| 官网图标 | 主动触发多策略获取（安全重定向、高清 apple-touch-icon、CDN、根域名与公共图标回退）、本地选图、多彩渐变首字母回退 |
| 外观模式 | 跟随系统自动切换、浅色与深色模式，支持侧边栏一键切换 |
| 自动锁定 | 闲置、系统锁屏、睡眠、快捷键；清理解锁会话 |
| 剪贴板保护 | 标记敏感和临时内容；到期只清除未被替换的本应用内容 |
| Touch ID | 可选设备快捷解锁；需设备生物识别与有效应用签名支持 |
| 本地加密备份 | 默认沿用当前主密码（可选独立口令）；恢复到新密码库，不覆盖原库 |
| 坚果云／WebDAV | 一次配置一键加密上传、下载校验、无变化去重、默认滚动保留最近 5 版与单条删除恢复 |
| Chrome／Edge 填充 | 随附扩展和原生桥接；精确 HTTPS 域名、本机逐次确认 |
| 桌面辅助填充 | ⌃⌥Space 唤起，选择账号后输入账号、Tab、密码；需要辅助功能权限 |

多身份不是企业 RBAC。同一 macOS 用户内，不提供“管理员不可看密码但能任意重置”“只读用户绝不能复制”等虚假隔离承诺。互不信任的使用者应使用不同 macOS 用户。

![表格整理](docs/screenshots/table.png)

## 浏览器填充

推荐使用应用内向导：解锁后打开左侧“连接与权限”，选 Chrome 或 Edge，点击“配置并显示扩展文件夹”，再打开扩展管理页，以开发者模式加载刚显示的文件夹。两个浏览器使用同一套代码和固定开发模式 ID，但通信清单分别注册。应用已经内置扩展资源；以下命令行步骤保留给开发者。


1. 先把应用放在固定位置。
2. 在 Chrome 的扩展管理页开启开发者模式，选择“加载已解压的扩展程序”，选择本目录的 `browser-extension/`。Edge 操作相同。
3. 复制扩展 ID，在终端执行一次：

```bash
python3 scripts/install-browser.py \
  --app "/Applications/Account Native.app" \
  --extension-id "替换为32位扩展ID" \
  --browser chrome
```

Edge 使用 `--browser edge`。脚本只注册 Native Messaging 清单，不读取浏览器密码数据库。移动应用后需要重新注册。

4. 解锁密码库，在设置中启用“允许 Chrome / Edge 请求填充”。此开关每次启动默认关闭。
5. 打开匹配的 HTTPS 登录页面，点击扩展，再到 Mac 应用确认本次填充。

仅填充选中的一条账号，不自动提交。域名及端口精确匹配，不自动放宽到子域；需要时为对应登录域名建立记录。跨域 iframe、多密码框、不可识别输入框会拒绝。分步登录可在下一步再次触发。

Safari 的系统 Credential Provider **尚未交付**，不能将 Chromium 扩展安装步骤用于 Safari。相关扩展需要完整 Xcode、签名 entitlement 与系统集成验证。桌面 Auto-Type 是有权限和兼容性限制的辅助功能，不保证所有应用可用，也不代替浏览器域名验证。

## 手动加密备份

![备份配置](docs/screenshots/backup.png)

**本地备份：** 打开左侧「手动备份」切换至「本地备份」页签，默认沿用当前密码库主密码加密（也可在界面勾选使用独立备份口令），点击「导出加密备份到本地…」。备份包含完整账号、回收站、图标、身份资料与密码历史。

**坚果云 / WebDAV 一键备份：**

1. 在坚果云网页的「账户信息 → 安全选项 → 第三方应用管理」创建第三方应用密码。
2. 在「坚果云备份」页签填写服务器（默认 `https://dav.jianguoyun.com/dav/`）、坚果云账号、第三方应用密码及专用目录，点击 **「测试连接并保存配置」**。
3. 配置完成后，日常点击 **「立即加密并上传备份」** 即可一键打包上传并执行回读 SHA-256 校验；内容自上次备份无变化时自动跳过重复上传。
4. 默认开启滚动清理，校验通过后自动保留最近 **5** 个版本（可在「高级选项」中调整为 3 / 5 / 10 / 20 个，或切换为独立备份口令），也支持在云端版本列表中直接单条删除或下载恢复。

第三方应用密码会随当前密码库一起用 AES-256-GCM **加密保存**，绝不写入明文 `config.json`；不会在未点击操作时自动联网。服务器只能看到密文体积、文件名与上传时间。配置中的服务器地址、账号与目录名称为非秘密本地配置，请勿在目录名中放入敏感信息。

**恢复：** 在「本地备份」选择本地 `.accountbackup` 文件，或在「坚果云备份」点击「刷新列表 → 恢复」，输入对应口令（默认即原密码库主密码）。验证成功后恢复为独立新密码库，不覆盖原库，也不依赖旧设备 Keychain。

口令忘记后没有云端重置途径。请在另一个安全位置保存备份口令，并实际演练恢复。更改主密码或轮换数据密钥不会撤销旧备份；旧备份必须单独管理。

## 旧项目迁移与 CSV

- 先新建密码库，再选择“导入 → 旧版数据库”。
- Python 版通常选择 `dao/sql/account.db` 与 `resource/aesKey`；Swift 雏形选择其对应文件。
- 两种格式不能互换。选择正确格式后预览，核对账号再确认导入。
- 保留原账号、网址、备注、时间、活动记录顺序及删除状态。旧用户登录表不迁移为新密码库的主密码。
- 解密失败则中止读取，不用空密码替代，也不输出明文临时 CSV。ECB 旧库本身没有认证标签，无法证明它过去未被修改。
- CSV 按表头识别，支持引号、逗号、BOM 和字段内换行；不符列数的行会明确提示。
- 默认跳过网址和账号完全一致的记录，也可关闭去重将冲突保留为独立记录。
- 明文 CSV 导出需要再次验证主密码。CSV 会保留原始字段（包括可能被电子表格解释为公式的内容），应作为迁移文件处理，不建议直接在电子表格中打开，更不能当作安全备份。

## 安全与数据位置

- Argon2id v19：默认 64 MiB、3 次迭代、4 lanes；使用官方 C 参考实现。
- 随机 256 位数据密钥；主密码派生密钥仅用于加密封装数据密钥。
- AES-256-GCM 加密完整内容；密码及历史另行封装，在读取列表时不解密密码。
- 随机 nonce；格式、密码库标识、KDF 参数及记录标识绑定到认证上下文。
- 同目录临时文件、`0600` 文件权限、写入同步、原子替换和并发冲突检查。
- 新库采用完整加密文件，不使用明文 SQLite 索引或数据库日志。最大文件 64 MB，适合个人小型密码库。
- 改主密码重新封装密钥；可同时轮换数据密钥，轮换后需重新启用 Touch ID。

默认数据目录：

```text
~/Library/Application Support/AccountNative/
```

密码库为 `.accountvault`。身份显示名称、界面偏好和 WebDAV 非秘密配置单独保存在本机，锁定页可以显示身份名称；不要把敏感信息用作身份名称。密码库内部的名称与记录仍加密。

应用不包含遥测、后台云同步或自动更新检查。解锁后的内存、填充目标页面和系统剪贴板仍是安全边界，无法抵御已控制系统的恶意软件。普通文件删除不保证 SSD、快照及历史备份上的物理擦除。完整说明见 [SECURITY.md](docs/SECURITY.md)。

![深色模式](docs/screenshots/dark.png)

## 快捷键

| 操作 | 快捷键 |
|---|---|
| 新建账号 | ⌘N |
| 应用内快速查找 | ⌘K |
| 全局快速查找 | ⌃⌥Space |
| 折叠 / 展开侧边栏 | ⌥⌘S |
| 立即锁定 | ⇧⌘L |
| 设置 | ⌘, |

## 构建与验证

```bash
./scripts/build.sh release
```

构建脚本使用本机 SDK，运行核心测试、创建 `.app`、临时签名、检查 30 MiB 体积预算与敏感文件混入，并生成 ZIP。本次 CLT 27 缺少 SwiftUI 宏插件，脚本优先使用已安装的 26.5 SDK；可通过 `ACCOUNT_SDK` 指定路径。

使用独立可执行测试程序，不依赖本机缺失的 XCTest 框架。查看 [验证报告](docs/VALIDATION.md) 区分实际通过、模拟传输验证与尚未验证的部分。

浏览器 DOM 测试需要 Node 与 Playwright（仅开发测试需要）：

```bash
ACCOUNT_PLAYWRIGHT=/absolute/path/to/playwright node scripts/test-browser.cjs
```

合成演示与应用自测：

```bash
"dist/Account Native.app/Contents/MacOS/AccountNative" \
  --demo --data-dir /tmp/account-native-demo --ui-self-test
```

演示模式必须显式指定独立数据目录，使用公开演示口令 `demo-only passphrase 123`。**不要向演示库保存真实账号。** README 图片均来自该模式的实际应用窗口。

## 目录

```text
Sources/VaultCore/       加密、密码库、迁移、CSV、WebDAV
Sources/AccountNative/   SwiftUI 界面、系统集成、本机桥接
Sources/AccountBridge/   浏览器 Native Messaging 可执行程序
Sources/CArgon2/         官方 Argon2 C 源码
Tests/VaultCoreTests/    可执行自动测试
browser-extension/      Chromium MV3 扩展
scripts/                构建、安装与测试脚本
docs/                   截图、安全设计、发布与验证报告
```

Argon2 源码来自 [官方仓库 20190702 标签](https://github.com/P-H-C/phc-winner-argon2/tree/20190702)，许可见 [ARGON2-LICENSE](docs/ARGON2-LICENSE)。参考 [RFC 9106](https://datatracker.ietf.org/doc/html/rfc9106)、[Chrome Native Messaging](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging)、[KeePassXC 官方指南](https://keepassxc.org/docs/KeePassXC_UserGuide) 和 [坚果云 WebDAV 配置](https://help.jianguoyun.com/?p=2064)。这些项目没有为本工具提供安全背书。
