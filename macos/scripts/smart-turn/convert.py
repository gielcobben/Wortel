"""Smart Turn v3.2 to Core ML: the ML Program in Resources/SmartTurn.mlpackage.

    python convert.py <smart-turn-v3.2-gpu.onnx> <out.mlpackage>

The model is rebuilt in PyTorch from the official unquantised ONNX weights
(smartturn_torch.py), with the Whisper log-mel front end in the graph, so
the package takes raw 16 kHz samples and Swift needs no feature extractor.
The front end runs in fp32 (it squares samples and takes logs, which
overflow in fp16), the encoder in fp16. The weights are then palettised to
8 bits (k-means, per groups of 16 channels): 9 MB rather than 17, within
0.05 of the original on every test clip. README.md has where the weights
come from and how the result was checked.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import coremltools as ct
import coremltools.optimize.coreml as cto
import numpy as np
import torch
from transformers import WhisperFeatureExtractor

from smartturn_torch import N_SAMPLES, Encoder, FrontEnd, Full, load_weights

onnx_path, out = sys.argv[1], sys.argv[2]
torch.manual_seed(0)
enc = load_weights(Encoder(), onnx_path).eval()
fe = FrontEnd(WhisperFeatureExtractor(chunk_length=8).mel_filters).eval()
m = Full(enc, fe).eval()
with torch.no_grad():
    traced = torch.jit.trace(m, torch.randn(1, N_SAMPLES) * 0.1)

# Every op that feeds the encoder's first convolution is the front end: kept
# in fp32. Everything else is cast to fp16.
cache = {}


def front_end_ops(op):
    block = op.enclosing_block
    first = next(o for o in block.operations
                 if o.op_type == "conv" and o.weight.val is not None and tuple(o.weight.val.shape) == (384, 80, 3))
    seen, stack = set(), [first.x.op]
    while stack:
        o = stack.pop()
        if o is None or id(o) in seen:
            continue
        seen.add(id(o))
        for v in o.inputs.values():
            for x in (v if isinstance(v, (list, tuple)) else [v]):
                if hasattr(x, "op"):
                    stack.append(x.op)
    return seen


def in_fp16(op):
    if "front" not in cache:
        cache["front"] = front_end_ops(op)
    return id(op) not in cache["front"]


ml = ct.convert(traced, inputs=[ct.TensorType(name="audio", shape=(1, N_SAMPLES), dtype=np.float32)],
                outputs=[ct.TensorType(name="probability", dtype=np.float32)],
                convert_to="mlprogram", minimum_deployment_target=ct.target.macOS15,
                compute_precision=ct.transform.FP16ComputePrecision(op_selector=in_fp16),
                compute_units=ct.ComputeUnit.ALL)
print("fp32 ops in the front end:", len(cache["front"]))
ml = cto.palettize_weights(ml, cto.OptimizationConfig(global_config=cto.OpPalettizerConfig(
    mode="kmeans", nbits=8, granularity="per_grouped_channel", group_size=16)))
ml.short_description = ("Smart Turn v3.2 (Pipecat, BSD-2-Clause): probability that the speaker's turn is complete. "
                        "Input: the last 8 s of 16 kHz mono audio, zero-padded at the front.")
ml.license = "BSD-2-Clause, Copyright (c) 2024-2025, Daily"
ml.save(out)
