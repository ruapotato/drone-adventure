"""Voice every spoken line of Drone Adventure with Zonos (local TTS), one reference voice per character.

    ~/.venvs/zonos/bin/python tools/voice/generate.py
        [--tier 1 2 3] [--speaker NAME ...] [--only ID ...] [--src PREFIX ...] [--force] [--retry-weak]
        [--tries 6] [--batch 3] [--lead-in] [--part i/n] [--minutes M] [--asr auto|cuda|cpu] [--dry]

Adapted from Kernel of Truth's production/tools/voice_episode.py (same engine, same checks).

- Lines come from tools/voice/lines.json (written by tools/voice/export_lines.gd).
- The voice comes from tools/voice/refs/<ref>.wav, the casting from tools/voice/cast.json: per speaker
  a reference, a default delivery (emotion, speaking rate, pitch range), how far a line's mood may move
  it ("range"), and an optional ffmpeg effect chain baked into the file ("fx": the Glonk, the racers).
  Optional per speaker: "resay" {line as written: the words to speak and check instead} (sound effects, odd
  numbers: the game still shows the line as written), "say" {line as written: how to spell it for the engine} (Harold's grunts; "Okay... | Testing." gives
  a line whose first word the engine fluffs a one-word lead-in, which is cut off the take),
  "check": false (wordless voices: no clarity check, only "something was said, and not for too long").
- Every take is FINISHED first (effect chain, trim, loudness, Ogg) and then judged as the player will
  hear it, by tools/voice/clarity.py (its header explains the check): every word heard, Whisper sure
  of the words, a speaking pace under the ceiling, and still understood under noise and, for anything
  that can come over the radio, through the radio band. A take that fails is tried again with a new
  seed; from the third try the delivery is slowed a little, and more from the fifth; a take that has
  every word but is hurried is time-stretched (pitch kept) to just under the pace ceiling. The best take is
  kept. A line with no passing take after --tries is NOT shipped: no file is written, the game shows
  that line as text only, and report.json lists it under "weak" with the reasons and what was heard.
- Output: voice/<speaker>/<id>.ogg, mono Ogg Vorbis, 32 kHz, about 72 kbit/s, loudness-normalised
  (-18 LUFS; peaks over -1.5 dBFS are limited, not the whole line turned down), silence trimmed. tools/voice/report.json has every line's numbers.
- Resumable: lines that already have a file are skipped, and so are lines already marked weak
  (--retry-weak tries those again with fresh seeds). --minutes stops cleanly after that long.
  Several copies can run at once on different speakers (the report is merged under a lock).
- After a run, let Godot import the new files:  ./godot.linuxbsd.editor.x86_64 --headless --import

Everything runs on this machine. Nothing is sent anywhere.
"""
import argparse, difflib, fcntl, hashlib, json, os, re, shutil, subprocess, sys, tempfile, time
os.environ.setdefault('HF_HUB_OFFLINE', '1')       # the models are already on disk: never call out

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
ap = argparse.ArgumentParser()
ap.add_argument('--lines', default=os.path.join(HERE, 'lines.json'))
ap.add_argument('--cast', default=os.path.join(HERE, 'cast.json'))
ap.add_argument('--refs', default=os.path.join(HERE, 'refs'))
ap.add_argument('--out', default=os.path.join(ROOT, 'voice'))
ap.add_argument('--report', default=os.path.join(HERE, 'report.json'))
ap.add_argument('--tier', nargs='*', type=int, default=[]); ap.add_argument('--only', nargs='*', default=[])
ap.add_argument('--speaker', nargs='*', default=[]); ap.add_argument('--not-speaker', nargs='*', default=[])
ap.add_argument('--force', action='store_true'); ap.add_argument('--retry-weak', action='store_true')
ap.add_argument('--src', nargs='*', default=[], help="only lines whose source starts with one of these ('story/', 'town/')")
ap.add_argument('--part', default='', help="i/n: only every n-th line, to share the work between n copies ('1/4' ... '4/4')")
ap.add_argument('--tries', type=int, default=6)
ap.add_argument('--lead-in', action='store_true', help='give every take a one-word run-up ("Okay..."), cut off afterwards: for lines whose first word keeps getting swallowed')
ap.add_argument('--batch', type=int, default=3, help='takes made per pass of the engine (they cost little more than one)')
ap.add_argument('--minutes', type=float, default=0.0, help='stop cleanly after this many minutes (0 = run to the end)')
ap.add_argument('--verbose', action='store_true', help='print every take and why it failed')
ap.add_argument('--dry', action='store_true', help='list what would be voiced, and the spoken text, without loading the model')
ap.add_argument('--asr', default='auto', choices=['auto', 'cuda', 'cpu'], help='where Whisper runs (auto: the GPU if cuDNN is found, about 10x faster)')
ap.add_argument('--keep-wav', default='', help='also keep the unprocessed takes (wav) in this directory')
args = ap.parse_args()

FFMPEG = shutil.which('ffmpeg')
if not FFMPEG:
    sys.exit('ffmpeg not found: it is needed to write the .ogg files (apt install ffmpeg).')

OUT_SR = 32000
BITRATE = '72k'
TARGET_LUFS = -18.0
PEAK = 10 ** (-1.5 / 20)

#               happy sad  disg fear surp angr othr neut
EMO = {
 'neutral':   [.05, .05, .05, .05, .05, .05, .10, .90],
 'happy':     [.85, .02, .02, .02, .25, .02, .10, .15],
 'sad':       [.02, .85, .02, .10, .02, .02, .10, .20],
 'bored':     [.02, .45, .05, .02, .02, .05, .10, .60],
 'fear':      [.02, .15, .02, .85, .30, .02, .10, .05],
 'surprise':  [.15, .02, .02, .20, .90, .02, .10, .15],
 'anger':     [.02, .05, .20, .05, .10, .85, .10, .05],
 'warm':      [.45, .05, .02, .02, .05, .02, .10, .50],
 'excited':   [.70, .02, .02, .02, .60, .02, .10, .05],
 'curious':   [.25, .02, .02, .05, .45, .02, .15, .45],
 'disgust':   [.02, .05, .85, .02, .10, .15, .10, .10],
}
# A line's mood (lines.json "how", inferred from its punctuation): emotion, change in speaking rate,
# pitch range. A speaker's "range" (0..1, cast.json) says how far the mood moves them off their default.
# Excitement goes into the pitch, hardly into the pace: hurried lines were the slurred ones.
MOOD = {
 'shouting': ('excited', 0.4, 95), 'excited': ('excited', 0.3, 85), 'cheerful': ('happy', 0.0, 70),
 'curious': ('curious', 0.0, 65), 'wondering': ('curious', -1.0, 55), 'stunned': ('surprise', -1.5, 50),
 'small': ('sad', -1.5, 18),          # a line written all in lower case (Gumbert, beaten): always applied in full
}

def style(cast, how):
    """-> (emotion vector, speaking rate, pitch std) for a speaker's line."""
    emo, rate, pstd = cast.get('style', ['neutral', 14, 40])
    vec = list(EMO[emo]); k = float(cast.get('range', 0.6))
    if how == 'small': k = 1.0
    if how in MOOD and k > 0:
        m_emo, d_rate, m_pstd = MOOD[how]
        vec = [a + (b - a) * k for a, b in zip(vec, EMO[m_emo])]
        rate = rate + d_rate * k; pstd = pstd + (m_pstd - pstd) * k
    return vec, float(rate), float(pstd)

# ---- the words Zonos is given ---------------------------------------------------------------------
KEEP_CAPS = {'TV', 'US', 'LED', 'UFO', 'OK', 'VTX', 'ESC', 'I', 'A'}
WORDS = [(r'\bkzzt\b', ''), (r'\bZzz\b\.?', ''), (r'\bWOOOO\b', 'Woohoo'), (r'\bPCHOO\b', 'pew'),
         (r'(\d) ?cm\b', r'\1 centimetres'), (r'(\d) m\b', r'\1 metres'), (r'(\d) ?s\b', r'\1 seconds'),
         (r'(\d) ?%', r'\1 percent'), (r'\bx (\d)', r'times \1'), (r'#(\d)', r'number \1'), (r' & ', ' and '),
         (r'\b1st\b', 'first'), (r'\s+-\s*', ', '), (r'[()"]', ''), (r"([.!?,])'", r'\1'), (r"(^|\s)'(\w)", r'\1\2'), (r"(\w)'([\s.,!?]|$)", r'\1\2'),
         (r'\bDr\.', 'Doctor'), (r'\bProf\.', 'Professor'), (r'\bVTX\b', 'V T X'), (r'\bUFOs\b', 'U F Oze'), (r"\bUFO('S|\b)", r'U F O\1'), (r"O'S\b", "O's"),
         (r'\bESC\b', 'E S C'), (r'\bLEDs\b', 'L E Dees'), (r'\bLED\b', 'L E D'), (r'\bTVs?\b', 'T V'), (r'\bUS Mail\b', 'U S Mail'), (r'\bOK\b', 'okay'),
         (r"fishin\b", "fishing"), (r"\bB+Z+T\b\.?", "Bzzt!"), (r"\bB+Z+\b", "Bzz")]
def speak_text(t):
    """The text as it should be SAID: no shouting capitals, units and symbols written out."""
    def uncap(m):
        w = m.group(0)
        return w if w.split("'")[0] in KEEP_CAPS or len(w) < 2 else w.lower()
    for pat, rep in WORDS[:4]: t = re.sub(pat, rep, t)
    t = re.sub(r"\b[A-Z][A-Z']+\b", uncap, t)
    for pat, rep in WORDS[4:]: t = re.sub(pat, rep, t)
    t = re.sub(r"\bi\b", 'I', t)
    t = re.sub(r'\.{3,}', '... ', t)
    t = re.sub(r'\s+', ' ', t).strip(' ,')
    t = re.sub(r'^[.\s]+', '', t)
    t = re.sub(r'(^|[.!?]\s+)([a-z])', lambda m: m.group(1) + m.group(2).upper(), t)
    return t

# How the ENGINE is given a word it otherwise mangles. The check still listens for the word as written.
ENGINE = [(r"\bUmpqua\b", "Ump-kwah"), (r"\bGlonk\b", "Glonk")]
def engine_text(t):
    for pat, rep in ENGINE: t = re.sub(pat, rep, t)
    return t

# ---- judging a take -------------------------------------------------------------------------------
sys.path.insert(0, HERE); sys.dont_write_bytecode = True
import clarity
from clarity import norm, score
def last_word(t):
    ws = re.findall(r"[A-Za-z0-9']+", t)
    return norm(ws[-1]) if ws else ''

# ---- the work list --------------------------------------------------------------------------------
lines = json.load(open(args.lines))
cast_all = json.load(open(args.cast))['speakers']
if args.tier: lines = [l for l in lines if l['tier'] in args.tier]
if args.only: lines = [l for l in lines if l['id'] in args.only]
if args.speaker: lines = [l for l in lines if l['speaker'] in args.speaker]
if args.not_speaker: lines = [l for l in lines if l['speaker'] not in args.not_speaker]
if args.src: lines = [l for l in lines if l['src'].startswith(tuple(args.src))]
if args.part:
    pi, pn = [int(x) for x in args.part.split('/')]
    lines = [l for l in lines if int(l['id'][:6], 16) % pn == pi - 1]
lines.sort(key=lambda l: l['tier'])                      # the story first (stable: file order within a tier)
missing = sorted({l['speaker'] for l in lines if l['speaker'] not in cast_all})
if missing and not args.dry: sys.exit('no casting for: %s (add them to %s)' % (', '.join(missing), args.cast))
report = json.load(open(args.report)) if os.path.exists(args.report) else {}
mine = {}                                             # what this run adds to the report
def save_report():
    """Merge this run's entries into the report file (other copies may be writing theirs)."""
    with open(args.report + '.lock', 'w') as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        cur = json.load(open(args.report)) if os.path.exists(args.report) else {}
        cur.update(mine)
        tmp = args.report + '.tmp%d' % os.getpid()
        json.dump(cur, open(tmp, 'w'), indent=1, sort_keys=True); os.replace(tmp, args.report)
    return cur
def ogg_path(l): return os.path.join(args.out, l['speaker'], l['id'] + '.ogg')
def is_weak(l): return report.get(l['id'], {}).get('status') == 'weak'
todo = [l for l in lines if args.force or not (os.path.exists(ogg_path(l)) or (is_weak(l) and not args.retry_weak))]
print('%d lines, %d already voiced, %d marked weak, %d to voice' % (
    len(lines), sum(os.path.exists(ogg_path(l)) for l in lines), sum(is_weak(l) and not os.path.exists(ogg_path(l)) for l in lines), len(todo)), flush=True)
if args.dry:
    for l in todo: print('%s %-12s %-9s %s' % (l['id'], l['speaker'], l['how'], speak_text(l['text'])))
    sys.exit(0)
if not todo: sys.exit(0)

import torch, torchaudio
from zonos.model import Zonos
from zonos.conditioning import make_cond_dict
from zonos.speaker_cloning import SpeakerEmbeddingLDA

dev = 'cuda'
model = Zonos.from_pretrained('Zyphra/Zonos-v0.1-transformer', device=dev)
def _prefill(self, prefix_hidden_states, input_ids, inference_params, cfg_scale):
    # zonos 0.1.0 expands input_ids here, which only works for one take at a time; repeat does for a batch.
    input_ids = input_ids.repeat(prefix_hidden_states.shape[0] // input_ids.shape[0], 1, 1)
    hidden_states = torch.cat([prefix_hidden_states, self.embed_codes(input_ids)], dim=1)
    return self._compute_logits(hidden_states, inference_params, cfg_scale)
Zonos._prefill = _prefill
asr = clarity.load_asr(args.asr)
# Names Whisper would otherwise spell its own way (it only biases the spelling).
HINT = clarity.HINT
lda = SpeakerEmbeddingLDA(device='cpu')
spk_cache = {}
def speaker(ref):
    if ref not in spk_cache:
        w, sr = torchaudio.load(os.path.join(args.refs, ref))
        _, emb = lda(w.to('cpu'), sr)              # CPU: avoids the two-devices bug (fairy_voice.py)
        spk_cache[ref] = emb.unsqueeze(0).bfloat16().to(dev)
    return spk_cache[ref]

# ---- ends and gaps -------------------------------------------------------------------------------
# Zonos tends to stop mid-way through the last word. So every line is voiced with a throwaway tail
# ("... and so on."), and Whisper's word timings cut the take just after the real last word.
# Lines of one or two words are voiced alone: the tail trick swallows them.
TAIL = ' ... and so on.'
def gen_text(t, tail):
    t = t.strip()
    t = t if t[-1] in '.!?' else t + '.'
    return t + TAIL if tail else t

def transcribe(path, **kw):
    segs, _ = asr.transcribe(path, language='en', beam_size=1, initial_prompt=HINT, condition_on_previous_text=False, **kw)
    return list(segs)

def cut_take(audio, path, want, lead=''):
    words = [w for sg in transcribe(path, word_timestamps=True) for w in sg.words]
    clean = [re.sub(r"[^a-z']", '', w.word.lower()) for w in words]
    idx = None
    for k in range(len(clean) - 3, -1, -1):          # last "and so on"
        if clean[k:k + 3] == ['and', 'so', 'on']: idx = k; break
    n_want = len(re.findall(r"[A-Za-z0-9']+", want))
    if idx is None:                                  # no tail heard: keep everything said
        idx = len(words)
    keep = words[:idx]
    if not keep: return audio
    # Whisper's word END times run early, so never cut on them. Cut on the audio instead: find the
    # pause the "..." puts between the real line and the tail, and cut inside it, after the last
    # word has fully died away.
    blk = int(SR * 0.01); mono = audio.abs().mean(0); nb = mono.shape[-1] // blk
    rms = mono[:nb * blk].reshape(nb, blk).pow(2).mean(1).sqrt()
    gate = max(1e-4, float(rms.max()) * 0.05)
    quiet = (rms < gate).tolist()
    lo = int(keep[-1].start / 0.01)                       # search from the start of the last word...
    hi = int(words[idx].start / 0.01) + 15 if idx < len(words) else nb   # ...to just into the tail
    hi = min(hi, nb)
    # The "..." pause is the quiet run that ends CLOSEST to where the tail begins (not the longest one:
    # a dramatic pause before the final word would otherwise win, and the final word would be cut off).
    runs, run = [], None
    for i in range(lo, hi):
        if quiet[i]: run = (run[0], i) if run else (i, i)
        else:
            if run: runs.append(run)
            run = None
    if run: runs.append(run)
    tail_at = int(words[idx].start / 0.01) if idx < len(words) else None
    runs = [r for r in runs if r[1] - r[0] >= 3]          # >= 30 ms
    if tail_at is not None and runs:
        r = min(runs, key=lambda r: abs(r[1] - tail_at))   # the pause right before the tail
        end = min(r[0] * 0.01 + 0.16, (r[1] + 1) * 0.01 - 0.01)
    elif idx >= len(words):                               # no tail heard: speech runs to the end
        voiced = [i for i in range(nb) if not quiet[i]]
        end = (voiced[-1] + 1) * 0.01 + 0.16 if voiced else nb * 0.01
    else:                                                 # no pause at all: cut at the quietest point
        k = min(range(lo, hi), key=lambda i: rms[i]); end = k * 0.01
    # Start by SOUND too: a stretched or made-up first word may not be transcribed at all.
    first_voiced = next((i for i in range(nb) if not quiet[i]), 0)
    start = max(0.0, min(first_voiced * 0.01 - 0.05, keep[0].start - 0.06))
    if lead:
        # A lead-in word ("Okay... | Testing.") gives the engine a run-up, for lines whose first word it
        # keeps fluffing. Cut it off: start in the quietest spot between it and the line's first word.
        j = next((k for k in range(min(3, len(clean))) if clean[k] == lead), None)
        if j is None or j + 1 >= len(keep): return audio[:, :0]          # no lead-in heard: not a usable take
        a0 = int(words[j].start / 0.01) + 8; a1 = max(a0 + 1, int(words[j + 1].start / 0.01) + 3)
        k = min(range(a0, min(a1, nb)), key=lambda i: rms[i]) if a0 < nb else a0
        start = k * 0.01
    a = audio[:, int(start * SR):int(end * SR)].clone()
    a = squeeze_silence(a)
    n = min(int(SR * 0.04), a.shape[-1] // 4)        # soft fade-out, short fade-in
    if n > 1: a[:, -n:] *= torch.linspace(1, 0, n)
    m = min(int(SR * 0.01), a.shape[-1] // 4)
    if m > 1: a[:, :m] *= torch.linspace(0, 1, m)
    return a

def end_level(a):
    """Loudness of the last 60-160 ms relative to the take's peak: high means the last word was chopped."""
    blk = int(SR * 0.02); mono = a.abs().mean(0); nb = mono.shape[-1] // blk
    if nb < 10: return 0.0
    rms = mono[:nb * blk].reshape(nb, blk).pow(2).mean(1).sqrt()
    return float(rms[-8:-3].max() / (rms.max() + 1e-9))

def squeeze_silence(a, longest=0.45, keep=0.3):
    # Shorten any pause inside a take longer than `longest` s down to `keep` s.
    blk = int(SR * 0.02); mono = a.abs().mean(0); nb = mono.shape[-1] // blk
    if nb < 3: return a
    rms = mono[:nb * blk].reshape(nb, blk).pow(2).mean(1).sqrt()
    quiet = (rms < max(1e-4, float(rms.max()) * 0.04)).tolist()
    pieces, i, cur = [], 0, 0
    while i < nb:
        if quiet[i]:
            j = i
            while j < nb and quiet[j]: j += 1
            if (j - i) * 0.02 > longest and i > 0 and j < nb:
                cut_a = i * blk + int(SR * keep / 2); cut_b = j * blk - int(SR * keep / 2)
                pieces.append(a[:, cur:cut_a]); cur = cut_b
            i = j
        else:
            i += 1
    pieces.append(a[:, cur:])
    return torch.cat(pieces, dim=-1)

# ---- finishing: effect, trim, loudness, Ogg Vorbis -----------------------------------------------
def run(cmd):
    r = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    if r.returncode: raise RuntimeError('ffmpeg failed: %s\n%s' % (' '.join(cmd), r.stderr.decode()[-600:]))

def trim(a, sr, pad=0.03):
    """Cut the silence off both ends (keeps `pad` s of air)."""
    blk = int(sr * 0.01); mono = a.abs().mean(0); nb = mono.shape[-1] // blk
    if nb < 3: return a
    rms = mono[:nb * blk].reshape(nb, blk).pow(2).mean(1).sqrt()
    loud = (rms > max(1e-4, float(rms.max()) * 0.03)).nonzero().flatten()
    if len(loud) == 0: return a
    s = max(0, int(loud[0]) * blk - int(sr * pad)); e = min(a.shape[-1], (int(loud[-1]) + 1) * blk + int(sr * pad * 3))
    return a[:, s:e]

def drop_click(a, sr):
    """A take sometimes opens with a click or two: under 100 ms of sound, then a quarter of a second or
    more of nothing, then the line. Cut them off (the first-word check makes sure it was not a word)."""
    blk = int(sr * 0.01); mono = a.abs().mean(0); nb = mono.shape[-1] // blk
    if nb < 60: return a
    rms = mono[:nb * blk].reshape(nb, blk).pow(2).mean(1).sqrt()
    quiet = (rms < max(1e-4, float(rms.max()) * 0.03)).tolist()
    i, loud = 0, 0
    while i < min(30, nb):                               # the first long gap that starts in the first 0.3 s
        if not quiet[i]:
            loud += 1; i += 1; continue
        j = i
        while j < nb and quiet[j]: j += 1
        if j - i >= 25 and j < nb:
            return a[:, max(0, j * blk - int(sr * 0.04)):] if 0 < loud <= 10 else a
        i = j
    return a

def loudness_gain(a, sr):
    """The gain that brings a take to TARGET_LUFS (it may push peaks over PEAK: finish() limits those)."""
    try:
        lufs = float(torchaudio.functional.loudness(a, sr))
    except Exception:
        lufs = float('nan')
    if lufs != lufs or lufs < -70:                          # too short to measure: by RMS
        rms = float(a.pow(2).mean().sqrt()) + 1e-9
        lufs = 20 * torch.log10(torch.tensor(rms)).item() - 0.7
    return 10 ** ((TARGET_LUFS - lufs) / 20)

def finish(takes, fx, dest, tmpdir):
    """takes: [wav paths] (more than one = a crowd, mixed). Writes dest (.ogg). Returns seconds."""
    mixed = os.path.join(tmpdir, 'mix.wav')
    if len(takes) > 1:
        cmd = [FFMPEG, '-y', '-v', 'error']
        for i, t in enumerate(takes): cmd += ['-i', t]
        delays = ''.join('[%d:a]adelay=%d[d%d];' % (i, 70 * i, i) for i in range(len(takes)))
        cmd += ['-filter_complex', delays + ''.join('[d%d]' % i for i in range(len(takes))) +
                'amix=inputs=%d:duration=longest:normalize=0%s' % (len(takes), (',' + fx) if fx else ''), '-ac', '1', mixed]
        run(cmd)
    elif fx:
        run([FFMPEG, '-y', '-v', 'error', '-i', takes[0], '-af', fx, '-ac', '1', mixed])
    else:
        mixed = takes[0]
    a, sr = torchaudio.load(mixed)
    if float(a.abs().max()) < 1e-3:
        raise RuntimeError('the effect chain produced silence: %s' % fx)      # (it has happened: the Glonk chain, first pass)
    a = trim(a.mean(0, keepdim=True), sr)
    a = drop_click(a, sr)
    a = a * loudness_gain(a, sr)
    # Every line at the same loudness: a take with one loud burst (they often start with one) used to be
    # turned DOWN until the burst fitted, and came out 3-10 dB quieter than the rest. Now the burst is
    # limited instead (a look-ahead limiter touches only the few peaks over the ceiling).
    over = float(a.abs().max()) / PEAK
    limit = ['-af', 'alimiter=limit=%.3f:attack=3:release=60:level=false' % PEAK] if over > 1.0 else []
    if over > 4.0: a = a * (4.0 / over)                    # more than 12 dB over: something is wrong with the take; stay sane
    norm_wav = os.path.join(tmpdir, 'norm.wav'); torchaudio.save(norm_wav, a, sr, encoding='PCM_F', bits_per_sample=32)
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    run([FFMPEG, '-y', '-v', 'error', '-i', norm_wav] + limit + ['-ac', '1', '-ar', str(OUT_SR), '-c:a', 'libvorbis', '-b:a', BITRATE, dest])
    return a.shape[-1] / sr

# ---- one line in one voice ------------------------------------------------------------------------
SR = model.autoencoder.sampling_rate
SLOWER = [1.0, 1.0, 0.94, 0.94, 0.88, 0.88, 0.84, 0.84, 0.8]      # the delivery, try by try
def seed_of(line_id, voice, t, extra=0):
    return 1000 + 97 * t + extra + int(hashlib.md5((line_id + voice).encode()).hexdigest()[:6], 16) % 9973

def on_air(l, cast):
    """Can this line come over the radio? Story, quest and boss dialogue does whenever the speaker is not beside you."""
    return bool(l.get('radio')) or bool(cast.get('radio')) or l['src'].startswith(('story/', 'quests/', 'bosses/'))

def voice_line(l, cast, spoken, dest_wav, dest_ogg, tmpdir, first_try=0, fx='', engine=None):
    """Tries until a take passes. -> (passed, measurements, tries); the best take is at dest_wav (dry) and
    dest_ogg (finished, with fx: for a crowd member that is only what was judged)."""
    vec, rate, pstd = style(cast, l['how'])
    check = cast.get('check', True)
    tail = check and len(re.findall(r"[A-Za-z0-9']+", spoken)) > 2
    best = None
    lead = ''
    if engine and ' | ' in engine:                         # "Okay... | Testing. Anybody?": lead-in, cut off afterwards
        lead = re.sub(r"[^a-z']", '', engine.split(' | ')[0].lower()); engine = engine.replace(' | ', ' ')
    def takes():
        """Candidate takes, a batch at a time (one pass of the engine makes args.batch of them, each its own
        sampling and, from the third, a slower delivery). -> (try number, raw audio)"""
        t = first_try
        while t < first_try + args.tries:
            nb = min(args.batch, first_try + args.tries - t)
            torch.manual_seed(seed_of(l['id'], cast['ref'], t))
            said = gen_text(engine or spoken, tail)
            pcs = [model.prepare_conditioning(make_cond_dict(text=said, speaker=speaker(cast['ref']), language='en-us', emotion=vec,
                   speaking_rate=rate * SLOWER[min(t + k, len(SLOWER) - 1)], pitch_std=pstd, device=dev)) for k in range(nb)]
            pc = torch.cat([p[0:1] for p in pcs] + [p[1:2] for p in pcs])
            # A cap on the length (86 tokens = 1 s): a take that never finds its end is a bad take anyway.
            codes = model.generate(pc, batch_size=nb, progress_bar=False, max_new_tokens=int(86 * min(30.0, 3.0 + len(said) / 8.0)))
            for k in range(nb):
                c = codes[k:k + 1]
                live = (c[0] != 0).any(0).nonzero().flatten()          # a take that ended early is padded with code 0
                if len(live) == 0: continue
                c = c[..., :int(live[-1]) + 1]
                yield t + k, model.autoencoder.decode(c).cpu()[0]
            t += nb
    t = first_try
    for t, raw in takes():
        tmp = os.path.join(tmpdir, 'cand.wav'); torchaudio.save(tmp, raw, SR)
        audio = cut_take(raw, tmp, spoken, lead) if check else trim(raw, SR)
        torchaudio.save(tmp, audio, SR)
        cand = os.path.join(tmpdir, 'cand.ogg')
        if audio.shape[-1] < SR * 0.2: continue                              # nothing was said
        try:
            finish([tmp], fx, cand, tmpdir)
        except RuntimeError as e:
            if 'silence' in str(e): raise
            continue
        if not check:
            # A wordless voice (Harold): any take that made a sound of a sensible length. Prefer the one
            # Whisper thinks is closest to the syllables asked for, so a take of babble does not win.
            secs = audio.shape[-1] / SR
            heard = ' '.join(x.text.strip() for x in transcribe(tmp))
            want = engine or spoken
            q = score(want, heard) - (0.5 if secs > 1.2 + 0.55 * len(want.split()) else 0.0)
            m = {'clean': round(score(want, heard), 3), 'heard': heard, 'secs': round(secs, 2), 'why': [], 'ok': True, 'unchecked': True}
        else:
            m = clarity.judge(asr, cand, spoken, radio=on_air(l, cast), hint=HINT, tmpdir=tmpdir)
            tempo = 1.0
            while m['why'] and all(w.startswith('too fast') for w in m['why']) and tempo > 0.8:
                # Every word is there, it is only hurried (some voices ignore the engine's pace): stretch the
                # take (pitch kept, at most 20 %) to under the ceiling and listen again. Twice if need be:
                # stretching also turns short gaps into pauses, which do not count as speaking time.
                tempo = max(0.8, tempo * clarity.MAX_SYL_S * 0.92 / m['syl_s'])
                finish([tmp], 'rubberband=tempo=%.3f' % tempo + (',' + fx if fx else ''), cand, tmpdir)
                m = clarity.judge(asr, cand, spoken, radio=on_air(l, cast), hint=HINT, tmpdir=tmpdir)
                m['stretched'] = round(tempo, 3)
            el = end_level(audio)
            heard = m['heard']
            if lead and clarity.words(heard)[:1] == clarity.words(lead): m['why'].append('lead-in left in')
            tail_heard = norm(' '.join(heard.split()[-3:])); lw = last_word(spoken)   # 'super user' = 'superuser'
            if not (tail_heard.endswith(lw) or difflib.SequenceMatcher(None, tail_heard[-len(lw):], lw).ratio() >= 0.6):
                m['why'].append('last word missing')
            if el > 0.2 and audio.shape[-1] > SR * 1.2: m['why'].append('cut off at the end')
            m['ok'] = not m['why']
            q = clarity.quality(m) - 0.3 * len([w for w in m['why'] if w.startswith(('last word', 'cut off'))])
        m['rate'] = round(rate * SLOWER[min(t, len(SLOWER) - 1)], 2)
        if args.verbose: print("   try %d rate %.1f: %s | %s" % (t + 1, m["rate"], "; ".join(m["why"]) or "ok", m.get("heard", "")[:90]), flush=True)
        if best is None or (m['ok'], q) > (best[0]['ok'], best[1]):
            best = (m, q, t + 1); shutil.copyfile(tmp, dest_wav); shutil.copyfile(cand, dest_ogg)
        if m['ok'] and (check or q >= 0.6): break
    if best is None: return False, {'why': ['nothing was said'], 'heard': '', 'clean': 0.0}, args.tries
    return best[0]['ok'], best[0], t + 1 - first_try

KEEP = ('clean', 'listen', 'syl_s', 'wps', 'lost', 'low', 'lost_listen', 'heard_listen', 'rate', 'unchecked', 'stretched')
t0 = time.time(); made = weak = 0
tmpdir = tempfile.mkdtemp(prefix='voicegen_')
if args.keep_wav: os.makedirs(args.keep_wav, exist_ok=True)
try:
    for i, l in enumerate(todo, 1):
        if args.minutes and time.time() - t0 > args.minutes * 60:
            print('time is up (%.0f min): %d lines left. Run the same command again to carry on.' % (args.minutes, len(todo) - i + 1)); break
        cast = cast_all[l['speaker']]
        spoken = speak_text(l['text'])
        # "resay": a line the engine cannot say as written (a sound effect, an odd number) is spoken, and
        # checked, in these words instead. The game still shows the line as written.
        if cast.get('resay', {}).get(l['text']): spoken = speak_text(cast['resay'][l['text']])
        engine = cast.get('say', {}).get(l['text']) or engine_text(spoken)   # "say": this line, spelled for the engine
        if args.lead_in and cast.get('check', True) and ' | ' not in engine and len(spoken.split()) > 2: engine = 'Okay... | ' + engine
        first_try = report.get(l['id'], {}).get('tries_total', 0) if args.retry_weak else 0
        voices = cast.get('mix') or [l['speaker']]            # a crowd is several voices at once
        crowd = len(voices) > 1
        takes, heard_all, why_all, tries, m = [], [], [], 0, {}
        cand_ogg = os.path.join(tmpdir, 'best.ogg')
        for v in voices:
            c = dict(cast_all[v], style=cast.get('style', cast_all[v].get('style')), range=cast.get('range', 0.6)) if crowd else cast
            w = os.path.join(tmpdir, 'take_%s.wav' % v)
            ok1, m, n = voice_line(l, c, spoken, w, cand_ogg, tmpdir, first_try, '' if crowd else cast.get('fx', ''), engine)
            heard_all.append(m.get('heard', '')); tries = max(tries, n)
            if not ok1:
                why_all += m.get('why', [])
                if crowd: continue                                       # a crowd goes on without the one who fluffed it
            takes.append(w)
        ok = bool(takes) and not (crowd and len(takes) < 2) and (crowd or not why_all)
        secs = 0.0
        if ok and crowd:
            # Each voice passed alone; the mix is what ships, and it must still be followed.
            finish(takes, cast.get('fx', ''), cand_ogg, tmpdir)
            m = clarity.judge(asr, cand_ogg, spoken, radio=on_air(l, cast), hint=HINT, tmpdir=tmpdir)
            lost = clarity.content(m['lost'])
            why_all = ['the crowd loses: ' + ' '.join(lost)] if len(lost) > m['n'] // 8 or m['clean'] < 0.85 else []
            ok = not why_all
        if ok:
            os.makedirs(os.path.dirname(ogg_path(l)), exist_ok=True)
            shutil.copyfile(cand_ogg, ogg_path(l)); made += 1
            a, sr = torchaudio.load(cand_ogg); secs = a.shape[-1] / sr
            if args.keep_wav: shutil.copyfile(takes[0], os.path.join(args.keep_wav, l['id'] + '.wav'))
        else:
            weak += 1
            if os.path.exists(ogg_path(l)): os.remove(ogg_path(l))          # --force on a line that got worse
            if os.path.exists(ogg_path(l) + '.import'): os.remove(ogg_path(l) + '.import')
        e = {'speaker': l['speaker'], 'text': l['text'], 'spoken': spoken, 'how': l['how'], 'tier': l['tier'], 'src': l['src'],
             'status': 'ok' if ok else 'weak', 'score': m.get('clean', 0.0), 'tries': tries, 'radio': on_air(l, cast),
             'tries_total': first_try + tries, 'heard': ' | '.join(heard_all), 'secs': round(secs, 2), 'why': why_all}
        e.update({k: m[k] for k in KEEP if k in m})
        mine[l['id']] = e
        print('[%d/%d] %s %-12s %-9s %.2f/%.2f %4.1f syl/s %4.1fs x%d%s' % (i, len(todo), l['id'], l['speaker'], l['how'] or '-', m.get('clean', 0), m.get('listen', 0),
              m.get('syl_s', 0), secs, tries, '' if ok else '   <-- weak, not shipped: ' + '; '.join(why_all) + ' | ' + ' | '.join(heard_all)), flush=True)
        if i % 10 == 0 or not ok: save_report()
finally:
    report = save_report()
    shutil.rmtree(tmpdir, ignore_errors=True)
all_lines = json.load(open(args.lines))
have = sum(os.path.exists(ogg_path(l)) for l in all_lines)
bad = [l['id'] for l in all_lines if report.get(l['id'], {}).get('status') == 'weak' and not os.path.exists(ogg_path(l))]
print('done in %.1f min: %d voiced, %d weak this run. Overall %d of %d lines have a file; %d weak (text only): %s' % (
    (time.time() - t0) / 60, made, weak, have, len(all_lines), len(bad), ' '.join(bad)))
