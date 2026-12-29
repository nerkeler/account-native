#!/bin/bash
set -euo pipefail

# One-command release + automatic Homebrew Tap version/SHA256 sync.
# Usage:
#   ./scripts/release.sh 1.0.1
#   ./scripts/release.sh 1.0.0 --sync-only   # Re-sync existing dist/SHA256SUMS.txt to homebrew-tap

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-}"
MODE="${2:-full}"
TAP_REPO="${ACCOUNT_TAP_REPO:-nerkeler/homebrew-tap}"
APP_REPO="${ACCOUNT_APP_REPO:-nerkeler/account-native}"

if [[ -z "$VERSION" || ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Usage: $0 <semver e.g. 1.0.1> [--sync-only]" >&2
  exit 1
fi

if [[ "$MODE" != "--sync-only" ]]; then
  # 1. Update CFBundleShortVersionString in scripts/build.sh
  python3 - "$ROOT/scripts/build.sh" "$VERSION" <<'PY'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
ver = sys.argv[2]
text = p.read_text(encoding="utf-8")
updated, count = re.subn(
    r"'CFBundleShortVersionString':'[^']+'",
    f"'CFBundleShortVersionString':'{ver}'",
    text,
)
assert count == 1, f"Expected 1 version replacement in build.sh, got {count}"
p.write_text(updated, encoding="utf-8")
PY

  # 2. Build release, run all 13 test groups, generate .app, .zip, .dmg, SHA256SUMS.txt
  "$ROOT/scripts/build.sh" release

  # 3. Upload or create GitHub Release v<VERSION>
  TAG="v$VERSION"
  ASSETS=(
    "$ROOT/dist/Account-Native-arm64.dmg"
    "$ROOT/dist/Account-Native-arm64.zip"
    "$ROOT/dist/Account-Native-browser-extension.zip"
    "$ROOT/dist/SHA256SUMS.txt"
  )
  if gh release view "$TAG" --repo "$APP_REPO" >/dev/null 2>&1; then
    gh release upload "$TAG" "${ASSETS[@]}" --repo "$APP_REPO" --clobber
  else
    gh release create "$TAG" "${ASSETS[@]}" --repo "$APP_REPO" \
      --title "Account Native $TAG (Apple Silicon)" \
      --generate-notes
  fi
fi

# 4. Extract DMG SHA256 and sync Casks/account-native.rb in homebrew-tap via GitHub API
SHA256="$(awk '$2 == "Account-Native-arm64.dmg" { print $1 }' "$ROOT/dist/SHA256SUMS.txt")"
if [[ -z "$SHA256" || ${#SHA256} -ne 64 ]]; then
  echo "ERROR: Could not read valid Account-Native-arm64.dmg SHA256 from dist/SHA256SUMS.txt" >&2
  exit 1
fi

CASK_CONTENT="$(cat <<EOF
cask "account-native" do
  version "$VERSION"
  sha256 "$SHA256"

  url "https://github.com/$APP_REPO/releases/download/v#{version}/Account-Native-arm64.dmg"
  name "Account Native"
  desc "Native offline-first password manager for Apple Silicon macOS"
  homepage "https://github.com/$APP_REPO"

  depends_on macos: :sonoma
  depends_on arch: :arm64

  app "Account Native.app"

  postflight_steps do
    run "/usr/bin/xattr",
        args: ["-dr", "com.apple.quarantine", "{{appdir}}/Account Native.app"],
        must_succeed: false
  end

  zap trash: [
    "~/Library/Application Support/AccountNative/preferences.json",
    "~/Library/Application Support/AccountNative/identity-labels.json",
    "~/Library/Application Support/AccountNative/identity-profiles.json",
  ]

  caveats <<~EOS
    Account Native is an open-source ad-hoc signed build (not Apple notarized).
    If macOS Gatekeeper blocks the first launch, run once:
      xattr -cr "/Applications/Account Native.app"
  EOS
end
EOF
)"

B64="$(printf '%s\n' "$CASK_CONTENT" | base64 | tr -d '\n')"
EXISTING_SHA="$(gh api "repos/$TAP_REPO/contents/Casks/account-native.rb" --jq '.sha' 2>/dev/null || true)"

if [[ -n "$EXISTING_SHA" ]]; then
  gh api --method PUT "repos/$TAP_REPO/contents/Casks/account-native.rb" \
    -f message="chore(cask): update account-native to v$VERSION" \
    -f content="$B64" \
    -f sha="$EXISTING_SHA" >/dev/null
else
  gh api --method PUT "repos/$TAP_REPO/contents/Casks/account-native.rb" \
    -f message="feat(cask): add account-native v$VERSION" \
    -f content="$B64" >/dev/null
fi

printf 'Synced %s Casks/account-native.rb -> v%s (sha256: %s)\n' "$TAP_REPO" "$VERSION" "$SHA256"
