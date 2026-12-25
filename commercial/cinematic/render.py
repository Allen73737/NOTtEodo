"""
Render the cinematic NOTtEodo film from film.html (deterministic: window.seekTo(t) per frame).

  python commercial/cinematic/render.py --stills 0.8 9.5 ...    proof stills (default: one per act)
  python commercial/cinematic/render.py --proxy                 960-wide 30 fps silent proxy, fast pacing check
  python commercial/cinematic/render.py                         1920x1080 60 fps master with soundtrack
  python commercial/cinematic/render.py --portrait              1080x1920 60 fps Reels cut with soundtrack

Frames are piped straight into FFmpeg (H.264 High, yuv420p, BT.709 tagged). The soundtrack comes from
build_audio.py (out/soundtrack.wav). Outputs never overwrite the earlier commercial files.
"""
import os
import subprocess
import sys
import time
from pathlib import Path

import imageio_ffmpeg
from playwright.sync_api import sync_playwright

HERE = Path(__file__).resolve().parent
OUT = HERE / "out"
CHROME = r"C:\Program Files\Google\Chrome\Application\chrome.exe"
FF = imageio_ffmpeg.get_ffmpeg_exe()
PORTRAIT = "--portrait" in sys.argv
W, H = (1080, 1920) if PORTRAIT else (1920, 1080)
FINAL = HERE.parent / ("notteodo_cinematic_reels_9x16_1080x1920_60fps.mp4" if PORTRAIT else "notteodo_cinematic_film_1920x1080_60fps.mp4")
ACTS = [0.9, 3.0, 5.6, 8.4, 9.45, 10.3, 12.2, 13.9, 15.6, 17.4, 18.6, 19.9, 21.2, 23.5, 25.6, 27.9, 30.4, 33.8, 37.4, 40.0, 41.4, 43.2, 45.0, 46.5, 48.6, 51.0]


def browser(p):
    # GPU raster through ANGLE/D3D11: about 20x faster than software raster on this machine.
    kw = dict(headless=True, args=["--enable-gpu", "--use-gl=angle", "--use-angle=d3d11", "--enable-gpu-rasterization",
                                   "--ignore-gpu-blocklist", "--font-render-hinting=none", "--force-color-profile=srgb",
                                   "--disable-dev-shm-usage", "--hide-scrollbars"])
    if os.path.exists(CHROME):
        kw["executable_path"] = CHROME
    return p.chromium.launch(**kw)


def open_page(b, scale=1.0):
    page = b.new_page(viewport={"width": int(W * scale), "height": int(H * scale)}, device_scale_factor=1)
    q = "?render" + ("&portrait" if PORTRAIT else "")
    page.set_default_timeout(120000)
    page.goto((HERE / "film.html").as_uri() + q, wait_until="networkidle")
    page.evaluate("""async (s) => {
        await document.fonts.ready;
        await Promise.all([...document.images].map(i => i.complete ? 0 : new Promise(r => { i.onload = i.onerror = r; })));
        if (s !== 1) { document.body.style.zoom = s; }
        window.seekTo(0);
    }""", scale)
    return page


def stills(times):
    d = OUT / ("stills_portrait" if PORTRAIT else "stills")
    d.mkdir(parents=True, exist_ok=True)
    with sync_playwright() as p:
        b = browser(p)
        page = open_page(b)
        for t in times:
            page.evaluate("t => window.seekTo(t)", t)
            page.screenshot(path=str(d / f"t{t:05.2f}.jpg"), type="jpeg", quality=88)
        b.close()
    print("stills ->", d)


def render(proxy=False, chunk=5.0):
    """Renders in fresh-browser chunks so a crash or memory squeeze costs one chunk; finished chunks are kept."""
    fps = 30 if proxy else 60
    scale = 0.5 if proxy else 1.0
    tag = "proxy" if proxy else ("portrait" if PORTRAIT else "landscape")
    segdir = OUT / f"seg_{tag}"
    segdir.mkdir(parents=True, exist_ok=True)
    audio = OUT / "soundtrack.wav"
    with sync_playwright() as p:
        b = browser(p)
        dur = float(open_page(b, scale).evaluate("window.TOTAL_DURATION"))
        b.close()
    total = int(round(dur * fps))
    per = int(chunk * fps)
    t0 = time.time()
    for ci, f0 in enumerate(range(0, total, per)):
        f1 = min(total, f0 + per)
        seg, done = segdir / f"{ci:03d}.mp4", segdir / f"{ci:03d}.done"
        if done.exists() and seg.exists():
            continue
        cmd = [FF, "-y", "-loglevel", "error", "-f", "image2pipe", "-vcodec", "mjpeg", "-framerate", str(fps), "-i", "-",
               "-vf", "scale=in_range=pc:out_range=tv:in_color_matrix=bt601:out_color_matrix=bt709,format=yuv420p",
               "-c:v", "libx264", "-preset", "veryfast" if proxy else "medium", "-crf", "23" if proxy else "16",
               "-profile:v", "high", "-g", str(fps), "-color_range", "tv", "-color_primaries", "bt709", "-color_trc", "bt709",
               "-colorspace", "bt709", str(seg)]
        enc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
        with sync_playwright() as p:
            b = browser(p)
            page = open_page(b, scale)
            for f in range(f0, f1):
                page.evaluate("t => window.seekTo(t)", f / fps)
                enc.stdin.write(page.screenshot(type="jpeg", quality=80 if proxy else 95))
            b.close()
        enc.stdin.close()
        if enc.wait():
            sys.exit(f"ffmpeg failed on chunk {ci}")
        done.write_text(str(f1 - f0))
        el = time.time() - t0
        print(f"  chunk {ci} frames {f0}-{f1} of {total}  elapsed {el / 60:.1f} min", flush=True)
    lst = segdir / "list.txt"
    lst.write_text("".join(f"file '{segdir / f'{i:03d}.mp4'}'\n".replace("\\", "/") for i in range((total + per - 1) // per)))
    picture = OUT / f"_picture_{tag}.mp4"
    subprocess.run([FF, "-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", str(lst), "-c", "copy", "-movflags", "+faststart", str(picture)], check=True)
    if proxy:
        if audio.exists():
            mux(picture, audio, OUT / "proxy_sound.mp4", aac="160k")
        print("proxy ->", picture)
        return
    deliver(picture, audio, FINAL)
    print("master ->", FINAL)


def deliver(picture, audio, out):
    """Web delivery: x264 slow CRF 23 (about 1 MB/s with the grain), full BT.709 tags, AAC 256 kbps. Fits GitHub's 100 MB limit."""
    subprocess.run([FF, "-y", "-loglevel", "error", "-i", str(picture), "-i", str(audio), "-map", "0:v", "-map", "1:a",
                    "-c:v", "libx264", "-preset", "slow", "-crf", "23", "-profile:v", "high", "-level:v", "4.2", "-pix_fmt", "yuv420p",
                    "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-color_range", "tv",
                    "-x264-params", "colorprim=bt709:transfer=bt709:colormatrix=bt709",
                    "-c:a", "aac", "-b:a", "256k", "-ar", "48000", "-shortest", "-movflags", "+faststart", str(out)], check=True)


def mux(picture, audio, out, aac="256k"):
    subprocess.run([FF, "-y", "-loglevel", "error", "-i", str(picture), "-i", str(audio), "-map", "0:v", "-map", "1:a",
                    "-c:v", "copy", "-c:a", "aac", "-b:a", aac, "-ar", "48000", "-shortest", "-movflags", "+faststart", str(out)], check=True)


if __name__ == "__main__":
    a = [x for x in sys.argv[1:] if not x.startswith("--")]
    if "--stills" in sys.argv:
        stills([float(x) for x in a] or ACTS)
    else:
        render(proxy="--proxy" in sys.argv)
