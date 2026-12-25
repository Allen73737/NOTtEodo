"""Fills the ribbon N paths (traced from the app's monogram, shared with ../index.html) into film.html."""
from pathlib import Path
import re
here = Path(__file__).resolve().parent
src = (here.parent / 'index.html').read_text(encoding='utf8')
paths = {k: re.search(r'id="%s"[^>]*?d="([^"]+)"' % k, src, re.S).group(1) for k in ('n0-main', 'n0-a', 'n0-b')}
page = (here / 'film.template.html').read_text(encoding='utf8')
page = page.replace('%%N_MAIN%%', paths['n0-main']).replace('%%N_A%%', paths['n0-a']).replace('%%N_B%%', paths['n0-b'])
assert '%%' not in page
(here / 'film.html').write_text(page, encoding='utf8')
print('film.html written')

# Pre-scaled captures: status bar (top 120 px) and gesture bar (bottom 70 px) cropped, 720 px wide.
from PIL import Image
shots = here / 'shots'
shots.mkdir(exist_ok=True)
for png in sorted((here.parent.parent / 'assets' / 'screenshots').glob('*.png')):
    out = shots / (png.stem + '.jpg')
    if out.exists() and out.stat().st_mtime > png.stat().st_mtime:
        continue
    im = Image.open(png).convert('RGB')
    im = im.crop((0, 120, im.width, 120 + 2222)).resize((720, round(720 * 2222 / im.width)), Image.LANCZOS)
    im.save(out, quality=90)
print('shots ready:', len(list(shots.glob('*.jpg'))))
