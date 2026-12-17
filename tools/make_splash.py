# 起動画面の絵を作る（まん中にロゴ＝アイコンの時計の輪と針。明るい背景と暗い背景の2枚）
#   python tools/make_splash.py
# できるもの: appstore/splash-2732.png（ふだん）と appstore/splash-2732-dark.png（ダークモード）。
# build_ios.sh が起動画面の絵として入れ、アプリはページの準備ができるまで同じ絵を上にかぶせておく
# （BounceViewController）。背景の色は index.html の --kami（ふだんとダーク）と同じにすること。
#
# ロゴはアイコン（appstore/app-icon-1024.png）から作る。輪の区切りの白い線をそのまま使うと、暗い背景で
# ふちが白く光るので、形（輪・区切り・針）は測った値で描き直し、色だけアイコンから取る。
import math
import pathlib

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageMath

ROOT = pathlib.Path(__file__).resolve().parent.parent
ICON = ROOT / "appstore" / "app-icon-1024.png"
SIZE = 2732          # 絵の大きさ（Capacitor の見本と同じ。画面いっぱいに切り取って出る）
RING = 340           # ロゴ（輪の外側）の直径。iPhone の縦向きで、およそ 106pt になる
BG = {"splash-2732.png": (0xF1, 0xEF, 0xF7), "splash-2732-dark.png": (0x17, 0x15, 0x1F)}

# アイコンの中の時計（1024px のアイコンで測った値）
CX = CY = 512
R_IN, R_OUT = 230, 391
GAPS_H = [5, 6, 6.5, 7, 11, 12, 14, 15, 17, 18, 19, 19.5, 21]   # 区切りの時刻（24時間の時計。0時が真上）
GAP_W = 5.5
HAND_DEG, HAND_LEN, HAND_W, DOT_R = 274.4, 387, 10.5, 19
HAND_RGB = (124, 122, 223)
SS = 4               # 形をなめらかにするため、4倍の大きさで描いてから縮める


def solid_colors(icon):
    """白っぽい所（区切りの線やふち）を、まわりの色で埋めた絵。ふちに白がまざらないようにする"""
    r, g, b = icon.split()
    sat = ImageChops.subtract(ImageChops.lighter(ImageChops.lighter(r, g), b),
                              ImageChops.darker(ImageChops.darker(r, g), b))
    sure = sat.point(lambda v: 255 if v > 40 else 0)
    wf = sure.filter(ImageFilter.GaussianBlur(6)).convert("F")
    out = []
    for ch in (r, g, b):
        p = ImageChops.multiply(ch, sure).filter(ImageFilter.GaussianBlur(6)).convert("F")
        out.append(ImageMath.lambda_eval(lambda a: a["p"] * 255.0 / (a["w"] + 0.01), p=p, w=wf).convert("L"))
    return Image.composite(icon, Image.merge("RGB", out), sure)


def logo():
    c = RING + 12                    # ロゴの絵の大きさ（少しだけ余白）
    k = (RING / 2) / R_OUT           # アイコン1px が、ロゴの何px か
    half = (c / 2) / k
    box = tuple(round(v) for v in (CX - half, CY - half, CX + half, CY + half))
    colors = solid_colors(Image.open(ICON).convert("RGB")).crop(box).resize((c, c), Image.Resampling.LANCZOS)

    m = c * SS
    o = m / 2
    s = k * SS
    def pt(r, deg):
        t = math.radians(deg)
        return (o + r * s * math.sin(t), o - r * s * math.cos(t))

    ring = Image.new("L", (m, m), 0)
    d = ImageDraw.Draw(ring)
    d.ellipse([o - R_OUT * s, o - R_OUT * s, o + R_OUT * s, o + R_OUT * s], fill=255)
    d.ellipse([o - R_IN * s, o - R_IN * s, o + R_IN * s, o + R_IN * s], fill=0)
    for h in GAPS_H:
        deg = h / 24 * 360
        t = math.radians(deg)
        px, py = math.cos(t) * GAP_W / 2 * s, math.sin(t) * GAP_W / 2 * s
        (ax, ay), (bx, by) = pt(R_IN - 6, deg), pt(R_OUT + 6, deg)
        d.polygon([(ax - px, ay - py), (bx - px, by - py), (bx + px, by + py), (ax + px, ay + py)], fill=0)

    hand = Image.new("L", (m, m), 0)
    d = ImageDraw.Draw(hand)
    tip = pt(HAND_LEN - HAND_W / 2, HAND_DEG)
    d.line([(o, o), tip], fill=255, width=round(HAND_W * s))
    rr = HAND_W / 2 * s
    d.ellipse([tip[0] - rr, tip[1] - rr, tip[0] + rr, tip[1] + rr], fill=255)
    d.ellipse([o - DOT_R * s, o - DOT_R * s, o + DOT_R * s, o + DOT_R * s], fill=255)

    out = colors.convert("RGBA")
    out.putalpha(ring.resize((c, c), Image.Resampling.BOX))
    top = Image.new("RGBA", (c, c), HAND_RGB + (0,))
    top.putalpha(hand.resize((c, c), Image.Resampling.BOX))
    return Image.alpha_composite(out, top)


def main():
    mark = logo()
    for name, rgb in BG.items():
        img = Image.new("RGBA", (SIZE, SIZE), rgb + (255,))
        img.alpha_composite(mark, ((SIZE - mark.width) // 2, (SIZE - mark.height) // 2))
        path = ROOT / "appstore" / name
        img.convert("RGB").save(path, optimize=True)
        print(path.relative_to(ROOT), f"{path.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
