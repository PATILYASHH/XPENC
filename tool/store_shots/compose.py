"""Frames the screens store_shots_test.dart renders into store screenshots.

    python tool/store_shots/compose.py <rendered dir> <out dir>

Each screenshot is 1080 x 1920 (9:16, Play's phone format, a 24-bit PNG with
no alpha): a headline and a line under it, then the screen in a plain phone
running off the bottom edge. The last one puts three styles side by side.
Fonts are the app's own (assets/fonts), so the captions match the app.
"""

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[2]
FONTS = ROOT / "assets" / "fonts"

W, H = 1080, 1920
BG = (244, 244, 242)
INK = (14, 14, 14)
MUTED = (92, 96, 102)

# The rendered screens are 1080 x 2400: a 360 x 800 dp phone at 3x, with a
# 32 dp status bar inset at the top.
STATUS_PX = 96

SHOTS = [
    ("1_dashboard", "dashboard", "Money, tracked\nhonestly.",
     "Offline. No ads, no account, no trackers."),
    ("2_type_it", "type_it", "Type it.\nDone.",
     "“340 groceries” files itself: amount, category and account."),
    ("3_transactions", "transactions", "Every rupee,\nin one place.",
     "Search, filter and tag across cash, bank and cards."),
    ("4_total_money", "total_money", "See where your\nmoney is.",
     "What you own, what you owe, and every account by kind."),
    ("5_persons", "persons", "Know who\nowes whom.",
     "Lend, borrow, split with a group, and settle up."),
    ("6_stats", "stats", "Your money,\nat a glance.",
     "XPENC Score, cash flow and spending, month by month."),
    ("7_calendar", "calendar", "Bills and paydays,\non a calendar.",
     "Auto payments, reminders and each day’s money in and out."),
]
# Left, right, then the one in front.
THEMES = ("8_themes", "Make it\nyours.", "Three looks: Classic, Glass and Noir.",
          [("dashboard", 470, -24, 720), ("theme_noir", 470, 634, 720),
           ("theme_glass", 540, None, 640)])


def font(name, size, weight):
    f = ImageFont.truetype(str(FONTS / name), size)
    axes = f.get_variation_axes()
    f.set_variation_by_axes([weight] if len(axes) == 1 else [size / 2.5, weight][: len(axes)])
    return f


def wrap(draw, text, fnt, width):
    """Fewest lines that fit [width], with the words shared out evenly so no
    line is left holding a single word."""
    words = text.split(" ")
    if draw.textlength(text, font=fnt) <= width:
        return [text]
    best = None
    for i in range(1, len(words)):
        a, b = " ".join(words[:i]), " ".join(words[i:])
        la, lb = draw.textlength(a, font=fnt), draw.textlength(b, font=fnt)
        if la <= width and lb <= width and (best is None or max(la, lb) < best[0]):
            best = (max(la, lb), [a, b])
    return best[1] if best else [text]


def caption(img, headline, sub, top=118):
    d = ImageDraw.Draw(img)
    hf = font("Sora-Variable.ttf", 96, 700)
    sf = font("Inter-Variable.ttf", 40, 450)
    y = top
    for line in headline.split("\n"):
        d.text((W / 2, y), line, font=hf, fill=INK, anchor="ma")
        y += 112
    y += 22
    for line in wrap(d, sub, sf, 880):
        d.text((W / 2, y), line, font=sf, fill=MUTED, anchor="ma")
        y += 54
    return y


def status_bar(screen):
    """Time, a punch-hole camera and the usual icons over the inset."""
    s = screen.copy()
    d = ImageDraw.Draw(s)
    r, g, b = s.getpixel((40, 40))[:3]
    fg = (255, 255, 255) if (r * 299 + g * 587 + b * 114) / 1000 < 128 else (20, 20, 20)
    tf = font("Inter-Variable.ttf", 40, 600)
    d.text((66, STATUS_PX / 2), "9:41", font=tf, fill=fg, anchor="lm")
    d.ellipse((s.width / 2 - 20, 28, s.width / 2 + 20, 68), fill=(8, 8, 8))
    x, cy = s.width - 66, STATUS_PX / 2
    # Battery.
    d.rounded_rectangle((x - 62, cy - 16, x - 6, cy + 16), radius=7, outline=fg, width=3)
    d.rounded_rectangle((x - 56, cy - 10, x - 18, cy + 10), radius=3, fill=fg)
    d.rectangle((x - 4, cy - 7, x, cy + 7), fill=fg)
    # Wi-Fi.
    wx = x - 104
    for i, rad in enumerate((30, 20, 10)):
        d.pieslice((wx - rad, cy + 14 - rad, wx + rad, cy + 14 + rad), 225, 315,
                   fill=fg if i == 2 else None, outline=fg, width=4)
    # Signal.
    sx = x - 196
    for i in range(4):
        h = 9 + i * 8
        d.rectangle((sx + i * 12, cy + 16 - h, sx + i * 12 + 7, cy + 16), fill=fg)
    return s


def phone(screen, width):
    """The screen at [width], in a thin black bezel with rounded corners."""
    scale = width / screen.width
    sw, sh = width, round(screen.height * scale)
    bezel = round(14 * width / 760)
    radius = round(84 * width / 760)
    body = Image.new("RGBA", (sw + 2 * bezel, sh + 2 * bezel), (0, 0, 0, 0))
    ImageDraw.Draw(body).rounded_rectangle(
        (0, 0, body.width - 1, body.height - 1), radius=radius + bezel, fill=(12, 12, 12, 255))
    scr = status_bar(screen).resize((sw, sh), Image.LANCZOS).convert("RGBA")
    mask = Image.new("L", (sw, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, sw - 1, sh - 1), radius=radius, fill=255)
    body.paste(scr, (bezel, bezel), mask)
    return body


def place(canvas, ph, x, y):
    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    a = ph.split()[3].point(lambda v: v * 0.22)
    blk = Image.new("RGBA", ph.size, (0, 0, 0, 255))
    blk.putalpha(a)
    shadow.paste(blk, (x, y + 26), blk)
    shadow = shadow.filter(ImageFilter.GaussianBlur(34))
    canvas.alpha_composite(shadow)
    canvas.alpha_composite(ph, (x, y))


def single(raw, out, name, src, headline, sub):
    canvas = Image.new("RGBA", (W, H), BG + (255,))
    y = caption(canvas, headline, sub)
    ph = phone(Image.open(raw / f"{src}.png").convert("RGB"), 760)
    place(canvas, ph, (W - ph.width) // 2, max(y + 56, 560))
    canvas.convert("RGB").save(out / f"{name}.png", optimize=True)


def themes(raw, out):
    name, headline, sub, shots = THEMES
    canvas = Image.new("RGBA", (W, H), BG + (255,))
    caption(canvas, headline, sub)
    for src, width, x, y in shots:
        ph = phone(Image.open(raw / f"{src}.png").convert("RGB"), width)
        place(canvas, ph, (W - ph.width) // 2 if x is None else x, y)
    canvas.convert("RGB").save(out / f"{name}.png", optimize=True)


def main():
    raw, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    for name, src, headline, sub in SHOTS:
        single(raw, out, name, src, headline, sub)
    themes(raw, out)
    print(f"wrote {len(SHOTS) + 1} screenshots to {out}")


if __name__ == "__main__":
    main()
