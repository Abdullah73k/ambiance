# Ambiance — Agent & Developer Guide

Ambiance is a calm, translucent macOS menu-bar and floating-panel ambient focus player written in **Blood (`v0.0.28`)** with `pkg/ui` (Metal + native macOS Liquid Glass / frosted `NSVisualEffectView`), `pkg/image` (pure-Blood animated GIF decoding), and C17/Objective-C shims (`AVFoundation`, `MediaPlayer`, `AppKit`).

## Commands

```sh
export PATH="$HOME/.blood/bin:$PATH"

blood pkg fetch              # Sync locked Blood dependencies
./scripts/fetch-tracks.sh    # Download the 10 curated tracks (.m4a loops) + moving .gif thumbnails
./scripts/check              # blood check + blood lint + blood test + clang -Werror + privacy + verify-e2e.sh
./scripts/build-app.sh       # Build & sign dist/Ambiance.app (--bundle-tracks, --install, --open)
./scripts/verify-e2e.sh      # Drive --demo --headless-daemon end-to-end via `ambiance ctl`
```

## Inspect & Drive the UI via `ctl`

**Never** use screen automation (`screencapture`, `cliclick`, `osascript`) or summon a real window to verify UI changes. Run an isolated zero-window headless daemon that never opens audio hardware:

```sh
SOCK="/tmp/ambiance-$$.sock"
./dist/Ambiance.app/Contents/MacOS/ambiance --demo --headless-daemon --socket "$SOCK" &

ambiance ctl --socket "$SOCK" status
ambiance ctl --socket "$SOCK" tracks
ambiance ctl --socket "$SOCK" play elysium
ambiance ctl --socket "$SOCK" volume 65
ambiance ctl --socket "$SOCK" timer 25
ambiance ctl --socket "$SOCK" view science
ambiance ctl --socket "$SOCK" inspect                    # Assert lint_findings == 0
ambiance ctl --socket "$SOCK" screenshot /tmp/shot.png   # Retina 2x PNG
ambiance ctl --socket "$SOCK" theme light
ambiance ctl --socket "$SOCK" logs --limit 20
ambiance ctl --socket "$SOCK" quit
```

One-shot Retina 2x QA suite across all views and themes:

```sh
ambiance --ui-qa /tmp/ambiance-qa
```

Always inspect generated screenshots visually and require `lint_findings == 0` under `ui.LayoutLintConfig.strict()`.

## Privacy & Media Hygiene

- Never commit hardcoded home-directory paths, personal browser histories, or copyrighted full-length audio binaries to git.
- `./scripts/check` fails automatically if any personal home path appears in source or docs.
- Use `--demo` for all screenshots, CI checks, and automated tests so live user preferences and audio hardware are never touched.

## Writing Blood (`v0.0.28`)

- Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide ui` for `pkg/ui`.
- Keep pure domain logic (catalog, queue, focus timer, theme math, GIF animation timing) free of `needs`; isolate FFI capabilities behind `extern service` (`BufSys`, `WakeSys`, `AudioSys`, `PlatformSys`, `CtlSys`, `UpdaterSys`).
- Always pass `blood lint` with **0 findings** (`blood-lint.json` enforces lexicon, explicit error handling, and `@derive(Copy)` discipline).
- Keep all C/Objective-C files warning-free under `clang -Wall -Wextra -Werror -Wdeprecated-declarations -std=c17`.

## Pre-PR Checklist

1. `./scripts/check` passes with 0 lint findings, all unit tests passing, clean `clang -Werror`, clean privacy scan, and green `./scripts/verify-e2e.sh`.
2. `./scripts/build-app.sh` produces a cleanly signed `dist/Ambiance.app` with zero non-system dylib dependencies (`otool -L`).
3. Any UI change has `lint_findings == 0` across OpenCode Dark/Light and built-in color schemes (`opencode`, `sakura`, `vesper`, `tokyonight`, `catppuccin`, `rosepine`, `nord`, `flexoki`) in `player`, `library`, `science`, and `settings`, with updated Retina 2x screenshots in `docs/screenshots/` if visuals changed.
4. `VERSION`, `package.blood`, `types.blood`, and `CHANGELOG.md` versions stay in sync.
