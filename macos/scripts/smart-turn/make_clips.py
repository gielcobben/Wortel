"""Test clips for check.py, spoken by macOS's own voices (`say`): finished sentences, the same cut
off, trailing "and then"s and fillers, in English and Dutch, plus silence, noise and a tone.

    python make_clips.py <folder>

Each is 16 kHz mono with 0.3 s before and 0.6 s after, as a voice-activity gate leaves a pause.
Synthetic speech: it says whether the conversion holds, not how the model does on a person.
"""
import subprocess, os, sys
import numpy as np, soundfile as sf
out = sys.argv[1]
os.makedirs(out, exist_ok=True)
def say(voice, text, name):
    aiff = f"{out}/{name}_raw.wav"
    subprocess.run(["say","-v",voice,"-o",aiff,"--data-format=LEI16@16000",text],check=True)
    x, sr = sf.read(aiff, dtype="float32"); assert sr==16000
    os.remove(aiff)
    return x
def save(name, x):
    sf.write(f"{out}/{name}.wav", x.astype(np.float32), 16000, subtype="FLOAT")
sil = lambda s: np.zeros(int(16000*s),np.float32)
clips = [
 # (name, voice, text, cut_fraction or None)
 ("en_samantha_done",  "Samantha", "Can you run the tests and tell me which ones failed.", None),
 ("en_samantha_mid",   "Samantha", "Can you run the tests and tell me which ones", None),
 ("en_daniel_done",    "Daniel",   "I think the build is fine now, so you can merge it.", None),
 ("en_daniel_filler",  "Daniel",   "I was wondering if we could maybe, um, look at the", None),
 ("en_ava_done",       "Ava (Premium)", "Please open the settings window and switch to the voice tab.", None),
 ("en_ava_cut",        "Ava (Premium)", "Please open the settings window and switch to the voice tab.", 0.62),
 ("en_karen_question", "Karen",    "What do you think about renaming that function to something shorter?", None),
 ("en_karen_cut",      "Karen",    "What do you think about renaming that function to something shorter?", 0.55),
 ("en_moira_done",     "Moira",    "Thanks, that is all I needed for now.", None),
 ("en_moira_and",      "Moira",    "First I want to look at the failing test, and then", None),
 ("nl_xander_done",    "Xander (Dutch (Netherlands))", "Kun je de tests draaien en laten zien welke zijn mislukt?", None),
 ("nl_xander_cut",     "Xander (Dutch (Netherlands))", "Kun je de tests draaien en laten zien welke zijn mislukt?", 0.6),
 ("nl_xander_done2",   "Xander (Dutch (Netherlands))", "Dat is genoeg voor nu, dankjewel.", None),
 ("nl_xander_mid",     "Xander (Dutch (Netherlands))", "Ik wil eerst even kijken naar de fout in de, eh, de", None),
 ("nl_ellen_done",     "Ellen",    "Ik denk dat het nu goed werkt, je kunt het samenvoegen.", None),
 ("nl_ellen_mid",      "Ellen",    "Ik denk dat het nu goed werkt, maar misschien moeten we nog", None),
]
for name, voice, text, cut in clips:
    x = say(voice, text, name)
    if cut: x = x[:int(len(x)*cut)]
    # short lead-in silence, and 0.6s trailing silence as the VAD would leave (the pause)
    save(name, np.concatenate([sil(0.3), x, sil(0.6)]))
rng = np.random.default_rng(7)
save("edge_silence", sil(3.0))
save("edge_noise", (rng.standard_normal(16000*3)*0.05).astype(np.float32))
t = np.arange(16000*3)/16000
save("edge_tone", (0.3*np.sin(2*np.pi*440*t)).astype(np.float32))
# long clip over 8 s: two sentences, tests truncation keeping the end
a = say("Samantha","I started by reading through the whole module to understand how the pieces fit together, and it took a while.","l1")
b = say("Samantha","Then I wrote a small test that fails in the way the user described, and I fixed it.","l2")
save("en_long_done", np.concatenate([sil(0.3),a,sil(0.3),b,sil(0.6)]))
save("en_long_cut", np.concatenate([sil(0.3),a,sil(0.3),b[:int(len(b)*0.7)],sil(0.6)]))
# very short
save("en_short_yes", np.concatenate([sil(0.2), say("Samantha","Yes.","s1"), sil(0.6)]))
