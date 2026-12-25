"""
Soundtrack for the cinematic NOTtEodo film -> out/soundtrack.wav (48 kHz stereo, -14 LUFS, <= -1.5 dBTP).

Only real recordings: one licensed music track cut on its bar lines, plus recorded SFX placed on the
picture's frames by their measured attack. Nothing is synthesised. Run fetch_audio.py first.

Music: "Golden Storm" (Mixkit, 130.25 BPM, bar = 1.84261 s). Film bar k starts at k * BAR.
"""
import json
import subprocess
from pathlib import Path

import imageio_ffmpeg
import numpy as np

HERE = Path(__file__).resolve().parent
SRC = HERE / "audio_src"
KENNEY = Path.home() / ".claude/plugins/cache/brag/brag/0.6.0/skills/brag/assets/sfx"
OUT = HERE / "out"
FF = imageio_ffmpeg.get_ffmpeg_exe()
SR = 48000
BEAT = 60 / 130.25
BAR = 4 * BEAT
PH = 0.1655                      # first downbeat in the source track (measured)
B = lambda k: k * BAR
src_beat = lambda n: PH + n * BEAT
T = dict(rise1=B(4), drop=B(5), capture=B(7), views=B(9), mods=B(11), priv=B(13), rise2=B(16), nodo=B(17),
         places=B(19), habits=B(21), wall=B(23), logo=B(25))
DUR = round(T["logo"] + 4.4, 3)
N = int(DUR * SR)
W, H = 1920, 1080


def load(path, rate=1.0):
    r = subprocess.run([FF, "-v", "error", "-i", str(path), "-f", "f32le", "-ac", "2", "-ar", str(SR), "-"], capture_output=True)
    x = np.frombuffer(r.stdout, np.float32).reshape(-1, 2).astype(np.float64)
    if rate != 1.0:   # varispeed (pitch and length together), like a tape
        idx = np.arange(0, len(x) - 1, rate)
        x = np.stack([np.interp(idx, np.arange(len(x)), x[:, c]) for c in (0, 1)], 1)
    return x


def ref_time(x, mode):
    """Where the sound 'lands': its envelope peak, or its first strong attack."""
    env = np.sqrt(np.convolve(np.mean(x ** 2, 1), np.ones(240) / 240, "same"))
    if mode == "start":
        return 0.0
    if mode == "onset":
        return np.argmax(env > env.max() * .12) / SR
    return env.argmax() / SR


bus = np.zeros((N, 2))
log = []


def place(path, at, db=0.0, pan=0.0, align="peak", trim=None, fade_in=0.004, fade_out=0.03, rate=1.0, length=None, reverse=False):
    x = load(path, rate)
    if trim:
        x = x[int(trim[0] * SR): int(trim[1] * SR) if trim[1] else None]
    if reverse:
        x = x[::-1]
    if length:
        x = x[: int(length * SR)]
    ref = ref_time(x, align)
    x = x.copy()
    fi, fo = max(1, min(len(x) // 2, int(fade_in * SR))), max(1, min(len(x) // 2, int(fade_out * SR)))
    x[:fi] *= np.linspace(0, 1, fi)[:, None]
    x[-fo:] *= np.linspace(1, 0, fo)[:, None]
    g = 10 ** (db / 20)
    lg, rg = np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4)
    x = x * g * np.array([lg, rg]) * np.sqrt(2)
    s = int(round((at - ref) * SR))
    a, b = max(0, s), min(N, s + len(x))
    if b > a:
        bus[a:b] += x[a - s: b - s]
    log.append({"at": round(at, 3), "file": Path(path).name, "db": db, "pan": round(pan, 2), "align": align})


def mx(i):   # Mixkit file by id
    p = SRC / "sfx" / f"{i}.wav"
    return p if p.exists() else SRC / "sfx" / f"{i}.mp3"


def kn(rel):
    return KENNEY / rel


# --- music: cut on bar lines ----------------------------------------------------------
def music():
    track = load(SRC / "470.mp3")
    # (film start, source start beat, length in bars, nudge s). The nudge puts each section's measured
    # hero kick (low band, not the beat grid) exactly on the picture's cut: the track is not quantised.
    segs = [
        (0.0, 80, 4, 0.0),         # bass breakdown: the problem
        (B(4), 96, 1, .068),       # riser, contiguous with the drop
        (B(5), 100, 8, .068),      # the drop: kick measured +68 ms after the grid
        (B(13), 164, 3, .029),     # breakdown: privacy
        (B(16), 96, 1, -.050),     # riser again, contiguous in feel with the next block
        (B(17), 132, 8, -.050),    # second full section: kick measured -50 ms
        (B(25), 180, 4.6, 0.0),    # airy tail under the mark
    ]
    out = np.zeros((N, 2))
    xf = int(0.012 * SR)
    for fs, sb, bars, nudge in segs:
        a = int((src_beat(sb) + nudge) * SR) - xf
        seg = track[a: a + int(bars * BAR * SR) + 2 * xf].copy()
        seg[:2 * xf] *= np.linspace(0, 1, 2 * xf)[:, None]
        seg[-2 * xf:] *= np.linspace(1, 0, 2 * xf)[:, None]
        s = int(fs * SR) - xf
        e = min(N, s + len(seg))
        out[max(0, s):e] += seg[max(0, -s): e - s]
    fi = int(0.35 * SR)
    out[:fi] *= np.linspace(0, 1, fi)[:, None]
    t = np.arange(N) / SR
    out *= np.where(t > 48.3, np.cos(np.clip((t - 48.3) / (DUR - 48.3), 0, 1) * np.pi / 2) ** 2, 1)[:, None]
    return out


# --- the page's own random layout (same LCG as film.html), so sounds sit where things move ---
def lcg(seed):
    s = seed & 0xFFFFFFFF
    def r():
        nonlocal s
        s = (s * 1664525 + 1013904223) & 0xFFFFFFFF
        return s / 4294967296
    return r


def fragments():
    r, out, nf = lcg(42), [], 50
    for i in range(nf):
        depth = .55 + r() * .6
        x = r() * W
        y = r() * H
        if abs(y - H * .5) < 90 and r() < .7:
            y += (-1 if y < H * .5 else 1) * 150
        r(); r(); r(); r(); r()                 # rot, vx, vy, ph, badge
        out.append((.03 + 6.9 * (i / nf) ** 1.25, x, depth))
    return out


def main():
    global bus
    m = music()

    # ACT I — the problem
    place(mx(1177), 0.0, -22, align="start", trim=(0.5, 10.2), fade_in=.6, fade_out=1.2)       # low wind bed
    pops = [kn("interface/drop_001.ogg"), mx(2356), mx(2357), kn("interface/drop_002.ogg")]
    for i, (a, x, depth) in enumerate(fragments()):
        if a < 3.6 and i % 2:
            continue
        rate = 0.86 + 0.28 * ((i * 37) % 11) / 10
        place(pops[i % 4], a + .02, db=-21 + 7 * (depth - .55) + (3 if a > 5 else 0), pan=(x / W * 2 - 1) * .75, align="onset", rate=rate)
    place(mx(498), 3.686, -9, align="onset")                       # heartbeat on "None of them…"
    place(mx(498), 5.529, -12, align="onset")
    place(mx(1021), 6.42, -20, pan=-.4, align="onset")
    place(mx(1031), 6.93, -19, pan=.45, align="onset")
    place(mx(1486), 8.55, -10, align="peak", fade_out=.4)          # the pull to the centre
    place(mx(790), T["drop"] - .03, -9, align="peak", fade_out=.05)  # riser into the drop
    place(mx(788), T["drop"] - .02, -6, align="onset", reverse=True, trim=(1.95, 4.4), fade_in=.3, fade_out=.004)  # reversed boom: the suck

    # DROP — one calm place
    place(mx(788), T["drop"], -3, align="onset", trim=(1.9, None), fade_out=1.5)
    place(mx(2909), T["drop"], -8, align="onset", fade_out=1.0)
    r2 = lcg(7)
    for i in range(8):
        d = i * .028 + r2() * .03; r2()
        place(kn(f"casino/card-slide-{1 + i % 8}.ogg"), T["drop"] + d + .05, -19, pan=((i % 4) / 3 * 2 - 1) * .6, align="onset")
    place(kn("impact/impactSoft_medium_001.ogg"), T["drop"] + 2.02, -14, align="onset")      # pods seat
    place(kn("interface/click_003.ogg"), 12.44, -12, pan=-.35, align="onset")              # task ticked

    # CAPTURE
    place(mx(3115), T["capture"] + .05, -15, align="peak")
    full = "Lunch with Maya tomorrow 1 pm  ₹640"
    for k in range(len(full)):
        if full[k] == " " and k and full[k - 1] == " ":
            continue
        tk = T["capture"] + .15 + 1.05 * (k + .5) / len(full)
        place(kn(f"keyboard/keypress-{1 + (k * 7) % 32:03d}.wav"), tk, -17 + (k % 3), pan=-.1 + .2 * k / len(full), align="onset")
    place(mx(2573), 14.16, -16, align="onset")
    place(mx(164), 14.62, -13, align="peak")
    for i in range(3):
        place(kn(f"impact/impactSoft_medium_00{i + 2}.ogg"), 14.74 + i * BEAT / 2 + .06, -11, pan=(i - 1) * .55, align="onset")
    place(mx(1490), T["views"] - .05, -14, align="peak")

    # TWO VIEWS
    place(mx(1469), T["views"] + .18, -15, align="peak")
    for tp in (18.27, 19.19):
        place(kn("ui/switch2.ogg"), tp, -10, pan=.45, align="onset")
    for tw in (18.43, 19.35):
        place(mx(3120), tw + .02, -11, align="onset")
        place(kn("impact/impactSoft_medium_004.ogg"), tw + .02, -17, align="onset")

    # ONE APP FOR …
    place(mx(1492), T["mods"] + .05, -13, align="peak")
    for idx in range(13):
        tt = T["mods"] + idx * BEAT / 2
        place(kn(f"ui/click{1 + idx % 5}.ogg"), tt + .01, -23 + (6 if idx == 12 else 0), pan=(-.25 if idx % 2 else .25), align="onset")
    place(kn("impact/impactBell_heavy_000.ogg"), T["mods"] + 12 * BEAT / 2 + .02, -17, align="onset")

    # PRIVATE BY DEFAULT
    place(mx(2297), T["priv"], -15, align="start", fade_in=.08, fade_out=1.0, length=5.6)
    place(mx(498), T["priv"] + .01, -8, align="onset")
    place(mx(2950), 24.95, -21, align="onset")
    place(mx(1031), 25.55, -24, pan=.3, align="onset")
    for k, tt in enumerate([24.3, 24.85, 25.35, 25.8, 26.2, 26.5]):          # dial ratchet slowing down
        place(mx(2856), tt, -24 + k, pan=.2 * (-1) ** k, align="onset", rate=1.15 - .03 * k, length=.15)
    place(mx(2853), 26.72, -9, align="onset")
    place(mx(2849), 27.64, -10, align="onset")

    # AND IT THINKS AHEAD
    place(mx(645), T["nodo"] - .02, -10, align="peak", fade_out=.06)
    place(mx(1486), T["nodo"] - .3, -14, align="peak", fade_out=.3)

    # NODO
    place(mx(2908), T["nodo"], -9, align="onset", fade_out=.8)
    qt = "What did I promise Maya?"
    for k in range(len(qt)):
        place(kn(f"keyboard/keypress-{1 + (k * 11) % 32:03d}.wav"), T["nodo"] + .25 + .8 * (k + .5) / len(qt), -18 + (k % 2), pan=.35, align="onset")
    place(mx(2356), T["nodo"] + 1.1, -15, pan=.35, align="onset")
    place(mx(2342), T["nodo"] + 1.28, -19, pan=.25, align="onset")
    for i in range(2):
        place(kn(f"interface/click_00{i + 2}.ogg"), T["nodo"] + 2.6 + i * .12, -14, pan=.3, align="onset")

    # PLACES
    place(mx(1469), T["places"] + .12, -15, align="peak")
    place(mx(951), 36.92, -9, pan=.35, align="onset")
    place(kn("impact/impactSoft_heavy_001.ogg"), 36.84, -13, pan=.25, align="onset")

    # HABITS + FOCUS
    place(mx(3115), T["habits"] + .06, -15, align="peak")
    place(kn("interface/select_008.ogg"), 39.62, -10, pan=-.35, align="onset")
    place(kn("impact/impactBell_heavy_003.ogg"), 39.66, -17, pan=-.35, align="onset")
    place(kn("ui/switch5.ogg"), 40.55, -11, pan=.35, align="onset")

    # THE WALL, then the mark
    place(mx(1492), T["wall"] + .05, -13, align="peak")
    place(mx(2918), T["logo"] - .04, -15, align="peak", fade_out=.05)
    place(mx(2909), T["logo"], -5, align="onset", fade_out=1.2)
    place(mx(2908), T["logo"], -9, align="onset", fade_out=1.4)
    place(mx(788), T["logo"], -2, align="onset", trim=(1.9, 6.1), fade_out=1.8)
    place(mx(2900), T["logo"], -9, align="peak", trim=(2.7, 7.0), fade_in=.15, fade_out=1.6)
    place(mx(2586), T["logo"] + 1.15, -18, align="peak", fade_out=.6)

    mix = m * 10 ** (-1.5 / 20) + bus
    mix[np.abs(np.arange(N) / SR - DUR) < 0.002] = 0
    OUT.mkdir(exist_ok=True)
    raw = OUT / "_premaster.wav"
    write_wav(raw, mix)
    master(raw, OUT / "soundtrack.wav")
    (OUT / "sound_cues.json").write_text(json.dumps(log, indent=1))
    print(f"{len(log)} sounds placed")


def write_wav(path, x):
    pcm = np.clip(x, -1, 1)
    subprocess.run([FF, "-y", "-v", "error", "-f", "f64le", "-ar", str(SR), "-ac", "2", "-i", "-", "-c:a", "pcm_f32le", str(path)],
                   input=pcm.astype(np.float64).tobytes(), check=True)


def master(src, dst, target=-14.0, tp=-1.5):
    """Gentle high-pass, a limiter, then a two-pass linear loudness normalisation."""
    pre = "highpass=f=28,alimiter=limit=0.89:attack=4:release=60:level=false"
    r = subprocess.run([FF, "-v", "info", "-i", str(src), "-af", f"{pre},loudnorm=I={target}:TP={tp}:LRA=11:print_format=json", "-f", "null", "-"],
                       capture_output=True, text=True)
    js = json.loads(r.stderr[r.stderr.rfind("{"): r.stderr.rfind("}") + 1])
    ln = (f"loudnorm=I={target}:TP={tp}:LRA=11:measured_I={js['input_i']}:measured_TP={js['input_tp']}:measured_LRA={js['input_lra']}"
          f":measured_thresh={js['input_thresh']}:offset={js['target_offset']}:linear=true:print_format=json")
    r = subprocess.run([FF, "-y", "-v", "info", "-i", str(src), "-af", f"{pre},{ln}", "-ar", str(SR), "-c:a", "pcm_s24le", str(dst)],
                       capture_output=True, text=True)
    js2 = json.loads(r.stderr[r.stderr.rfind("{"): r.stderr.rfind("}") + 1])
    print(f"master: {js2['output_i']} LUFS, {js2['output_tp']} dBTP ({js2['normalization_type']})")


if __name__ == "__main__":
    main()
