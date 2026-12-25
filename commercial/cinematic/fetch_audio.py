"""
Downloads the licensed recordings the soundtrack is built from into audio_src/ (git-ignored:
the Mixkit licence allows use inside a video, not redistribution of the files themselves).

Music  : "Golden Storm", Mixkit (Mixkit Stock Music Free License) https://mixkit.co/free-stock-music/tag/cinematic/
SFX    : Mixkit sound effects (Mixkit Sound Effects Free License) https://mixkit.co/free-sound-effects/
Also   : Kenney.nl impacts/clicks and unicae_games keypresses (CC0), read from the brag plugin's bundled assets.
"""
import time
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
SRC = HERE / "audio_src"
MUSIC = {"470.mp3": "https://assets.mixkit.co/music/470/470.mp3"}
SFX_IDS = [2900, 784, 790, 1486, 2918, 2903, 163, 164, 3115, 3120, 2356, 2357, 951, 1395, 1396, 2853, 2856, 2849,
           2586, 2583, 2297, 1177, 1021, 1031, 2950, 498, 546, 645, 2573, 900, 2908, 2909, 1469, 2342, 1490, 1492]
PREVIEW_ONLY = [788, 1143, 2354]   # no WAV on the CDN; the HQ preview MP3 is the published file


def get(url, out):
    if out.exists() and out.stat().st_size:
        return
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    out.write_bytes(urllib.request.urlopen(req, timeout=60).read())
    time.sleep(0.3)


if __name__ == "__main__":
    (SRC / "sfx").mkdir(parents=True, exist_ok=True)
    for name, url in MUSIC.items():
        get(url, SRC / name)
    for i in SFX_IDS:
        get(f"https://assets.mixkit.co/active_storage/sfx/{i}/{i}.wav", SRC / "sfx" / f"{i}.wav")
    for i in PREVIEW_ONLY:
        get(f"https://assets.mixkit.co/active_storage/sfx/{i}/{i}-preview.mp3", SRC / "sfx" / f"{i}.mp3")
    print("audio sources ready in", SRC)
