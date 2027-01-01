<p align="center">
  <img src="assets/logo_128.png" width="84" height="84" alt="Ambiance">
</p>

<h1 align="center">Ambiance</h1>

<p align="center">
  A calm, translucent macOS menu-bar ambient focus player written in <a href="https://github.com/anomalyco/blood">Blood</a>.
</p>

<p align="center">
  <img src="docs/screenshots/01_player_opencode_dark.png" width="240" alt="Ambiance Player (OpenCode Dark)">
  &nbsp;
  <img src="docs/screenshots/06_player_sakura_dark.png" width="240" alt="Ambiance Player (Sakura Dark)">
  &nbsp;
  <img src="docs/screenshots/05_player_opencode_light.png" width="240" alt="Ambiance Player (OpenCode Light)">
</p>

---

## Why Ambiance

Ambiance lives quietly in your macOS menu bar as a compact (`340×448`) floating panel (`LSUIElement`), playing a curated 10-track library backed by peer-reviewed psychoacoustics, cognitive psychology, and auditory neuroscience—zero lyrics, zero harsh percussion, zero unverified frequency pseudoscience.

- **OpenCode-Styled Minimal UI & 8 Built-In Themes:** Architectural layered surfaces, critically damped `pkg/motion` spring animations (sliding segmented tabs, continuous sprung volume slider, rectangular switches), GPU-native breathing audio canvas, and exact OpenCode V2 Dark/Light themes (`OpenCode`, `Sakura`, `Vesper`, `Tokyo`, `Catppuccin`, `Rosé Pine`, `Nord`, `Flexoki`).
- **Low-Memory Streaming Moving Loops:** Single-canvas pure-Blood streaming GIF decoding (`pkg/image` `GifReader`) uploaded directly to Metal textures and released immediately when hidden—zero web views, zero Electron, zero idle wakeups.
- **Gapless Crossfading Audio:** Dual-deck `AVFoundation` engine normalized to `-16 LUFS` with equal-power crossfade, infinite looping, Focus Timer gentle fade-out, and hardware MacBook media keys (`MediaPlayer`).
- **Agent-First Verification:** Built-in `0600` AF_UNIX control socket (`ambiance ctl`), zero-window `--headless-daemon`, Retina 2x `--ui-qa` rendering, and strict `ui.LayoutLintConfig.strict()` checks (`lint_findings == 0`).

---

## Scientifically-Backed 10-Track Library

Full literature synthesis, effect sizes, caveats, and exclusions live in [docs/RESEARCH.md](docs/RESEARCH.md).

| # | Track | Creator | Category | Empirical Basis |
|---|---|---|---|---|
| 1 | **Elysium** | Eternal Depth | Ambient | Legato pads, zero speech formants, mind-wandering reduction (Kiss & Linnell 2021; Schlittmeier & Hellbrück 2009; Scarratt et al. 2023) |
| 2 | **Syndicate** | Quiet Dystopia | Ambient | Dark low-pass drone, minimal fluctuation strength (Schlittmeier et al. 2012; Thompson et al. 2012) |
| 3 | **Folding Space** | State Azure | Ambient | 4-voice unattended generative Eurorack preventing loop fatigue (Eno 1978; Jones & Macken 1993; Gonzalez & Aiello 2019) |
| 4 | **Kyoto · 16 Hz Beta** | Brain.fm | Neuro | Rapid ~16 Hz beta amplitude modulation & salience reduction (Woods et al. 2024, *Nature Comm. Bio.*; Beauchene et al. 2016) |
| 5 | **40 Hz Gamma Space** | Mind Amend | Neuro | Physical 40 Hz isochronic AM with 39.5–40.5 Hz anti-habituation jitter (Orozco Perez et al. 2020, *eNeuro*; Colzato et al. 2017) |
| 6 | **Endel Focus** | Endel | Neuro | Algorithmic predictive low-salience soundscape validated via EEG (Haruvi et al. 2022, *Frontiers*, $p=0.008$) |
| 7 | **Woods Rain** | Relaxing White Noise | Nature | Unbroken forest rain masking below STI 0.20, no thunder or birds (Hongisto 2005, ISO 3382-3; Gould van Praag et al. 2017) |
| 8 | **Forest Stream** | TheSilentWatcher | Nature | Bird-free flowing mountain water masking + Attention Restoration (DeLoach et al. 2015, *JASA*; Van Hedger et al. 2019, *PBR*) |
| 9 | **Smoothed Brown Noise** | ADHD Focus Club | Noise | $1/f^2$ (`-6 dB/oct`) peak psychoacoustic comfort masking slope (Hongisto et al. 2015, *JASA*; Gover & Bradley 2004) |
| 10 | **Pink Noise** | Relaxing White Noise | Noise | $1/f$ (`-3 dB/oct`) clinically evidenced stochastic resonance (Nigg et al. 2024, *JAACAP*; Söderlund et al. 2010; Angwin et al. 2017) |

---

## Quick Start (macOS arm64)

```sh
# 1. Sync Blood packages (requires Blood v0.0.28)
blood pkg fetch

# 2. Download the 10 seamless -16 LUFS audio loops + moving GIF thumbnails
./scripts/fetch-tracks.sh

# 3. Build, sign, bundle tracks, install to ~/Applications, and launch in menu bar
./scripts/build-app.sh --bundle-tracks --install --open
```

Left-click the cloud icon in your macOS menu bar to toggle the compact floating player; right-click for quick Play/Pause/Next/Quit actions. Keyboard shortcuts inside the panel: `Space` (play/pause), `Left`/`Right` (switch track), `Cmd+1..4` (switch views), `Cmd+T` (cycle OpenCode themes), `Cmd+D` (toggle Dark/Light), `Esc` (hide panel).

---

## CLI & Headless Control (`ambiance ctl`)

```sh
ambiance ctl status
ambiance ctl tracks
ambiance ctl play kyoto-beta-am
ambiance ctl volume 60
ambiance ctl timer 25
ambiance ctl view science
ambiance ctl scheme sakura
ambiance ctl theme light
ambiance ctl inspect
ambiance ctl screenshot /tmp/ambiance.png
ambiance ctl quit
```

Run the full static check, unit test, `clang -Werror`, privacy, and headless E2E verification suite:

```sh
./scripts/check
```

Build release `.zip`, `.dmg`, and `SHA256SUMS.txt`:

```sh
./scripts/release-macos.sh --bundle-tracks
```

---

## License

MIT — see [LICENSE](LICENSE).
