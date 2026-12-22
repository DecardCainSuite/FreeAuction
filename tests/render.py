"""Draws the pages of the addon from its real Lua code, without the game: tests/fake_ui.lua keeps the anchors, sizes,
colours and texts of every widget, and this script paints them. An approximation: the game's own window around the
page, its text smoothing and the item icons are not the real ones.

Usage (from the repository folder):  python tests/render.py <output folder> [scene name part]
Needs: pip install lupa pillow   (and Arial Narrow, the font of the game's ARIALN.TTF, in the Windows fonts)
"""
import os
import re
import sys

from lupa.lua51 import LuaRuntime
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = sys.argv[1]
ONLY = sys.argv[2] if len(sys.argv) > 2 else ""
Z = 2                                            # pixels per unit
FONT = os.path.join(os.environ.get("WINDIR", "C:/Windows"), "Fonts", "ARIALN.TTF")
fonts = {}


def font(size):
    if size not in fonts:
        fonts[size] = ImageFont.truetype(FONT, max(4, round(size * Z)))
    return fonts[size]


rt = LuaRuntime(unpack_returned_tuples=True)
lua = rt.globals()
rt.execute("date = os.date; time = os.time")
for name in ["fake_client.lua", "fake_ui.lua"]:
    rt.execute(open(os.path.join(HERE, name), encoding="utf-8").read())
lua.FAKEUI.Measure = lambda text, size: font(size).getlength(text) / Z

toc = open(os.path.join(ROOT, "FreeAuction.toc"), encoding="utf-8").read().split("\n")
ns = rt.table()
loader = rt.eval("function(path, ns) local f = assert(loadfile(path)); f('FreeAuction', ns) end")
SKIP = ("CallbackHandler", "LibDataBroker", "LibDBIcon", "Minimap.lua")
for line in toc:
    line = line.strip()
    if line and not line.startswith("#") and not any(s in line for s in SKIP):
        loader(os.path.join(ROOT, line).replace("\\", "/"), ns)
lua.ns = ns
rt.execute(open(os.path.join(HERE, "render_scenes.lua"), encoding="utf-8").read())

images = {}
COIN = {"Gold": (232, 184, 60), "Silver": (190, 196, 204), "Copper": (196, 112, 62)}


def texture(path, w, h):
    """The image of a texture, w x h pixels, white where the game tints it."""
    path = str(path)
    if path.startswith("icon:") or "\\Icons\\" in path:
        n = int(path[5:]) if path.startswith("icon:") else 7
        im = Image.new("RGBA", (64, 64))
        d = ImageDraw.Draw(im)
        a = ((n * 47) % 130 + 50, (n * 83) % 120 + 45, (n * 31) % 130 + 45)
        for y in range(64):
            d.line([(0, y), (64, y)], fill=tuple(int(c * (1.15 - y / 90)) for c in a) + (255,))
        d.ellipse([14, 14, 50, 50], fill=tuple(min(255, c + 70) for c in a) + (255,))
        return im.resize((w, h), Image.LANCZOS)
    m = re.search(r"UI-(Gold|Silver|Copper)Icon", path)
    if m:
        im = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
        ImageDraw.Draw(im).ellipse([6, 6, 58, 58], fill=COIN[m.group(1)] + (255,), outline=tuple(c // 2 for c in COIN[m.group(1)]) + (255,), width=5)
        return im.resize((w, h), Image.LANCZOS)
    if "FreeAuction\\Media" in path:
        if path not in images:
            f = os.path.join(ROOT, "Media", path.split("\\")[-1])
            f = f if f.endswith(".tga") else f + ".tga"
            if not os.path.exists(f):
                raise SystemExit("missing image: " + path)
            images[path] = Image.open(f).convert("RGBA")
        return images[path]
    return None                                  # WHITE8X8: a plain fill


def rgba(c, alpha):
    c = [c[i] if c[i] is not None else 1 for i in (1, 2, 3, 4)] if c else [1, 1, 1, 1]
    return tuple(round(max(0, min(1, v)) * 255) for v in c[:3]) + (round(255 * max(0, min(1, c[3] * alpha))),)


TOKEN = re.compile(r"\|T([^:|]*):(\d+):?(\d*)[^|]*\|t|\|c(\w{8})|\|r")


def pieces(text, color):
    pos, cur = 0, color
    for m in TOKEN.finditer(text):
        if m.start() > pos:
            yield "text", text[pos:m.start()], cur
        if m.group(1):
            yield "image", (m.group(1), int(m.group(3) or m.group(2))), cur
        elif m.group(4):
            h = m.group(4)
            cur = tuple(int(h[i:i + 2], 16) for i in (2, 4, 6)) + (color[3],)
        else:
            cur = color
        pos = m.end()
    if pos < len(text):
        yield "text", text[pos:], cur


def width(text, f):
    return sum(f.getlength(v) if k == "text" else v[1] * Z for k, v, _ in pieces(text, (0, 0, 0, 0)))


def draw_text(img, d, box, it, text):
    f, W = font(it.size), box[2] - box[0]
    if it.insets:
        box = (box[0] + it.insets[1] * Z, box[1], box[2] - it.insets[2] * Z, box[3])
        W = box[2] - box[0]
    limited = it.w is not None
    lines = []
    for para in text.split("\n"):
        if limited and it.wrap and width(para, f) > W + 1:
            cur = ""
            for word in para.split(" "):
                if cur and width(cur + " " + word, f) > W + 1:
                    lines.append(cur)
                    cur = word
                else:
                    cur = (cur + " " + word) if cur else word
            lines.append(cur)
        else:
            if limited and width(para, f) > W + 1:
                CUT.append(para)
                while para and width(para + "...", f) > W:
                    para = para[:-1]
                para += "..."
            lines.append(para)
    lh = it.size * 1.2 * Z
    y = (box[1] + box[3]) / 2 - lh * len(lines) / 2
    if it.justifyV == "TOP":
        y = box[1]
    for line in lines:
        w = width(line, f)
        x = box[0] if it.justify == "LEFT" else box[2] - w if it.justify == "RIGHT" else (box[0] + box[2] - w) / 2
        for kind, v, c in pieces(line, rgba(it.color, it.alpha)):
            if kind == "text":
                if c[3] < 255:
                    layer = Image.new("RGBA", (int(f.getlength(v)) + 8, int(lh) + 8), c[:3] + (0,))
                    ImageDraw.Draw(layer).text((4, lh * 0.5 + 4), v, font=f, fill=c, anchor="lm")
                    img.alpha_composite(layer, (max(0, round(x) - 4), max(0, round(y) - 4)))
                else:
                    d.text((x, y + lh * 0.5), v, font=f, fill=c, anchor="lm")
                x += f.getlength(v)
            else:
                s = v[1] * Z
                img.alpha_composite(texture(v[0], s, s), (round(x), round(y + lh / 2 - s / 2)))
                x += s
        y += lh


def window(size, title):
    """A plain stand-in for the auction house window of the game."""
    im = Image.new("RGBA", size, (24, 22, 20, 255))
    d = ImageDraw.Draw(im)
    W, H = 800 * Z, 538 * Z
    d.rectangle([0, 0, W - 1, H - 1], fill=(52, 46, 41, 255), outline=(120, 90, 50, 255), width=3 * Z)
    d.rectangle([3 * Z, 3 * Z, W - 3 * Z, 22 * Z], fill=(38, 24, 14, 255))
    d.text((W / 2, 12 * Z), title, font=font(12), fill=(255, 209, 0, 255), anchor="mm")
    d.rectangle([W - 26 * Z, 3 * Z, W - 5 * Z, 21 * Z], fill=(120, 20, 15, 255))
    d.text((W - 15.5 * Z, 12 * Z), "x", font=font(14), fill=(255, 209, 0, 255), anchor="mm")
    d.rectangle([5 * Z, H - 27 * Z, 165 * Z, H - 7 * Z], fill=(8, 8, 8, 255), outline=(110, 90, 50, 255), width=Z)
    d.text((70 * Z, H - 17 * Z), "28 g  60 s  44 c", font=font(12), fill=(255, 255, 255, 255), anchor="lm")
    for i, t in enumerate(["Buy", "Sell", "Auctions", "Free Auction", "Shopping", "Selling"]):
        d.rectangle([(16 + i * 88) * Z, H, (100 + i * 88) * Z, H + 24 * Z], fill=(120, 84, 20, 255) if i == 3 else (40, 32, 24, 255), outline=(110, 90, 50, 255), width=Z)
        d.text(((58 + i * 88) * Z, H + 12 * Z), t, font=font(12), fill=(255, 255, 255, 255) if i == 3 else (255, 209, 0, 255), anchor="mm")
    return im


os.makedirs(OUT, exist_ok=True)
CUT = []
for i in range(1, len(lua.SCENES) + 1):
    scene = lua.SCENES[i]
    before = len(lua.FAKE.printed)
    scene[2]()
    errors = ns.Store().errors
    if errors and len(errors):
        raise SystemExit("%s: %s" % (scene[1], errors[len(errors)].err))
    if ONLY not in scene[1]:
        continue
    root = lua[scene[3]] if scene[3] else lua.FreeAuctionAHPanel
    frame = lua.FAKEUI.Rect(root if scene[3] else lua.AuctionHouseFrame)
    fw, fh = frame.r - frame.l, frame.t - frame.b
    img = Image.new("RGBA", (round(fw * Z), round(fh * Z)), (24, 22, 20, 255)) if scene[3] else window((800 * Z, 566 * Z), "Free Auction")
    CUT.clear()
    d = ImageDraw.Draw(img)
    for it in lua.DUMP(root).values():
        box = ((it.l - frame.l) * Z, (frame.t - it.t) * Z, (it.r - frame.l) * Z, (frame.t - it.b) * Z)
        if it.kind in ("FontString", "EditBox"):
            if it.text:
                draw_text(img, d, box, it, str(it.text))
            continue
        c = rgba(it.vcolor if it.texture else it.color, it.alpha) if (it.vcolor or it.color or it.texture) else None
        b = [round(v) for v in box]
        if it.clip:
            k = it.clip
            b = [max(b[0], round((k.l - frame.l) * Z)), max(b[1], round((frame.t - k.t) * Z)), min(b[2], round((k.r - frame.l) * Z)), min(b[3], round((frame.t - k.b) * Z))]
        w, h = b[2] - b[0], b[3] - b[1]
        if not c or w <= 0 or h <= 0:
            continue
        tex = texture(it.texture, w, h) if it.texture else None
        if tex is None:
            layer = Image.new("RGBA", (w, h), c)
        else:
            tc = it.texcoord
            if tc:
                T = tex.size
                x0, x1, y0, y1 = tc[1] * T[0], tc[2] * T[0], tc[3] * T[1], tc[4] * T[1]
                if y0 > y1:
                    tex, y0, y1 = tex.transpose(Image.FLIP_TOP_BOTTOM), T[1] - y0, T[1] - y1
                tex = tex.crop((round(x0), round(y0), round(x1), round(y1)))
            tex = tex.resize((w, h), Image.LANCZOS)
            r, g, bl, a = tex.split()
            layer = Image.merge("RGBA", [ch.point(lambda v, m=m: v * m // 255) for ch, m in zip((r, g, bl, a), c)])
        if it.rotation:
            layer = layer.rotate(it.rotation * 57.2958, expand=True, resample=Image.BICUBIC)
            b[0] += (w - layer.size[0]) // 2
            b[1] += (h - layer.size[1]) // 2
        if b[0] < 0 or b[1] < 0:
            layer = layer.crop((max(0, -b[0]), max(0, -b[1]), layer.size[0], layer.size[1]))
        img.alpha_composite(layer, (max(0, b[0]), max(0, b[1])))
    if not scene[3]:                            # the portrait of the game's window is above everything
        d.ellipse([-5 * Z, -7 * Z, 56 * Z, 54 * Z], fill=(70, 52, 30, 255), outline=(150, 115, 60, 255), width=4 * Z)
    img.convert("RGB").save(os.path.join(OUT, scene[1] + ".png"))
    printed = [str(lua.FAKE.printed[j]) for j in range(before + 1, len(lua.FAKE.printed) + 1)]
    print(scene[1], "| cut:", sorted(set(CUT)), "| chat:", printed)
