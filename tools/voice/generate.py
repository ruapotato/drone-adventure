"""Voice every spoken line of Drone Adventure with Zonos (local TTS), one reference voice per character.

    ~/.venvs/zonos/bin/python tools/voice/generate.py
        [--tier 1 2 3] [--speaker NAME ...] [--only ID ...] [--force] [--retry-weak]
        [--tries 4] [--accept 0.86] [--good 0.94] [--minutes M] [--asr auto|cuda|cpu] [--dry]

Adapted from Kernel of Truth's production/tools/voice_episode.py (same engine, same checks).

- Lines come from tools/voice/lines.json (written by tools/voice/export_lines.gd).
- The voice comes from tools/voice/refs/<ref>.wav, the casting from tools/voice/cast.json: per speaker
  a reference, a default delivery (emotion, speaking rate, pitch range), how far a line's mood may move
  it ("range"), and an optional ffmpeg effect chain baked into the file ("fx": the Glonk, the racers).
- Each take is transcribed back with faster-whisper. If the words don't match it retries with a new
  seed, up to --tries (stopping early at --good), and keeps the closest take. A line whose best take is still below --accept is
  NOT shipped: no file is written, the game shows that line as text only, and report.json lists it
  under "weak" with what Whisper heard.
- Output: voice/<speaker>/<id>.ogg, mono Ogg Vorbis, 32 kHz, about 72 kbit/s, loudness-normalised
  (-18 LUFS, peaks under -1.5 dBFS), silence trimmed. tools/voice/report.json has every line's score.
- Resumable: lines that already have a file are skipped, and so are lines already marked weak
  (--retry-weak tries those again with fresh seeds). --minutes stops cleanly after that long.
- After a run, let Godot import the new files:  ./godot.linuxbsd.editor.x86_64 --headless --import

Everything runs on this machine. Nothing is sent anywhere.
"""
import argparse, ctypes, difflib, glob, hashlib, json, os, re, shutil, subprocess, sys, tempfile, time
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
ap.add_argument('--speaker', nargs='*', default=[])
ap.add_argument('--force', action='store_true'); ap.add_argument('--retry-weak', action='store_true')
ap.add_argument('--tries', type=int, default=4)
ap.add_argument('--accept', type=float, default=0.86, help='the lowest score that is shipped')
ap.add_argument('--good', type=float, default=0.94, help='a take this close stops the retries early')
ap.add_argument('--minutes', type=float, default=0.0, help='stop cleanly after this many minutes (0 = run to the end)')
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
MOOD = {
 'shouting': ('excited', 1.5, 95), 'excited': ('excited', 1.0, 85), 'cheerful': ('happy', 0.5, 70),
 'curious': ('curious', 0.0, 65), 'wondering': ('curious', -1.0, 55), 'stunned': ('surprise', -1.5, 50),
}

def style(cast, how):
    """-> (emotion vector, speaking rate, pitch std) for a speaker's line."""
    emo, rate, pstd = cast.get('style', ['neutral', 14, 40])
    vec = list(EMO[emo]); k = float(cast.get('range', 0.6))
    if how in MOOD and k > 0:
        m_emo, d_rate, m_pstd = MOOD[how]
        vec = [a + (b - a) * k for a, b in zip(vec, EMO[m_emo])]
        rate = rate + d_rate * k; pstd = pstd + (m_pstd - pstd) * k
    return vec, float(rate), float(pstd)

# ---- the words Zonos is given ---------------------------------------------------------------------
KEEP_CAPS = {'TV', 'US', 'LED', 'UFO', 'OK', 'VTX', 'I', 'A'}
WORDS = [(r'\bkzzt\b', ''), (r'\bZzz\b\.?', ''), (r'\bWOOOO\b', 'Woohoo'), (r'\bPCHOO\b', 'pew'),
         (r'(\d) ?cm\b', r'\1 centimetres'), (r'(\d) m\b', r'\1 metres'), (r'(\d) ?s\b', r'\1 seconds'),
         (r'(\d) ?%', r'\1 percent'), (r'\bx (\d)', r'times \1'), (r'#(\d)', r'number \1'), (r' & ', ' and '),
         (r'\b1st\b', 'first'), (r'\s+-\s*', ', '), (r'[()"]', ''), (r"([.!?,])'", r'\1'), (r"(^|\s)'(\w)", r'\1\2'), (r"(\w)'([\s.,!?]|$)", r'\1\2'),
         (r'\bDr\.', 'Doctor'), (r'\bProf\.', 'Professor'), (r'\bVTX\b', 'V T X'), (r'\bUFOs\b', 'U F Oze'), (r"\bUFO('S|\b)", r'U F O\1'), (r"O'S\b", "O's"),
         (r'\bLEDs\b', 'L E Dees'), (r'\bLED\b', 'L E D'), (r'\bTVs?\b', 'T V'), (r'\bUS Mail\b', 'U S Mail'), (r'\bOK\b', 'okay'),
         (r"fishin\b", "fishing")]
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

# ---- judging a take -------------------------------------------------------------------------------
ONES = ['zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve', 'thirteen',
        'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen']
TENS = ['', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety']
def num_words(n):
    if n < 20: return ONES[n]
    if n < 100: return TENS[n // 10] + (ONES[n % 10] if n % 10 else '')
    if n < 1000: return ONES[n // 100] + 'hundred' + (num_words(n % 100) if n % 100 else '')
    if 1900 <= n < 2100 and n % 100: return num_words(n // 100) + num_words(n % 100)     # years
    if n < 10000: return num_words(n // 1000) + 'thousand' + (num_words(n % 1000) if n % 1000 else '')
    return str(n)
SAME = {'metres': 'meters', 'centimetres': 'centimeters', 'okay': 'ok', 'doctor': 'dr', 'professor': 'prof', 'licence': 'license',
        'and': '', 'apologised': 'apologized', 'colour': 'color', 'favourite': 'favorite', 'authorise': 'authorize',
        'catalogue': 'catalog', 'sceptic': 'skeptic', 'scepticism': 'skepticism', 'practising': 'practicing', 'labelled': 'labeled',
        'grey': 'gray', 'honour': 'honor', 'neighbour': 'neighbor', 'programme': 'program', 'first': '1st'}
def norm(t):
    words = re.findall(r"[a-z0-9']+", t.lower().replace('-', ' ').replace(',', ''))
    out = []
    for w in words:
        w = w.replace("'", '')
        if w.isdigit() and len(w) < 5: w = num_words(int(w))
        out.append(SAME.get(w, w))
    return ''.join(out)
def last_word(t):
    ws = re.findall(r"[A-Za-z0-9']+", t)
    return norm(ws[-1]) if ws else ''
def score(want, got):
    return difflib.SequenceMatcher(None, norm(want), norm(got)).ratio()

# ---- the work list --------------------------------------------------------------------------------
lines = json.load(open(args.lines))
cast_all = json.load(open(args.cast))['speakers']
if args.tier: lines = [l for l in lines if l['tier'] in args.tier]
if args.only: lines = [l for l in lines if l['id'] in args.only]
if args.speaker: lines = [l for l in lines if l['speaker'] in args.speaker]
lines.sort(key=lambda l: l['tier'])                      # the story first (stable: file order within a tier)
missing = sorted({l['speaker'] for l in lines if l['speaker'] not in cast_all})
if missing and not args.dry: sys.exit('no casting for: %s (add them to %s)' % (', '.join(missing), args.cast))
report = json.load(open(args.report)) if os.path.exists(args.report) else {}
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
from faster_whisper import WhisperModel

dev = 'cuda'
model = Zonos.from_pretrained('Zyphra/Zonos-v0.1-transformer', device=dev)
def cudnn_ready():
    """faster-whisper on the GPU needs cuDNN 9 and cuBLAS 12, which pip puts in site-packages/nvidia where the
    loader doesn't look (and it aborts, not raises, without them). Load them by hand; False if they aren't there."""
    roots = [os.path.join(p, 'nvidia') for p in sys.path] + glob.glob(os.path.expanduser('~/.pyenv/versions/*/lib/python*/site-packages/nvidia'))
    for root in roots:
        ops = os.path.join(root, 'cudnn', 'lib', 'libcudnn_ops.so.9')
        if not os.path.exists(ops): continue
        try:
            for lib in sorted(glob.glob(os.path.join(root, 'cublas', 'lib', 'libcublas*.so.12')), reverse=True) + \
                       sorted(glob.glob(os.path.join(root, 'cudnn', 'lib', 'libcudnn*.so.9'))):
                ctypes.CDLL(lib, mode=ctypes.RTLD_GLOBAL)
            return True
        except OSError:
            continue
    return False
if args.asr != 'cpu' and cudnn_ready():
    asr = WhisperModel('small', device='cuda', compute_type='float16', local_files_only=True)
else:
    asr = WhisperModel('small', device='cpu', compute_type='int8', local_files_only=True)
    print('Whisper on the CPU (cuDNN not found): the check is slower, the result is the same.', flush=True)
# Names Whisper would otherwise spell its own way (it only biases the spelling).
HINT = 'Glonk, Dr. Blip, Prof. Zibbet, Moop, Quarka, Glorp, Zorp, Sutherlin, Umpqua, Moolan, Bessie, Duchess, Marge, Milo, a Tiny Whoop, whoop.'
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

def cut_take(audio, path, want):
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

def loudness_gain(a, sr):
    try:
        lufs = float(torchaudio.functional.loudness(a, sr))
    except Exception:
        lufs = float('nan')
    if lufs != lufs or lufs < -70:                          # too short to measure: by RMS
        rms = float(a.pow(2).mean().sqrt()) + 1e-9
        lufs = 20 * torch.log10(torch.tensor(rms)).item() - 0.7
    g = 10 ** ((TARGET_LUFS - lufs) / 20)
    return min(g, PEAK / (float(a.abs().max()) + 1e-9))     # never clip: turn it down instead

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
    a = trim(a.mean(0, keepdim=True), sr)
    a = a * loudness_gain(a, sr)
    norm_wav = os.path.join(tmpdir, 'norm.wav'); torchaudio.save(norm_wav, a, sr)
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    run([FFMPEG, '-y', '-v', 'error', '-i', norm_wav, '-ac', '1', '-ar', str(OUT_SR), '-c:a', 'libvorbis', '-b:a', BITRATE, dest])
    return a.shape[-1] / sr

# ---- one line in one voice ------------------------------------------------------------------------
SR = model.autoencoder.sampling_rate
def seed_of(line_id, voice, t, extra=0):
    return 1000 + 97 * t + extra + int(hashlib.md5((line_id + voice).encode()).hexdigest()[:6], 16) % 9973

def voice_line(l, cast, spoken, dest_wav, tmpdir, first_try=0):
    """Tries until a take passes. -> (score, heard, tries); the best take is at dest_wav."""
    vec, rate, pstd = style(cast, l['how'])
    tail = len(re.findall(r"[A-Za-z0-9']+", spoken)) > 2
    best = None
    for t in range(first_try, first_try + args.tries):
        torch.manual_seed(seed_of(l['id'], cast['ref'], t))
        cond = make_cond_dict(text=gen_text(spoken, tail), speaker=speaker(cast['ref']), language='en-us',
                              emotion=vec, speaking_rate=rate, pitch_std=pstd, device=dev)
        # A cap on the length (86 tokens = 1 s): a take that never finds its end is a bad take anyway.
        said = gen_text(spoken, tail)
        codes = model.generate(model.prepare_conditioning(cond), progress_bar=False, max_new_tokens=int(86 * min(30.0, 3.0 + len(said) / 8.0)))
        raw = model.autoencoder.decode(codes).cpu()[0]
        tmp = os.path.join(tmpdir, 'cand.wav'); torchaudio.save(tmp, raw, SR)
        audio = cut_take(raw, tmp, spoken)
        torchaudio.save(tmp, audio, SR)
        el = end_level(audio)
        heard = ' '.join(x.text.strip() for x in transcribe(tmp))            # judge the FINAL take
        tail_heard = norm(' '.join(heard.split()[-3:])); lw = last_word(spoken)   # 'super user' = 'superuser'
        last_ok = tail_heard.endswith(lw) or difflib.SequenceMatcher(None, tail_heard[-len(lw):], lw).ratio() >= 0.6
        sc = score(spoken, heard) - (0.3 if el > 0.2 and audio.shape[-1] > SR * 1.2 else 0.0) - (0.0 if last_ok else 0.3)
        if audio.shape[-1] < SR * 0.25: sc -= 0.5                           # nothing was said
        if best is None or sc > best[0]:
            best = (sc, heard, t + 1); shutil.copyfile(tmp, dest_wav)
        if sc >= args.good: break
    return best

t0 = time.time(); made = weak = 0
tmpdir = tempfile.mkdtemp(prefix='voicegen_')
if args.keep_wav: os.makedirs(args.keep_wav, exist_ok=True)
try:
    for i, l in enumerate(todo, 1):
        if args.minutes and time.time() - t0 > args.minutes * 60:
            print('time is up (%.0f min): %d lines left. Run the same command again to carry on.' % (args.minutes, len(todo) - i + 1)); break
        cast = cast_all[l['speaker']]
        spoken = speak_text(l['text'])
        first_try = report.get(l['id'], {}).get('tries_total', 0) if args.retry_weak else 0
        voices = cast.get('mix') or [l['speaker']]            # a crowd is several voices at once
        takes, worst, heard_all, tries = [], None, [], 0
        for v in voices:
            c = dict(cast_all[v], style=cast.get('style', cast_all[v].get('style')), range=cast.get('range', 0.6)) if cast.get('mix') else cast
            w = os.path.join(tmpdir, 'take_%s.wav' % v)
            sc, heard, n = voice_line(l, c, spoken, w, tmpdir, first_try)
            heard_all.append(heard); tries = max(tries, n)
            if len(voices) > 1 and sc < args.accept: continue           # a crowd goes on without the one who fluffed it
            takes.append(w)
            worst = sc if worst is None else min(worst, sc)
        if worst is None or (len(voices) > 1 and len(takes) < 2): worst = 0.0
        ok = worst >= args.accept
        secs = 0.0
        if ok:
            secs = finish(takes, cast.get('fx', ''), ogg_path(l), tmpdir); made += 1
            if args.keep_wav: shutil.copyfile(takes[0], os.path.join(args.keep_wav, l['id'] + '.wav'))
        else:
            weak += 1
            if os.path.exists(ogg_path(l)): os.remove(ogg_path(l))          # --force on a line that got worse
        report[l['id']] = {'speaker': l['speaker'], 'text': l['text'], 'spoken': spoken, 'how': l['how'], 'tier': l['tier'],
                           'status': 'ok' if ok else 'weak', 'score': round(worst, 3), 'tries': tries,
                           'tries_total': first_try + tries, 'heard': ' | '.join(heard_all), 'secs': round(secs, 2)}
        print('[%d/%d] %s %-12s %-9s %.2f %4.1fs%s' % (i, len(todo), l['id'], l['speaker'], l['how'] or '-', worst, secs,
                                                     '' if ok else '   <-- weak, not shipped: ' + ' | '.join(heard_all)), flush=True)
        if i % 10 == 0 or not ok: json.dump(report, open(args.report, 'w'), indent=1, sort_keys=True)
finally:
    json.dump(report, open(args.report, 'w'), indent=1, sort_keys=True)
    shutil.rmtree(tmpdir, ignore_errors=True)
all_lines = json.load(open(args.lines))
have = sum(os.path.exists(ogg_path(l)) for l in all_lines)
bad = [l['id'] for l in all_lines if report.get(l['id'], {}).get('status') == 'weak' and not os.path.exists(ogg_path(l))]
print('done in %.1f min: %d voiced, %d weak this run. Overall %d of %d lines have a file; %d weak (text only): %s' % (
    (time.time() - t0) / 60, made, weak, have, len(all_lines), len(bad), ' '.join(bad)))
