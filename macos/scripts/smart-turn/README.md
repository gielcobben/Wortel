# Smart Turn, converted to Core ML

How `macos/Resources/SmartTurn.mlpackage` was made from Smart Turn v3.2, and
how to check it. The voice call's own use of it is in
`docs/voice-call.md` ("Smart Turn, watching"). Nothing here runs at build time: the
package is in the repository, and Xcode compiles it into the Debug app.

## Where it comes from

- **Code**: [pipecat-ai/smart-turn](https://github.com/pipecat-ai/smart-turn)
  at commit `4e12f2bbef04e47c348836f57100885f6973a5ae`. BSD 2-Clause,
  Copyright (c) 2024-2025, Daily (the full text is in
  `THIRD-PARTY-NOTICES.md`). Its `inference.py` and `audio_utils.py` are
  the reference for what the model is given: the last 8 s of 16 kHz mono,
  zero-padded at the front, through `WhisperFeatureExtractor(chunk_length=8)`
  with `do_normalize=True`. Its `record_and_predict.py` keeps 200 ms before
  the speech (`PRE_SPEECH_MS`), which is where the app's
  `VoiceText.smartTurnPreRoll` comes from.
- **Weights**: [pipecat-ai/smart-turn-v3](https://huggingface.co/pipecat-ai/smart-turn-v3)
  at revision `f766f81d3cfdf7737ac64aad813d91bbfd56bf93`, the unquantised
  `smart-turn-v3.2-gpu.onnx`, SHA-256
  `ab8dc64b88713f90b571c15b714bd1330e6c883cad8763dacf65c9376dc539be`.
  (The int8 `smart-turn-v3.2-cpu.onnx`,
  `2bb026316b14a660486a75b1733cd3fbab8c2fd0314dc9af7be49f8cca967e4f`, was
  not used: it is up to 0.69 away from the fp32 model on the test clips and
  on the other side of 0.5 for four of them.)
- **The model**: a Whisper Tiny encoder (OpenAI, MIT) with a small
  classifier on top, about 8 M parameters. It hears the sound only, no
  words, and answers one number: the probability that the speaker has
  finished.

## What the conversion does

`smartturn_torch.py` rebuilds the model in plain PyTorch and loads the ONNX
file's weights into it, and adds the log-mel front end (Whisper's, as the
feature extractor computes it) to the graph, so the package takes raw
samples. `convert.py` traces that and converts it with coremltools:

- an ML Program for macOS 15, input `audio` Float32 `[1, 128000]` (8 s at
  16 kHz, zero-padded at the front), output `probability`;
- the front end in fp32 (it squares samples and takes logs: fp16 overflows
  there), the encoder in fp16;
- then the weights palettised to 8 bits (k-means, groups of 16 channels):
  9 MB instead of 17.

Our own conversion, rather than a ready-made one: there is no Core ML build
of Smart Turn upstream, and running the ONNX file would mean shipping
onnxruntime.

## Doing it again

```sh
python3.12 -m venv venv && venv/bin/pip install -r requirements.txt
# the weights, at the revision above
curl -LO https://huggingface.co/pipecat-ai/smart-turn-v3/resolve/f766f81d3cfdf7737ac64aad813d91bbfd56bf93/smart-turn-v3.2-gpu.onnx
shasum -a 256 smart-turn-v3.2-gpu.onnx
venv/bin/python convert.py smart-turn-v3.2-gpu.onnx SmartTurn.mlpackage
venv/bin/python make_clips.py clips
venv/bin/python check.py SmartTurn.mlpackage smart-turn-v3.2-gpu.onnx clips/*.wav
```

Python 3.12: coremltools 9.0's native parts don't load under 3.14
("BlobWriter not loaded"). The k-means is not seeded, so a new conversion
differs from the package in the repository byte for byte; on the clips it
lands within the same distance of the original (2026-12-12: 0.045 against
the package's 0.046, neither on the other side of 0.5). Without the
palettising step the result is byte for byte the same each time.

## The package in the repository

| File | SHA-256 |
| --- | --- |
| `Manifest.json` | `0b3d37c95ffd0914ec33e2316dfce3b948ad0e6636c817cb88ca8296aa92f0b8` |
| `Data/com.apple.CoreML/model.mlmodel` | `45b6aea174bf1b256dd05e44b70a61dab82bdd80a17b5710c9417ebb48342709` |
| `Data/com.apple.CoreML/weights/weight.bin` | `1793c5cd247e8aa52909cab4e900f4f477454e1641087e5f921be91bf63610c9` |

## How it was checked (2026-12-11 and 12)

- `check.py` on the 22 clips of `make_clips.py` (macOS voices, English and
  Dutch, finished, cut off, trailing "and then", fillers, silence, noise, a
  tone): within 0.046 of the fp32 ONNX run the way Smart Turn runs it, and
  never on the other side of 0.5. The fp32 conversion, before palettising,
  was within 0.000005.
- The compiled model run from Swift through Core ML, as `VoiceTurnDetector`
  runs it, on the same clips: the same numbers as coremltools' to the last
  digit printed; a judgement takes about 4 to 15 ms on an M-series Mac.
- What the model makes of synthetic speech (the fp32 ONNX's numbers):
  finished sentences 0.92 to 0.99, except one of over 8 s (0.40, of which
  the model hears only the last 8 s); clips ending on "and then" or a
  filler ("um, look at the", "eh, de") 0.01 to 0.03; but a sentence stopped
  plainly mid-clause is taken for finished, 0.82 to 0.99 for all six, as
  `say` ends every clip with a falling tone. That is the reason the call
  only watches with it for now (`docs/decisions.md`, 2026-12-12).

`make_recordings.py` puts the clips together into two call recordings with
pauses, for `scripts/replay-voice-turns.sh --gate-only --smart`.
