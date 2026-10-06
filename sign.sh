#!/bin/bash
# Build, sign, notarize, and package Tab Finder for Chrome, like camdic/sign.sh.
# Run ./sign.sh from any working directory. The existing "notary" Keychain
# profile is reused; the first run prompts securely if credentials are missing.
# Optional overrides: APPLE_ID, TEAM_ID, IDENTITY, NOTARY_PROFILE, ZIP.

set -euo pipefail

APP_NAME="Tab Finder for Chrome"
TEAM_ID="${TEAM_ID:-9QNMAN8CT6}"
IDENTITY="${IDENTITY:-Developer ID Application: Oleh Kopyl ($TEAM_ID)}"
NOTARY_PROFILE="${NOTARY_PROFILE:-notary}"

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
APP="$BUILD_DIR/$APP_NAME.app"
HOST="$APP/Contents/MacOS/TabFinderChromeHost"
ZIP="${ZIP:-$HOME/Downloads/$APP_NAME.zip}"

# Resolve a relative ZIP override before the build script changes directories.
if [[ "$ZIP" != /* ]]; then ZIP="$PWD/$ZIP"; fi

if ! security find-identity -v -p codesigning | grep -Fq "\"$IDENTITY\""; then
    printf 'ERROR: signing identity not found: %s\n' "$IDENTITY" >&2
    exit 1
fi

echo "==> Checking notarization access"
NOTARY_CHECK_LOG=$(mktemp "${TMPDIR:-/tmp}/tab-finder-notary-check.XXXXXX")
trap 'rm -f "$NOTARY_CHECK_LOG"' EXIT
if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" \
    --output-format json >/dev/null 2>"$NOTARY_CHECK_LOG"; then
    # Network, account-agreement, and Keychain-access failures do not mean
    # credentials are missing. Preserve those diagnostics and fail early.
    if ! grep -Eq 'No Keychain password item found for( profile)?:' "$NOTARY_CHECK_LOG"; then
        cat "$NOTARY_CHECK_LOG" >&2
        echo 'ERROR: could not validate notarization access; saved credentials were not changed.' >&2
        if grep -Eqi 'agreement.*(missing|expired)|agreement.*not been signed' "$NOTARY_CHECK_LOG"; then
            echo 'Review pending agreements at https://developer.apple.com/account/ with your Account Holder, then rerun ./sign.sh.' >&2
        fi
        exit 1
    fi

    printf "==> Configuring missing Keychain profile '%s'\n" "$NOTARY_PROFILE"
    # Open the controlling terminal afresh. An inherited stdin can have
    # O_NONBLOCK set by an earlier tool, causing Bash read to fail with EAGAIN.
    if ! { : </dev/tty; } 2>/dev/null; then
        printf 'ERROR: credential setup needs a terminal. In Terminal, run:\n  xcrun notarytool store-credentials %q --team-id %q\n' \
            "$NOTARY_PROFILE" "$TEAM_ID" >&2
        exit 1
    fi
    CREDENTIAL_FLAGS=(--team-id "$TEAM_ID")
    if [[ -n "${APPLE_ID:-}" ]]; then CREDENTIAL_FLAGS+=(--apple-id "$APPLE_ID"); fi
    echo '    Follow notarytool’s prompts; the app-specific password is hidden.'
    xcrun notarytool store-credentials "$NOTARY_PROFILE" "${CREDENTIAL_FLAGS[@]}" </dev/tty
fi

echo "==> Building universal Release build (Apple Silicon + Intel)"
bash "$PROJECT_DIR/scripts/build.sh" --universal
for executable in "$APP/Contents/MacOS/TabFinderChrome" "$HOST"; do
    lipo "$executable" -verify_arch arm64 x86_64
done

echo "==> Signing the native messaging helper, then the app"
# Both executables require hardened runtime and a secure timestamp. Sign
# nested code first; --deep is for verification, not recursive signing.
codesign --force --sign "$IDENTITY" --timestamp --options runtime "$HOST"
codesign --force --sign "$IDENTITY" --timestamp --options runtime "$APP"

mkdir -p "$BUILD_DIR/notarization"
RUN_DIR=$(mktemp -d "$BUILD_DIR/notarization/run.XXXXXX")

echo "==> Verifying signatures and release entitlements"
for signed_item in "$HOST" "$APP"; do
    codesign --verify --deep --strict --verbose=2 "$signed_item"
    codesign -d --entitlements - --xml "$signed_item" > "$RUN_DIR/entitlements.plist" 2>/dev/null
    if grep -q 'get-task-allow' "$RUN_DIR/entitlements.plist"; then
        printf 'ERROR: %s carries get-task-allow; notarization would reject it.\n' "$signed_item" >&2
        exit 1
    fi
done
codesign -dv --verbose=2 "$APP" 2>&1 | grep -E '^(Authority|TeamIdentifier|Timestamp)'

echo "==> Packaging and submitting to Apple (this takes a few minutes)"
UPLOAD_ZIP="$RUN_DIR/upload.zip"
ditto -c -k --keepParent --sequesterRsrc "$APP" "$UPLOAD_ZIP"
SUBMIT_STATUS=0
xcrun notarytool submit "$UPLOAD_ZIP" --keychain-profile "$NOTARY_PROFILE" \
    --wait --output-format json > "$RUN_DIR/submission.json" || SUBMIT_STATUS=$?
cat "$RUN_DIR/submission.json"

# A successful process exit alone does not mean Apple accepted the app.
STATUS=$(plutil -extract status raw -o - "$RUN_DIR/submission.json" 2>/dev/null) || STATUS=""
SUBMISSION_ID=$(plutil -extract id raw -o - "$RUN_DIR/submission.json" 2>/dev/null) || SUBMISSION_ID=""
if [[ "$SUBMIT_STATUS" -ne 0 || "$STATUS" != "Accepted" ]]; then
    printf '\nERROR: notarization did not succeed (status: %s, exit: %s).\n' "${STATUS:-unknown}" "$SUBMIT_STATUS" >&2
    if [[ -n "$SUBMISSION_ID" ]]; then
        xcrun notarytool log "$SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE" \
            "$RUN_DIR/notary-log.json" || true
        if [[ -f "$RUN_DIR/notary-log.json" ]]; then cat "$RUN_DIR/notary-log.json" >&2; fi
    fi
    printf 'Submission details: %s\n' "$RUN_DIR" >&2
    exit 1
fi

echo "==> Stapling and validating the ticket"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

echo "==> Gatekeeper assessment"
spctl --assess --type execute --verbose=2 "$APP"

echo "==> Packaging the stapled app"
ditto -c -k --keepParent --sequesterRsrc "$APP" "$RUN_DIR/stapled.zip"
mkdir -p "$(dirname "$ZIP")"
# Keep any previous distributable untouched until every release check passes.
mv -f "$RUN_DIR/stapled.zip" "$ZIP"
printf '\nDone: %s\nNotarization details: %s\n' "$ZIP" "$RUN_DIR"
