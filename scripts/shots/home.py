#!/usr/bin/env python3
"""Makes a home folder for the pictures of the features: everything in it is made up here, and nothing is downloaded.
   scripts/shots/home.py <folder>      the folder must not be there yet"""
import datetime, math, os, random, subprocess, sys, zipfile
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont

home = Path(sys.argv[1])
home.mkdir(parents=True)
now = datetime.datetime.now()
random.seed(7)


def ago(days=0, hours=0): return (now - datetime.timedelta(days=days, hours=hours)).timestamp()


def write(path, text, days=0, hours=0):
    file = home / path
    file.parent.mkdir(parents=True, exist_ok=True)
    file.write_bytes(text if isinstance(text, bytes) else text.encode())
    os.utime(file, (ago(days, hours),) * 2)
    return file


def pdf(path, title, lines, days=0, pages=1):
    """A page with a heading, a rule and lines of text, in the fonts every reader has."""
    clean = lambda s: s.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
    objects, kids = [], []
    for page in range(pages):
        text = f"0.07 0.42 0.31 rg 56 770 483 4 re f BT /B 24 Tf 0.1 0.12 0.11 rg 56 720 Td ({clean(title)}) Tj ET "
        y = 684
        for line in lines if page == 0 else [f"Page {page + 1}"] + lines[2:]:
            bold = line.startswith("#")
            text += f"BT /{'B' if bold else 'R'} {13 if bold else 11} Tf 0.2 0.23 0.22 rg 56 {y} Td ({clean(line.lstrip('# '))}) Tj ET "
            y -= 24 if bold else 18
        kids.append(text)
    count = len(kids)
    objects = ["<</Type/Catalog/Pages 2 0 R>>", f"<</Type/Pages/Count {count}/Kids[{' '.join(f'{5 + 2 * i} 0 R' for i in range(count))}]>>",
               "<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>", "<</Type/Font/Subtype/Type1/BaseFont/Helvetica-Bold>>"]
    for i, text in enumerate(kids):
        objects.append(f"<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents {6 + 2 * i} 0 R/Resources<</Font<</R 3 0 R/B 4 0 R>>>>>>")
        objects.append(f"<</Length {len(text)}>>stream\n{text}\nendstream")
    out, places = "%PDF-1.4\n", []
    for n, body in enumerate(objects, 1):
        places.append(len(out))
        out += f"{n} 0 obj{body}endobj\n"
    start = len(out)
    out += f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n" + "".join(f"{p:010} 00000 n \n" for p in places)
    out += f"trailer<</Size {len(objects) + 1}/Root 1 0 R>>\nstartxref\n{start}\n%%EOF"
    write(path, out.encode("latin-1"), days)


def mix(a, b, t): return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


SKIES = [((22, 38, 74), (246, 160, 110)), ((86, 148, 200), (232, 240, 238)), ((44, 28, 74), (238, 120, 130)), ((250, 196, 130), (252, 236, 200)),
         ((24, 66, 82), (150, 208, 196)), ((112, 156, 206), (250, 214, 190)), ((14, 20, 44), (70, 96, 140))]


def scene(width, height, kind, seed):
    """Hills under a sky, with a sun or a moon."""
    r = random.Random(seed)
    top, low = SKIES[kind % len(SKIES)]
    image = Image.new("RGB", (width, height))
    draw = ImageDraw.Draw(image)
    for y in range(height): draw.line([(0, y), (width, y)], fill=mix(top, low, min(1, y / (height * 0.72))))
    x, y, size = r.uniform(0.2, 0.8) * width, r.uniform(0.22, 0.5) * height, r.uniform(0.035, 0.07) * width
    glow = Image.new("L", (width, height), 0)
    ImageDraw.Draw(glow).ellipse([x - size * 3, y - size * 3, x + size * 3, y + size * 3], fill=90)
    image.paste(Image.new("RGB", (width, height), (255, 244, 220)), mask=glow.filter(ImageFilter.GaussianBlur(size * 1.4)))
    draw = ImageDraw.Draw(image)
    draw.ellipse([x - size, y - size, x + size, y + size], fill=(255, 246, 226))
    for layer in range(5):
        depth, waves = layer / 4, [(r.uniform(0.6, 3.2), r.uniform(0, 7), r.uniform(0.02, 0.07)) for _ in range(3)]
        base = 0.52 + depth * 0.36
        ridge = [(px, height * (base - sum(a * math.sin(px / width * f * 6.28 + p) for f, p, a in waves) * (1.1 - depth * 0.4))) for px in range(0, width + 8, 8)]
        draw.polygon(ridge + [(width, height), (0, height)], fill=mix(mix(low, top, 0.45), mix(top, (8, 14, 16), 0.72), depth))
    return image.filter(ImageFilter.GaussianBlur(0.6))


def photo(path, kind, seed, days, size=(2400, 1600)):
    file = home / path
    file.parent.mkdir(parents=True, exist_ok=True)
    scene(*size, kind, seed).save(file, quality=90)
    os.utime(file, (ago(days),) * 2)


def font(size, bold=False): return ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", size, index=1 if bold else 0)


def screenshot(path, title, lines, days, colour=(14, 116, 88)):
    image = Image.new("RGB", (1600, 1000), (236, 239, 240))
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle([130, 90, 1470, 910], 28, fill=(255, 255, 255), outline=(214, 219, 220), width=2)
    for n, dot in enumerate(((255, 95, 87), (254, 188, 46), (40, 200, 64))): draw.ellipse([170 + n * 40, 124, 194 + n * 40, 148], fill=dot)
    draw.text((180, 200), title, font=font(56, True), fill=(24, 32, 30))
    for n, line in enumerate(lines): draw.text((180, 310 + n * 66), line, font=font(36), fill=(70, 80, 78))
    draw.rounded_rectangle([180, 760, 470, 840], 20, fill=colour)
    draw.text((228, 780), "Continue", font=font(36, True), fill=(255, 255, 255))
    file = home / path
    file.parent.mkdir(parents=True, exist_ok=True)
    image.save(file)
    os.utime(file, (ago(days),) * 2)


# Documents and Desktop
pdf("Documents/Rental contract.pdf", "Rental contract", ["Between Northside Homes and Maya Lind", "Flat 14, 3 Harbour Street", "", "# 1. Rent", "The rent is 940 a month, due on the first.", "A late fee of 2 % applies after five days.", "", "# 2. Deposit", "Two months, returned within 30 days of moving out.", "", "# 3. Notice", "Either side may end this contract with two months of notice."], 41, 3)
pdf("Documents/Invoice 0142 Northwind.pdf", "Invoice 0142", ["Northwind Studio", "Website, second part", "", "# Total 2 400", "Payable within 30 days. A late fee applies after that."], 18)
pdf("Documents/Invoice 0143 Alder.pdf", "Invoice 0143", ["Alder Books", "Shop and checkout", "", "# Total 1 850", "Payable within 30 days."], 9)
pdf("Documents/Travel insurance.pdf", "Travel insurance", ["Policy 88-2041", "Covers Europe, 12 months", "", "# In an emergency", "Call the number on the back of your card."], 63)
pdf("Documents/Boarding pass LIS.pdf", "Boarding pass", ["Maya Lind", "Lisbon, gate B14, seat 9A", "", "# Boarding 10:25"], 27)
write("Documents/Flat notes.md", "# The new flat\n\nMoving in on the 2nd. Keys from Theo at noon.\n\n- Is the **late fee** really 2 %?\n- Ask about the bike room\n- Internet: order two weeks before\n\n## Before Friday\n\n1. Send Northside the signed contract\n2. Book the van for *Saturday*\n3. Measure the kitchen\n", 2)
write("Documents/Harbour walk.md", "# Harbour walk\n\nStart at the lighthouse, end at the market.\n", 34)
write("Documents/Reading list.md", "# Reading list\n\n- The Overstory\n- Piranesi\n- A Psalm for the Wild-Built\n", 12)
write("Documents/Budget 2027.csv", "month,rent,food,travel\nJanuary,940,310,80\nFebruary,940,295,0\nMarch,940,320,240\n", 5)
for name, days in (("Thesis outline.md", 30), ("Lecture 04.md", 22), ("Lecture 05.md", 15)): write(f"Documents/Studies/{name}", f"# {name[:-3]}\n\nNotes from the seminar on tides and harbours.\n", days)
write("Desktop/todo.txt", "Call the bank\nSend invoice 0143\nBook the van\n", 0, 3)
pdf("Desktop/Harbour Street inventory.pdf", "Inventory", ["Flat 14, 3 Harbour Street", "", "# Kitchen", "Oven, sink, four hooks, one stubborn window"], 2)
pdf("Desktop/Floor plan.pdf", "Floor plan", ["3 Harbour Street, flat 14", "Kitchen 7.4, bedroom 13.0, bath 4.2"], 3)
write("Desktop/Letter to Northside.md", "# Letter to Northside Homes\n\nPlease confirm the date of the keys.\n", 1)
os.makedirs(home / "Personal/Recipes")
for name in ("Lentil soup", "Focaccia", "Plum cake"): write(f"Personal/Recipes/{name}.md", f"# {name}\n\nServes four.\n", random.randint(20, 90))

# Pictures
places = ["Alfama at dusk", "Belem morning", "Miradouro", "Tram stop", "Cais do Sodre", "Sintra hills", "Cabo da Roca", "Cascais", "Tagus", "Last evening", "Fog", "Night ferry"]
for n, name in enumerate(places): photo(f"Pictures/Lisbon/{name}.jpg", n, n + 11, 26 - n * 0.3, (2400, 1600) if n % 5 else (1600, 2000))
for n, name in enumerate(("Lighthouse", "Dunes", "Pines")): photo(f"Pictures/Print these/{name}.jpg", n + 3, n + 60, 8, (3600, 2400))
screenshot("Pictures/Screenshots/Booking.png", "Your booking is confirmed", ["Reference QX7 LMA", "Lisbon, 3 nights, arriving Friday", "A late fee applies after 14:00"], 6)
screenshot("Pictures/Screenshots/Van rental.png", "Van for the move", ["Saturday, 09:00 to 13:00", "Late fee of 15 for each started hour"], 4, (150, 74, 8))
screenshot("Pictures/Screenshots/Router.png", "Set up your router", ["Network: Harbour 14", "Turn it off and on again after the update"], 3, (30, 90, 160))
file = home / "Movies/Lisbon in a minute.mp4"
file.parent.mkdir()
subprocess.run(["ffmpeg", "-loglevel", "error", "-loop", "1", "-i", str(home / "Pictures/Lisbon/Sintra hills.jpg"), "-t", "42", "-vf", "scale=1280:-2,format=yuv420p", "-r", "24", str(file)], check=True)

# Downloads
with zipfile.ZipFile(home / "Documents/Brand kit.zip", "w", zipfile.ZIP_DEFLATED) as z:
    for name in ("Logo/mark.svg", "Logo/wordmark.svg", "Colours.pdf", "Fonts/Read me.txt", "Fonts/Harbour-Regular.otf", "Fonts/Harbour-Bold.otf", "Photos/cover.jpg"): z.writestr("Brand kit/" + name, os.urandom(9000) if name.endswith(("jpg", "otf")) else "harbour " * 400)
os.makedirs(home / "Downloads")
for name, hours in (("Statement November.pdf", 2), ("Theo - keys.pdf", 5), ("Harbour Street map.pdf", 28)): pdf(f"Downloads/{name}", name[:-4], ["Downloaded for the move"], hours / 24)
write("Downloads/contacts.csv", "name,phone\nTheo,\nNorthside,\n", 0, 7)

# Projects
ME, THEO = ("Maya Lind", "maya@example.com"), ("Theo Marsh", "theo@example.com")


def git(project, *words, who=ME, days=0.0):
    when = (now - datetime.timedelta(days=days)).strftime("%Y-%m-%dT%H:%M:%S")
    env = dict(os.environ, GIT_AUTHOR_NAME=who[0], GIT_AUTHOR_EMAIL=who[1], GIT_COMMITTER_NAME=who[0], GIT_COMMITTER_EMAIL=who[1], GIT_AUTHOR_DATE=when, GIT_COMMITTER_DATE=when, GIT_CONFIG_GLOBAL="/dev/null")
    subprocess.run(["git", "-C", str(home / project), *words], check=True, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def commit(project, message, days, who=ME):
    git(project, "add", "-A")
    git(project, "commit", "-m", message, who=who, days=days)


def begin(project):
    (home / project).mkdir(parents=True)
    git(project, "init", "-b", "main")


def publish(project):
    far = home.parent / (home.name + ".far") / Path(project).name
    subprocess.run(["git", "init", "-q", "--bare", str(far)], check=True)
    git(project, "remote", "add", "origin", str(far))
    git(project, "push", "-u", "origin", "main")
    git(project, "config", "remote.origin.url", f"git@github.com:example/{Path(project).name.lower()}.git")


shop = "Work/Harbor"
begin(shop)
write(f"{shop}/.gitignore", "node_modules\ndist\n")
write(f"{shop}/README.md", "# Harbor\n\nA small shop for a small bookshop. Fast pages, a calm checkout.\n\n## Start\n\n    pnpm install\n    pnpm dev\n")
write(f"{shop}/package.json", '{\n  "name": "harbor",\n  "scripts": {\n    "dev": "vite",\n    "build": "vite build",\n    "test": "vitest run",\n    "lint": "eslint src",\n    "deploy": "wrangler deploy"\n  }\n}\n')
write(f"{shop}/pnpm-lock.yaml", "lockfileVersion: '9.0'\n")
write(f"{shop}/src/cart.ts", 'import { Book } from "./books"\n\n/** What is in the basket, by book. */\nexport type Cart = Map<string, number>\n\nexport function add(cart: Cart, book: Book) {\n  cart.set(book.id, (cart.get(book.id) ?? 0) + 1)\n}\n\nexport function total(cart: Cart, books: Book[]) {\n  let sum = 0\n  for (const book of books) sum += book.price * (cart.get(book.id) ?? 0)\n  return sum\n}\n')
write(f"{shop}/src/books.ts", 'export type Book = { id: string; title: string; price: number }\n\nexport const books: Book[] = [\n  { id: "tides", title: "Tides", price: 18 },\n  { id: "lanterns", title: "Lanterns", price: 14 },\n]\n')
commit(shop, "feat: list the books", 24)
write(f"{shop}/src/checkout.ts", '// Takes the order and says what it will cost.\nimport { Cart, total } from "./cart"\nimport { books } from "./books"\n\nconst shipping = 4\n\nexport function checkout(cart: Cart) {\n  const sum = total(cart, books)\n  return { sum, shipping, all: sum + shipping }\n}\n')
commit(shop, "feat: add a checkout", 16)
write(f"{shop}/scripts/seed.sh", "#!/bin/bash\n# Fills the shop with sample books.\necho seeding\n")
(home / shop / "scripts/seed.sh").chmod(0o755)
write(f"{shop}/src/page.css", ":root {\n  --ink: #14201c;\n  --paper: #f7f5ef;\n}\n\nbody {\n  color: var(--ink);\n  background: var(--paper);\n}\n")
commit(shop, "style: warmer paper and darker ink", 9, THEO)
write(f"{shop}/src/checkout.ts", '// Takes the order and says what it will cost.\nimport { Cart, total } from "./cart"\nimport { books } from "./books"\n\nconst shipping = 4\nconst freeFrom = 40\n\nexport function checkout(cart: Cart) {\n  const sum = total(cart, books)\n  const post = sum >= freeFrom ? 0 : shipping\n  return { sum, post, all: sum + post }\n}\n')
commit(shop, "feat: free shipping from 40", 4)
publish(shop)
write(f"{shop}/src/books.ts", 'export type Book = { id: string; title: string; price: number }\n\nexport const books: Book[] = [\n  { id: "tides", title: "Tides", price: 18 },\n  { id: "lanterns", title: "Lanterns", price: 14 },\n  { id: "saltmarsh", title: "Saltmarsh", price: 21 },\n]\n')
commit(shop, "feat: add Saltmarsh to the shelf", 1)
write(f"{shop}/src/checkout.ts", '// Takes the order and says what it will cost.\nimport { Cart, total } from "./cart"\nimport { books } from "./books"\n\nconst shipping = 4\nconst freeFrom = 35\nconst lateFee = 0.02\n\nexport function checkout(cart: Cart, isLate = false) {\n  const sum = total(cart, books)\n  const post = sum >= freeFrom ? 0 : shipping\n  const fee = isLate ? sum * lateFee : 0\n  return { sum, post, fee, all: sum + post + fee }\n}\n', 0, 1)
write(f"{shop}/src/gift.ts", "// Wraps an order as a gift.\nexport const wrap = 3\n", 0, 2)
write(f"{shop}/public/cover.jpg", b"", 3)
scene(2000, 1200, 4, 88).save(home / shop / "public/cover.jpg", quality=88)
for n, name in enumerate(("typescript", "esbuild", "vitest", "eslint", "vite")): write(f"{shop}/node_modules/{name}/index.js", os.urandom(9_000_000 - n * 1_500_000), 9)
write(f"{shop}/node_modules/.modules.yaml", "layoutVersion: 5\n", 9)
write(f"{shop}/dist/bundle.js", os.urandom(4_200_000), 4)

app = "Work/Tidepool"
begin(app)
write(f"{app}/Package.swift", '// swift-tools-version: 6.0\nimport PackageDescription\n\nlet package = Package(name: "Tidepool", targets: [.executableTarget(name: "Tidepool")])\n')
write(f"{app}/Sources/Tidepool/main.swift", 'import Foundation\n\n/// When the next high tide is, to the minute.\nstruct Tide {\n    let harbour: String\n    let high: Date\n\n    var words: String { "High tide in \\(harbour) at \\(high.formatted(date: .omitted, time: .shortened))" }\n}\n\nprint(Tide(harbour: "Lisbon", high: .now).words)\n')
commit(app, "feat: say when the tide is high", 33)
write(f"{app}/README.md", "# Tidepool\n\nTides for the next week, in the menu bar.\n")
commit(app, "docs: what it is", 12)
publish(app)
write(f"{app}/Sources/Tidepool/Harbours.swift", 'let harbours = ["Lisbon", "Cascais", "Porto"]\n', 2)
commit(app, "feat: more harbours", 2, THEO)
write(f"{app}/Sources/Tidepool/Moon.swift", "enum Moon { case new, half, full }\n", 1)
commit(app, "feat: count the moon in", 1)

notes = "Work/Almanac"
begin(notes)
write(f"{notes}/README.md", "# Almanac\n\nA calendar that knows the moon.\n")
write(f"{notes}/Makefile", "# Builds the calendar\nbuild:\n\techo build\n")
commit(notes, "feat: begin", 50)
write(f"{notes}/moon.py", "def phase(day):\n    return (day % 29.53) / 29.53\n")
commit(notes, "feat: phases of the moon", 47)
publish(notes)
write(f"{notes}/README.md", "# Almanac\n\nA calendar that knows the moon and the tides.\n", 3)

write("Work/Client films/Harbour tour.mov", os.urandom(38_000_000), 14)
write("Work/Client films/Interview Theo.mov", os.urandom(26_000_000), 13)
write("Templates/Letter.md", "# Dear\n")
print(home)
