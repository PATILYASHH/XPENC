"""Frames the screens store_shots_test.dart renders into store screenshots.

    python tool/store_shots/compose.py <rendered dir> <out dir> [phone|tablet|fold]

The last argument is the Play section the images are for; it says which
renders <rendered dir> holds (STORE_DEVICE in store_shots_test.dart):

    phone   (default) phone renders        8 x 1080 x 1920   Phone
    tablet  tablet renders                 7 x 1600 x 2560   Tablet (7- and 10-inch)
    fold    <dir>/fold_square, <dir>/fold_wide and <dir>/phone
            6: 2106 x 2106 and 2688 x 2016 (inner screen), 1260 x 2016 (outer)
                                                             Foldable

Each screenshot is a 24-bit PNG with no alpha: a headline and a line under
it, then the screen in a plain device frame. The phone and tablet sets end
with three styles side by side. Fonts are the app's own (assets/fonts), so
the captions match the app.
"""

import math
import sys
from dataclasses import dataclass
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[2]
FONTS = ROOT / "assets" / "fonts"

BG = (244, 244, 242)
INK = (14, 14, 14)
MUTED = (92, 96, 102)

CAPTIONS = {
    "dashboard": ("Money, tracked\nhonestly.",
                  "Offline. No ads, no account, no trackers."),
    "type_it": ("Type it.\nDone.",
                "“340 groceries” files itself: amount, category and account."),
    "transactions": ("Every rupee,\nin one place.",
                     "Search, filter and tag across cash, bank and cards."),
    "total_money": ("See where your\nmoney is.",
                    "What you own, what you owe, and every account by kind."),
    "persons": ("Know who\nowes whom.",
                "Lend, borrow, split with a group, and settle up."),
    "stats": ("Your money,\nat a glance.",
              "XPENC Score, cash flow and spending, month by month."),
    "calendar": ("Bills and paydays,\non a calendar.",
                 "Auto payments, reminders and each day’s money in and out."),
    "themes": ("Make it\nyours.", "Three looks: Classic, Glass and Noir."),
}


@dataclass
class Format:
    """One Play section's canvas, and how a screen sits on it."""
    size: tuple
    head: int          # headline size in px; the rest of the caption follows
    one_line: bool     # headline on one line (wide canvases) or as written
    top: int           # headline's top edge
    device_w: int      # the framed screen's width
    device_y: int      # its top edge, at the least
    status_px: int     # the rendered screen's status bar inset, in px
    radius: int        # corner radius and bezel at a 760 px wide device
    bezel: int
    hole: bool         # a punch-hole camera in the status bar


PHONE = Format((1080, 1920), 96, False, 118, 760, 560, 96, 84, 14, True)
# The tablet whole, not run off the edge: its corner tab bar and ➕ are
# what set it apart from the phone.
TABLET = Format((1600, 2560), 132, False, 175, 1040, 760, 48, 40, 18, False)
FOLD_SQUARE = Format((2106, 2106), 112, True, 110, 1500, 430, 78, 40, 14, False)
FOLD_WIDE = Format((2688, 2016), 124, True, 100, 1940, 420, 78, 40, 14, False)
FOLD_OUTER = Format((1260, 2016), 104, False, 124, 860, 610, 96, 84, 14, True)

SETS = {
    # (file, screen, render subdir, format)
    "phone": [(f"{i}_{s}", s, "", PHONE) for i, s in enumerate(
        ["dashboard", "type_it", "transactions", "total_money", "persons",
         "stats", "calendar"], 1)],
    "tablet": [(f"{i}_{s}", s, "", TABLET) for i, s in enumerate(
        ["dashboard", "transactions", "total_money", "stats", "calendar",
         "type_it"], 1)],
    "fold": [
        ("1_dashboard_inner", "dashboard", "fold_square", FOLD_SQUARE),
        ("2_transactions_inner", "transactions", "fold_wide", FOLD_WIDE),
        ("3_total_money_inner", "total_money", "fold_square", FOLD_SQUARE),
        ("4_stats_inner", "stats", "fold_wide", FOLD_WIDE),
        ("5_type_it_outer", "type_it", "phone", FOLD_OUTER),
        ("6_persons_inner", "persons", "fold_square", FOLD_SQUARE),
    ],
}
# The three looks, last: left, right, then the one in front, as
# (render, width, x, y) with x None for centred.
THEMES = {
    "phone": ("8_themes", PHONE,
              [("dashboard", 470, -24, 720), ("theme_noir", 470, 634, 720),
               ("theme_glass", 540, None, 640)]),
    "tablet": ("7_themes", TABLET,
               [("dashboard", 760, -40, 1000), ("theme_noir", 760, 880, 1000),
                ("theme_glass", 880, None, 880)]),
}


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


def caption(img, fmt, headline, sub):
    """The headline and the line under it, centred; returns where they end."""
    d = ImageDraw.Draw(img)
    w = img.width
    k = fmt.head / 96
    hf = font("Sora-Variable.ttf", fmt.head, 700)
    sf = font("Inter-Variable.ttf", round(40 * k), 450)
    lines = [headline.replace("\n", " ")] if fmt.one_line else headline.split("\n")
    y = fmt.top
    for line in lines:
        d.text((w / 2, y), line, font=hf, fill=INK, anchor="ma")
        y += round(112 * k)
    y += round(22 * k)
    width = w * (0.62 if fmt.one_line else 880 / 1080)
    for line in wrap(d, sub, sf, width):
        d.text((w / 2, y), line, font=sf, fill=MUTED, anchor="ma")
        y += round(54 * k)
    return y


def status_bar(screen, fmt, corner):
    """Time, the usual icons and, on a phone, a punch-hole camera over the
    status bar inset, kept clear of the screen's [corner] radius."""
    s = screen.copy()
    d = ImageDraw.Draw(s)
    k = fmt.status_px / 96

    def px(v):
        return round(v * k)

    r, g, b = s.getpixel((px(40), px(40)))[:3]
    fg = (255, 255, 255) if (r * 299 + g * 587 + b * 114) / 1000 < 128 else (20, 20, 20)
    cy = fmt.status_px / 2
    # Where the rounded corner's edge is at the text's height, plus a gap.
    curve = corner - math.sqrt(max(0.0, corner**2 - (corner - cy) ** 2)) if cy < corner else 0
    inset = max(px(66), round(curve + px(40)))
    d.text((inset, cy), "9:41", font=font("Inter-Variable.ttf", px(40), 600),
           fill=fg, anchor="lm")
    if fmt.hole:
        d.ellipse((s.width / 2 - px(20), px(28), s.width / 2 + px(20), px(68)),
                  fill=(8, 8, 8))
    x = s.width - inset
    # Battery.
    d.rounded_rectangle((x - px(62), cy - px(16), x - px(6), cy + px(16)),
                        radius=px(7), outline=fg, width=max(1, px(3)))
    d.rounded_rectangle((x - px(56), cy - px(10), x - px(18), cy + px(10)),
                        radius=px(3), fill=fg)
    d.rectangle((x - px(4), cy - px(7), x, cy + px(7)), fill=fg)
    # Wi-Fi.
    wx = x - px(104)
    for i, rad in enumerate((30, 20, 10)):
        rad = px(rad)
        d.pieslice((wx - rad, cy + px(14) - rad, wx + rad, cy + px(14) + rad), 225, 315,
                   fill=fg if i == 2 else None, outline=fg, width=max(1, px(4)))
    # Signal.
    sx = x - px(196)
    for i in range(4):
        h = px(9 + i * 8)
        d.rectangle((sx + px(i * 12), cy + px(16) - h, sx + px(i * 12 + 7), cy + px(16)),
                    fill=fg)
    return s


def device(screen, width, fmt):
    """The screen at [width], in a thin black bezel with rounded corners."""
    scale = width / screen.width
    sw, sh = width, round(screen.height * scale)
    bezel = round(fmt.bezel * width / 760)
    radius = round(fmt.radius * width / 760)
    body = Image.new("RGBA", (sw + 2 * bezel, sh + 2 * bezel), (0, 0, 0, 0))
    ImageDraw.Draw(body).rounded_rectangle(
        (0, 0, body.width - 1, body.height - 1), radius=radius + bezel, fill=(12, 12, 12, 255))
    scr = status_bar(screen, fmt, radius / scale)
    scr = scr.resize((sw, sh), Image.LANCZOS).convert("RGBA")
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


def single(raw, out, name, src, fmt):
    canvas = Image.new("RGBA", fmt.size, BG + (255,))
    y = caption(canvas, fmt, *CAPTIONS[src])
    ph = device(Image.open(raw / f"{src}.png").convert("RGB"), fmt.device_w, fmt)
    place(canvas, ph, (canvas.width - ph.width) // 2,
          max(y + round(56 * fmt.head / 96), fmt.device_y))
    canvas.convert("RGB").save(out / f"{name}.png", optimize=True)


def themes(raw, out, name, fmt, shots):
    canvas = Image.new("RGBA", fmt.size, BG + (255,))
    caption(canvas, fmt, *CAPTIONS["themes"])
    for src, width, x, y in shots:
        ph = device(Image.open(raw / f"{src}.png").convert("RGB"), width, fmt)
        place(canvas, ph, (canvas.width - ph.width) // 2 if x is None else x, y)
    canvas.convert("RGB").save(out / f"{name}.png", optimize=True)


def main():
    raw, out = Path(sys.argv[1]), Path(sys.argv[2])
    kind = sys.argv[3] if len(sys.argv) > 3 else "phone"
    out.mkdir(parents=True, exist_ok=True)
    for name, src, sub, fmt in SETS[kind]:
        single(raw / sub, out, name, src, fmt)
    count = len(SETS[kind])
    if kind in THEMES:
        themes(raw, out, *THEMES[kind])
        count += 1
    print(f"wrote {count} {kind} screenshots to {out}")


if __name__ == "__main__":
    main()
