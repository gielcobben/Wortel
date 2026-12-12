"""Smart Turn v3.2 rebuilt in plain PyTorch from the official fp32 ONNX weights, plus a log-mel front end
that runs in the graph (so the Core ML model takes raw 16 kHz samples)."""
import numpy as np, torch, torch.nn as nn, torch.nn.functional as F
import onnx
from onnx import numpy_helper

D, H, L, FF = 384, 6, 4, 1536

class Layer(nn.Module):
    def __init__(s):
        super().__init__()
        s.ln1 = nn.LayerNorm(D, eps=1e-5); s.q = nn.Linear(D, D); s.k = nn.Linear(D, D, bias=False)
        s.v = nn.Linear(D, D); s.o = nn.Linear(D, D); s.ln2 = nn.LayerNorm(D, eps=1e-5)
        s.fc1 = nn.Linear(D, FF); s.fc2 = nn.Linear(FF, D)
    def forward(s, x):
        B, T, _ = x.shape
        h = s.ln1(x)
        q = s.q(h).view(B, T, H, D//H).transpose(1, 2)
        k = s.k(h).view(B, T, H, D//H).transpose(1, 2)
        v = s.v(h).view(B, T, H, D//H).transpose(1, 2)
        a = torch.softmax((q * 0.125) @ k.transpose(-1, -2), dim=-1) @ v   # q scaled by head_dim^-0.5, as the export does
        x = x + s.o(a.transpose(1, 2).reshape(B, T, D))
        return x + s.fc2(F.gelu(s.fc1(s.ln2(x))))

class Encoder(nn.Module):
    """input_features [B, 80, 800] -> probability [B, 1]"""
    def __init__(s):
        super().__init__()
        s.conv1 = nn.Conv1d(80, D, 3, padding=1); s.conv2 = nn.Conv1d(D, D, 3, stride=2, padding=1)
        s.pos = nn.Parameter(torch.zeros(400, D)); s.layers = nn.ModuleList([Layer() for _ in range(L)])
        s.ln = nn.LayerNorm(D, eps=1e-5)
        s.pool = nn.Sequential(nn.Linear(D, 256), nn.Tanh(), nn.Linear(256, 1))
        s.cls = nn.Sequential(nn.Linear(D, 256), nn.LayerNorm(256, eps=1e-5), nn.GELU(), nn.Linear(256, 64), nn.GELU(), nn.Linear(64, 1))
    def forward(s, feats):
        x = F.gelu(s.conv1(feats)); x = F.gelu(s.conv2(x)).transpose(1, 2) + s.pos
        for l in s.layers: x = l(x)
        x = s.ln(x)
        w = torch.softmax(s.pool(x), dim=1)
        return torch.sigmoid(s.cls((x * w).sum(1)))

def load_weights(m, onnx_path):
    g = onnx.load(onnx_path).graph
    I = {t.name: torch.from_numpy(numpy_helper.to_array(t).copy()) for t in g.initializer}
    p = "inner."
    m.conv1.weight.data = I[p+"encoder.conv1.weight"]; m.conv1.bias.data = I[p+"encoder.conv1.bias"]
    m.conv2.weight.data = I[p+"encoder.conv2.weight"]; m.conv2.bias.data = I[p+"encoder.conv2.bias"]
    m.pos.data = I[p+"encoder.embed_positions.weight"]
    # the MatMul weights are anonymous "val_N", already [in, out]; take them in graph order
    mm = [n.input[1] for n in g.node if n.op_type == "MatMul" and n.input[1] in I and I[n.input[1]].ndim == 2]
    assert len(mm) == 4*6 + 2, len(mm)
    for i, l in enumerate(m.layers):
        q, k, v, o, f1, f2 = [I[n].t().contiguous() for n in mm[i*6:(i+1)*6]]
        b = p+f"encoder.layers.{i}."
        l.q.weight.data, l.k.weight.data, l.v.weight.data, l.o.weight.data, l.fc1.weight.data, l.fc2.weight.data = q, k, v, o, f1, f2
        l.q.bias.data = I[b+"self_attn.q_proj.bias"]; l.v.bias.data = I[b+"self_attn.v_proj.bias"]; l.o.bias.data = I[b+"self_attn.out_proj.bias"]
        l.fc1.bias.data = I[b+"fc1.bias"]; l.fc2.bias.data = I[b+"fc2.bias"]
        l.ln1.weight.data, l.ln1.bias.data = I[b+"self_attn_layer_norm.weight"], I[b+"self_attn_layer_norm.bias"]
        l.ln2.weight.data, l.ln2.bias.data = I[b+"final_layer_norm.weight"], I[b+"final_layer_norm.bias"]
    m.ln.weight.data, m.ln.bias.data = I[p+"encoder.layer_norm.weight"], I[p+"encoder.layer_norm.bias"]
    m.pool[0].weight.data = I[mm[-2]].t().contiguous(); m.pool[0].bias.data = I[p+"pool_attention.0.bias"]
    m.pool[2].weight.data = I[mm[-1]].t().contiguous(); m.pool[2].bias.data = I[p+"pool_attention.2.bias"]
    m.cls[0].weight.data, m.cls[0].bias.data = I[p+"classifier.0.weight"], I[p+"classifier.0.bias"]
    m.cls[1].weight.data, m.cls[1].bias.data = I[p+"classifier.1.weight"], I[p+"classifier.1.bias"]
    m.cls[3].weight.data, m.cls[3].bias.data = I[p+"classifier.4.weight"], I[p+"classifier.4.bias"]
    m.cls[5].weight.data, m.cls[5].bias.data = I[p+"classifier.6.weight"], I[p+"classifier.6.bias"]
    return m

N_SAMPLES, N_FFT, HOP, N_MELS = 128000, 400, 160, 80

class FrontEnd(nn.Module):
    """Whisper-style log-mel, as WhisperFeatureExtractor(chunk_length=8) with do_normalize=True computes it.
    audio [B, 128000] (already zero-padded at the FRONT to 8 s) -> [B, 80, 800]."""
    def __init__(s, mel_filters, eps_var=1e-7):
        super().__init__()
        win = torch.hann_window(N_FFT, periodic=True).double()
        n = torch.arange(N_FFT).double(); k = torch.arange(N_FFT//2+1).double()
        ang = 2*np.pi*k[:, None]*n[None, :]/N_FFT
        s.register_buffer("cos_k", (win*torch.cos(ang)).float()[:, None, :])
        s.register_buffer("sin_k", (win*torch.sin(ang)).float()[:, None, :])
        s.register_buffer("mel", torch.from_numpy(np.asarray(mel_filters, np.float32)).t().contiguous())  # [80, 201]
        s.eps_var = eps_var
    def forward(s, audio):
        x = audio
        mean = x.mean(dim=1, keepdim=True)
        var = ((x - mean) ** 2).mean(dim=1, keepdim=True)
        x = (x - mean) / torch.sqrt(var + s.eps_var)          # zero mean, unit variance over all 8 s, padding included
        x = F.pad(x.unsqueeze(1), (N_FFT//2, N_FFT//2), mode="reflect")   # torch.stft(center=True)
        re = F.conv1d(x, s.cos_k, stride=HOP); im = F.conv1d(x, s.sin_k, stride=HOP)   # [B, 201, 801]
        p = (re*re + im*im)[:, :, :-1]                       # drop the last frame, as Whisper does
        mel = torch.matmul(s.mel, p)                          # [B, 80, 800]
        lg = torch.log10(torch.clamp(mel, min=1e-10))
        lg = torch.maximum(lg, lg.amax(dim=(1, 2), keepdim=True) - 8.0)
        return (lg + 4.0) / 4.0

class Full(nn.Module):
    def __init__(s, enc, fe):
        super().__init__(); s.fe = fe; s.enc = enc
    def forward(s, audio):
        return s.enc(s.fe(audio))
