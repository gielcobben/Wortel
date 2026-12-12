"""Two synthetic call recordings for scripts/replay-voice-turns.sh --gate-only --smart: the clips of
make_clips.py, trimmed, with pauses between them, as 16 kHz float CAF with an events file and a marks
file beside each (where the pauses mid-thought and the turn ends are).

    python make_recordings.py <clips folder> <out folder>
    scripts/replay-voice-turns.sh <out>/en.caf --gate-only --smart --marks <out>/en-marks.txt
"""
import sys, numpy as np, soundfile as sf
clips, out = sys.argv[1], sys.argv[2]
R = 16000
def clip(name):
    x, sr = sf.read(f"{clips}/{name}.wav", dtype="float32"); assert sr == R
    nz = np.flatnonzero(np.abs(x) > 1e-4)
    return x[nz[0]:nz[-1] + 1]
rng = np.random.default_rng(1)
def make(name, plan, language):
    parts, marks, t = [np.zeros(int(0.5 * R), np.float32)], [], 0.5
    for clipname, gap, kind in plan:
        x = clip(clipname); parts.append(x); t += len(x) / R
        marks.append(f"{t + 0.05:.3f} {'end' if kind == 'end' else 'pause'}   # {clipname}, then {gap} s")
        parts.append(np.zeros(int(gap * R), np.float32)); t += gap
    a = np.concatenate(parts)
    a = a + (rng.standard_normal(len(a)) * 1e-4).astype(np.float32)   # a microphone's floor, about -80 dBFS
    sf.write(f"{out}/{name}.caf", a, R, format="CAF", subtype="FLOAT")
    open(f"{out}/{name}-events.txt", "w").write(
        f"# synthetic\n0.000 setup rate=16000 pause=normal scale=1.00 language={language} bits=32 float\n0.000 buffers seconds=0.100\n")
    open(f"{out}/{name}-marks.txt", "w").write("\n".join(marks) + "\n")
    print(name, f"{len(a)/R:.2f} s")
make("en", [("en_samantha_mid", 0.9, "pause"), ("en_samantha_done", 2.0, "end"),
            ("en_moira_and", 1.2, "pause"), ("en_moira_done", 2.0, "end"),
            ("en_karen_cut", 0.8, "pause"), ("en_karen_question", 2.0, "end"),
            ("en_daniel_filler", 1.0, "pause"), ("en_daniel_done", 2.0, "end"),
            ("en_short_yes", 2.0, "end"), ("en_long_done", 2.5, "end")], "en-US")
make("nl", [("nl_xander_mid", 1.0, "pause"), ("nl_xander_done", 2.0, "end"),
            ("nl_ellen_mid", 0.9, "pause"), ("nl_ellen_done", 2.0, "end"),
            ("nl_xander_cut", 0.8, "pause"), ("nl_xander_done2", 2.5, "end")], "nl-NL")
