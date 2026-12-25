# NOTtEodo: the cinematic launch film

A 50.5-second launch film that explains the whole app: the problem (a life split across ten apps), the
answer (one calm place), and the evidence (capture, two views, every module, privacy, Nodo, place
reminders, habits and focus), ending on the mark. Cut to the music's bar lines.

| File | Format |
|---|---|
| `../notteodo_cinematic_film_1920x1080_60fps.mp4` | 16:9 master, 1920×1080, 60 fps, H.264 High (BT.709), AAC 256 kbps, −14 LUFS |
| `../notteodo_cinematic_reels_9x16_1080x1920_60fps.mp4` | 9:16 Reels / Shorts cut, same soundtrack, composed for portrait |

The earlier films (`../notteodo_launch_commercial_1080p.mp4`, `../notteodo_reels_9x16_1080x1920.mp4`) are untouched.

## The cut (film seconds, 130.25 BPM, one bar = 1.843 s)

| Time | Music | Picture | Words |
|---|---|---|---|
| 0.0 | bass breakdown | Fifty notifications from ten different apps pile up | Your life is split across ten apps. · None of them talk to each other. |
| 7.4 | riser | Every card spirals into one point; the ribbon N draws itself | |
| 9.2 | **drop** | The N and wordmark hit; the cards land as one bento home | Your whole day. One calm place. |
| 12.9 | full | One typed line splits into a task, an event and an expense | Write it once. · It lands where it belongs. |
| 16.6 | full | Real captures: Cards → Editorial → Ivory, wiped on the beat | Cards you can touch. · Or pages you can read. |
| 20.3 | full | Two streams of real screens; one word changes every half beat | One app for your notes … all of it. |
| 24.0 | breakdown | A private note scrambles into cipher; the safe dial seats; the padlock shuts | Private by default. · Encrypted on your phone. · Free. No ads. No catch. |
| 29.5 | riser | Light streams inward | And it thinks ahead. |
| 31.3 | full | Real Nodo capture; Nodo answers from tasks and money | Ask about anything you saved. |
| 35.0 | full | You walk to the market; the fence fires; the reminder arrives | Reminders that know where you are. |
| 38.7 | full | A habit ticks to a 12-day streak and sprouts; the focus dial starts | Habits that stick. · Focus that holds. |
| 42.4 | full | A 3D wall of every real capture, collapsing into the mark | Free and open source. · Made for Android. |
| 46.1 | logo hit, airy tail | N + wordmark, light sweep | Curate your everyday. · Free on Android · github.com/Allen73737/NOTtEodo |

## What is real and what is reconstructed

- **Real captures** (from `assets/screenshots/`, status and gesture bars cropped): the Cards/Editorial/Ivory home,
  notes and money screens, the module streams, the Nodo panel and the 3D wall.
- **Reconstructed in the app's own style** with invented example content (Ana, Maya, ₹640, the market): the bento
  home grid, the capture line and its three results, the private note, the map and reminder card, the habit card,
  and the focus dial. They show real features; the layouts are editorial enlargements, not exact screens.
- The ten "other apps" in the opening are generic, unbranded cards.

## Rebuild

```powershell
python commercial/cinematic/fetch_audio.py          # licensed recordings -> audio_src/ (git-ignored)
python commercial/cinematic/build_page.py           # film.html + pre-scaled captures in shots/
python commercial/cinematic/build_audio.py          # out/soundtrack.wav, -14 LUFS, <= -1.5 dBTP
python commercial/cinematic/render.py --stills      # proof stills, one per beat of the story
python commercial/cinematic/render.py --proxy       # 960-wide 30 fps proxy with sound
python commercial/cinematic/render.py               # 16:9 master
python commercial/cinematic/render.py --portrait    # 9:16 Reels cut
```

`film.html` also plays live in a browser (open it directly; add `?portrait` for the vertical layout).
Rendering uses headless Chrome on the GPU (ANGLE/D3D11); each frame is drawn by `window.seekTo(t)`.

## Credits and licences

- Music: "Golden Storm", Mixkit, [Mixkit Stock Music Free License](https://mixkit.co/license/#musicFree)
  (commercial use in videos allowed, no attribution required; the raw track may not be redistributed, so it is not in the repo).
- Sound effects: Mixkit, [Mixkit Sound Effects Free License](https://mixkit.co/license/#sfxFree); Kenney.nl (CC0);
  "Keyboard Soundpack #1" by unicae_games (CC0).
- Type: DM Sans, Space Grotesk, Bodoni Moda (wordmark only), bundled with the app.
