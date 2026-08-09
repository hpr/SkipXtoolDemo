# Prototype Results: Linux-Only Skip + xtool Pipeline

**Verdict: the pipeline holds.** One SwiftUI codebase builds to an installable
Android APK and an iOS IPA entirely on Linux.

## Artifacts

| Artifact | Path | Size | Status |
|---|---|---|---|
| APK (debug-signed, installable) | `skip-hello/.build/Android/app/outputs/apk/debug/app-debug.apk` | ~495 MB (all ABIs) | **verified running on a physical arm64 phone** (installed via `pm install`, Swift runtime logs confirmed in logcat) |
| IPA (unsigned) | `skip-hello/xtool/Hello.ipa` | 0.7 MB | valid structure; arm64 Mach-O executable |

## One-command build

`./build.sh` builds both artifacts (idempotent, incremental; `--clean`,
`--skip-apk`, `--skip-ipa` flags). It automates every workaround below,
including regenerating poisoned skipstone outputs and patching the generated
Gradle files.

## What was built

- `skip-hello/` — `skip init --native-app` (Skip Fuse) project; single SwiftUI
  codebase in `Sources/Hello/` (TabView, list, settings, platform heart view).
  The same package feeds both build paths — **no wrapper package**: the iOS
  entry point is `Sources/Hello/AppMain.swift` (guarded by
  `#if canImport(UIKit) || canImport(AppKit)` so it is inert on Android) and
  `Darwin/Sources/Main.swift` is a symlink to it for Skip's Xcode flow.
  `skip-hello/xtool.yml` carries the bundle id.

## Build commands (both on Linux)

```
./build.sh        # everything below, idempotently

# Android APK
cd skip-hello/Android && gradle assembleDebug

# iOS IPA
cd skip-hello && SKIP_ZERO=1 xtool dev build --ipa
```

## Deviations from documented workflows (the integration seams)

1. **`Android/settings.gradle.kts`: `--prebuild` → `--no-prebuild`.** The
   generated prebuild runs `xcrun swift build --triple arm64-apple-ios` (macOS
   only). The skipstone transpiler outputs must instead be produced manually.
2. **skipstone codegen requires a Darwin-oriented `swift build` on Linux.**
   Plain `swift build` (Linux destination) fails compiling SkipUI
   (`no such module 'CoreGraphics'`) — but the skipstone plugin itself runs
   fine on Linux via the static MUSL artifactbundle. The working sequence:
   - `rm -rf .build/plugins/outputs` (see #3)
   - `swift build --swift-sdk arm64-apple-ios` (xtool's Darwin SDK) — this run
     generates the Kotlin bridge files (`src/main/kotlin/**`) that the Android
     Gradle build needs. The Android-SDK build (`skip android build`) generates
     only the Swift `_Bridge.swift` side, not the Kotlin side.
   - then `gradle assembleDebug` (which internally re-runs
     `skip android build` per ABI via the vendored `src/main/swift` package).
3. **Interrupted builds poison `.build/plugins/outputs`.** skipstone marks
   partial outputs fresh via `.sourcehash` files; after any failed/interrupted
   build, delete `.build/plugins/outputs` before retrying (an OOM-killed first
   build left an empty vendored `skip-bridge` package that broke the Gradle
   build with a misleading missing-Package.swift error).
4. **`skip icon` is macOS-only.** Generated the Android launcher mipmaps
   (background/foreground/monochrome PNGs) with a small Python/Pillow script
   instead. iOS side uses xtool's default icon.
5. **iOS entry point must live inside the SwiftPM package.** Skip's template
   keeps it in `Darwin/Sources/Main.swift` (Xcode-only); xtool requires the
   `@main` App in the package it builds. Solved without a wrapper package:
   the entry point is `Sources/Hello/AppMain.swift`, wrapped in
   `#if canImport(UIKit) || canImport(AppKit)` so it compiles to nothing on
   Android, and `Darwin/Sources/Main.swift` is a symlink to it so Skip's
   Xcode flow still works. Two gotchas: the file must not be named
   `Main.swift` inside the package (SwiftPM would classify the target as an
   executable, which xtool rejects), and xtool rejects `type: .dynamic`
   library products ("No library products were found") — the product is a
   plain automatic library, which both toolchains accept.
6. **SKIP_ZERO is required on the iOS side.** Without it, xtool's packaging
   step fails copying `libSwiftJNI.dylib` twice (Skip's Android-only JNI lib
   gets linked into the iOS graph). Added the standard SKIP_ZERO strip block
   to `skip-hello/Package.swift` and guarded `import SkipFuse` with
   `#if canImport(SkipFuse)` / `#else import OSLog` in the two shared sources.
   Android build is unaffected (`canImport(SkipFuse)` is true there).
7. **xtool input shape:** the package must have exactly one (non-dynamic)
   library product + `xtool.yml` with the shared bundle id
   (`org.skipxdemo.hello`). Resources (Localizable.xcstrings, Module.xcassets)
   pass through as a resource bundle; no asset catalog compilation needed for
   this prototype.
8. **Generated Gradle defaults to the host ABI.** skipstone emits
   `--arch automatic` for the Swift Android build, which resolves to the
   *host* arch (x86_64) when no adb device is attached. The resulting APK
   installs on arm64 phones but crashes at launch with
   `UnsatisfiedLinkError` (no `lib/arm64-v8a/lib*.so` packaged). Fix: patch
   the generated `Hello/build.gradle.kts` to `--arch all` (done by
   `build.sh`).

## Signing

- **A paid ($99/yr) Apple Developer account is NOT required.** A free Apple ID
  works via `xtool auth` password mode (private APIs): xtool creates a
  development certificate, registers the bundle ID and device UDID, and
  generates a provisioning profile automatically during `xtool dev` /
  `xtool install`. Confirmed: free-tier login shows the
  "Xcode Free Provisioning Program" team via `xtool ds teams list`.
- Free-tier limits: profiles expire after **7 days**, max **3 app IDs**
  (10/week), device must be registered (automatic).
- Device install requires the iPhone plugged in over USB (any data cable);
  `usbmuxd` is udev/socket-activated and starts on plug-in.

## Notes

- Memory: full Gradle builds OOM'd a 14 GB machine with other apps running;
  successful runs used `--no-daemon --max-workers=1 -Dorg.gradle.jvmargs=-Xmx3g
  -Dkotlin.compiler.execution.strategy=in-process`.
- Debug APK is 223 MB (Skip Fuse bundles the Swift runtime and .so libs for all
  ABIs). Release builds with ABI splits/minify will shrink this substantially.
- Skip is AGPL (commercial license available) — flagged per handoff.
