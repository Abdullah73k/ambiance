# Changelog

All notable changes to Ambiance are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-31

### Added
- Peer-reviewed scientific focus audio research dossier (`docs/RESEARCH.md`) and 10-track curated catalog (`tracks/catalog.json`).
- Idempotent YouTube audio and moving GIF thumbnail fetcher (`scripts/fetch-tracks.sh`).
- Native macOS menu-bar and floating translucent glass desktop player written in Blood (`v0.0.28`) with `pkg/ui` Metal rendering, `AVFoundation` dual-deck crossfading playback, hardware media-key support, pure-Blood animated GIF decoding, and focus session timer.
- Hardened `0600` AF_UNIX control socket (`ctl.sock`) and `ambiance ctl` CLI with headless Retina 2x screenshots and strict `ui.LayoutLintConfig.strict()` verification.
- Cross-platform static checks (`scripts/check`), headless E2E harness (`scripts/verify-e2e.sh`), macOS app bundling (`scripts/build-app.sh`), notarizable release pipeline (`scripts/release-macos.sh`), and GitHub Actions CI/Release workflows.
