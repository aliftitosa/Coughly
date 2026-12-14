# Coughly

Coughly is an iOS app that listens during sleep, detects cough sounds on-device, and classifies each cough as **healthy** or **symptomatic**. It then summarizes the night (cough count, peak hours, per-cough recordings) so you can track trends over time.

Built as Challenge 5 at the Apple Developer Academy.

## How it works

1. **Recording**: the microphone audio is captured in chunks during a sleep session (with pre-roll and post-roll around each event).
2. **Detection (AED)**: a Create ML sound classifier (`CoughDetection.mlmodel`) separates `cough` from `non_cough`.
3. **Classification**: a second Create ML sound classifier (`CoughClassifier.mlmodel`) labels each detected cough as `healthy` or `symptomatic`.
4. **Summary & analytics**: events are stored locally and shown in a nightly summary, list, and hourly chart.

Everything runs on-device with Core ML and SoundAnalysis.

## Repository structure

```
.
├── ios/                         # Xcode project
│   ├── Coughly.xcodeproj
│   ├── Coughly_Info.plist
│   └── Coughly/
│       ├── App/                 # App entry point & root view (onboarding → home)
│       ├── Views/
│       │   ├── Onboarding/      # Welcome, sleep/wake time, setup tips
│       │   ├── Home/            # Summary screen, weekly chart, recommendation
│       │   ├── Session/         # Live monitoring screen & nightly result
│       │   ├── Analytics/       # Daily analytics & cough recordings
│       │   ├── Settings/        # Schedule & about
│       │   └── Components/      # Shared UI pieces
│       ├── ViewModels/          # Sleep session state & pipeline wiring
│       ├── Services/            # Audio recording, detection, classification, analysis, storage, reminders
│       ├── Models/              # CoughEvent, NightSummary, WeeklyCoughStats, AppSettings
│       └── Resources/
│           ├── Assets.xcassets
│           └── ML/              # Core ML models used by the app
├── ml/                          # Machine learning research
│   ├── notebooks/
│   │   ├── 01-data-preparation/ # Audio conversion, segmentation, AST preprocessing
│   │   ├── 02-exploration/      # Analysis & clustering of cough features
│   │   ├── 03-training/         # CNN, AST and classifier experiments
│   │   └── 04-inference-export/ # Core ML conversion & prediction POC
│   ├── reports/figures/         # Plots produced by the notebooks
│   ├── models/                  # Trained weights (not tracked, see README inside)
│   └── createml/                # Create ML projects (not tracked)
└── data/                        # Datasets (not tracked, see data/README.md)
```

## Getting started

### iOS app

Requirements: Xcode 26+, iOS 26.0+ device (the microphone is needed, so a real device is recommended).

```bash
open ios/Coughly.xcodeproj
```

Choose your own Development Team in *Signing & Capabilities* before running on a device.

Illustrations are loaded from `Assets.xcassets` by name. Until they are added, an SF Symbol placeholder is shown:
`OnboardingWelcome`, `OnboardingKeepClose`, `OnboardingPluggedIn`, `HomeEmpty`, `HomeHealthy`, `HomeSick`.

### ML notebooks

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install jupyter numpy pandas librosa scikit-learn matplotlib tensorflow torch transformers coremltools
jupyter lab
```

> Note: the notebooks still contain absolute paths from the original layout (`.../Challenge 5/Cough Datasets/...`). Update them to the new `data/` folders before running. The mapping is in [`data/README.md`](data/README.md).

## Datasets

- [COUGHVID](https://zenodo.org/records/7024894): crowdsourced cough recordings with expert labels
- [VocalSound](https://github.com/YuanGongND/vocalsound): non-speech human vocalizations, used for cough / non-cough samples

Datasets are not included in this repository. See [`data/README.md`](data/README.md).

## Disclaimer

Coughly is a student project and is **not a medical device**. Its output is not a diagnosis.
