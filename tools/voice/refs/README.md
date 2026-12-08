# Voice references and casting

Each `.wav` here is the sample a character's voice is cloned from by `tools/voice/generate.py` (Zonos, running locally).
The casting itself is `tools/voice/cast.json`; this page records who got which voice and where each voice came from.

**No real person's voice is used except the owner's own (`CEDAR.wav`).** Every other reference is an *invented* voice:
Zonos run with no speaker sample makes up a voice from a random seed (`tools/voice/voice_search.py`).

- `CEDAR.wav`, `ALICE.wav`, `BASH.wav`, `FINDER.wav`, `GREP.wav`, `INSPECTOR.wav`, `KITTY.wav`, `MONTY.wav`: copied unchanged from
  `~/blender/Kernel of Truth/production/voices/refs/` on 2026-12-07 (see that folder's README: CEDAR is the owner, the rest are
  invented voices from its `search_alice` run).
- `INVnn_Fppp.wav` / `INVnn_Mppp.wav`: invented for this game on 2026-12-07 with
  `voice_search.py OUT "Morning! The corn is high, the sky is clear, and somebody has to fly this little drone over the valley today." 48`.
  `nn` is the seed, `F`/`M` how it sounds by pitch, `ppp` its median pitch in Hz. All 48 candidates, with pitch and Whisper
  clarity, are listed in `invented_candidates.json`; the ones used were picked by pitch (women above about 180 Hz, men below
  about 165 Hz) and clarity, not by ear, so recast freely.
- `INV1nn_*.wav` (seeds 100 and up): invented on 2026-12-07 for the second voice pass (Jinx, Skids, Sheriff Biggs, Gumbert) with
  `voice_search.py OUT "Morning. The relay on the ridge is back up, so somebody has to fly this little drone over the valley and take a look." 44 --first 100`.
  All 44 candidates are in `invented_candidates_2.json`; picked by pitch and Whisper clarity, not by ear.
- `.gdignore` keeps Godot from importing these files into the game.

Older-sounding characters get a low reference and a slow delivery; the two kids get the highest voices, pitched up a little more;
the Glonk, the Swarm, Zorp and the candy racers get an effect chain baked into their files (the `fx` column: ffmpeg filters).
Radio calls are the same files played through the game's `VoiceRadio` bus.

## Casting

| Speaker | Character | Reference | Delivery (emotion, rate, pitch range) | Effect baked in | Lines |
|---|---|---|---|---|---|
| `narrator` | Narrator: placards, curiosities, easter eggs | `CEDAR.wav` | warm, 14, 45 | - | 687 |
| `coach` | Flight training coach | `CEDAR.wav` | warm, 14, 55 | - | 28 |
| `gus` | Gus, Umpqua Hobby & Drone: quick, warm shopkeeper, the main radio voice | `INV05_M162.wav` | warm, 13.5, 45 | - | 47 |
| `hank` | Hank Henderson, farmer, forty years married: deep, slow, older | `INV109_M117.wav` | warm, 12, 30 | - | 36 |
| `lorraine` | Lorraine Henderson, Hank's wife: older woman | `INV20_F188.wav` | warm, 12.5, 45 | - | 2 |
| `milo` | Milo, Hank's grandson, about eight: kid voice (the highest invented voice, not pitch-shifted) | `INV143_F313.wav` | happy, 14, 65 | - | 18 |
| `marge` | Aunt Marge, truth seeker in a foil hat: older woman, intense | `INV15_F181.wav` | curious, 14, 60 | - | 83 |
| `june` | June Okafor, photographer: calm, dry woman | `INV16_F215.wav` | warm, 14, 45 | - | 31 |
| `kim` | Kim, parcels: breezy young woman | `INV14_F241.wav` | happy, 14.5, 65 | - | 35 |
| `pell` | Doc Pell, vet and doctor: calm, level woman | `INV25_F194.wav` | neutral, 13.5, 35 | - | 28 |
| `ray` | Coach Ray, race coach: loud, hearty man | `BASH.wav` | happy, 14, 70 | - | 18 |
| `ott` | Old Ott, fisherman: old man (pitched down, slow) | `INV43_M126.wav` | warm, 11.5, 35 | `rubberband=pitch=0.94` | 1 |
| `mayor` | Mayor Hobbs: pompous, formal man | `INV35_M149.wav` | neutral, 13, 45 | - | 10 |
| `crowd` | The crowd at the fair: five villagers at once | mix of ray, kim, gus, june, hank | excited, 13.5, 90 | - | 2 |
| `dispatch` | Sheriff's dispatcher: deadpan woman, always over the radio | `KITTY.wav` | neutral, 14, 12 | - | 6 |
| `cap_farmer` | Farmer Dale: easy-going man | `FINDER.wav` | warm, 13, 45 | - | 4 |
| `cap_courier` | Courier Bea: bright young woman | `INV28_F233.wav` | happy, 14.5, 65 | - | 4 |
| `cap_doctor` | Doc Pruitt: precise, tired man | `INV19_M161.wav` | neutral, 13.5, 35 | - | 4 |
| `cap_coach` | Coach Ray's cousin: hearty man | `INV05_M162.wav` | happy, 14.5, 65 | - | 4 |
| `cap_kid` | Little Timmy: kid voice (high voice, pitched up) | `INV24_F286.wav` | excited, 14.5, 70 | `rubberband=pitch=1.07` | 4 |
| `blip` | Dr. Blip, Head of Invasion Studies: formal, deadpan | `INV19_M161.wav` | neutral, 13.5, 30 | `rubberband=pitch=1.25,aecho=0.9:0.6:13:0.3,highpass=f=160,vibrato=f=6.5:d=0.1` | 30 |
| `zib` | Prof. Zibbet, Comparative Abductions: fussy professor | `FINDER.wav` | neutral, 13, 40 | `rubberband=pitch=1.20,aecho=0.9:0.6:13:0.3,highpass=f=160,vibrato=f=6.5:d=0.1` | 17 |
| `moop` | Intern Moop: anxious junior | `ALICE.wav` | fear, 14, 55 | `rubberband=pitch=1.15,aecho=0.9:0.6:13:0.3,highpass=f=160,vibrato=f=6.5:d=0.1` | 15 |
| `quarka` | Dr. Quarka, Destructive Testing: gleeful | `INV13_F205.wav` | happy, 14.5, 60 | `rubberband=pitch=1.14,aecho=0.9:0.6:13:0.3,highpass=f=160,vibrato=f=6.5:d=0.1` | 40 |
| `nib` | Nib, Sprinkle Meteorologist: sing-song forecaster | `INV22_F283.wav` | warm, 14, 70 | `rubberband=pitch=1.08,aecho=0.9:0.6:13:0.3,highpass=f=160,vibrato=f=6.5:d=0.1` | 16 |
| `glorp` | Glorp, shopkeeper: brisk | `BASH.wav` | neutral, 14.5, 40 | `rubberband=pitch=1.20,aecho=0.9:0.6:13:0.3,highpass=f=160,vibrato=f=6.5:d=0.1` | 10 |
| `fudd` | Old Fudd, groundskeeper: old, slow, gravelly | `MONTY.wav` | bored, 11, 25 | `rubberband=pitch=1.18,aecho=0.9:0.6:13:0.3,highpass=f=160,vibrato=f=6.5:d=0.1` | 10 |
| `pip` | Pip, Race Marshal: chirpy | `INV07_F269.wav` | happy, 14.5, 70 | `rubberband=pitch=1.08,aecho=0.9:0.6:13:0.3,highpass=f=160,vibrato=f=6.5:d=0.1` | 3 |
| `dot` | Dot, Hive Watch night shift: dry, tired | `INV25_F194.wav` | neutral, 13, 35 | `rubberband=pitch=1.10,aecho=0.9:0.6:13:0.3,highpass=f=160,vibrato=f=6.5:d=0.1` | 12 |
| `wim` | Wim, Bridge Inspector: officious | `INV35_M149.wav` | neutral, 14, 35 | `rubberband=pitch=1.22,aecho=0.9:0.6:13:0.3,highpass=f=160,vibrato=f=6.5:d=0.1` | 6 |
| `zeep` | Attache Zeep, Glonk Embassy: diplomatic | `INV32_M140.wav` | neutral, 13.5, 35 | `rubberband=pitch=1.26,aecho=0.9:0.6:13:0.3,highpass=f=160,vibrato=f=6.5:d=0.1` | 9 |
| `diary` | The Glonk field diary, read by its author | `INV19_M161.wav` | neutral, 13, 30 | `rubberband=pitch=1.24,aecho=0.9:0.6:13:0.3,highpass=f=160,vibrato=f=6.5:d=0.1` | 8 |
| `swarm` | The Swarm (unknown caller): huge, low, chorused, always over the radio | `BASH.wav` | neutral, 11.5, 20 | `rubberband=pitch=0.78,chorus=0.7:0.9:40\|55:0.3\|0.22:0.3\|0.4:1.2\|2,aecho=0.8:0.5:70:0.2` | 1 |
| `zorp` | Zorp, hive worker (break room). No spoken lines yet: his voice is ready for when he gets some | `MONTY.wav` | bored, 12, 30 | `rubberband=pitch=0.80,flanger=delay=4:depth=3:speed=0.6` | 0 |
| `rival_gus` | Gummi Gus, gummy drone: sleepy, wobbly | `INV05_M162.wav` | bored, 10.5, 15 | `rubberband=pitch=1.30,vibrato=f=4.5:d=0.25` | 6 |
| `rival_probe7` | Lolli Probe 7: flat, robotic | `KITTY.wav` | neutral, 14, 8 | `aecho=0.9:0.85:7\|11:0.6\|0.4,tremolo=f=38:d=0.3` | 6 |
| `rival_sour` | Sour Patch, gummy drone: bratty, fast | `INV27_F255.wav` | anger, 14, 60 | `rubberband=pitch=1.15,vibrato=f=7:d=0.08` | 6 |
| `rival_fizz` | Professor Fizz, lolli probe: posh, carbonated | `INV44_M147.wav` | neutral, 13, 45 | `rubberband=pitch=1.12,aphaser=type=t:speed=2:decay=0.4,tremolo=f=11:d=0.25` | 6 |
| `jinx` | Jinx, the valley's other FPV pilot: girl, 17, quick and cocky, a grin in the voice (always over the radio) | `INV101_F258.wav` | happy, 14.5, 75 | - | 30 |
| `skids` | Deputy "Skids" Malloy, pilot of Sky Hog One: man, fifties, laconic, weary and amused | `INV131_M136.wav` | warm, 12.5, 30 | - | 17 |
| `sheriff` | Sheriff Biggs: man, sixties, gruff, slow, permanently put-upon (pitched down a little) | `INV137_M110.wav` | bored, 11.5, 25 | `rubberband=pitch=0.95` | 2 |
| `gumbert` | Gumbert, a runaway gumball machine: booming, cheerful shop-announcer robot; small and sorry in his one lower-case line | `INV108_M140.wav` | excited, 13, 70 | `rubberband=pitch=0.93,aecho=0.8:0.7:23\|37:0.3\|0.2,tremolo=f=50:d=0.2` | 11 |
| `harold` | Harold (Bigfoot): wordless rumbles, hoots and grunts. Short syllables from a low voice, pitched far down and slowed; not checked by Whisper | `MONTY.wav` | warm, 9.5, 60 | `rubberband=pitch=0.6:tempo=0.85,aecho=0.8:0.6:60:0.25,lowpass=f=3500,acompressor=threshold=0.08:ratio=8:attack=4:release=90:makeup=2` | 11 |
| `above` | 'A voice from above': Dr. Blip before he is introduced. The same voice, slower and flatter, with one soft echo for distance | `INV19_M161.wav` | neutral, 12.5, 22 | `rubberband=pitch=1.25,aecho=0.9:0.6:13:0.3,highpass=f=160,vibrato=f=6.5:d=0.1,aecho=0.8:0.5:85:0.16` | 4 |

The Candy City's one-off Glonk (Vex, Daub, Agent Hush...) borrow the voice of a Glonk with a speaking part: `features/voice/voice_lines.gd` BIT_PARTS.

## Where each reference is used

| Reference | Source | Speakers |
|---|---|---|
| `ALICE.wav` | Kernel of Truth cast (invented synthetic voice). | moop |
| `BASH.wav` | Kernel of Truth cast (invented synthetic voice). | ray, glorp, swarm |
| `CEDAR.wav` | The owner's own voice, unshifted. From Kernel of Truth `production/voices/refs/CEDAR.wav`. | narrator, coach |
| `FINDER.wav` | Kernel of Truth cast (invented synthetic voice). | cap_farmer, zib |
| `INV05_M162.wav` | Invented for this game: voice_search seed 05, median pitch 162 Hz. | gus, cap_coach, rival_gus |
| `INV07_F269.wav` | Invented for this game: voice_search seed 07, median pitch 269 Hz. | pip |
| `INV101_F258.wav` | Invented for this game: voice_search seed 101, median pitch 258 Hz. | jinx |
| `INV108_M140.wav` | Invented for this game: voice_search seed 108, median pitch 140 Hz. | gumbert |
| `INV109_M117.wav` | Invented for this game: voice_search seed 109, median pitch 117 Hz. | hank |
| `INV131_M136.wav` | Invented for this game: voice_search seed 131, median pitch 136 Hz. | skids |
| `INV137_M110.wav` | Invented for this game: voice_search seed 137, median pitch 110 Hz. | sheriff |
| `INV13_F205.wav` | Invented for this game: voice_search seed 13, median pitch 205 Hz. | quarka |
| `INV143_F313.wav` | Invented for this game: voice_search seed 143, median pitch 313 Hz. | milo |
| `INV14_F241.wav` | Invented for this game: voice_search seed 14, median pitch 241 Hz. | kim |
| `INV15_F181.wav` | Invented for this game: voice_search seed 15, median pitch 181 Hz. | marge |
| `INV16_F215.wav` | Invented for this game: voice_search seed 16, median pitch 215 Hz. | june |
| `INV19_M161.wav` | Invented for this game: voice_search seed 19, median pitch 161 Hz. | cap_doctor, blip, diary, above |
| `INV20_F188.wav` | Invented for this game: voice_search seed 20, median pitch 188 Hz. | lorraine |
| `INV22_F283.wav` | Invented for this game: voice_search seed 22, median pitch 283 Hz. | nib |
| `INV24_F286.wav` | Invented for this game: voice_search seed 24, median pitch 286 Hz. | cap_kid |
| `INV25_F194.wav` | Invented for this game: voice_search seed 25, median pitch 194 Hz. | pell, dot |
| `INV27_F255.wav` | Invented for this game: voice_search seed 27, median pitch 255 Hz. | rival_sour |
| `INV28_F233.wav` | Invented for this game: voice_search seed 28, median pitch 233 Hz. | cap_courier |
| `INV32_M140.wav` | Invented for this game: voice_search seed 32, median pitch 140 Hz. | zeep |
| `INV35_M149.wav` | Invented for this game: voice_search seed 35, median pitch 149 Hz. | mayor, wim |
| `INV43_M126.wav` | Invented for this game: voice_search seed 43, median pitch 126 Hz. | ott |
| `INV44_M147.wav` | Invented for this game: voice_search seed 44, median pitch 147 Hz. | rival_fizz |
| `KITTY.wav` | Kernel of Truth cast (invented synthetic voice). | dispatch, rival_probe7 |
| `MONTY.wav` | Kernel of Truth cast (invented synthetic voice). | fudd, zorp, harold |

## Recasting

Replace a file here (10-20 s of clean speech; only use a real person's voice with their agreement) or point a speaker at another
reference in `cast.json`, then re-voice that speaker:

    ~/.venvs/zonos/bin/python tools/voice/generate.py --force --speaker marge
    ./godot.linuxbsd.editor.x86_64 --headless --import
