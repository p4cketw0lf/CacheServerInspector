#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="CacheServerInspector"
HELPER_NAME="CacheInspectorHelper"
APP_BUNDLE_ID="com.cacheserverinspector.app"
HELPER_PLIST_NAME="com.cacheserverinspector.helper.plist"

BUILD_ROOT="/tmp/${APP_NAME}-dist-build"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
DMG_PATH="${DIST_DIR}/${APP_NAME}.dmg"
DMG_STAGE="/tmp/${APP_NAME}-dmg-stage"
ICON_PNG="${ROOT_DIR}/Resources/AppIcon-1024.png"
ICONSET_DIR="/tmp/${APP_NAME}.iconset"
ICNS_PATH="${ROOT_DIR}/Resources/AppIcon.icns"

NATIVE_ONLY=false
if [[ "${1:-}" == "--native" ]]; then
    NATIVE_ONLY=true
fi

cd "${ROOT_DIR}"

if [[ "${NATIVE_ONLY}" == "true" ]]; then
    echo "1) Building ${APP_NAME} & ${HELPER_NAME} (native release)..."
    swift build -c release --build-path "${BUILD_ROOT}/native"
    APP_BIN="${BUILD_ROOT}/native/release/${APP_NAME}"
    HELPER_BIN="${BUILD_ROOT}/native/release/${HELPER_NAME}"
else
    echo "1) Building Universal Binary (arm64 + x86_64) for ${APP_NAME} & ${HELPER_NAME}..."
    swift build -c release --arch arm64 --build-path "${BUILD_ROOT}/arm64"
    swift build -c release --arch x86_64 --build-path "${BUILD_ROOT}/x86_64"
    ARM64_BIN_DIR="$(swift build -c release --arch arm64 --build-path "${BUILD_ROOT}/arm64" --show-bin-path)"
    X64_BIN_DIR="$(swift build -c release --arch x86_64 --build-path "${BUILD_ROOT}/x86_64" --show-bin-path)"
    mkdir -p "${BUILD_ROOT}/universal"
    lipo -create \
        "${ARM64_BIN_DIR}/${APP_NAME}" \
        "${X64_BIN_DIR}/${APP_NAME}" \
        -output "${BUILD_ROOT}/universal/${APP_NAME}"
    lipo -create \
        "${ARM64_BIN_DIR}/${HELPER_NAME}" \
        "${X64_BIN_DIR}/${HELPER_NAME}" \
        -output "${BUILD_ROOT}/universal/${HELPER_NAME}"
    APP_BIN="${BUILD_ROOT}/universal/${APP_NAME}"
    HELPER_BIN="${BUILD_ROOT}/universal/${HELPER_NAME}"
fi

if [[ -f "${ICON_PNG}" ]]; then
    echo "2) Generating AppIcon.icns..."
    rm -rf "${ICONSET_DIR}"
    mkdir -p "${ICONSET_DIR}"
    sips -z 16 16     "${ICON_PNG}" --out "${ICONSET_DIR}/icon_16x16.png"      >/dev/null
    sips -z 32 32     "${ICON_PNG}" --out "${ICONSET_DIR}/icon_16x16@2x.png"   >/dev/null
    sips -z 32 32     "${ICON_PNG}" --out "${ICONSET_DIR}/icon_32x32.png"      >/dev/null
    sips -z 64 64     "${ICON_PNG}" --out "${ICONSET_DIR}/icon_32x32@2x.png"   >/dev/null
    sips -z 128 128   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_128x128.png"    >/dev/null
    sips -z 256 256   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_128x128@2x.png" >/dev/null
    sips -z 256 256   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_256x256.png"    >/dev/null
    sips -z 512 512   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_256x256@2x.png" >/dev/null
    sips -z 512 512   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_512x512.png"    >/dev/null
    sips -z 1024 1024 "${ICON_PNG}" --out "${ICONSET_DIR}/icon_512x512@2x.png" >/dev/null
    iconutil -c icns "${ICONSET_DIR}" -o "${ICNS_PATH}"
    rm -rf "${ICONSET_DIR}"
fi

echo "3) Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p \
    "${APP_BUNDLE}/Contents/MacOS" \
    "${APP_BUNDLE}/Contents/Resources" \
    "${APP_BUNDLE}/Contents/Library/LaunchDaemons"

cp "${APP_BIN}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${HELPER_BIN}" "${APP_BUNDLE}/Contents/MacOS/${HELPER_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
cp "${ROOT_DIR}/Resources/${HELPER_PLIST_NAME}" "${APP_BUNDLE}/Contents/Library/LaunchDaemons/${HELPER_PLIST_NAME}"
if [[ -f "${ICNS_PATH}" ]]; then
    cp "${ICNS_PATH}" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
fi

# Auto-detect Developer ID Application certificate from Keychain unless SIGNING_IDENTITY is set
SIGNING_IDENTITY="${SIGNING_IDENTITY:-}"
if [[ -z "${SIGNING_IDENTITY}" ]]; then
    SIGNING_IDENTITY="$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application:/ { print $2; exit }')"
fi

if [[ -n "${SIGNING_IDENTITY}" ]]; then
    echo "4) Code signing with Developer ID + Hardened Runtime..."
    codesign --force --options runtime --timestamp \
        --identifier "com.cacheserverinspector.helper" \
        --sign "${SIGNING_IDENTITY}" \
        "${APP_BUNDLE}/Contents/MacOS/${HELPER_NAME}"
    codesign --force --options runtime --timestamp \
        --identifier "${APP_BUNDLE_ID}" \
        --sign "${SIGNING_IDENTITY}" \
        "${APP_BUNDLE}"
    codesign --verify --deep --strict --verbose=2 "${APP_BUNDLE}"
else
    echo "4) No Developer ID certificate found; ad-hoc signing..."
    codesign --force --deep --sign - "${APP_BUNDLE}"
fi

echo "5) Creating DMG at ${DMG_PATH}..."
rm -rf "${DMG_STAGE}" "${DMG_PATH}"
mkdir -p "${DMG_STAGE}"
cp -R "${APP_BUNDLE}" "${DMG_STAGE}/"
ln -s /Applications "${DMG_STAGE}/Applications"
hdiutil create -volname "Content Caching Inspector" \
    -srcfolder "${DMG_STAGE}" \
    -ov -format UDZO \
    "${DMG_PATH}" >/dev/null
rm -rf "${DMG_STAGE}"

if [[ -n "${SIGNING_IDENTITY}" ]]; then
    codesign --force --timestamp --sign "${SIGNING_IDENTITY}" "${DMG_PATH}"
fi

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    echo "6) Submitting ${DMG_PATH} for Apple Notarization (profile: ${NOTARY_PROFILE})..."
    xcrun notarytool submit "${DMG_PATH}" --keychain-profile "${NOTARY_PROFILE}" --wait
    echo "   Stapling notarization ticket..."
    xcrun stapler staple "${DMG_PATH}"
    xcrun stapler staple "${APP_BUNDLE}" || true
else
    echo "6) Skipping notarization (set NOTARY_PROFILE=<keychain-profile> to notarize & staple)."
fi

echo ""
echo "Done!"
echo "  App: ${APP_BUNDLE}"
echo "  DMG: ${DMG_PATH}"
