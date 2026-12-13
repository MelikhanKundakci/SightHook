#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: Scripts/generate-cask.sh <version> <sha256> [output-path]

  <version>      Marketing version without the leading "v" (for example 1.0.0)
  <sha256>       SHA-256 of SightHook-<version>-universal.zip
  [output-path]  Defaults to Casks/sighthook.rb

The generated cask targets the MelikhanKundakci/homebrew-tap repository.
USAGE
}

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

case "${1:-}" in
  -h|--help)
    usage
    exit 0
    ;;
esac

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
  usage
  exit 1
fi

VERSION="${1#v}"
SHA256="$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')"
OUTPUT_PATH="${3:-Casks/sighthook.rb}"

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
  || fail "version must look like 1.0.0"
[[ "$SHA256" =~ ^[0-9a-f]{64}$ ]] \
  || fail "sha256 must be a 64-character hexadecimal digest"

command -v ruby >/dev/null 2>&1 || fail "ruby is required to validate the generated cask"

OUTPUT_DIRECTORY="$(dirname "$OUTPUT_PATH")"
mkdir -p "$OUTPUT_DIRECTORY"

cat > "$OUTPUT_PATH" <<EOF
cask "sighthook" do
  version "$VERSION"
  sha256 "$SHA256"

  url "https://github.com/MelikhanKundakci/SightHook/releases/download/v#{version}/SightHook-#{version}-universal.zip"
  name "SightHook"
  desc "Native macOS menu bar watcher with on-device Vision OCR"
  homepage "https://github.com/MelikhanKundakci/SightHook"

  depends_on macos: ">= :sonoma"

  app "SightHook.app"

  zap trash: [
    "~/Library/Application Support/SightHook",
    "~/Library/Preferences/com.melikhankundakci.sighthook.plist",
    "~/Library/Caches/com.melikhankundakci.sighthook",
    "~/Library/HTTPStorages/com.melikhankundakci.sighthook",
  ]
end
EOF

ruby -c "$OUTPUT_PATH" >/dev/null
printf 'Generated and validated cask: %s\n' "$OUTPUT_PATH"
