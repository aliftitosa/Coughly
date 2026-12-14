# Models

Trained weights are not tracked by git (several are over GitHub's 100 MB limit).

| File                          | Description                                   |
|-------------------------------|-----------------------------------------------|
| `best_ast_model.pth`          | Audio Spectrogram Transformer (PyTorch)       |
| `best_ast_model (5).pth`      | Another AST checkpoint                        |
| `best_cough_model.keras`      | Keras cough model                             |
| `model_batuk_balita.h5`       | Keras model, toddler cough experiment         |
| `CoughClassifier.mlpackage`   | Core ML package converted from the notebooks  |

The Create ML projects (`CoughDetection.mlproj`, `CoughClassifier.mlproj`) live in `ml/createml/` and are also untracked.
The small `.mlmodel` files the app actually ships with are tracked in `ios/Coughly/Resources/ML/`.
