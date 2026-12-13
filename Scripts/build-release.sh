#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

usage() {
  cat <<'USAGE'
Usage: Scripts/build-release.sh <version> [--dry-run]

  <version>   Marketing version without the leading "v" (for example 1.0.0).
  --dry-run   Build, ad-hoc sign, package, and verify without using signing or
              notarization credentials. Useful for local release validation.

Environment:
  BUILD_NUMBER                       Optional CFBundleVersion (defaults to version)
  DEVELOPER_ID_APPLICATION           Optional Developer ID Application identity
  DEVELOPER_ID_CERT_P12              Base64-encoded .p12 or a path to a .p12
  DEVELOPER_ID_CERT_PASSWORD         Password for the .p12
  APPLE_ID                           Notarization Apple ID
  APPLE_TEAM_ID                      Notarization Apple team ID
  APPLE_APP_SPECIFIC_PASSWORD        Notarization app-specific password
USAGE
}

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

VERSION=""
DRY_RUN=0

for argument in "$@"; do
  case "$argument" in
    --dry-run)
      DRY_RUN=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      if [ -n "$VERSION" ]; then
        fail "unexpected argument: $argument"
      fi
      VERSION="$argument"
      ;;
  esac
done

[ -n "$VERSION" ] || {
  usage
  exit 1
}

VERSION="${VERSION#v}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
  || fail "version must look like 1.0.0 (optionally prefixed with v)"

BUILD_NUMBER="${BUILD_NUMBER:-$VERSION}"
[[ "$BUILD_NUMBER" =~ ^[0-9]+([.][0-9]+)*$ ]] \
  || fail "BUILD_NUMBER must be one or more period-separated integers"

command -v xcodegen >/dev/null 2>&1 || fail "xcodegen is required"
command -v xcodebuild >/dev/null 2>&1 || fail "xcodebuild is required"
command -v codesign >/dev/null 2>&1 || fail "codesign is required"
command -v ditto >/dev/null 2>&1 || fail "ditto is required"

BUILD_ROOT="$ROOT/build/release"
DERIVED_DATA="$BUILD_ROOT/DerivedData"
DIST_DIR="$ROOT/dist"
APP_PATH="$DERIVED_DATA/Build/Products/Release/SightHook.app"
MAIN_BINARY="$APP_PATH/Contents/MacOS/SightHook"
FRAMEWORK_PATH="$APP_PATH/Contents/Frameworks/SightHookCore.framework"
FRAMEWORK_BINARY="$FRAMEWORK_PATH/Versions/A/SightHookCore"
ENTITLEMENTS="$ROOT/Resources/SightHook.entitlements"
ZIP_NAME="SightHook-${VERSION}-universal.zip"
BUILD_LOG="$BUILD_ROOT/build.log"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/sighthook-release.XXXXXX")"
KEYCHAIN_PATH=""
KEYCHAIN_CREATED=0
ORIGINAL_KEYCHAINS=()
SIGN_IDENTITY=""
SIGNING_KIND="ad-hoc"

cleanup() {
  if [ "$KEYCHAIN_CREATED" = "1" ] && [ -n "$KEYCHAIN_PATH" ]; then
    if [ "${#ORIGINAL_KEYCHAINS[@]}" -gt 0 ]; then
      security list-keychains -d user -s "${ORIGINAL_KEYCHAINS[@]}" >/dev/null 2>&1 || true
    fi
    security delete-keychain "$KEYCHAIN_PATH" >/dev/null 2>&1 || true
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

verify_universal() {
  local label="$1"
  local binary="$2"

  [ -f "$binary" ] || fail "missing $label binary at $binary"

  local info
  info="$(lipo -info "$binary")"
  printf '%s: %s\n' "$label" "$info"

  [[ "$info" =~ (^|[[:space:]])arm64([[:space:]]|$) ]] \
    || fail "$label does not contain an arm64 slice"
  [[ "$info" =~ (^|[[:space:]])x86_64([[:space:]]|$) ]] \
    || fail "$label does not contain an x86_64 slice"
}

resolve_framework_binary() {
  if [ ! -f "$FRAMEWORK_BINARY" ]; then
    FRAMEWORK_BINARY="$FRAMEWORK_PATH/SightHookCore"
  fi
  [ -f "$FRAMEWORK_BINARY" ] \
    || fail "SightHookCore.framework binary was not found in the app bundle"
}

read_keychain_search_list() {
  ORIGINAL_KEYCHAINS=()

  while IFS= read -r keychain_line; do
    keychain_line="${keychain_line#"${keychain_line%%[![:space:]]*}"}"
    keychain_line="${keychain_line%"${keychain_line##*[![:space:]]}"}"
    keychain_line="${keychain_line%\"}"
    keychain_line="${keychain_line#\"}"
    if [ -n "$keychain_line" ]; then
      ORIGINAL_KEYCHAINS+=("$keychain_line")
    fi
  done < <(security list-keychains -d user)
}

prepare_signing_identity() {
  if [ -n "${DEVELOPER_ID_APPLICATION:-}" ]; then
    SIGN_IDENTITY="$DEVELOPER_ID_APPLICATION"
    SIGNING_KIND="Developer ID"
    return
  fi

  [ -n "${DEVELOPER_ID_CERT_P12:-}" ] || return
  [ -n "${DEVELOPER_ID_CERT_PASSWORD:-}" ] \
    || fail "DEVELOPER_ID_CERT_PASSWORD is required with DEVELOPER_ID_CERT_P12"

  read_keychain_search_list

  local p12_file="$TMP_DIR/developer-id.p12"
  if [ -f "$DEVELOPER_ID_CERT_P12" ]; then
    cp "$DEVELOPER_ID_CERT_P12" "$p12_file"
  else
    if ! printf '%s' "$DEVELOPER_ID_CERT_P12" | base64 -D > "$p12_file" 2>/dev/null; then
      fail "DEVELOPER_ID_CERT_P12 is neither a file path nor valid base64"
    fi
  fi
  [ -s "$p12_file" ] || fail "developer certificate is empty"

  KEYCHAIN_PATH="$TMP_DIR/sighthook-signing.keychain-db"
  local keychain_password
  keychain_password="$(openssl rand -hex 20)"

  security create-keychain -p "$keychain_password" "$KEYCHAIN_PATH" >/dev/null
  KEYCHAIN_CREATED=1
  security set-keychain-settings -lut 21600 "$KEYCHAIN_PATH"
  security unlock-keychain -p "$keychain_password" "$KEYCHAIN_PATH"

  local import_error=""
  if ! import_error="$(security import "$p12_file" \
    -k "$KEYCHAIN_PATH" \
    -P "$DEVELOPER_ID_CERT_PASSWORD" \
    -T /usr/bin/codesign \
    -T /usr/bin/security 2>&1 >/dev/null)"; then
    import_error="${import_error//"$DEVELOPER_ID_CERT_PASSWORD"/[redacted]}"
    if [ -n "$import_error" ]; then
      printf '%s\n' "$import_error" >&2
    fi
    fail "could not import the Developer ID certificate"
  fi

  security set-key-partition-list \
    -S apple-tool:,apple: \
    -s \
    -k "$keychain_password" \
    "$KEYCHAIN_PATH" >/dev/null 2>&1

  if [ "${#ORIGINAL_KEYCHAINS[@]}" -gt 0 ]; then
    security list-keychains \
      -d user \
      -s "$KEYCHAIN_PATH" "${ORIGINAL_KEYCHAINS[@]}" >/dev/null
  else
    security list-keychains -d user -s "$KEYCHAIN_PATH" >/dev/null
  fi

  local discovered_identity
  discovered_identity="$(
    security find-identity -v -p codesigning "$KEYCHAIN_PATH" \
      | awk -F '"' '/Developer ID Application/ { print $2; exit }'
  )"

  [ -n "$discovered_identity" ] \
    || fail "the imported certificate does not contain a Developer ID Application identity"

  SIGN_IDENTITY="$discovered_identity"
  SIGNING_KIND="Developer ID"
}

sign_nested_code() {
  if [ ! -d "$APP_PATH/Contents/Frameworks" ]; then
    return
  fi

  local -a codesign_args
  if [ "$SIGNING_KIND" = "Developer ID" ]; then
    codesign_args=(--force --timestamp --options runtime --sign "$SIGN_IDENTITY")
  else
    codesign_args=(--force --sign -)
  fi

  local file file_info
  while IFS= read -r -d '' file; do
    case "$file" in
      *".framework/"*)
        continue
        ;;
    esac
    file_info="$(/usr/bin/file "$file")"
    [[ "$file_info" == *"Mach-O"* ]] || continue
    codesign "${codesign_args[@]}" "$file" >/dev/null
  done < <(find "$APP_PATH/Contents/Frameworks" -type f -print0)

  local bundle
  while IFS= read -r -d '' bundle; do
    codesign "${codesign_args[@]}" "$bundle" >/dev/null
  done < <(
    find "$APP_PATH/Contents" -depth \
      \( -name '*.framework' -o -name '*.xpc' -o -name '*.appex' \) \
      -type d -print0
  )
}

sign_app() {
  printf 'Signing with %s\n' "$SIGNING_KIND"

  sign_nested_code

  if [ "$SIGNING_KIND" = "Developer ID" ]; then
    codesign \
      --force \
      --timestamp \
      --options runtime \
      --entitlements "$ENTITLEMENTS" \
      --sign "$SIGN_IDENTITY" \
      "$APP_PATH"
  else
    codesign \
      --force \
      --entitlements "$ENTITLEMENTS" \
      --sign - \
      "$APP_PATH"
  fi

  codesign --verify --deep --strict --verbose=2 "$APP_PATH"
}

notarize_if_configured() {
  local configured=0
  if [ -n "${APPLE_ID:-}" ]; then
    configured=$((configured + 1))
  fi
  if [ -n "${APPLE_TEAM_ID:-}" ]; then
    configured=$((configured + 1))
  fi
  if [ -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]; then
    configured=$((configured + 1))
  fi

  if [ "$DRY_RUN" = "1" ]; then
    printf 'Dry run: skipping notarization.\n'
    return
  fi

  if [ "$configured" -eq 0 ]; then
    printf 'No notarization credentials supplied; skipping notarization.\n'
    return
  fi

  if [ "$configured" -ne 3 ]; then
    fail "APPLE_ID, APPLE_TEAM_ID, and APPLE_APP_SPECIFIC_PASSWORD must all be set together"
  fi

  if [ "$SIGNING_KIND" != "Developer ID" ]; then
    fail "notarization requires Developer ID signing credentials"
  fi

  local notarization_zip="$TMP_DIR/SightHook-notarization.zip"
  printf 'Submitting for notarization...\n'
  ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$notarization_zip"

  xcrun notarytool submit "$notarization_zip" \
    --apple-id "$APPLE_ID" \
    --team-id "$APPLE_TEAM_ID" \
    --password "$APPLE_APP_SPECIFIC_PASSWORD" \
    --wait

  xcrun stapler staple "$APP_PATH"
  xcrun stapler validate "$APP_PATH"
  spctl --assess --type execute --verbose=2 "$APP_PATH"
  rm -f "$notarization_zip"
}

printf 'SightHook release %s (build %s) — %s\n' \
  "$VERSION" \
  "$BUILD_NUMBER" \
  "$([ "$DRY_RUN" = "1" ] && echo "dry run" || echo "release")"

rm -rf "$BUILD_ROOT" "$DIST_DIR"
mkdir -p "$BUILD_ROOT" "$DIST_DIR"

printf 'Generating Xcode project...\n'
xcodegen generate >/dev/null

printf 'Building universal Release app...\n'
xcodebuild \
  -project "$ROOT/SightHook.xcodeproj" \
  -scheme SightHook \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$DERIVED_DATA" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build 2>&1 | tee "$BUILD_LOG"

[ -d "$APP_PATH" ] || fail "release app was not produced at $APP_PATH"

BUILT_VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP_PATH/Contents/Info.plist")"
BUILT_BUILD="$(plutil -extract CFBundleVersion raw "$APP_PATH/Contents/Info.plist")"
[ "$BUILT_VERSION" = "$VERSION" ] \
  || fail "Info.plist CFBundleShortVersionString is $BUILT_VERSION, expected $VERSION"
[ "$BUILT_BUILD" = "$BUILD_NUMBER" ] \
  || fail "Info.plist CFBundleVersion is $BUILT_BUILD, expected $BUILD_NUMBER"

resolve_framework_binary
printf 'Verifying architecture slices...\n'
verify_universal "SightHook" "$MAIN_BINARY"
verify_universal "SightHookCore.framework" "$FRAMEWORK_BINARY"

if [ "$DRY_RUN" = "0" ] && \
   { [ -n "${DEVELOPER_ID_APPLICATION:-}" ] || [ -n "${DEVELOPER_ID_CERT_P12:-}" ]; }; then
  prepare_signing_identity
else
  SIGNING_KIND="ad-hoc"
  SIGN_IDENTITY=""
fi

sign_app
notarize_if_configured

printf 'Packaging %s...\n' "$ZIP_NAME"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$DIST_DIR/$ZIP_NAME"
(
  cd "$DIST_DIR"
  shasum -a 256 "$ZIP_NAME" > checksums.txt
)

SHA256="$(awk '{print $1}' "$DIST_DIR/checksums.txt")"

printf '\nRelease artifacts\n'
printf '  App:        %s\n' "$APP_PATH"
printf '  Zip:        %s\n' "$DIST_DIR/$ZIP_NAME"
printf '  Checksums:  %s\n' "$DIST_DIR/checksums.txt"
printf '  SHA256:     %s\n' "$SHA256"
printf '  Signing:    %s\n' "$SIGNING_KIND"
printf '  Universal:  arm64 + x86_64 verified\n'

if [ "$SIGNING_KIND" = "ad-hoc" ]; then
  printf '  Note:       ad-hoc signed; use xattr -cr after download if Gatekeeper blocks it.\n'
fi
