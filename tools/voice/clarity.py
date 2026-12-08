"""How clearly a voice take can be understood: the strict check used by generate.py, and an audit
of the files already in voice/.

    ~/.venvs/zonos/bin/python tools/voice/clarity.py [--speaker NAME ...] [--only ID ...] [--part i/n] [--out audit.json]

Why: a take can score 0.93+ on "Whisper wrote down roughly the right letters" and still sound
slurred, because Whisper is very good at guessing. So a take is judged four ways, on the FINISHED
sound (after the speaker's effect chain, at the shipped loudness):

 1. words     Every word of the line must be heard, in order, by Whisper (small, greedy, with the
              list of names as a spelling hint). A word counts as heard if what was written in its
              place is at least 60 % the same letters ('seen' / 'scene', 'body' / 'bodies'). Missing words are counted, not averaged
              away: a 20-word line with two words gone still scores 0.9 by letters.
 2. doubt     Whisper gives every word a probability. Slurred words come back with a low one even
              when the guess is right. Words under LOW_P count as doubtful (made-up names aside:
              Whisper is never sure of 'Umpqua').
 3. pace      Syllables per second while actually speaking (pauses taken out). Above the ceiling a
              listener who cannot rewind starts losing words, whatever Whisper says.
 4. listener  The same take heard the way the player hears it: through the radio band for radio
              lines (the VoiceRadio bus: high-pass 300 Hz, low-pass 5200 Hz, mild overdrive), and
              for every line under pink noise at LISTEN_SNR dB (the game's ducked music, rotors and
              wind). Transcribed WITHOUT the names hint. Only one Whisper model (small) is on this
              machine, so the noise is the stand-in for a weaker listener.

verdict(): a take passes when
  - clean pass: no content word lost in a line under 12 words (1 per 12 words above that), at most one
    small word ("a", "the", "is"...) lost, the letter score at least 0.90, and no more than 1 word in 8
    doubtful;
  - the line's first word is there (the engine likes to swallow an opening "A", "You", "The");
  - pace: at most MAX_SYL_S syllables per second of speech (lines of 6 words or more);
  - listener pass: at most 1 content word lost (plus 1 per 10 words), names aside (a listener has the
    subtitle for "Umpqua" and "Glonk"; Whisper without its hint spells them any old way), and a letter
    score of at least 0.85 (0.80 for lines under 8 words, where one changed word moves it a long way).
Lines of one or two words ("Help!") are only checked by letters. generate.py adds two checks of its
own: the last word must be there, and the take must not end abruptly.
"""
import difflib, os, re, subprocess, sys, tempfile, json

LOW_P = 0.4            # a word Whisper is less sure of than this is doubtful
MAX_SYL_S = 5.6         # syllables per second of speech: the ceiling
LISTEN_SNR = 12.0       # dB, speech over pink noise in the listener pass
MIN_CLEAN = 0.90
MIN_LISTEN = 0.85
RADIO = 'highpass=f=300,lowpass=f=5200,asplit[d][w];[w]volume=6dB,asoftclip=type=tanh,volume=-6dB[x];[d][x]amix=inputs=2:weights=0.93 0.07:normalize=0'

ONES = ['zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve', 'thirteen',
        'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen']
TENS = ['', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety']
SAME = {'metres': 'meters', 'centimetres': 'centimeters', 'okay': 'ok', 'doctor': 'dr', 'professor': 'prof', 'licence': 'license',
        'and': '', 'apologised': 'apologized', 'colour': 'color', 'favourite': 'favorite', 'authorise': 'authorize',
        'catalogue': 'catalog', 'sceptic': 'skeptic', 'scepticism': 'skepticism', 'practising': 'practicing', 'labelled': 'labeled',
        'grey': 'gray', 'honour': 'honor', 'neighbour': 'neighbor', 'programme': 'program', '1st': 'first', '2nd': 'second', '3rd': 'third',
        'authorised': 'authorized', 'catalogued': 'cataloged', 'colours': 'colors', 'neighbours': 'neighbors', 'realise': 'realize',
        'realised': 'realized', 'recognise': 'recognize', 'organised': 'organized', 'theatre': 'theater', 'centre': 'center',
        'millimetre': 'millimeter', 'millimetres': 'millimeters', 'kilometres': 'kilometers', 'mister': 'mr', 'missus': 'mrs',
        'alright': 'allright', 'till': 'until', 'til': 'until', 'cheque': 'check', 'tonne': 'ton', 'tyre': 'tire', 'tyres': 'tires',
        'mould': 'mold', 'plough': 'plow', 'storey': 'story', 'cosy': 'cozy', 'pyjamas': 'pajamas', 'moustache': 'mustache',
        'aeroplane': 'airplane', 'doughnut': 'donut', 'doughnuts': 'donuts', 'yoghurt': 'yogurt', 'whisky': 'whiskey',
        'jewellery': 'jewelry', 'travelling': 'traveling', 'cancelled': 'canceled', 'marvellous': 'marvelous', 'rumours': 'rumors',
        'rumour': 'rumor', 'flavour': 'flavor', 'flavours': 'flavors', 'humour': 'humor', 'armour': 'armor', 'harbour': 'harbor',
        'apologise': 'apologize', 'sulphur': 'sulfur', 'litre': 'liter', 'litres': 'liters', 'metre': 'meter', 'ok': 'ok',
        'gonna': 'goingto', 'em': 'them', 'cause': 'because', 'yeah': 'yes', 'yep': 'yes', 'ya': 'you', 'whoa': 'woah'}
def wnorm(w):
    w = w.replace("'", '')
    return SAME.get(w, w)
def digits(tokens):
    """Numbers as single digits, however they were written: 'ninety four' = '94' = '9 4', '4:15' = '415',
    'cloud nine' = 'cloud9', 'three one four' = '314'. (Whisper writes numbers as figures when it likes.)"""
    out, i = [], 0
    while i < len(tokens):
        w = tokens[i]
        if w in ONES: out.append(str(ONES.index(w)))
        elif w in TENS and w:
            v = TENS.index(w) * 10
            if i + 1 < len(tokens) and tokens[i + 1] in ONES[1:10]:
                v += ONES.index(tokens[i + 1]); i += 1
            out.append(str(v))
        elif w == 'hundred' and out and out[-1].isdigit(): out[-1] += '00'
        elif w == 'thousand' and out and out[-1].isdigit(): out[-1] += '000'
        else: out.append(w)
        i += 1
    flat = []
    for w in out:
        for part in re.findall(r'\d+|[^\d]+', w):
            flat += list(part) if part.isdigit() else [part]
    return flat
def words(t):
    """The words of a text, normalised, empty ones ('and') dropped, numbers as digits."""
    t = t.lower().replace('-', ' ').replace(',', '').replace('%', ' percent ').replace('&', ' and ')
    out = [wnorm(w) for w in re.findall(r"[a-z0-9']+", t)]
    return digits([w for w in out if w])
def norm(t):
    return ''.join(words(t))
def score(want, got):
    return difflib.SequenceMatcher(None, norm(want), norm(got)).ratio()

def syllables(t):
    n = 0
    for w in re.findall(r"[a-z']+", t.lower()):
        w = w.replace("'", '')
        if not w: continue
        k = len(re.findall(r'[aeiouy]+', w))
        if w.endswith('e') and not w.endswith(('le', 'ee')) and k > 1: k -= 1
        if w.endswith('ed') and len(w) > 3 and w[-3] not in 'td' and k > 1: k -= 1
        n += max(1, k)
    for d in re.findall(r'\d+', t):
        n += len(d) + 1
    return max(1, n)

def missing(want, got):
    """-> (wanted words that were not heard, extra words heard). Fuzzy: 'zibit' is 'zibbet'.
    Joined and split words ('super user' / 'superuser') are matched by letters."""
    a, b = words(want), words(got)
    sm = difflib.SequenceMatcher(None, a, b, autojunk=False)
    lost, extra = [], 0
    for op, i1, i2, j1, j2 in sm.get_opcodes():
        if op == 'equal': continue
        wa, wb = a[i1:i2], b[j1:j2]
        if not wa:
            extra += len(wb); continue
        if not wb:
            lost += wa; continue
        ja, jb = ''.join(wa), ''.join(wb)
        if difflib.SequenceMatcher(None, ja, jb).ratio() >= 0.8:
            continue
        # word by word inside the block
        used = [False] * len(wb)
        for w in wa:
            best, bk = 0.0, -1
            for k, v in enumerate(wb):
                if used[k]: continue
                r = difflib.SequenceMatcher(None, w, v).ratio()
                if r > best: best, bk = r, k
            if best >= 0.6 or (len(w) <= 3 and best >= 0.5 and len(wb) >= len(wa)):
                used[bk] = True
            else:
                lost.append(w)
        extra += used.count(False)
    return lost, extra

def speech_seconds(samples, sr):
    """Seconds of actual speech: the take minus its pauses (runs of 120 ms or more under 4 % of peak)."""
    import numpy as np
    x = np.abs(np.asarray(samples, dtype=np.float32))
    blk = int(sr * 0.02); nb = len(x) // blk
    if nb < 3: return len(x) / sr
    rms = np.sqrt((x[:nb * blk].reshape(nb, blk) ** 2).mean(1))
    quiet = rms < max(1e-4, float(rms.max()) * 0.04)
    sil, run = 0, 0
    for q in list(quiet) + [False]:
        if q: run += 1
        else:
            if run >= 6: sil += run
            run = 0
    return max(0.2, (nb - sil) * 0.02)

def ffmpeg_wav(src, dest, af=None, complex_af=None):
    cmd = ['ffmpeg', '-y', '-v', 'error', '-i', src]
    if complex_af: cmd += ['-filter_complex', complex_af]
    elif af: cmd += ['-af', af]
    cmd += ['-ac', '1', '-ar', '16000', dest]
    r = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    if r.returncode: raise RuntimeError('ffmpeg: ' + r.stderr.decode()[-400:])

def listener_copy(src, dest, radio, snr=LISTEN_SNR, seed=7):
    """src as the player hears it: radio band (radio lines) and pink noise under it. 16 kHz wav."""
    import numpy as np, soundfile as sf
    tmp = dest + '.r.wav'
    ffmpeg_wav(src, tmp, complex_af=RADIO if radio else None)
    x, sr = sf.read(tmp, dtype='float32'); os.remove(tmp)
    if x.ndim > 1: x = x.mean(1)
    rng = np.random.default_rng(seed)
    w = rng.standard_normal(len(x) + 16)
    f = np.fft.rfft(w); k = np.arange(len(f)); k[0] = 1
    pink = np.fft.irfft(f / np.sqrt(k), n=len(w))[:len(x)].astype(np.float32)
    loud = x[np.abs(x) > 0.05 * (np.abs(x).max() + 1e-9)]
    p_s = float((loud ** 2).mean()) if len(loud) else 1e-6
    pink *= np.sqrt(p_s / (10 ** (snr / 10)) / (float((pink ** 2).mean()) + 1e-12))
    y = x + pink
    y /= max(1.0, float(np.abs(y).max()) / 0.98)
    sf.write(dest, y, sr)

def hear(asr, path, hint=None):
    """-> (text, [(word, probability)])"""
    segs, _ = asr.transcribe(path, language='en', beam_size=1, initial_prompt=hint, condition_on_previous_text=False,
                             word_timestamps=True, temperature=0.0)
    segs = list(segs)
    return ' '.join(s.text.strip() for s in segs), [(w.word.strip(), float(w.probability)) for s in segs for w in (s.words or [])]

def judge(asr, path, want, radio=False, hint=None, tmpdir=None, noise=True):
    """path: the finished take (any format ffmpeg reads). -> a dict of measurements + 'ok', 'why'."""
    import soundfile as sf
    tmpdir = tmpdir or tempfile.gettempdir()
    clean = os.path.join(tmpdir, 'clar_clean_%d.wav' % os.getpid()); lis = os.path.join(tmpdir, 'clar_listen_%d.wav' % os.getpid())
    ffmpeg_wav(path, clean)
    x, sr = sf.read(clean, dtype='float32')
    heard, wp = hear(asr, clean, hint)
    n = max(1, len(words(want)))
    lost, extra = missing(want, heard)
    low = [w for w, p in wp[1:] if p < LOW_P and re.search(r'[A-Za-z0-9]', w) and re.sub(r'[^a-z]', '', w.lower()) not in NAMES]     # not the first word: Whisper always doubts it
    secs = speech_seconds(x, sr)
    ww, hw = words(want), words(heard)
    first = bool(ww and lost and lost[0] == ww[0] and hw[:1] != ww[:1] and ww[0] not in NOISES)
    m = {'clean': round(score(want, heard), 3), 'heard': heard, 'lost': lost, 'extra': extra, 'low': low, 'first_lost': first,
         'wp': [[w, round(p, 2)] for w, p in wp], 'n': n, 'secs': round(len(x) / sr, 2),
         'syl_s': round(syllables(want) / secs, 2), 'wps': round(n / secs, 2)}
    if noise and not verdict(m):                 # a take that already fails is not worth the second pass
        listener_copy(clean, lis, radio)
        heard2, _ = hear(asr, lis, None)
        lost2, _ = missing(want, heard2)
        m.update({'listen': round(score(want, heard2), 3), 'heard_listen': heard2, 'lost_listen': lost2})
    for f in (clean, lis):
        if os.path.exists(f): os.remove(f)
    m['why'] = verdict(m); m['ok'] = not m['why']
    return m

STOP = set("a an the is are was were am be been it its of to in on at and or but for with as by that this you your i we he she they his her our my me us do does did not no so if then than there here have has had will would can could just very".split())
NOISES = set("bzzt bzz bzzz fssss ploink splosh aagh om ooh uh um hmm".split())      # however they come out is fine
STOP |= NOISES
# Names a listener learns from the subtitles; without the spelling hint Whisper writes them any old way.
NAMES = set("umpqua glonk sutherlin zibbet moolan quarka glorp zorp moop blip calapooya gumbert jinx biggs malloy nib fudd wim zeep".split())
def content(ws, names=True):
    return [w for w in ws if w not in STOP and (names or w not in NAMES)]

def verdict(m, max_syl=MAX_SYL_S):
    """Why a take fails ([] = it passes)."""
    n = m['n']; why = []
    if n <= 2:                                   # "Help!", "Thank you!": just the letters
        return ['clean %.2f' % m['clean']] if m['clean'] < 0.8 else []
    lost, small = content(m['lost']), len(m['lost']) - len(content(m['lost']))
    if len(lost) > n // 12 or small > 1 + n // 12: why.append('words lost: ' + ' '.join(m['lost']))
    if m.get('first_lost'): why.append('first word missing')        # the engine likes to swallow an opening "A" or "You"
    if m['clean'] < MIN_CLEAN: why.append('clean %.2f' % m['clean'])
    if len(m['low']) > max(1, n // 8): why.append('doubtful: ' + ' '.join(m['low']))
    if m['syl_s'] > max_syl and n >= 6: why.append('too fast: %.1f syllables/s' % m['syl_s'])
    if 'listen' in m:
        lost2 = content(m['lost_listen'], names=False)
        if len(lost2) > 1 + n // 10: why.append('listener lost: ' + ' '.join(m['lost_listen']))
        if m['listen'] < (MIN_LISTEN if n >= 8 else MIN_LISTEN - 0.05):     # on a short line one changed word moves the score a long way
            why.append('listener %.3f' % m['listen'])
    return why

def quality(m):
    """One number to rank takes of the same line by (higher is better)."""
    n = m['n']
    q = min(m['clean'], m.get('listen', m['clean']) + 0.05)
    q -= 0.6 * len(content(m['lost'])) / n + 0.3 * len(content(m.get('lost_listen', []))) / n + 0.15 * len(m['low']) / n
    if m['syl_s'] > MAX_SYL_S and n >= 6: q -= 0.05 * (m['syl_s'] - MAX_SYL_S)
    return round(q, 3)

def load_asr(device='auto'):
    import ctypes, glob
    from faster_whisper import WhisperModel
    def cudnn_ready():
        roots = [os.path.join(p, 'nvidia') for p in sys.path] + glob.glob(os.path.expanduser('~/.pyenv/versions/*/lib/python*/site-packages/nvidia'))
        for root in roots:
            if not os.path.exists(os.path.join(root, 'cudnn', 'lib', 'libcudnn_ops.so.9')): continue
            try:
                for lib in sorted(glob.glob(os.path.join(root, 'cublas', 'lib', 'libcublas*.so.12')), reverse=True) + \
                           sorted(glob.glob(os.path.join(root, 'cudnn', 'lib', 'libcudnn*.so.9'))):
                    ctypes.CDLL(lib, mode=ctypes.RTLD_GLOBAL)
                return True
            except OSError:
                continue
        return False
    if device != 'cpu' and cudnn_ready():
        return WhisperModel('small', device='cuda', compute_type='float16', local_files_only=True)
    print('Whisper on the CPU (cuDNN not found): the check is slower, the result is the same.', flush=True)
    return WhisperModel('small', device='cpu', compute_type='int8', local_files_only=True)

HINT = 'Glonk, Dr. Blip, Prof. Zibbet, Moop, Quarka, Glorp, Zorp, Sutherlin, Umpqua, Moolan, Bessie, Duchess, Marge, Milo, a Tiny Whoop, whoop.'

if __name__ == '__main__':
    import argparse
    os.environ.setdefault('HF_HUB_OFFLINE', '1')
    HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(HERE))
    ap = argparse.ArgumentParser()
    ap.add_argument('--speaker', nargs='*', default=[]); ap.add_argument('--only', nargs='*', default=[])
    ap.add_argument('--out', default=os.path.join(HERE, 'audit.json'))
    ap.add_argument('--voice', default=os.path.join(ROOT, 'voice'))
    ap.add_argument('--lines', default=os.path.join(HERE, 'lines.json'))
    ap.add_argument('--part', default='', help="i/n: every n-th line (to run n copies side by side)")
    ap.add_argument('--all-radio', action='store_true', help='judge every line through the radio band')
    a = ap.parse_args()
    lines = json.load(open(a.lines)); rep = json.load(open(os.path.join(HERE, 'report.json')))
    cast = json.load(open(os.path.join(HERE, 'cast.json')))['speakers']
    asr = load_asr(); out = {}; tmp = tempfile.mkdtemp(prefix='clar_')
    for l in lines:
        if a.speaker and l['speaker'] not in a.speaker: continue
        if a.only and l['id'] not in a.only: continue
        if a.part and int(l['id'][:6], 16) % int(a.part.split('/')[1]) != int(a.part.split('/')[0]) - 1: continue
        if cast.get(l['speaker'], {}).get('check') is False: continue
        p = os.path.join(a.voice, l['speaker'], l['id'] + '.ogg')
        if not os.path.exists(p): continue
        want = rep.get(l['id'], {}).get('spoken') or l['text']
        m = judge(asr, p, want, radio=a.all_radio or bool(l.get('radio')) or l['src'].startswith(('story/', 'quests/', 'bosses/')), hint=HINT, tmpdir=tmp)
        m.update(speaker=l['speaker'], text=want)
        out[l['id']] = m
        print('%s %-12s %s clean %.2f listen %.2f %.1f syl/s  %s' % (l['id'], l['speaker'], 'ok  ' if m['ok'] else 'FAIL', m['clean'], m.get('listen', 0), m['syl_s'], '; '.join(m['why'])), flush=True)
        if len(out) % 25 == 0: json.dump(out, open(a.out, 'w'), indent=1)
    json.dump(out, open(a.out, 'w'), indent=1)
    by = {}
    for m in out.values():
        s = by.setdefault(m['speaker'], [0, 0, 0.0]); s[0] += 1; s[1] += m['ok']; s[2] += m['syl_s']
    for k in sorted(by, key=lambda k: by[k][1] / by[k][0]):
        print('%-14s %3d/%3d pass   %.1f syl/s' % (k, by[k][1], by[k][0], by[k][2] / by[k][0]))
