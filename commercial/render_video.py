"""
NOTtEodo Launch Commercial — Deterministic Frame Renderer & FFmpeg Encoder
Renders c:/My_Project/Notteodo/commercial/index.html frame-by-frame via Playwright Chromium
and pipes directly into FFmpeg (H.264 High, yuv420p, Rec.709, 1920x1080 @ 30fps + 48kHz AAC).

Usage:
  python commercial/render_video.py --stills   # Render 9 keyframe proof stills for visual QC
  python commercial/render_video.py            # Render full 36.0s 1080p MP4 master
"""

import os
import sys
import subprocess
import time
from pathlib import Path

import imageio_ffmpeg
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent
HTML_PATH = ROOT / "index.html"
SCRATCH = Path(r"C:\Users\allen\.gemini\antigravity\brain\5cbb193b-092a-46d1-ad4f-15f4d6d15db8\scratch\commercial_v2")
STILLS_DIR = SCRATCH / "stills"
AUDIO_WAV = SCRATCH / "soundtrack_v4.wav"
OUT_MP4 = ROOT / "notteodo_launch_commercial_1080p.mp4"

FPS = 30
WIDTH = 1920
HEIGHT = 1080
CHROME_PATH = r"C:\Program Files\Google\Chrome\Application\chrome.exe"


def launch_browser(p):
    kwargs = dict(
        headless=True,
        args=[
            "--disable-dev-shm-usage",
            "--disable-gpu-sandbox",
            "--use-gl=angle",
            "--use-angle=swiftshader-webgl",
            "--enable-unsafe-swiftshader",
            "--font-render-hinting=none",
            "--force-color-profile=srgb",
        ],
    )
    if os.path.exists(CHROME_PATH):
        kwargs["executable_path"] = CHROME_PATH
    return p.chromium.launch(**kwargs)


def prepare_page(page):
    url = HTML_PATH.as_uri()
    page.goto(url, wait_until="networkidle")
    page.evaluate("""async () => {
        document.body.classList.add('rendering');
        await document.fonts.ready;
        const imgs = Array.from(document.querySelectorAll('img'));
        await Promise.all(imgs.map(img => img.complete ? Promise.resolve() : new Promise(r => {
            img.addEventListener('load', r, { once: true });
            img.addEventListener('error', r, { once: true });
        })));
        window.seekTo(0);
    }""")
    page.wait_for_timeout(150)


def render_stills():
    STILLS_DIR.mkdir(parents=True, exist_ok=True)
    # One keyframe per act (plus mid-flip & split proof)
    times = [0.6, 2.8, 5.2, 8.6, 11.6, 15.6, 21.6, 26.2, 28.4, 32.6, 35.2, 36.5, 40.4]
    with sync_playwright() as p:
        browser = launch_browser(p)
        page = browser.new_page(viewport={"width": WIDTH, "height": HEIGHT}, device_scale_factor=1)
        prepare_page(page)
        for t in times:
            page.evaluate("(t) => window.seekTo(t)", t)
            out = STILLS_DIR / f"still_{t:04.1f}s.jpg"
            page.screenshot(path=str(out), type="jpeg", quality=90)
            print(f"STILL: {out.name} ({out.stat().st_size} bytes)")
        browser.close()


def render_mp4():
    if not AUDIO_WAV.exists():
        print("Building soundtrack first...")
        subprocess.run([sys.executable, str(ROOT / "build_audio.py")], check=True)

    ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()
    t0 = time.time()
    with sync_playwright() as p:
        browser = launch_browser(p)
        page = browser.new_page(viewport={"width": WIDTH, "height": HEIGHT}, device_scale_factor=1)
        prepare_page(page)
        duration = float(page.evaluate("() => window.TOTAL_DURATION"))
        total_frames = int(round(duration * FPS))
        print(f"Rendering {total_frames} frames ({duration:.1f}s @ {FPS}fps, {WIDTH}x{HEIGHT}) -> {OUT_MP4}")

        cmd = [
            ffmpeg, "-y",
            "-f", "image2pipe", "-vcodec", "mjpeg", "-framerate", str(FPS), "-i", "-",
            "-i", str(AUDIO_WAV),
            "-vf", "scale=in_range=pc:out_range=tv:in_color_matrix=bt601:out_color_matrix=bt709,format=yuv420p",
            "-c:v", "libx264", "-preset", "fast", "-crf", "17",
            "-profile:v", "high", "-level:v", "4.2",
            "-color_range", "tv",
            "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
            "-c:a", "aac", "-b:a", "256k", "-ar", "48000",
            "-movflags", "+faststart",
            "-shortest",
            str(OUT_MP4),
        ]
        proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stderr=subprocess.PIPE)
        assert proc.stdin is not None
        try:
            for f in range(total_frames):
                t = f / FPS
                page.evaluate("(t) => window.seekTo(t)", t)
                jpg = None
                for attempt in range(3):
                    try:
                        jpg = page.screenshot(type="jpeg", quality=92, animations="allow", timeout=120000)
                        break
                    except Exception as ex:
                        if attempt == 2:
                            raise
                        print(f"  Retry frame {f+1} (attempt {attempt+2}): {ex}", flush=True)
                        page.wait_for_timeout(500)
                proc.stdin.write(jpg)
                if (f + 1) % 60 == 0 or f == 0 or f == total_frames - 1:
                    elapsed = time.time() - t0
                    fps_eff = (f + 1) / max(elapsed, 0.01)
                    eta = (total_frames - f - 1) / max(fps_eff, 0.01)
                    print(f"  Frame {f+1}/{total_frames} ({t:.2f}s) | {fps_eff:.2f} fps | elapsed {elapsed:.1f}s | ETA {eta:.1f}s", flush=True)
        finally:
            proc.stdin.close()
        stderr = proc.stderr.read().decode("utf-8", errors="ignore") if proc.stderr else ""
        rc = proc.wait()
        browser.close()

    if rc != 0:
        print("FFMPEG ERROR:\n", stderr[-2000:])
        sys.exit(rc)

    mb = OUT_MP4.stat().st_size / (1024 * 1024)
    print(f"SUCCESS: {OUT_MP4} ({mb:.2f} MB) in {time.time() - t0:.1f}s")


if __name__ == "__main__":
    if "--stills" in sys.argv:
        render_stills()
    else:
        render_mp4()
