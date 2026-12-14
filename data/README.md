# Data

This folder is ignored by git because the datasets are very large (~26 GB). Download them yourself and place them as shown below.

```
data/
├── raw/
│   ├── public_dataset_v3/        # COUGHVID v3 (.webm/.ogg/.wav + .json metadata)
│   └── vs_release_16k/           # VocalSound 16 kHz release
└── processed/
    ├── preprocessed_audio/       # .npy waveforms & spectrograms (AST preprocessing)
    ├── tabular_form/             # CSVs: metadata, extracted features, merged/filtered sets
    ├── segmented_coughs/         # Segmented cough clips
    ├── split_vs/                 # VocalSound split into cough / not_cough
    ├── createml_aed/             # Create ML training/testing folders: cough vs non_cough
    └── createml_data(ovs_v2)/    # Create ML training/testing folders: healthy vs symptomatic
```

## Path changes

The notebooks were written against the old folder layout. Replace the old paths with the new ones:

| Old path (`Challenge 5/...`)              | New path                                  |
|-------------------------------------------|-------------------------------------------|
| `Cough Datasets/public_dataset_v3`        | `data/raw/public_dataset_v3`              |
| `Cough Datasets/vs_release_16k`           | `data/raw/vs_release_16k`                 |
| `Cough Datasets/preprocessed_audio`       | `data/processed/preprocessed_audio`       |
| `Cough Datasets/tabular_form`             | `data/processed/tabular_form`             |
| `Cough Datasets/split_vs`                 | `data/processed/split_vs`                 |
| `Cough Datasets/createml_aed`             | `data/processed/createml_aed`             |
| `Cough Datasets/createml_data(ovs_v2)`    | `data/processed/createml_data(ovs_v2)`    |
| `segmented_coughs`                        | `data/processed/segmented_coughs`         |
| `best_ast_model.pth` (and other weights)  | `ml/models/`                              |
