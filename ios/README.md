# ios/ — xtool build scaffolding (NO APP CODE HERE)

This directory contains **no application code**. It is the minimal SwiftPM
package shape that [xtool](https://github.com/xtool-org/xtool) requires to
produce an iOS IPA on Linux:

- `Package.swift` — exactly one library product, depends on `../skip-hello`
- `xtool.yml` — bundle id (must match `Skip.env`)
- `Sources/HelloApp/AppMain.swift` — a **symlink** to the real entry point at
  `skip-hello/Darwin/Sources/Main.swift` (renamed: a file literally named
  `Main.swift` makes SwiftPM treat the target as an executable, which xtool
  rejects)

All UI and logic lives in **`skip-hello/Sources/Hello/`** and is shared by
both platforms. Never add source files here; edit the shared module instead.

Build: `SKIP_ZERO=1 xtool dev build --ipa` (or just run `../build.sh`).
