# Handoff: Linux-Only Cross-Platform SwiftUI App Pipeline (Prototype)

## Your first task

**Build a basic prototype before doing anything else.** Create the smallest possible single-codebase app (e.g., a "Hello World" counter screen written once in Swift/SwiftUI) and get it building for both Android (APK) and iOS (IPA) entirely on Linux, using the toolchain described below. Do not attempt app-store signing, distribution, or any production polish yet. The goal of the prototype is purely to validate that the pipeline holds end-to-end.

---

## Background and goal

The user is a developer on **Linux** who wants to ship a mobile app to both Android and iOS with these hard constraints:

1. **No cloud build services** (no EAS Build, no GitHub-hosted macOS runners, etc.). Everything must build locally on their own hardware.
2. **No Apple hardware** (no Mac, no macOS VM on non-Apple hardware — they want to stay license-clean).
3. **One UI codebase** — they explicitly do not want to write the UI twice (once in SwiftUI, once in Compose).

They originally asked about Expo (React Native) and were told iOS builds require macOS somewhere, so they pivoted to a Swift-based approach after discovering the tools below.

## The toolchain pieces (what exists today)

| Tool | Role in this pipeline | Status |
|---|---|---|
| **xtool** (https://github.com/xtool-org/xtool) | Builds a SwiftPM package (including SwiftUI apps) into a signed IPA on Linux; can sign and install to a physical iPhone via Apple Developer Services. Replaces `xcodebuild`. | Works, young project (1.x), open source |
| **Skip** (https://skip.tools) | Takes a Swift/SwiftUI SwiftPM package and produces a native Android app (Jetpack Compose). Two modes: Skip Lite (transpile to Kotlin) and Skip Fuse (compile Swift natively for Android). Fully open source (AGPL) since Jan 2026. | Works, but the officially supported dev workflow requires macOS + Xcode |
| **Swift SDK for Android** (official, swift.org) | Officially supported as of Swift 6.3 (March 2026). Lets SwiftPM packages compile for Android on a Linux host, with `swift-java` handling JNI bridging into Kotlin. Backs Skip Fuse / `skip android`. | Official, stable |
| **`skip` CLI + skipstone plugin** | Skip's command-line tool and transpiler. The CLI installs on Linux via Homebrew and officially supports: creating projects, building/testing **framework** projects, CI, and driving the Android side (`skip android build/test/sdk/emulator`). Skip's release process ships a **static Linux (MUSL) artifactbundle** of the skipstone SwiftPM build plugin (`skip-linux.zip`), so transpilation under plain `swift build` on Linux is plausible. | Partially supported on Linux — see caveats |

## Why the obvious paths were ruled out

- **Expo + EAS Build**: works from Linux but is a cloud service — violates constraint 1.
- **Expo local iOS build** (`eas build --local`): requires Xcode → macOS → violates constraint 2.
- **macOS VM on Linux (OSX-KVM/Docker-OSX)**: works but violates Apple's macOS EULA on non-Apple hardware — user wants to stay license-clean.
- **Raw Linux cross-toolchain (cctools-port + zsign)**: real but cannot handle the CocoaPods/Xcode-workspace build graph of a React Native app; impractical.
- **Skip the officially supported way**: requires macOS + Xcode (their docs state macOS 15 + Xcode 16.4 as system requirements; their FAQ says the CLI "cannot yet be used to build complete apps due to the reliance on the SwiftUI and Xcode toolchain distributed as part of macOS").
- **xtool alone**: builds iOS apps on Linux but is iOS-only; UI would still need to be written separately for Android — violates constraint 3.

## The proposed pipeline (this is the experiment)

The handoff thesis: **combine Skip and xtool to cover each other's gaps.** Skip's stated Linux blocker is exactly the piece xtool provides (an Xcode-free iOS build of a SwiftPM SwiftUI package), and xtool's gap (Android) is exactly what Skip provides.

```
Sources/  (single SwiftPM package, SwiftUI, Skip-compatible APIs)
   │
   ├─ Android:  swift build with skipstone plugin → transpiled Kotlin/Gradle project
   │            → skip android build (or gradle directly) → APK/AAB
   │
   └─ iOS:      xtool build → signed IPA → install to device
```

The strongest argument this can work: with **Skip Zero** (sticking to Skip's core modules — SkipLib, SkipFoundation, SkipModel, SkipUI), the iOS side of the package excludes all Skip code and is an ordinary SwiftUI SwiftPM package — which is precisely the input shape xtool expects.

## Prototype acceptance criteria

1. One SwiftUI view (written once) renders on both platforms.
2. `skip android build` (or equivalent Gradle invocation) produces an installable APK on Linux.
3. `xtool build` (or `xtool dev`) produces an IPA from the same package on Linux and installs it to a physical iPhone.
4. Document every deviation from documented workflows — these are the integration seams, and they will matter later.

## Known caveats and likely failure points

- **Nobody has tested Skip + xtool together.** Skip has never blessed an iOS build path that isn't Xcode. You are the integration layer; expect to read source.
- **xtool limitations**: no asset catalogs (raw image files only), no App Extensions, no proprietary macros (e.g., SwiftData's `@Model`), no App Store Connect deployment yet (`iTMSTransporter` is cross-platform and can cover upload later).
- **Skip Fuse constraint**: dependencies must be source-only SwiftPM packages — no binary SwiftPM dependencies on the Android side.
- **skipstone plugin on Linux**: the Linux artifactbundle exists, but running the plugin outside an Xcode build under plain `swift build` is undocumented. If it resists, try Skip Lite's transpilation directly via the CLI/plugin rather than via an Xcode-driven dual build.
- **Skip's transpiler tolerance**: apps written with Skip's supported API subset in mind from day one work well; don't import arbitrary iOS APIs and expect transpilation. Keep the prototype strictly within SkipUI's documented surface.
- **Signing**: an Apple Developer account ($99/yr) is still required for installing the IPA on a real device. xtool's `auth`/`ds` subcommands handle this from Linux. Android side uses standard local keystore signing.
- **Licensing**: Skip is AGPL — if the user ever ships a closed-source app, they need to review the AGPL implications (Skip sells/commercially licenses around this; flag it early, don't discover it at launch).

## Suggested working order

1. Set up environment: Swift toolchain + Swift SDK for Android + Android SDK/NDK + Homebrew + `skip` CLI + `xtool` on the Linux box.
2. Follow Skip's documented getting-started flow as far as it goes on Linux (project creation, framework build/test).
3. Get the Android APK out of a trivial SwiftUI package via `skip android build`.
4. Feed the same package to `xtool dev`/`xtool build`; resolve input-shape mismatches (folder layout, Info.plist generation, entitlements).
5. If skipstone won't run under plain `swift build`, fall back: keep iOS and Android package manifests thin wrappers around one shared `Sources/` tree, and drive the transpiler manually.
6. Report back which seams held and which broke, with exact error output — that determines whether this pipeline is viable for a real app or whether the fallback (a used Mac Mini running Skip the supported way) is needed.

## Key references

- xtool: https://github.com/xtool-org/xtool (docs linked from README)
- Skip: https://skip.tools (docs, FAQ, Skip Zero guide, system requirements)
- Swift SDK for Android: https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html
- swift-java (JNI bridging): https://github.com/swiftlang/swift-java
