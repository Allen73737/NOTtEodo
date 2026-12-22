"""
NOTtEodo Launch Commercial v4 — Seamless Musical Bridge & Blended In-Key SFX Mix
Uses `happy-beats-business-moves-vol-9-by-ende-dot-app.mp3` (E Major, 114.84 BPM,
by Sascha Ende / ende.app, CC BY 4.0) paired with custom, zero-harshness,
in-key (E Major) tactile SFX glued into ONE shared warm dark stereo reverb bus:
  - Fixes the 37-38s gap with a seamless low-pass reverb carry + reversed B->E
    velvet chord swell bridging straight into the 38.0s Dawn Lockup.
  - Adds subtle, musically tuned felt plucks, stereo silk curtain sweeps,
    carousel glides, soft keyboard thocks, vault latch, and chest-warm smash drops.
  - Warm mastering: highpass 32 Hz, -3.5 dB @ 3.5 kHz ear-comfort dip, 10.5 kHz
    roll-off, natural studio dynamics, safety peak limiter (-1.5 dBFS, ~-16 LUFS).

Music Credit (CC BY 4.0): "Music: Sascha Ende, ende.app (CC BY 4.0)"
"""

import os
import subprocess
import wave
import numpy as np
import imageio_ffmpeg

FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()
SR = 48000
DUR = 42.0
N = int(SR * DUR)

MUSIC_PATH = r"C:\Users\allen\.gemini\antigravity\skills\brag\assets\music\happy-beats-business-moves-vol-9-by-ende-dot-app.mp3"
BRAG_SFX = r"C:\Users\allen\.gemini\antigravity\skills\brag\assets\sfx"
SCRATCH = r"C:\Users\allen\.gemini\antigravity\brain\5cbb193b-092a-46d1-ad4f-15f4d6d15db8\scratch\commercial_v2"
os.makedirs(SCRATCH, exist_ok=True)


def decode_audio(path: str, lowpass_hz: float | None = None, max_dur: float | None = None) -> np.ndarray:
    """Decode any audio file to float64 stereo [samples, 2] at 48 kHz."""
    cmd = [FFMPEG, "-y", "-i", path]
    if max_dur is not None:
        cmd += ["-t", f"{max_dur:.3f}"]
    if lowpass_hz is not None:
        cmd += ["-af", f"lowpass=f={int(lowpass_hz)}:poles=2"]
    cmd += ["-f", "s16le", "-acodec", "pcm_s16le", "-ar", str(SR), "-ac", "2", "-"]
    r = subprocess.run(cmd, capture_output=True)
    if r.returncode != 0 or not r.stdout:
        raise RuntimeError(f"Failed decoding {path}: {r.stderr.decode('utf-8', 'ignore')[-400:]}")
    pcm = np.frombuffer(r.stdout, dtype=np.int16).astype(np.float64) / 32768.0
    if len(pcm) % 2:
        pcm = pcm[:-1]
    return np.stack([pcm[0::2], pcm[1::2]], axis=1)


def one_pole_lp_stereo(sig: np.ndarray, cutoff_hz: np.ndarray | float) -> np.ndarray:
    """Smooth zero-ringing one-pole low-pass filter (supports swept cutoff array)."""
    out = np.empty_like(sig)
    if np.ndim(cutoff_hz) == 0:
        a = 1.0 - np.exp(-2.0 * np.pi * float(cutoff_hz) / SR)
        y0 = y1 = 0.0
        for i in range(len(sig)):
            y0 += a * (sig[i, 0] - y0)
            y1 += a * (sig[i, 1] - y1)
            out[i, 0] = y0
            out[i, 1] = y1
        return out
    alphas = 1.0 - np.exp(-2.0 * np.pi * np.clip(cutoff_hz, 80.0, 20000.0) / SR)
    y0 = y1 = 0.0
    for i in range(len(sig)):
        a = alphas[i]
        y0 += a * (sig[i, 0] - y0)
        y1 += a * (sig[i, 1] - y1)
        out[i, 0] = y0
        out[i, 1] = y1
    return out


def env_fade(sig: np.ndarray, att_s: float = 0.008, rel_s: float = 0.06) -> np.ndarray:
    out = sig.copy()
    na = min(int(att_s * SR), len(out) // 2)
    nr = min(int(rel_s * SR), len(out) // 2)
    if na > 0:
        ramp = np.sin(np.linspace(0.0, np.pi * 0.5, na)) ** 1.5
        out[:na] *= ramp[:, None]
    if nr > 0:
        ramp = np.cos(np.linspace(0.0, np.pi * 0.5, nr)) ** 1.5
        out[-nr:] *= ramp[:, None]
    return out


def normalize_peak(sig: np.ndarray, target: float = 0.9) -> np.ndarray:
    p = float(np.max(np.abs(sig)))
    return sig * (target / p) if p > 1e-6 else sig


def pan_mono(mono: np.ndarray, pan: float | np.ndarray = 0.0) -> np.ndarray:
    ang = (np.clip(pan, -1.0, 1.0) + 1.0) * (np.pi / 4.0)
    return np.stack([mono * np.cos(ang), mono * np.sin(ang)], axis=1)


def to_pan(sig: np.ndarray, pan: float | np.ndarray = 0.0) -> np.ndarray:
    mono = 0.5 * (sig[:, 0] + sig[:, 1])
    return pan_mono(mono, pan)


def mix_at(bus: np.ndarray, t_start: float, clip: np.ndarray, gain: float = 1.0, rev_bus: np.ndarray | None = None, rev: float = 0.0):
    i0 = int(round(t_start * SR))
    if i0 >= len(bus):
        return
    if i0 < 0:
        clip = clip[-i0:]
        i0 = 0
    m = min(len(clip), len(bus) - i0)
    if m <= 0:
        return
    bus[i0:i0 + m] += clip[:m] * gain
    if rev_bus is not None and rev > 0.0:
        rev_bus[i0:i0 + m] += clip[:m] * (gain * rev)


def place_music_segment(bus: np.ndarray, full_track: np.ndarray, src_start_s: float, dst_start_s: float, dur_s: float, fin_s: float = 0.25, fout_s: float = 0.25, gain: float = 1.0):
    s0 = int(round(src_start_s * SR))
    n = int(round(dur_s * SR))
    seg = full_track[s0:s0 + n].copy()
    if len(seg) < n:
        seg = np.vstack([seg, np.zeros((n - len(seg), 2), dtype=np.float64)])
    seg = env_fade(seg, att_s=fin_s, rel_s=fout_s)
    mix_at(bus, dst_start_s, seg, gain=gain)


def m2hz(m: float) -> float:
    return 440.0 * (2.0 ** ((m - 69.0) / 12.0))


# ==============================================================================
# WARM, IN-KEY, ZERO-HARSHNESS TONAL & AIR INSTRUMENTS (E MAJOR)
# ==============================================================================
def felt_pluck(midi: float, dur: float = 1.15, vel: float = 0.22, pan: float = 0.0) -> np.ndarray:
    """Warm damped felt marimba / electric-piano harmonic pluck (no metallic ring)."""
    n = int(round(dur * SR))
    t = np.arange(n) / SR
    f = m2hz(midi)
    att = 1.0 - np.exp(-t / 0.012)
    body = (
        np.sin(2 * np.pi * f * t) * np.exp(-t * 2.9)
        + 0.22 * np.sin(2 * np.pi * (f * 2.0) * t) * np.exp(-t * 6.5)
        + 0.06 * np.sin(2 * np.pi * (f * 3.0) * t) * np.exp(-t * 11.0)
    )
    tail = np.clip((dur - t) / 0.14, 0.0, 1.0)
    sig = pan_mono(body * att * tail * vel, pan)
    return one_pole_lp_stereo(sig, 1850.0)


def felt_pad_swell(midis: list[float], dur: float, vel: float = 0.16, att: float = 0.35, rel: float = 0.85, lp_hz: float = 1350.0, reverse: bool = False) -> np.ndarray:
    """Silky analog felt chord pad in E Major (supports reverse swells!)."""
    n = int(round(dur * SR))
    t = np.arange(n) / SR
    sl = np.zeros(n)
    sr_ch = np.zeros(n)
    for i, m in enumerate(midis):
        f = m2hz(m)
        det = 0.0028 * (i - (len(midis) - 1) / 2.0)
        sl += (np.sin(2 * np.pi * f * (1 - det) * t) + 0.16 * np.sin(2 * np.pi * f * 2 * (1 - det) * t)) / len(midis)
        sr_ch += (np.sin(2 * np.pi * f * (1 + det) * t) + 0.16 * np.sin(2 * np.pi * f * 2 * (1 + det) * t)) / len(midis)
    stereo = np.stack([sl, sr_ch], axis=1)
    if reverse:
        # Exponential pull peaking cleanly right at the end of the swell
        p = t / max(dur, 1e-6)
        env = (p ** 2.6) * np.clip((dur - t) / 0.045, 0.0, 1.0)
        lp_sweep = 280.0 * ((lp_hz / 280.0) ** (p ** 1.4))
        stereo = one_pole_lp_stereo(stereo, lp_sweep) * (env[:, None] * vel)
    else:
        env = np.clip(t / max(att, 0.02), 0.0, 1.0) * np.clip((dur - t) / max(rel, 0.02), 0.0, 1.0)
        env = env * env * (3.0 - 2.0 * env)
        stereo = one_pole_lp_stereo(stereo, lp_hz) * (env[:, None] * vel)
    return stereo


def sub_cushion(dur: float = 0.65, f0: float = 92.0, f1: float = 41.2, vel: float = 0.32) -> np.ndarray:
    """Chest-warm pitched sub drop (zero click, zero harshness)."""
    n = int(round(dur * SR))
    t = np.arange(n) / SR
    f = f1 + (f0 - f1) * np.exp(-t * 11.0)
    ph = 2 * np.pi * np.cumsum(f) / SR
    env = (1.0 - np.exp(-t / 0.010)) * np.exp(-t * 4.4)
    tail = np.clip((dur - t) / 0.08, 0.0, 1.0)
    mono = np.sin(ph) * env * tail * vel
    return pan_mono(mono, 0.0)


def velvet_whoosh(dur: float = 0.72, f_start: float = 240.0, f_end: float = 1100.0, pan_start: float = -0.35, pan_end: float = 0.35, vel: float = 0.16, peak_pos: float = 0.62, seed: int = 11) -> np.ndarray:
    """Silky, hiss-free filtered pink-ish air sweep (never exceeds ~1.6 kHz)."""
    n = int(round(dur * SR))
    rng = np.random.default_rng(seed)
    white = rng.normal(0.0, 1.0, n)
    # Soften white -> warm pink-brown noise via cumulative integration with leak
    pink = np.empty(n)
    y = 0.0
    for i in range(n):
        y = 0.965 * y + 0.035 * white[i]
        pink[i] = y
    pink = pink / max(np.max(np.abs(pink)), 1e-6)
    # Remove sub rumble via slow moving average subtraction
    k = int(0.008 * SR)
    lp_slow = np.convolve(pink, np.ones(k) / k, mode="same")
    body = pink - 0.65 * lp_slow
    body = body / max(np.max(np.abs(body)), 1e-6)

    p = np.linspace(0.0, 1.0, n)
    # Asymmetric smooth breath envelope
    up = np.sin(np.clip(p / max(peak_pos, 1e-4), 0.0, 1.0) * np.pi * 0.5) ** 1.9
    dn = np.cos(np.clip((p - peak_pos) / max(1.0 - peak_pos, 1e-4), 0.0, 1.0) * np.pi * 0.5) ** 1.7
    env = np.where(p <= peak_pos, up, dn)
    pan_arr = pan_start + (pan_end - pan_start) * p
    cutoff = f_start * ((f_end / f_start) ** (p ** 1.15))
    sig = pan_mono(body * env * vel, pan_arr)
    return one_pole_lp_stereo(sig, cutoff)


def soft_shutter_thock(vel: float = 0.20, pan: float = 0.0) -> np.ndarray:
    """Warm muffled camera/dial mechanical double-thock (pure woody low-mid)."""
    n = int(round(0.11 * SR))
    t = np.arange(n) / SR
    p1 = np.sin(2 * np.pi * 310.0 * t) * np.exp(-t * 85.0)
    t2 = np.maximum(t - 0.034, 0.0)
    m2 = (t >= 0.034).astype(np.float64)
    p2 = m2 * np.sin(2 * np.pi * 460.0 * t2) * np.exp(-t2 * 95.0) * 0.72
    mono = (p1 + p2) * vel
    return one_pole_lp_stereo(pan_mono(mono, pan), 1100.0)


def apply_warm_reverb(rev_in: np.ndarray) -> np.ndarray:
    """Shared multi-tap dark studio room reverb (glues BGM & SFX together)."""
    taps = [
        (0.073, 0.34, True),
        (0.129, 0.27, False),
        (0.197, 0.22, True),
        (0.283, 0.17, False),
        (0.391, 0.13, True),
        (0.523, 0.09, False),
        (0.677, 0.06, True),
    ]
    wet = np.zeros_like(rev_in)
    for ds, g, swap in taps:
        d = int(round(ds * SR))
        if d >= len(rev_in):
            continue
        if swap:
            wet[d:, 0] += rev_in[:-d, 1] * g
            wet[d:, 1] += rev_in[:-d, 0] * g
        else:
            wet[d:, 0] += rev_in[:-d, 0] * g
            wet[d:, 1] += rev_in[:-d, 1] * g
    # Keep reverb silky dark so it never adds hiss or mud
    return one_pole_lp_stereo(wet, 1950.0)


def main():
    print("Decoding real studio music track (vol-9, E Major, Sascha Ende / ende.app, CC BY 4.0)...")
    music_full = decode_audio(MUSIC_PATH)
    music_bus = np.zeros((N, 2), dtype=np.float64)
    sfx_bus = np.zeros((N, 2), dtype=np.float64)
    rev_bus = np.zeros((N, 2), dtype=np.float64)

    # ==========================================================================
    # MUSIC BED — Cohesive E Major edit with SEAMLESS 37 -> 38s bridge
    # ==========================================================================
    # Segment A (0.00 -> 24.75s): Uninterrupted intro -> warm groove (16.86s)
    seg_a = music_full[0:int(round(24.75 * SR))].copy()
    n_a = len(seg_a)
    ta = np.arange(n_a) / SR
    cutoff_a = np.full(n_a, 13000.0, dtype=np.float64)
    m_open = ta < 2.35
    cutoff_a[m_open] = 1250.0 + (2200.0 - 1250.0) * (ta[m_open] / 2.35)
    m_bloom = (ta >= 2.35) & (ta < 3.15)
    p = (ta[m_bloom] - 2.35) / 0.80
    cutoff_a[m_bloom] = 2200.0 * ((13000.0 / 2200.0) ** p)
    seg_a = one_pole_lp_stereo(seg_a, cutoff_a)
    seg_a = env_fade(seg_a, att_s=0.16, rel_s=0.45)
    g_a = np.ones(n_a, dtype=np.float64)
    g_a[ta < 2.35] = 0.78 + 0.14 * (ta[ta < 2.35] / 2.35)
    g_a[(ta >= 2.35) & (ta < 2.75)] = 0.92 + 0.08 * ((ta[(ta >= 2.35) & (ta < 2.75)] - 2.35) / 0.40)
    seg_a *= g_a[:, None]
    mix_at(music_bus, 0.0, seg_a, gain=0.90)

    # Segment B (24.22 -> 28.00s): Real intimate stripped-back breakdown (src 50.53s)
    place_music_segment(
        music_bus, music_full,
        src_start_s=50.53, dst_start_s=24.22, dur_s=3.80,
        fin_s=0.22, fout_s=0.16, gain=0.93,
    )

    # Segment C (27.98 -> 38.25s): Real full groove (src 67.35s) — let it CARRY
    # warmly across 37.0 -> 38.0s via a dreamy low-pass suction sweep instead of
    # cutting out to a dead hole! Sends rich tail into shared reverb bus.
    seg_c_len = int(round(10.27 * SR))
    sc0 = int(round(67.35 * SR))
    seg_c = music_full[sc0:sc0 + seg_c_len].copy()
    tc = np.arange(len(seg_c)) / SR
    cutoff_c = np.full(len(seg_c), 13000.0, dtype=np.float64)
    # Dst 37.10 -> 38.10 corresponds to tc 9.12 -> 10.12
    m_melt = tc >= 9.05
    pm = np.clip((tc[m_melt] - 9.05) / 1.15, 0.0, 1.0)
    cutoff_c[m_melt] = 13000.0 * ((380.0 / 13000.0) ** (pm ** 0.85))
    seg_c = one_pole_lp_stereo(seg_c, cutoff_c)
    seg_c = env_fade(seg_c, att_s=0.025, rel_s=0.42)
    # Gentle volume cushion (stays warmly audible at 37.5-38.0, never drops to silence!)
    gc = np.ones(len(seg_c), dtype=np.float64)
    m_dim = tc >= 9.25
    pd = np.clip((tc[m_dim] - 9.25) / 0.98, 0.0, 1.0)
    gc[m_dim] = 0.28 + 0.72 * (np.cos(pd * np.pi * 0.5) ** 1.4)
    seg_c *= gc[:, None]
    mix_at(music_bus, 27.98, seg_c, gain=0.92)
    # Feed 36.8-37.9s of Segment C gently into shared reverb so it blooms into 38.0s!
    r0 = int(round(8.82 * SR))
    r1 = int(round(9.95 * SR))
    rev_send_c = env_fade(seg_c[r0:r1], att_s=0.35, rel_s=0.35)
    mix_at(rev_bus, 27.98 + 8.82, rev_send_c, gain=0.28)

    # Segment D (37.96 -> 42.00s): Natural final resolved E Major chords (src 108.41s)
    seg_d_raw = music_full[int(round(108.41 * SR)):int(round(112.45 * SR))].copy()
    if len(seg_d_raw) < int(round(4.04 * SR)):
        seg_d_raw = np.vstack([seg_d_raw, np.zeros((int(round(4.04 * SR)) - len(seg_d_raw), 2))])
    seg_d = one_pole_lp_stereo(seg_d_raw, 8200.0)
    seg_d = env_fade(seg_d, att_s=0.14, rel_s=1.25)
    mix_at(music_bus, 37.96, seg_d, gain=0.96, rev_bus=rev_bus, rev=0.22)

    # Subtle room glue from the music bus on key emotional moments (keeps SFX sounding native)
    # (gentle send only during breakdown & dawn so it stays crisp and punchy elsewhere)
    mix_at(rev_bus, 24.22, music_bus[int(24.22 * SR):int(28.00 * SR)], gain=0.07)

    # ==========================================================================
    # BLENDED, IN-KEY (E MAJOR) ORGANIC & MUSICAL SOUND EFFECTS
    # ==========================================================================
    def load_foley(rel: str, lp_hz: float, max_dur: float | None = None) -> np.ndarray:
        return normalize_peak(decode_audio(os.path.join(BRAG_SFX, rel), lowpass_hz=lp_hz, max_dur=max_dur), 0.9)

    soft_heavy = env_fade(load_foley(r"impact\impactSoft_heavy_000.ogg", 1500), 0.004, 0.14)
    soft_med = env_fade(load_foley(r"impact\impactSoft_medium_001.ogg", 1450), 0.004, 0.08)
    wood_med = env_fade(load_foley(r"impact\impactWood_medium_000.ogg", 1100), 0.003, 0.08)
    wood_tock = env_fade(load_foley(r"impact\impactWood_medium_000.ogg", 800, max_dur=0.06), 0.002, 0.03)
    wood_light = env_fade(load_foley(r"impact\impactWood_light_001.ogg", 1400), 0.003, 0.08)
    card_slide_a = env_fade(load_foley(r"casino\card-slide-2.ogg", 1650), 0.010, 0.12)
    card_slide_b = env_fade(load_foley(r"casino\card-slide-1.ogg", 1550), 0.010, 0.12)
    card_place = env_fade(load_foley(r"casino\card-place-1.ogg", 1700), 0.006, 0.10)
    drop_soft = env_fade(load_foley(r"interface\drop_002.ogg", 1550), 0.003, 0.06)
    key_thock = env_fade(load_foley(r"keyboard\keypress-007.wav", 1500, max_dur=0.085), 0.002, 0.04)

    # --- ACT 0 (0.0 -> 3.4s): Chaos paper cards -> magnetic collapse into ribbon N ---
    mix_at(sfx_bus, 0.25, to_pan(card_slide_a, -0.45), gain=0.065, rev_bus=rev_bus, rev=0.25)
    mix_at(sfx_bus, 0.78, to_pan(card_slide_b, 0.40), gain=0.065, rev_bus=rev_bus, rev=0.25)
    mix_at(sfx_bus, 1.38, to_pan(card_slide_a, -0.15), gain=0.075, rev_bus=rev_bus, rev=0.28)
    # Magnetic pull & reversed B->E felt swell right into 2.35s ribbon N lock!
    mix_at(sfx_bus, 1.55, velvet_whoosh(0.84, 220, 1180, -0.30, 0.0, vel=0.14, peak_pos=0.88, seed=1), gain=1.0, rev_bus=rev_bus, rev=0.35)
    mix_at(sfx_bus, 1.65, felt_pad_swell([59, 64, 71], 0.74, vel=0.13, lp_hz=1450, reverse=True), gain=1.0, rev_bus=rev_bus, rev=0.45)
    mix_at(sfx_bus, 2.34, soft_heavy, gain=0.18)
    mix_at(sfx_bus, 2.34, sub_cushion(0.75, 88, 41.2, vel=0.26))
    # Ribbon N completion harmonic glow (E4 + B4)
    mix_at(sfx_bus, 2.36, felt_pluck(64, 1.4, vel=0.10, pan=-0.18), rev_bus=rev_bus, rev=0.55)
    mix_at(sfx_bus, 2.48, felt_pluck(71, 1.5, vel=0.09, pan=0.18), rev_bus=rev_bus, rev=0.55)

    # --- ACT I (3.4 -> 7.4s): Hero Phone circle reveal + 4 capability pills ---
    mix_at(sfx_bus, 3.16, velvet_whoosh(0.68, 260, 980, -0.20, 0.25, vel=0.12, peak_pos=0.45, seed=2), rev_bus=rev_bus, rev=0.35)
    mix_at(sfx_bus, 3.38, soft_med, gain=0.12)
    # 4 ascending E-major pentatonic felt marimba taps synced to the capability pills (4.15 + i*0.11)
    for i, midi in enumerate([64, 66, 68, 71]):
        mix_at(sfx_bus, 4.15 + i * 0.11, felt_pluck(midi, 0.85, vel=0.068, pan=-0.30 + i * 0.20), rev_bus=rev_bus, rev=0.45)

    # --- ACT II (7.4 -> 13.4s): Ink wash -> live Aa curtain -> split duo ---
    mix_at(sfx_bus, 7.05, velvet_whoosh(0.78, 950, 240, 0.55, -0.15, vel=0.13, peak_pos=0.46, seed=3), rev_bus=rev_bus, rev=0.38)
    mix_at(sfx_bus, 7.38, soft_heavy, gain=0.17)
    mix_at(sfx_bus, 7.38, sub_cushion(0.68, 96, 46.2, vel=0.22))
    # Stereo-tracking silk curtain sweeps (L -> R at 7.75-9.15, R -> center at 9.20-10.25)
    mix_at(sfx_bus, 7.78, to_pan(card_slide_a, np.linspace(-0.55, 0.55, len(card_slide_a))), gain=0.095, rev_bus=rev_bus, rev=0.30)
    mix_at(sfx_bus, 8.20, velvet_whoosh(0.95, 320, 920, -0.55, 0.55, vel=0.085, peak_pos=0.50, seed=4), rev_bus=rev_bus, rev=0.32)
    mix_at(sfx_bus, 9.20, velvet_whoosh(0.92, 860, 340, 0.55, 0.0, vel=0.080, peak_pos=0.45, seed=5), rev_bus=rev_bus, rev=0.30)
    # Split duo open snap (10.50s)
    mix_at(sfx_bus, 10.48, wood_light, gain=0.10, rev_bus=rev_bus, rev=0.25)
    mix_at(sfx_bus, 10.50, felt_pluck(64, 1.1, vel=0.08, pan=-0.28), rev_bus=rev_bus, rev=0.50)
    mix_at(sfx_bus, 10.54, felt_pluck(68, 1.1, vel=0.075, pan=0.28), rev_bus=rev_bus, rev=0.50)

    # --- ACT III (13.4 -> 18.8s): Horizontal curtain -> 3D Carousel Orbit ---
    mix_at(sfx_bus, 13.10, velvet_whoosh(0.65, 240, 1050, 0.0, 0.0, vel=0.12, peak_pos=0.50, seed=6), rev_bus=rev_bus, rev=0.35)
    mix_at(sfx_bus, 13.38, soft_med, gain=0.11)
    # 3 orbiting phone glides (Travel 13.42, Journal 15.20, Moodboard 17.00)
    for ct, pan, midi in [(13.42, -0.35, 64), (15.20, 0.0, 66), (17.00, 0.35, 68)]:
        if ct > 14.0:
            mix_at(sfx_bus, ct - 0.14, velvet_whoosh(0.55, 280, 820, pan - 0.35, pan, vel=0.09, peak_pos=0.52, seed=int(ct * 10)), rev_bus=rev_bus, rev=0.32)
        mix_at(sfx_bus, ct, to_pan(card_place, pan), gain=0.095, rev_bus=rev_bus, rev=0.25)
        mix_at(sfx_bus, ct, felt_pluck(midi, 1.0, vel=0.075, pan=pan), rev_bus=rev_bus, rev=0.45)

    # --- ACT IV (18.8 -> 24.4s): Ivory Reset + Heatmap Wave + ₹500 Ring ---
    mix_at(sfx_bus, 18.50, velvet_whoosh(0.68, 280, 1100, 0.45, -0.35, vel=0.12, peak_pos=0.48, seed=7), rev_bus=rev_bus, rev=0.35)
    mix_at(sfx_bus, 18.78, soft_heavy, gain=0.15)
    mix_at(sfx_bus, 18.78, sub_cushion(0.62, 92, 46.2, vel=0.20))
    # Ascending delicate droplets + E-major pentatonic shimmer on heatmap & envelopes
    for dt, pan, midi in [(19.55, -0.30, 66), (19.95, -0.10, 68), (20.35, 0.15, 71), (20.75, 0.30, 73), (21.18, 0.32, 76)]:
        mix_at(sfx_bus, dt, to_pan(drop_soft, pan), gain=0.048, rev_bus=rev_bus, rev=0.35)
        mix_at(sfx_bus, dt, felt_pluck(midi, 0.90, vel=0.055, pan=pan), rev_bus=rev_bus, rev=0.48)

    # --- ACT V (24.4 -> 30.0s): Watchmaker Focus Dial -> Quick Dial shutter ---
    mix_at(sfx_bus, 24.10, velvet_whoosh(0.65, 920, 260, 0.0, 0.0, vel=0.11, peak_pos=0.45, seed=8), rev_bus=rev_bus, rev=0.35)
    # Ultra-warm muffled wooden felt watch-tocks synchronized to the 114.84 BPM breakdown
    for i in range(7):
        tt = 24.74 + i * 0.5225
        if tt < 27.65:
            mix_at(sfx_bus, tt, to_pan(wood_tock, 0.30 if i % 2 else -0.30), gain=0.048, rev_bus=rev_bus, rev=0.20)
    # Micro felt-lift pull right into the 28.00s shutter swap + beat slam!
    mix_at(sfx_bus, 27.45, felt_pad_swell([59, 64, 68], 0.56, vel=0.11, lp_hz=1300, reverse=True), rev_bus=rev_bus, rev=0.40)
    mix_at(sfx_bus, 27.98, soft_shutter_thock(vel=0.19, pan=0.0), rev_bus=rev_bus, rev=0.28)
    mix_at(sfx_bus, 27.98, soft_med, gain=0.14)
    mix_at(sfx_bus, 27.98, sub_cushion(0.60, 95, 41.2, vel=0.24))

    # --- ACT VI (30.0 -> 34.4s): Nodo AI + prompt typing + 3D Vault Shield ---
    mix_at(sfx_bus, 29.72, velvet_whoosh(0.64, 240, 1020, 0.0, 0.18, vel=0.11, peak_pos=0.46, seed=9), rev_bus=rev_bus, rev=0.35)
    mix_at(sfx_bus, 29.98, soft_med, gain=0.12)
    rng = np.random.default_rng(42)
    t_key = 30.82
    while t_key < 32.72:
        mix_at(sfx_bus, t_key, to_pan(key_thock, float(rng.uniform(0.18, 0.36))), gain=float(rng.uniform(0.036, 0.056)), rev_bus=rev_bus, rev=0.12)
        t_key += float(rng.uniform(0.092, 0.142))
    # Vault shield outline completes at 33.4s -> warm ascending harmonic glow + wood latch
    mix_at(sfx_bus, 32.78, felt_pad_swell([59, 64, 68], 0.68, vel=0.095, lp_hz=1350, reverse=True), rev_bus=rev_bus, rev=0.45)
    mix_at(sfx_bus, 33.38, to_pan(wood_med, 0.18), gain=0.11, rev_bus=rev_bus, rev=0.28)
    mix_at(sfx_bus, 33.40, felt_pluck(76, 1.3, vel=0.075, pan=0.18), rev_bus=rev_bus, rev=0.52)

    # --- ACT VII (34.4 -> 38.0s): 3 Smash Cuts + 6-Col Montage + SEAMLESS BRIDGE ---
    # 3 rising E-major root sub-cushions (E1 -> F#1 -> G#1) + soft paper snap on color flips
    for st, f_end, g_hit, pan in [(34.39, 41.2, 0.17, -0.15), (34.99, 46.2, 0.19, 0.15), (35.59, 51.9, 0.21, 0.0)]:
        mix_at(sfx_bus, st, soft_heavy, gain=g_hit)
        mix_at(sfx_bus, st, sub_cushion(0.48, f_end * 2.1, f_end, vel=0.26))
        mix_at(sfx_bus, st, to_pan(card_place, pan), gain=0.075, rev_bus=rev_bus, rev=0.22)
    # 6-col montage open (36.20s) + "Nothing you don't." pivot (36.88s)
    mix_at(sfx_bus, 36.12, velvet_whoosh(0.42, 320, 1250, -0.35, 0.35, vel=0.12, peak_pos=0.35, seed=10), rev_bus=rev_bus, rev=0.35)
    mix_at(sfx_bus, 36.19, soft_heavy, gain=0.21)
    mix_at(sfx_bus, 36.19, sub_cushion(0.58, 98, 41.2, vel=0.28))
    mix_at(sfx_bus, 36.87, soft_med, gain=0.14)
    mix_at(sfx_bus, 36.87, sub_cushion(0.42, 86, 46.2, vel=0.18))

    # *** THE SEAMLESS 37.0 -> 38.0s CINEMATIC BRIDGE (FIXES THE MISSING GAP!) ***
    # Pulls the ear magnetically across the 37.55-38.00s black breath directly
    # from the montage's dominant B chord into the 38.00s tonic E Major Dawn Lockup!
    mix_at(sfx_bus, 37.00, velvet_whoosh(1.06, 220, 1320, -0.25, 0.25, vel=0.14, peak_pos=0.92, seed=13), rev_bus=rev_bus, rev=0.52)
    # Harmonically locked Bsus4 -> B reversed velvet chord swell peaking RIGHT at 38.00s!
    mix_at(sfx_bus, 37.02, felt_pad_swell([47, 54, 59, 64, 66], 1.00, vel=0.21, lp_hz=1650, reverse=True), rev_bus=rev_bus, rev=0.58)
    # Soft pre-dawn heartbeat tick right at 37.68s inside the breath so momentum stays alive
    mix_at(sfx_bus, 37.64, to_pan(wood_tock, 0.0), gain=0.042, rev_bus=rev_bus, rev=0.50)

    # --- ACT VIII (38.0 -> 42.0s): Tonic E Major Dawn Bloom & Warm Fadeout ---
    mix_at(sfx_bus, 37.98, soft_heavy, gain=0.16)
    mix_at(sfx_bus, 37.98, sub_cushion(1.65, 82.4, 41.2, vel=0.26))
    # Lush, warm, subtle Eadd9 dawn pad cradling vol-9's real final resolved chords
    mix_at(sfx_bus, 37.98, felt_pad_swell([52, 59, 64, 66, 68], 3.75, vel=0.15, att=0.18, rel=1.65, lp_hz=1400, reverse=False), rev_bus=rev_bus, rev=0.60)
    # Gentle ribbon N logo trace harp shimmer (E4 -> B4 -> E5 -> F#5)
    for dt, midi, pan, v in [(38.02, 64, -0.22, 0.085), (38.18, 71, 0.22, 0.075), (38.36, 76, -0.14, 0.065), (38.58, 78, 0.14, 0.048)]:
        mix_at(sfx_bus, dt, felt_pluck(midi, 2.5, vel=v, pan=pan), rev_bus=rev_bus, rev=0.65)

    # Shared dark luxury stereo reverb glue across music & SFX
    wet = apply_warm_reverb(rev_bus)
    mix = music_bus + sfx_bus + wet * 0.44

    # Smooth tail safety fade
    fn = int(0.85 * SR)
    tail = np.cos(np.linspace(0.0, np.pi * 0.5, fn)) ** 1.4
    mix[-fn:] *= tail[:, None]

    peak = float(np.max(np.abs(mix)))
    if peak > 0:
        mix = mix / peak * 0.85

    raw_wav = os.path.join(SCRATCH, "soundtrack_v4_raw.wav")
    final_wav = os.path.join(SCRATCH, "soundtrack_v4.wav")
    pcm = np.clip(mix * 32767.0, -32768, 32767).astype(np.int16)
    with wave.open(raw_wav, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm.tobytes())

    # Warm, comfortable mastering chain (no aggressive loudnorm pumping, zero ear fatigue!)
    af = (
        "highpass=f=32,"
        "equalizer=f=3500:t=q:w=1.8:g=-3.5,"
        "lowpass=f=10500,"
        "volume=-1.5dB,"
        "alimiter=limit=-1.5dB:level=false:attack=5:release=60"
    )
    cmd = [
        FFMPEG, "-y", "-i", raw_wav,
        "-af", af,
        "-ar", str(SR), "-ac", "2", "-c:a", "pcm_s16le",
        final_wav,
    ]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"FFmpeg master failed:\n{r.stderr[-1000:]}")

    print(f"WROTE {final_wav} ({os.path.getsize(final_wav)} bytes, {DUR}s, {SR}Hz stereo, warm v4 studio mix)")


if __name__ == "__main__":
    main()
