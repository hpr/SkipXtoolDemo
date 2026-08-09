#!/usr/bin/env bash
# Builds both the Android APK and the iOS IPA from the single SwiftUI
# codebase in skip-hello/Sources/Hello/. Idempotent: safe to re-run; each
# step is incremental and skipped/fixed-up as needed.
#
# Prerequisites (one-time): swift + Darwin SDK (xtool sdk install),
# Swift SDK for Android (skip android sdk install), Android SDK, gradle, java.
#
# Usage: ./build.sh [--clean] [--skip-apk] [--skip-ipa]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
PKG="$ROOT/skip-hello"

CLEAN=0; SKIP_APK=0; SKIP_IPA=0
for arg in "$@"; do
    case "$arg" in
        --clean) CLEAN=1 ;;
        --skip-apk) SKIP_APK=1 ;;
        --skip-ipa) SKIP_IPA=1 ;;
        *) echo "unknown arg: $arg" >&2; exit 2 ;;
    esac
done

if [ "$CLEAN" = 1 ]; then
    rm -rf "$PKG/.build" "$PKG/xtool"
fi

# --- Step 1: skipstone codegen -------------------------------------------
# The transpiler plugin only emits the Kotlin bridge sources during a
# Darwin-oriented build (the Android-SDK build emits only *_Bridge.swift).
# A plain Linux `swift build` fails on CoreGraphics, so use xtool's
# Darwin SDK. Detect poisoned/partial outputs (from interrupted builds)
# and regenerate from scratch.
GRADLE_GEN="$PKG/.build/plugins/outputs/skip-hello/Hello/destination/skipstone"
KOTLIN_GEN="$GRADLE_GEN/Hello/src/main/kotlin/hello/module/HelloApp.kt"
SWIFT_PKG_VENDORED="$GRADLE_GEN/Hello/src/main/swift/Packages/skip-fuse-ui/Packages/skip-bridge/Package.swift"
if [ ! -f "$KOTLIN_GEN" ] || [ ! -f "$SWIFT_PKG_VENDORED" ]; then
    echo "==> regenerating skipstone outputs (Darwin-oriented swift build)"
    rm -rf "$PKG/.build/plugins/outputs"
fi
(cd "$PKG" && swift build --swift-sdk arm64-apple-ios -j 2)

# --- Step 2: patch generated gradle for device ABIs ----------------------
# skipstone emits `--arch automatic`, which falls back to the host arch
# (x86_64) when no adb device is attached -> APK lacks arm64 .so libs and
# crashes on phones with UnsatisfiedLinkError. Patch to build all ABIs.
HELLO_GRADLE="$GRADLE_GEN/Hello/build.gradle.kts"
if grep -q -- "--arch automatic" "$HELLO_GRADLE"; then
    chmod u+w "$HELLO_GRADLE"
    sed -i 's/--arch automatic/--arch all/' "$HELLO_GRADLE"
    echo "==> patched generated Hello/build.gradle.kts: --arch automatic -> --arch all"
fi

# --- Step 3: Android APK --------------------------------------------------
APK="$PKG/.build/Android/app/outputs/apk/debug/app-debug.apk"
if [ "$SKIP_APK" = 0 ]; then
    echo "==> building Android APK"
    # settings.gradle.kts must use --no-prebuild (prebuild shells out to
    # xcrun, which does not exist on Linux); keep the fix idempotent.
    SETTINGS="$PKG/Android/settings.gradle.kts"
    if grep -q -- "skip plugin --prebuild" "$SETTINGS"; then
        sed -i 's/skip plugin --prebuild/skip plugin --no-prebuild/' "$SETTINGS"
        echo "==> patched Android/settings.gradle.kts: --prebuild -> --no-prebuild"
    fi
    (cd "$PKG/Android" && gradle assembleDebug --console=plain --no-daemon \
        --max-workers=1 -Dorg.gradle.jvmargs="-Xmx3g" \
        -Dkotlin.compiler.execution.strategy=in-process)
    echo "==> APK: $APK"
fi

# --- Step 4: iOS IPA -------------------------------------------------------
IPA="$PKG/xtool/Hello.ipa"
if [ "$SKIP_IPA" = 0 ]; then
    echo "==> building iOS IPA"
    # SKIP_ZERO=1 strips all Skip deps/plugin from the iOS build so the
    # package is a plain SwiftUI package (and avoids xtool's duplicate
    # libSwiftJNI.dylib packaging failure). xtool.yml lives in the package
    # root and the @main entry is Sources/Hello/AppMain.swift, so no
    # wrapper package is needed.
    (cd "$PKG" && SKIP_ZERO=1 xtool dev build --ipa)
    echo "==> IPA: $IPA"
fi

echo "==> done"
[ "$SKIP_APK" = 0 ] && ls -la "$APK"
[ "$SKIP_IPA" = 0 ] && ls -la "$IPA"
exit 0
