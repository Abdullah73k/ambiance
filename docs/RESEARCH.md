# Scientific Basis for Ambiance's Focus Audio Catalog

Ambiance is built on a single premise: **background audio should eliminate attentional friction rather than compete for working memory.** Every track in the default 10-track catalog was selected after synthesizing peer-reviewed psychoacoustics, cognitive psychology, and auditory neuroscience literature across three independent research pillars—and filtering out both popular pseudoscience and acoustically disruptive genres.

---

## 1. Core Acoustic Mechanisms (Peer-Reviewed Evidence)

### Pillar A — Ethereal & Generative Ambient (Zero Vocals, Low Fluctuation Strength)

| Study | Key Empirical Finding | Design Rule for Ambiance |
|---|---|---|
| **Salamé & Baddeley (1989)**, *Quarterly Journal of Experimental Psychology* | Disruption on verbal serial recall follows **vocal music > instrumental music > steady noise ≈ silence**. Speech acoustics gain obligatory access to the phonological store. | Strictly zero lyrics and minimal human speech-formant energy (300–3400 Hz). |
| **Jones & Macken (1993)**, *J. Exp. Psychol.: Learn. Mem. Cogn.* | Established the **Changing-State Hypothesis**: varying non-speech tones disrupt serial recall equipotently to spoken syllables, whereas acoustically steady-state sounds produce negligible disruption. | Favor slow-evolving harmonic drones and sustained pads over shifting melodies or staccato motifs. |
| **Schlittmeier & Hellbrück (2009)**, *Applied Cognitive Psychology*; **Schlittmeier et al. (2012)**, *Attention, Perception, & Psychophysics* | Psychoacoustic **fluctuation strength** (slow envelope modulations peaking near ~4 Hz syllable rates) predicts verbal serial-recall errors across speech, music, and noise ($r_s = .74, p < .01$). Smooth **legato** instrumental music did not impair recall vs. silence. | Require legato attack/decay envelopes, long reverb tails, and zero crisp drum transients. |
| **Shih, Huang & Chiang (2012)**, *Work*; **Perham & Currie (2014)**, *Applied Cognitive Psychology*; **Vasilev et al. (2018)**, *Persp. Psychol. Sci.*; **Souza & Barbosa (2023)**, *Journal of Cognition* | Lyrical music reduces reading/verbal performance ($d \approx -0.3$) **whether liked or disliked**, whereas lyricless instrumental music does not reliably impair objective performance. | Exclude vocal tracks even when listener-preferred. |
| **Thompson, Schellenberg & Letnic (2012)**, *Psychology of Music* | Significant **tempo × intensity interaction**: only fast + loud music disrupted reading comprehension; slow or soft instrumental music showed no decrement. | Target beatless or slow (~50–65 BPM) pacing and normalize all tracks to `-16 LUFS`. |
| **Gonzalez & Aiello (2019)**, *J. Exp. Psychol.: Applied*; **Lehmann & Seufert (2017)**, *Frontiers in Psychology* | **Task complexity × music complexity** interact: complex music impairs high-load analytical tasks, while low-complexity audio preserves working-memory capacity. | Pair complex coding/writing tasks with sparse, low-entropy textures. |
| **Kiss & Linnell (2021)**, *Psychological Research*; **Lesiuk (2005)**, *Psychology of Music* | Preferred low-friction background music reduced mind-wandering from **27% to 18%** and raised task-focused states from **54% to 62%**; in software developers ($N = 56$), access to preferred music improved work quality and positive affect. | Anchor the catalog in user-preferred low-salience ambient aesthetics. |
| **Scarratt et al. (2023)**, *Scientific Reports*; **Brian Eno (1978)**, *Ambient 1: Music for Airports* | Large-scale Spotify acoustic analysis showed study/focus and sleep/meditative playlists converge on identical high-instrumentalness, low-energy smooth spectra. Unattended generative textures prevent loop fatigue over multi-hour sessions. | Validate meditative/space ambient and unattended generative modular pieces for daytime deep work. |

### Pillar B — Neuro-Acoustic Amplitude Modulation & Cortical Entrainment

| Study | Key Empirical Finding | Design Rule & Honest Caveat |
|---|---|---|
| **Woods et al. (2024)**, *Communications Biology* (Nature Portfolio) + Brain.fm × Northeastern MIND Lab White Paper | Embedding **~16 Hz beta rapid amplitude modulation (AM)** at medium depth in low-salience music increased frontocentral EEG phase-locking, elevated salience/executive fMRI BOLD activity, and improved SART sustained attention ($d'$) specifically in listeners with elevated attention-difficulty (ASRS) scores. Neighboring 8 Hz and 32 Hz rates did not replicate the gain. | Include a validated ~16 Hz beta AM track (`kyoto-beta-am`). Works on both speakers and headphones; gains are strongest early in a session and for listeners needing arousal stabilization. |
| **Haruvi et al. (2022)**, *Frontiers in Computational Neuroscience* (Endel × Arctop EEG White Paper) | In $N = 62$ adults across four 1-hour real-world sessions, algorithmic low-salience focus soundscapes significantly raised EEG-decoded focus over silence ($p = 0.008$), outperforming generic playlists. | Include an algorithmic low-salience predictive soundscape (`endel-focus`). |
| **Orozco Perez, Dumas & Lehmann (2020)**, *eNeuro*; **Schwarz & Taylor (2005)**; **Chaieb et al. (2015)**, *Frontiers in Psychiatry* | Physical **amplitude modulation / monaural isochronic envelopes** elicit markedly stronger cortical **40 Hz Auditory Steady-State Responses (ASSR)** than binaural beats, which rely on fragile brainstem phase comparison and degrade above ~1–1.5 kHz. | Prefer physical 40 Hz AM/isochronic modulation embedded inside a warm space-ambient bed (`gamma-space-40hz`) rather than harsh pure sine-wave binaural beats. |
| **Colzato et al. (2017)**, *Psychological Research*; **Jirakittayakorn & Wongsawat (2017)**, *Int. J. Psychophysiol.*; **Beauchene et al. (2016)**, *PLOS ONE*; **Garcia-Argibay et al. (2019)**, *Psychological Research* | 40 Hz gamma stimulation narrowed the visual attentional spotlight (Colzato 2017) and boosted frontal/temporal gamma activity + working-memory recall after ~15–20 minutes (Jirakittayakorn 2017); 15 Hz beta raised visuospatial working memory accuracy by +3% (Beauchene 2016). Meta-analysis ($k=22$) reported pooled $g = 0.45$, noting masking with ambient/noise preserves efficacy. | Allow a 15–20 minute continuous ramp (aligned with Ambiance's 25/50-minute focus timer presets). |
| **Ingendoh, Posny & Heine (2023)**, *PLOS ONE* | Systematic review of 14 EEG binaural-beat studies found mixed cortical entrainment (5 supporting, 8 contradicting, 1 mixed). | Frame entrainment tracks transparently as low-salience attentional conditioning—never as guaranteed EEG control. |
| **Large & Jones (1999)**, *Psychological Review*; **Schroeder & Lakatos (2009)**, *Trends in Neurosciences* | Dynamic Attending Theory: cortical oscillations phase-lock to steady, predictable envelopes while sudden transient surprises hijack involuntary orienting networks. | Enforce smooth envelope regularity across all neuro-acoustic tracks. |

### Pillar C — Psychoacoustic Spectral Noise ($1/f^\beta$) & Biophilic Masking

| Study | Key Empirical Finding | Design Rule for Ambiance |
|---|---|---|
| **Nigg et al. (2024)**, *JAACAP* (Meta-Analysis, 13 studies); **Söderlund et al. (2010)**, *Behav. Brain Funct.*; **Angwin et al. (2017)**, *Scientific Reports* | Continuous white/pink noise produced a significant small positive effect in ADHD / elevated attention-problem cohorts ($g = 0.249, p < .0001$) via **Moderate Brain Arousal / Stochastic Resonance**, and 70 dB noise improved healthy adult word learning (Angwin 2017). Notably, Nigg et al. highlighted a small negative effect in already-optimal neurotypical controls ($g = -0.212$) and zero clinical RCTs on brown noise to date. | Include clinically evidenced **pink noise ($1/f$, `-3 dB/oct`)** for stochastic-resonance focus and keep volume moderate. |
| **Hongisto, Oliva & Rekola (2015)**, *JASA*; **Gover & Bradley (2004)**, *JASA* | Testing 11 spectrally sloped masking noises revealed subjective long-duration comfort peaks around **`-5` to `-7 dB/octave`**, far more tolerable than harsh flat white noise (`0 dB/oct`). | Include **smoothed brown noise ($1/f^2$, `-6 dB/oct`)** for zero-hiss multi-hour acoustic masking. |
| **Hongisto (2005)**, *Indoor Air* (basis of **ISO 3382-3**) | Cognitive impairment from unattended background speech starts at **STI > 0.20** and saturates by **STI ≥ 0.60**. A steady masking floor pulling STI below 0.20 neutralizes speech distraction. | Use continuous broadband rain, water, pink, or brown noise to mask open-office or home speech. |
| **Mehta, Zhu & Cheema (2012)**, *Journal of Consumer Research* | Inverted-U relationship across 50, **70**, and 85 dB: moderate (~70 dB) ambient noise boosted creative/abstract cognition over 50 dB, whereas **85 dB** impaired performance. | Guide users to 45–65 dBA for analytical work and ~65–70 dBA max for creative work; never exceed 75 dBA. |
| **DeLoach, Carter & Braasch (2015)**, *JASA*; **Haapakangas et al. (2011)**, *Acta Acustica*; **Hongisto et al. (2017)**, *Frontiers in Psychology* | Smooth flowing mountain/spring water matched pink noise for speech masking while improving mood and cognitive performance; conversely, *repetitive splashing* loops caused long-term office fatigue. | Select smooth, continuous, **bird-free** flowing stream and steady rain recordings. |
| **Van Hedger et al. (2019)**, *Psychon. Bull. Rev.*; **Gould van Praag et al. (2017)**, *Scientific Reports*; **Alvarsson et al. (2010)**, *IJERPH* | Audio-only nature soundscapes improved directed attention (dual n-back & backward digit span) independent of mood, shifted DMN connectivity away from inward rumination, and sped sympathetic recovery at 50 dBA (**Attention Restoration Theory**). | Pair biophilic rain and mountain-stream tracks with calm natural moving thumbnails. |

---

## 2. Final Curated 10-Track Catalog

| # | Track ID | Title & Creator | Category | Primary Scientific Mechanism | Optimal Level |
|---|---|---|---|---|---|
| 1 | `elysium` | **Elysium** — Eternal Depth | Ambient | Zero-vocal legato ambient pads; low fluctuation strength; user taste anchor (Kiss & Linnell 2021; Schlittmeier 2009; Scarratt 2023) | 45–60 dBA |
| 2 | `syndicate` | **Syndicate** — Quiet Dystopia | Ambient | Dark low-pass drone; subdued spectral centroid & ultra-low transient flux (Schlittmeier 2012; Thompson 2012) | 45–60 dBA |
| 3 | `folding-space` | **Folding Space** — State Azure | Generative | 4-voice unattended generative Eurorack ambient; zero loop fatigue (Eno 1978; Jones & Macken 1993; Gonzalez & Aiello 2019) | 45–60 dBA |
| 4 | `kyoto-beta-am` | **Kyoto · 16 Hz Beta** — Brain.fm | Neuro | Rapid ~16 Hz beta amplitude modulation + salience reduction (Woods et al. 2024 *Nature Comm. Bio.*; Beauchene 2016) | 50–65 dBA |
| 5 | `gamma-space-40hz` | **40 Hz Gamma Space** — Mind Amend | Neuro | Physical 40 Hz gamma AM / isochronic modulation with 39.5–40.5 Hz anti-habituation jitter (Orozco Perez 2020; Colzato 2017; Jirakittayakorn 2017) | 50–62 dBA |
| 6 | `endel-focus` | **Endel Focus** — Endel | Neuro | Algorithmic low-salience predictive soundscape (Haruvi et al. 2022 *Frontiers* EEG, $p=0.008$; Large & Jones 1999) | 45–60 dBA |
| 7 | `woods-rain` | **Woods Rain** — Relaxing White Noise | Biophilic | Continuous forest rainfall masking without thunder or birds (Hongisto 2005 ISO 3382-3; Gould van Praag 2017) | 45–62 dBA |
| 8 | `forest-stream` | **Forest Stream** — TheSilentWatcher | Biophilic | Smooth bird-free mountain water masking + Attention Restoration (DeLoach 2015 *JASA*; Van Hedger 2019 *PBR*; Alvarsson 2010) | 45–52 dBA |
| 9 | `brown-noise` | **Smoothed Brown Noise** — ADHD Focus Club | Spectral | $1/f^2$ (`-6 dB/oct`) peak psychoacoustic comfort masking slope (Hongisto et al. 2015 *JASA*; Gover & Bradley 2004) | 50–62 dBA |
| 10 | `pink-noise` | **Pink Noise** — Relaxing White Noise | Spectral | $1/f$ (`-3 dB/oct`) clinically evidenced stochastic resonance & speech masking (Nigg et al. 2024 *JAACAP*; Söderlund 2010; Angwin 2017) | 50–68 dBA |

### Verified Honorable Mentions (Optional Additions)
- **Biome** — Eternal Depth (`aoT2Q1Sv1s8`): Ultra-minimal space ambient from the same acoustic family as *Elysium*.
- **Winter Solitude** — Tizl Ambient (`g4XOG9e9AIQ`): Ethereal winter pads blended with steady snow/rain ambience.
- **40 Hz Gamma Valley** — SleepTube (`QqQ5fYc8WqM`): Stereo-headphone 40 Hz binaural beats masked in cloudy mountain ambience.

---

## 3. Explicit Exclusions (Evidence-Backed & Pseudoscience Filter)

- **Slowed + Reverb Vocals & Phonk:** Retained energy in the 300–3400 Hz speech formant band causes obligatory phonological interference ($d \approx -0.3$; Salamé & Baddeley 1989; Souza & Barbosa 2023), unaffected by listener enjoyment (Perham & Currie 2014).
- **Vocal-Pad Ambient Tracks:** Even wordless "airy vocal phrases" risk activating speech-stream processing and were excluded in favor of pure synth/natural textures.
- **Solo Piano, Jazz & Lo-Fi Beats:** Sharp transient attacks, syncopated percussion, and melodic hooks raise psychoacoustic fluctuation strength and changing-state interference during high-WMC tasks (Schlittmeier et al. 2012; Gonzalez & Aiello 2019).
- **Flat White Noise, Thunderstorms & Birdsong:** Flat `0 dB/oct` hiss accelerates cochlear fatigue (Hongisto 2015); abrupt thunderclaps and discrete bird chirps trigger involuntary orienting responses (Jones & Macken 1993).
- **Unverified Frequency Pseudoscience:** Rejected Solfeggio "528 Hz DNA repair", "432 Hz cosmic tuning", "7.83 Hz Schumann resonance", and physically impossible single-ear binaural recipes.
