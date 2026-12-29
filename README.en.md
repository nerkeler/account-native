# Account Native

<p align="center">
  <img src="docs/icon.png" width="112" height="112" alt="Account Native Icon" />
</p>

<p align="center">
  <strong>A native, offline-first password manager for Apple Silicon macOS.</strong><br/>
  Built with SwiftUI, CryptoKit, and Argon2id — zero telemetry, zero cloud lock-in, independent encrypted vaults.
</p>

<p align="center">
  <a href="README.md">简体中文</a> · <strong>English</strong> · <a href="docs/SECURITY.md">Security Design</a> · <a href="docs/RELEASE.md">Build &amp; Release</a>
</p>

![Main Workspace (synthetic demo data)](docs/screenshots/main.png)

## Highlights

- **Native macOS Experience**: Built purely in SwiftUI & AppKit for Apple Silicon (macOS 14+). Lightweight (~6 MB, DMG ~2.4 MB), instant startup, Auto / Light / Dark appearance switcher, collapsible sidebar (`⌥⌘S`), three-pane inspector with keyboard arrow navigation, full-width table view with double-click editing, and drag-and-drop account reordering.
- **Offline-First & Zero Telemetry**: No background sync, no analytics, no accounts required. Network requests only happen when you explicitly fetch a website icon or trigger a manual WebDAV action.
- **Independent Encrypted Vaults**: Separate personal, work, and project identities into isolated `.accountvault` files, each with its own master passphrase, 256-bit random data key, and customizable profile (name, subtitle, avatar/icon).
- **Strong Modern Cryptography**: Official Argon2id v19 (`64 MiB`, `t=3`, `p=4`) key derivation + AES-256-GCM full-vault encryption + per-entry secret sealing (passwords are only decrypted on demand).
- **One-Click Encrypted Backups**: Local `.accountbackup` export and manual WebDAV / Jianguoyun cloud backup — reuses your vault's master password by default (optional independent backup passphrase in Advanced), stores WebDAV app passwords encrypted inside the vault, skips unchanged uploads, verifies readback SHA-256, and auto-prunes to the latest 5 versions by default.
- **Flexible Password Generator**: Cryptographically secure 4–128 character generator (default 18 chars) with manual numeric input, stepper, everyday presets (`6 / 8 / 12 / 16 / 18`), and live strength meter.
- **Browser & Desktop Autofill**: Bundled Chromium (Chrome / Edge) MV3 extension + Native Messaging bridge with exact HTTPS origin matching and per-request macOS confirmation, plus global Quick Search (`⌃⌥Space`) with Accessibility-guarded Auto-Type for Safari and native apps.
- **Multi-Strategy Site Icons**: Safe HTTPS redirect-following HTML discovery (`apple-touch-icon`, PNG/ICO/CDN icons), root-domain fallback, public icon fallback, or local image upload — encrypted inside your vault.

## Requirements & Quick Start

- **Apple Silicon Mac** running **macOS 14.0+**
- No Python, Node.js, Homebrew, or external database required to run.

### Install via Homebrew (Recommended)

```bash
brew tap nerkeler/tap
brew install --cask account-native
```

Upgrade later:

```bash
brew upgrade --cask account-native
```

> Note: Modern Homebrew removed the `--no-quarantine` flag. This tap clears the quarantine attribute automatically on install; if macOS Gatekeeper still blocks first launch, run `xattr -cr "/Applications/Account Native.app"` once.

### Install via DMG

1. Download **`Account-Native-arm64.dmg`** from [GitHub Releases](https://github.com/nerkeler/account-native/releases/latest).
2. Open the DMG and drag **`Account Native.app`** into **`Applications`**.
3. **First Launch (Unsigned Open-Source Build)**: Because this open-source release uses ad-hoc signing instead of a paid Apple Developer ID notarization, macOS Gatekeeper will block the first launch of downloaded binaries. Choose any of the following options:
   - **Option A (Terminal — fastest)**:
     ```bash
     xattr -cr "/Applications/Account Native.app"
     ```
   - **Option B (System Settings)**: Attempt to open the app once, then go to **System Settings → Privacy & Security** and click **Open Anyway**.
   - **Option C (Build locally from source — no Gatekeeper prompt)**: Run `./scripts/build.sh release` below.

### Build from Source

```bash
./scripts/build.sh release
```

This compiles `AccountNative`, `AccountBridge`, and `VaultCore`, runs all 13 automated test groups, signs the bundle ad-hoc, verifies bundle integrity, and outputs `dist/Account Native.app`, `dist/Account-Native-arm64.dmg`, and `dist/Account-Native-arm64.zip`.

Move `dist/Account Native.app` to `/Applications` and launch it.

> **Note**: Local ad-hoc builds are not Apple Developer ID notarized and have not undergone an independent third-party security audit. See [docs/RELEASE.md](docs/RELEASE.md) for Developer ID signing & notarization instructions.

## Keyboard Shortcuts

| Action | Shortcut |
|---|---|
| New Account | `⌘N` |
| In-App Quick Search | `⌘K` |
| Global Quick Search | `⌃⌥Space` |
| Toggle Sidebar | `⌥⌘S` |
| Lock Immediately | `⇧⌘L` |
| Settings | `⌘,` |

## Security Overview

- **Argon2id v19** (`64 MiB`, `3` iterations, `4` lanes) via official C reference implementation.
- **256-bit random Data Encryption Key (DEK)** wrapped by the KDF-derived key; changing master passphrase re-wraps the DEK, or optionally rotates the DEK across all entries.
- **AES-256-GCM** with fresh random nonces and AAD binding format, version, vault UUID, KDF parameters, salt, and entry UUID.
- **Atomic `0600` file writes** with `flock` serialization and stale-instance overwrite protection.
- **Clipboard protection**: Marks copied secrets as concealed & transient (`org.nspasteboard.ConcealedType` / `TransientType`) and auto-clears after 15/30/60s if unchanged.

Full threat model and format specification: [docs/SECURITY.md](docs/SECURITY.md).

## License

MIT License — see [LICENSE](LICENSE). Argon2 C reference source license: [docs/ARGON2-LICENSE](docs/ARGON2-LICENSE).
