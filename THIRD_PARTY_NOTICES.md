# Third-party notices

Murmeli is MIT licensed (see `LICENSE`). It builds on the following work.

## Code compiled into the app

### FluidAudio
Swift SDK for on-device speech models on Apple platforms.
https://github.com/FluidInference/FluidAudio
Licensed under the Apache License 2.0, see `LICENSES/Apache-2.0.txt`.

### fastcluster
Hierarchical clustering routines, compiled as part of FluidAudio.
Copyright © 2011 Daniel Müllner, © Google Inc. (changes from version 1.1.24 on).
Licensed under the BSD 2-Clause License, see `LICENSES/fastcluster-BSD-2-Clause.txt`.

### VBx
Clustering of a meeting's voices by speaker, compiled as part of FluidAudio, which rewrote it in Swift.
https://github.com/BUTSpeechFIT/VBx
Copyright 2021-2024 BUT Speech@FIT. Licensed under the Apache License 2.0, see `LICENSES/Apache-2.0.txt`.

## Frameworks in the app bundle

### Sparkle
Software update framework for macOS, embedded as `Sparkle.framework`. Only release builds use it to
check for and install updates.
https://sparkle-project.org
Copyright © 2006-2013 Andy Matuschak and the other Sparkle authors. Licensed under the MIT License; it
contains parts under their own licenses (bsdiff, sais-lite, ed25519 and others). See `LICENSES/Sparkle.txt`.

### llama.cpp
Runs the rewriting model (rewriting by app), embedded as `llama.framework`, the prebuilt framework of
release b12992 (ggml included).
https://github.com/ggml-org/llama.cpp
Copyright (c) 2023-2026 The ggml authors. Licensed under the MIT License, see `LICENSES/llama.cpp-MIT.txt`.

## Models downloaded on first use

The models are not part of this repository or the app bundle. Murmeli downloads them from
Hugging Face the first time it runs and keeps them on your Mac.

### Parakeet Ultra (speech recognition)
- Core ML conversion: https://huggingface.co/FluidInference/parakeet-ultra-coreml
- Model: https://huggingface.co/moondream/parakeet-ultra, a post-training of NVIDIA Parakeet TDT 0.6B v3
  (https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3)
- License: Creative Commons Attribution 4.0 International (CC BY 4.0),
  https://creativecommons.org/licenses/by/4.0/

### Parakeet CTC 110M (dictionary word boosting, only downloaded when the dictionary has words)
- Core ML conversion: https://huggingface.co/FluidInference/parakeet-ctc-110m-coreml
- License: CC BY 4.0, https://creativecommons.org/licenses/by/4.0/

### pyannote speaker diarization community-1 (telling the others in a meeting apart, only downloaded when you turn it on)
- Core ML conversion: https://huggingface.co/FluidInference/speaker-diarization-coreml (segmentation, embedding and
  PLDA models of the offline pipeline)
- Model: https://huggingface.co/pyannote/speaker-diarization-community-1, by pyannote
- License: CC BY 4.0, https://creativecommons.org/licenses/by/4.0/

### Qwen3.5 4B (rewriting by app, only downloaded when you turn it on)
- 4-bit GGUF conversion: https://huggingface.co/unsloth/Qwen3.5-4B-GGUF (file `Qwen3.5-4B-Q4_K_M.gguf`)
- Model: https://huggingface.co/Qwen/Qwen3.5-4B, by the Qwen team, Alibaba Cloud
- License: Apache License 2.0, https://www.apache.org/licenses/LICENSE-2.0 (see `LICENSES/Apache-2.0.txt`)

## Speech clips in the app bundle

### FLEURS (context for very short dictations)
`Resources/Primers` holds one short read sentence per language from the FLEURS test set, unchanged,
taken from the reorganised copy at https://huggingface.co/datasets/FluidInference/fleurs
(`scripts/fetch-primers.sh` lists the exact files). Murmeli plays them to the speech model, never to
you, in front of dictations under three seconds and removes their words from the result.
- Dataset: FLEURS, Google (Conneau et al., 2022, "FLEURS: Few-shot Learning Evaluation of Universal
  Representations of Speech"), https://huggingface.co/datasets/google/fleurs
- License: Creative Commons Attribution 4.0 International (CC BY 4.0),
  https://creativecommons.org/licenses/by/4.0/
