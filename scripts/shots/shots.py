#!/usr/bin/env python3
"""Takes a picture of each feature with made-up files. Nothing is seen on screen and nothing real is read or changed.
   scripts/shots/shots.py [path to Whippet.app] [part of the names to take]
The panel is drawn by the app itself. Its glass only exists on a real screen, so the wallpaper behind it is blurred and
tinted here the way macOS does it."""
import random, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter
sys.path.insert(0, str(Path(__file__).parent))

root = Path(__file__).resolve().parents[2]
app = Path(sys.argv[1] if len(sys.argv) > 1 else root / "build/Build/Products/Release/Whippet.app")
only = sys.argv[2] if len(sys.argv) > 2 else ""
images = root / "docs/features"
images.mkdir(parents=True, exist_ok=True)


def at(folder): return f"open;paste:~/{folder};key:return;wait:500"


downs = lambda n: ";".join(["key:down"] * n)
mark = lambda n: ";".join(["key:shift-down"] * n)
used = "open;type:rental;key:return;wait:150;open;key:cmd-a;type:flat notes;key:return;wait:150;open;key:cmd-a;type:floor plan;key:return;wait:150;open;key:cmd-a;type:cart.ts;key:return;wait:150;open;key:cmd-a;key:back;wait:300"
renaming = f"{at('Pictures/Lisbon')};key:cmd-2;wait:300;key:down;{mark(6)};key:cmd-r;wait:300"
gather = f"{at('Documents')};type:invoice;wait:300;key:cmd-b;wait:100;{at('Desktop')};key:cmd-b;wait:100;{at('Pictures/Print these')};key:cmd-2;wait:200;key:cmd-b;wait:100"
shop = at("Work/Harbor")

# name: (options, steps)
shots = {
    "start": ("", f"{used};key:down"),
    "search": ("", "open;type:har;wait:700"),
    "search-kinds": ("", "open;type:lis;wait:400;menu:kinds;key:down;key:down"),
    "search-words": ("", "open;type:harbour .pdf;wait:900"),
    "path": ("", "open;type:~/Work/Har;wait:500"),
    "browse": ("", f"{at('Documents')};{downs(3)};wait:900"),
    "preview-pdf": ("", f"{at('Documents')};type:rental;wait:1200"),
    "preview-code": ("", f"{at('Work/Tidepool/Sources/Tidepool')};key:down;wait:900"),
    "preview-picture": ("", f"{at('Pictures/Print these')};key:cmd-2;wait:300;key:down;wait:1200"),
    "preview-zip": ("", "open;type:brand kit;wait:1200"),
    "preview-markdown": ("", f"{at('Documents')};type:flat;wait:900"),
    "inside": ("--inside", "open;type:late fee;wait:2500;key:down;wait:1200"),
    "inside-only": ("--inside", "open;type:late fee;wait:2500;key:cmd-f;wait:900;key:down;key:down;wait:900"),
    "inside-screenshots": ("--inside", "open;menu:kinds;key:down;key:down;key:return;type:late fee;key:cmd-f;wait:5500"),
    "grid": ("", f"{at('Pictures/Lisbon')};wait:2000;key:right;key:right;wait:900"),
    "grid-wide": ("", f"{at('Pictures/Lisbon')};key:cmd-y;wait:2500;key:right"),
    "actions": ("", f"{at('Documents')};type:rental;wait:900;key:cmd-k;wait:300"),
    "make-smaller": ("", f"{at('Pictures/Print these')};key:cmd-2;wait:200;key:down;{mark(2)};wait:300;key:cmd-k;type:make sm;key:return;wait:2500"),
    "make-pdf": ("", f"{at('Documents')};type:invoice;wait:300;{mark(2)};key:cmd-k;type:join;key:return;wait:1200"),
    "make-convert": ("", f"{at('Pictures/Print these')};key:cmd-2;wait:200;key:down;wait:300;key:cmd-k;type:convert;wait:900"),
    "paste": ("", f"copied-text:Ideas for the flat\\n\\n- Blue kitchen\\n- Shelves in the hall\\n- A lamp for the desk;{at('Documents')};key:shift-cmd-v;wait:1200"),
    "new-file": ("", f"{shop};type:new notes.md;wait:500"),
    "marked": ("", f"{at('Documents')};key:down;{mark(4)};wait:1500"),
    "rename-number": ("", f"{renaming};key:cmd-2;wait:200;key:right;wait:100;key:right;key:tab;type:Lisbon;wait:700"),
    "rename-replace": ("", f"{at('Documents')};type:invoice;wait:300;{mark(2)};key:cmd-r;wait:300;type:Invoice;key:tab;type:2026 invoice;wait:600"),
    "move": ("", f"{at('Downloads')};key:down;{mark(2)};key:cmd-m;type:doc;wait:700"),
    "undo": ("", f"{renaming};key:cmd-2;wait:200;key:right;wait:100;key:right;key:tab;type:Lisbon;wait:700;key:return;wait:900"),
    "shelf": ("", f"{gather};key:shift-cmd-b;wait:1500"),
    "shelf-bring": ("", f"{gather};{at('Desktop')};menu:shelf;key:down;wait:600"),
    "share": ("", f"{at('Documents')};type:invoice;wait:500;key:shift-cmd-s;wait:600"),
    "space": ("", f"{at('Work')};key:cmd-s;wait:1500;key:down;wait:900"),
    "space-builds": ("", f"{at('Work')};key:cmd-s;wait:900;key:cmd-s;key:cmd-s;wait:1500"),
    "projects": ("", "open;type:git;wait:1500"),
    "changes": ("", f"{shop};type:checkout;wait:1500"),
    "project-home": ("", f"{shop};wait:1500"),
    "history": ("", f"{shop};wait:500;key:cmd-t;wait:1500"),
    "history-file": ("", f"{at('Work/Harbor/src')};type:checkout;wait:700;key:cmd-t;wait:1500;key:down;wait:900"),
    "scripts": ("", f"{shop};key:cmd-e;wait:900;key:down;wait:500"),
    "scripts-asks": ("", f"{shop};key:cmd-e;wait:700;type:deploy;wait:300;key:return;wait:500"),
    "front": ("", "open;front:Warp|Work/Harbor|Work/Tidepool;wait:500;key:up;key:up;wait:1200"),
    "commands": ("", f"{shop};type:claude;wait:600"),
    "empty-search": ("", "open;type:invoice 2031;wait:500"),
    "empty-folder": ("", f"{at('Work')};wait:200;copied:Desktop/todo.txt;open;paste:~/Personal/Empty;key:return;wait:700"),
    "keyboard": ("", "open;paste:صخقن;wait:900"),
    "settings": ("", "settings;wait:900"),
    "settings-more": ("", "settings;wait:500;scroll-settings:596;wait:500"),
    "menubar": ("", f"{used};key:esc;menubar:Work/Harbor;wait:900"),
    "small": ("", "open;type:har;key:cmd-y;wait:700"),
    "panel-menu": ("", f"{shop};menu:panel;wait:500"),
}
# A page of a PDF cannot be told from a light menu over it.
in_light = {"actions": f"{at('Documents')};type:flat;wait:900;key:cmd-k;wait:300"}
light = {"browse", "actions", "grid", "project-home", "shelf"}


def wallpaper(width, height, is_light):
    """Hills at dusk, or in the morning."""
    r = random.Random(5)
    top, low = ((150, 186, 206), (250, 232, 208)) if is_light else ((20, 34, 60), (214, 128, 104))
    mix = lambda a, b, t: tuple(round(x + (y - x) * t) for x, y in zip(a, b))
    import math
    small = Image.new("RGB", (width // 2, height // 2))
    w, h, draw = *small.size, ImageDraw.Draw(small)
    for y in range(h): draw.line([(0, y), (w, y)], fill=mix(top, low, min(1, y / (h * 0.7)) ** 1.3))
    ends = ((176, 196, 188), (62, 104, 94)) if is_light else ((132, 92, 104), (9, 20, 24))
    for n in range(6):
        t, waves = n / 5, [(r.uniform(0.5, 2.6), r.uniform(0, 7), r.uniform(0.02, 0.06)) for _ in range(3)]
        ridge = [(x, h * (0.46 + t * 0.42 - sum(a * math.sin(x / w * f * 6.28 + p) for f, p, a in waves))) for x in range(0, w + 6, 6)]
        draw.polygon(ridge + [(w, h), (0, h)], fill=mix(*ends, t))
    return small.resize((width, height), Image.LANCZOS)


def compose(panel, out, is_light, radius=48, margin=150):
    width, height = panel.width + margin * 2, panel.height + margin * 2
    back = wallpaper(width, height, is_light)
    shape = Image.new("L", (panel.width * 2, panel.height * 2), 0)
    ImageDraw.Draw(shape).rounded_rectangle([0, 0, panel.width * 2 - 1, panel.height * 2 - 1], radius * 2, fill=255)
    shape = shape.resize(panel.size, Image.LANCZOS)
    whole = Image.new("L", (width, height), 0)
    whole.paste(shape, (margin, margin))
    shadow = ImageChops.offset(whole, 0, 34).filter(ImageFilter.GaussianBlur(46)).point(lambda v: int(v * (0.28 if is_light else 0.5)))
    canvas = Image.composite(Image.new("RGB", back.size, (4, 10, 12)), back, shadow)
    glass = ImageEnhance.Color(back.filter(ImageFilter.GaussianBlur(70))).enhance(1.35)
    tint, amount = ((247, 249, 248), 0.72) if is_light else ((26, 29, 28), 0.72)
    canvas.paste(Image.blend(glass, Image.new("RGB", back.size, tint), amount), mask=whole)
    # Only what is inside the panel's shape: its corners are cut by the window.
    canvas.paste(panel.convert("RGB"), (margin, margin), ImageChops.multiply(panel.getchannel("A"), shape))
    canvas.save(out, quality=90, method=5)


def take(job):
    name, is_light = job
    options, steps = shots[name]
    if is_light: steps = in_light.get(name, steps)
    home = Path(tempfile.mkdtemp(prefix="whippet-check-home.", dir="/private/tmp"))
    raw = home.parent / (home.name + ".png")
    # Copies that share their space on the disk are quick, but free nothing when deleted, which is what these two show.
    subprocess.run(["cp", "-Rp" if name.startswith("space") else "-Rcp", f"{sample}/.", str(home)], check=True)
    (home / "Personal/Empty").mkdir()
    step = "settings-picture" if name.startswith("settings") else "menubar-picture" if name == "menubar" else "picture"
    words = [str(app / "Contents/MacOS/Whippet"), "--check", str(home), *options.split(), "--script", f"no-pointer;{steps};wait:700;{step}:{raw}"] + (["--light"] if is_light else [])
    said = subprocess.run(["nice", "-n", "5", *words], capture_output=True, text=True, timeout=60).stdout
    shutil.rmtree(home)
    title = name + ("-light" if is_light else "")
    if not raw.exists(): return f"FAIL  {title}\n{said[-600:]}"
    panel = Image.open(raw).convert("RGBA")
    raw.unlink()
    # The strip for the title bar is empty.
    if name.startswith("settings"): panel = panel.crop((0, 0, panel.width, panel.height - 64))
    compose(panel, images / f"{title}.webp", is_light)
    unknown = [line for line in said.splitlines() if line.startswith("?")]
    return f"ok    {title} {panel.width}x{panel.height} {' '.join(unknown)}"


sample = Path(tempfile.mkdtemp(prefix="whippet-check-home.", dir="/private/tmp")) / "Maya"
subprocess.run([sys.executable, str(root / "scripts/shots/home.py"), str(sample)], check=True, stdout=subprocess.DEVNULL)
jobs = [(name, is_light) for name in shots if only in name for is_light in ([False, True] if name in light else [False])]
with ThreadPoolExecutor(4) as pool:
    for line in pool.map(take, jobs): print(line, flush=True)
shutil.rmtree(sample.parent)
