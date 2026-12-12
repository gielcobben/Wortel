"""The converted package against the original, clip by clip.

    python check.py <SmartTurn.mlpackage> <smart-turn-v3.2-gpu.onnx> <clip.wav>...

Each clip (16 kHz mono) goes through Smart Turn's own inference path (the
last 8 s, zero-padded at the front; WhisperFeatureExtractor; onnxruntime on
the fp32 ONNX) and through the Core ML package on raw samples. Prints both
probabilities, the largest difference, and any clip on the other side of 0.5.
"""
import sys

import coremltools as ct
import numpy as np
import onnxruntime as ort
import soundfile as sf
from transformers import WhisperFeatureExtractor

package, onnx_path, clips = sys.argv[1], sys.argv[2], sys.argv[3:]
N = 8 * 16000


def last_8_seconds(x):
    # Smart Turn's audio_utils.truncate_audio_to_last_n_seconds.
    return x[-N:] if len(x) > N else np.pad(x, (N - len(x), 0))


extractor = WhisperFeatureExtractor(chunk_length=8)
session = ort.InferenceSession(onnx_path)
model = ct.models.MLModel(package, compute_units=ct.ComputeUnit.ALL)
worst, flips = 0.0, []
for path in clips:
    x, rate = sf.read(path, dtype="float32")
    assert rate == 16000 and x.ndim == 1, f"{path}: need 16 kHz mono"
    x = last_8_seconds(x)
    features = extractor(x, sampling_rate=16000, return_tensors="np", padding="max_length", max_length=N,
                         truncation=True, do_normalize=True).input_features.astype(np.float32)
    reference = float(session.run(None, {"input_features": features})[0].ravel()[0])
    ours = float(np.asarray(model.predict({"audio": x[None]})["probability"]).ravel()[0])
    worst = max(worst, abs(ours - reference))
    if (ours >= 0.5) != (reference >= 0.5):
        flips.append(path)
    print(f"{path}: onnx fp32 {reference:.4f}, core ml {ours:.4f}")
print(f"largest difference {worst:.4f}; on the other side of 0.5: {flips or 'none'}")
