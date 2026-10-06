#!/bin/bash
set -euo pipefail
cd -P "$(dirname "$0")/.."

UNIVERSAL=false
case "${1:-}" in
    "") ;;
    --universal) UNIVERSAL=true ;;
    *) printf 'Usage: %s [--universal]\n' "$0" >&2; exit 2 ;;
esac
if (( $# > 1 )); then
    printf 'Usage: %s [--universal]\n' "$0" >&2
    exit 2
fi

SWIFT_FLAGS=(--disable-sandbox --cache-path .build/cache --config-path .build/config --security-path .build/security)
mkdir -p .build/cache .build/config .build/security build

# Swift/Clang PCHs and generated resource accessors contain absolute paths.
# A moved/copied project (or an older cache without this stamp) needs a clean
# build once; subsequent builds in the same location can reuse their artifacts.
CACHE_STAMP=".build/.tab-finder-project-path"
if [[ ! -f "$CACHE_STAMP" ]] || [[ "$(cat "$CACHE_STAMP")" != "$PWD" ]]; then
    echo "==> Resetting Swift build artifacts for this project location"
    swift package "${SWIFT_FLAGS[@]}" clean
    mkdir -p .build/cache .build/config .build/security
    printf '%s\n' "$PWD" > "$CACHE_STAMP"
fi

BUILD_FLAGS=(-c release "${SWIFT_FLAGS[@]}")
if "$UNIVERSAL"; then
    swift build "${BUILD_FLAGS[@]}" --triple arm64-apple-macosx12.0
    ARM_BIN_DIR=$(swift build "${BUILD_FLAGS[@]}" --triple arm64-apple-macosx12.0 --show-bin-path)
    swift build "${BUILD_FLAGS[@]}" --triple x86_64-apple-macosx12.0
    INTEL_BIN_DIR=$(swift build "${BUILD_FLAGS[@]}" --triple x86_64-apple-macosx12.0 --show-bin-path)
    BIN_DIR="$ARM_BIN_DIR"
else
    swift build "${BUILD_FLAGS[@]}"
    BIN_DIR=$(swift build "${BUILD_FLAGS[@]}" --show-bin-path)
fi

APP="$PWD/build/Tab Finder for Chrome.app"
# Start with a fresh bundle so old extensions, resources, signatures, or a
# previous notarization ticket cannot leak into the next release.
PACKAGE_DIR=$(mktemp -d "$PWD/build/.package.XXXXXX")
cleanup_package() {
    if [[ ! -e "$APP" && -d "$PACKAGE_DIR/previous.app" ]]; then
        mv "$PACKAGE_DIR/previous.app" "$APP"
    fi
    rm -rf "$PACKAGE_DIR"
}
trap cleanup_package EXIT
STAGED_APP="$PACKAGE_DIR/Tab Finder for Chrome.app"
mkdir -p "$STAGED_APP/Contents/MacOS" "$STAGED_APP/Contents/Resources"
if "$UNIVERSAL"; then
    for executable in TabFinderChrome TabFinderChromeHost; do
        lipo -create "$ARM_BIN_DIR/$executable" "$INTEL_BIN_DIR/$executable" \
            -output "$STAGED_APP/Contents/MacOS/$executable"
        lipo "$STAGED_APP/Contents/MacOS/$executable" -verify_arch arm64 x86_64
    done
else
    cp "$BIN_DIR/TabFinderChrome" "$BIN_DIR/TabFinderChromeHost" "$STAGED_APP/Contents/MacOS/"
fi
cp Resources/Info.plist "$STAGED_APP/Contents/Info.plist"
cp Resources/ExtensionID.txt "$STAGED_APP/Contents/Resources/"
ditto extension "$STAGED_APP/Contents/Resources/extension"
for bundle in "$BIN_DIR"/*.bundle; do
    [ ! -d "$bundle" ] || ditto "$bundle" "$STAGED_APP/Contents/Resources/$(basename "$bundle")"
done
xcrun actool Resources/Assets.xcassets --compile "$STAGED_APP/Contents/Resources" --platform macosx --minimum-deployment-target 12.0 --app-icon AppIcon --output-partial-info-plist build/assets-info.plist --output-format human-readable-text
codesign --force --sign - "$STAGED_APP/Contents/MacOS/TabFinderChromeHost"
codesign --force --sign - "$STAGED_APP"
codesign --verify --deep --strict "$STAGED_APP"
# Preserve the previous bundle until the replacement is complete.
if [[ -e "$APP" ]]; then mv "$APP" "$PACKAGE_DIR/previous.app"; fi
mv "$STAGED_APP" "$APP"
printf '\nBuilt: %s\n' "$APP"
