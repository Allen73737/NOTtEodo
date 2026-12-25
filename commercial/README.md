# NOTtEodo Commercials

## New: the Cinematic Edition (50 s)
- `notteodo_cinematic_film_1920x1080_60fps.mp4` and `notteodo_cinematic_reels_9x16_1080x1920_60fps.mp4`: a problem-to-answer
  launch film covering the whole app (capture, Cards and Editorial views, every module, privacy, Nodo, place reminders,
  habits and focus), cut to the bar lines of a licensed cinematic track with recorded sound design.
- Source, rebuild steps, what is real versus reconstructed, and credits: [`cinematic/README.md`](cinematic/README.md).

---

# NOTtEodo Launch Commercial — Director's Cut (v2)

A **42.0-second, 1920×1080 @ 30 fps (`tv`-range `bt709`, `yuv420p`)** launch commercial matching both the **NOTtEodo Android app** and **`NOTtEodo_web`** design tokens (Warm Archival Ivory `#F7F3EE`, True Pitch Black OLED `#000000`, Deep Oxblood `#7A1F2B` / `#8E2433`, Oxblood Blush `#D0485A`, `Bodoni Moda` italic `te`, `DM Sans`, and `Space Grotesk`).

## Files
- `notteodo_launch_commercial_1080p.mp4` — **16:9 Master** (`1920×1080`, H.264 High L4.2, `yuv420p` `tv` range `bt709`, CRF 17, `+faststart` + 48 kHz 256 kbps AAC stereo, warm **−16.0 LUFS** studio master).
- `notteodo_reels_9x16_1080x1920.mp4` — **9:16 Reels / Shorts / TikTok Cut** (`10 80×1920`, native portrait composition with safe zones, exact same warm mastered soundtrack).
- `index.html` / `reels.html` — Live, frame-deterministic (`window.seekTo(t)`) visual sources using bundled fonts, the exact traced ribbon **N** path, and authentic screenshots from `../assets/screenshots/`. Open in any browser to play interactively.
- `build_audio.py` — Beat-aligned E Major studio music edit using `happy-beats-business-moves-vol-9-by-ende-dot-app.mp3` layered with blended, in-key (E Major) zero-harshness SFX (felt plucks, stereo velvet whooshes, silk `Aa` curtain sweeps, carousel glides, soft shutter double-thock, muffled `keypress-007` thocks, vault latch, chest-warm smash drops, and a seamless `37–38s` reversed B→E swell bridge) glued through one shared dark studio reverb (`~−16.1 LUFS`).
- `render_video.py` / `render_reels.py` — Headless Chromium (Playwright) deterministic frame renderers piped straight into FFmpeg.

## Music Attribution (CC BY 4.0)
- **Music: Sascha Ende, [ende.app](https://ende.app/en) (CC BY 4.0)** — *"Happy Beats / Business Moves (Vol. 9)"*. Please include this credit in the description whenever publishing these videos publicly (YouTube, Instagram Reels, TikTok, Play Store, etc.).

## Rebuild Commands
```powershell
python commercial/build_audio.py             # Build warm studio soundtrack_v4.wav (-16 LUFS)
python commercial/render_video.py --stills   # Render 13 landscape QC stills
python commercial/render_video.py            # Render 16:9 master MP4
python commercial/render_reels.py --stills   # Render 12 portrait QC stills
python commercial/render_reels.py            # Render 9:16 Reels MP4
```
