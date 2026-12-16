# App Store のスクショ（宣伝用の絵）を作る。appstore/raw/ にあるアプリの画面写真（8月に撮ったもの）に、
# 見出し・マーカー・拡大した部分・傾けた端末などを付ける。Windows で動かす（日本語の字体を Windows から借りる）。
#
#   python tools/make_shots.py   → appstore/shots/ に
#        iphone69_1〜6.png（6.9インチ 1290×2796）、iphone65_1〜6.png（6.5インチ 1284×2778）、ipad_1〜6.png（13インチ 2048×2732）
#
# 見出しの【】で囲んだところに、明るい背景では黄色のマーカー、暗い背景では黄色の文字を付ける。
# iPad のスクショには iPad の画面写真を使う（iPhone の絵を iPad 用に使うと、審査で断られるため）。
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "appstore", "raw")
OUT = os.path.join(ROOT, "appstore", "shots")
F_HEAD = "C:/Windows/Fonts/yumindb.ttf"   # 游明朝 Demibold（見出し）
F_SUB = "C:/Windows/Fonts/YuGothB.ttc"    # 游ゴシック Bold（説明・札）
SS = 2  # 2倍の大きさで描いてから縮める（斜めの線や文字のふちを、なめらかにするため）

THEMES = {
    "dark": dict(top=(26, 34, 82), bottom=(9, 14, 38), glow=(92, 104, 230, 70), head=(255, 255, 255), hl=(255, 214, 77),
                 marker=None, sub=(201, 210, 255), pill_bg=(255, 214, 77), pill_fg=(22, 26, 64)),
    "light": dict(top=(234, 229, 255), bottom=(250, 249, 255), glow=(176, 160, 255, 60), head=(28, 24, 72), hl=(28, 24, 72),
                  marker=(255, 224, 82), sub=(84, 82, 122), pill_bg=(96, 86, 218), pill_fg=(255, 255, 255)),
}

# 端末ごとの寸法（幅に対する割合）
DEVICES = {
    "iphone69": dict(size=(1290, 2796), raw="APP_IPHONE_65", head=0.088, sub=0.040, pill=0.036, top=0.070,
                     screen=0.70, bezel=0.022, r_out=0.118, r_in=0.094, tilt=1.0, cw=1.0),
    "iphone65": dict(size=(1284, 2778), raw="APP_IPHONE_65", head=0.088, sub=0.040, pill=0.036, top=0.070,
                     screen=0.70, bezel=0.022, r_out=0.118, r_in=0.094, tilt=1.0, cw=1.0),
    "ipad": dict(size=(2048, 2732), raw="APP_IPAD_PRO_3GEN_129", head=0.068, sub=0.031, pill=0.028, top=0.060,
                 screen=0.64, bezel=0.020, r_out=0.050, r_in=0.032, tilt=0.6, cw=0.78),
}

# 拡大して見せる部分（画面写真の中の位置。iPhone と iPad で写真が違うので、それぞれ持つ）
CROPS = {
    "card": {"iphone": (50, 1120, 1234, 1570), "ipad": (205, 795, 1845, 1195)},     # 釣りの枠（タイマー・釣れた魚など）
    "worms": {"iphone": (50, 1600, 1234, 1930), "ipad": (205, 1205, 1845, 1515)},   # ワームを選ぶ列
    "clock": {"iphone": (85, 670, 1205, 1790), "ipad": (270, 490, 1790, 2010)},     # 24時間の円
    "form": {"iphone": (50, 1450, 1234, 2200), "ipad": (205, 1075, 1845, 1725)},    # やることを足す欄
}

# 1枚ずつの中身。raw は画面写真の番号（1 時計・2 やること・3 カレンダー・4 釣り中・5 失敗・6 ためし釣り・7 釣れた）
# phone: 端末の傾き（度）と横の位置（0〜1）。call: 拡大する部分・幅（画面の幅に対する割合）・中心の位置・傾き・丸いか
SLIDES = [
    dict(raw=4, theme="dark", head=["画面を離れたら", "【罰金】。"], sub="だから、本気で集中できる",
         pill="他のアプリを開くと糸が切れる",
         phone=dict(angle=-6, cx=0.40), call=dict(crop="card", w=0.76, cx=0.58, cy=0.66, angle=4)),
    dict(raw=7, theme="dark", head=["集中できたら", "魚が【釣れる】"], sub="成功すればお金は0円。126種類を集めよう",
         phone=dict(angle=6, cx=0.60), call=dict(crop="card", w=0.78, cx=0.44, cy=0.64, angle=-3)),
    dict(raw=1, theme="light", head=["1日の予定が", "【ひと目で】わかる"], sub="24時間の円を、つまんで回すだけ",
         phone=dict(angle=5, cx=0.60), call=dict(crop="clock", w=0.60, cx=0.33, cy=0.70, angle=0, round=True)),
    dict(raw=5, theme="dark", head=["よそ見をすると", "糸が【切れる】"], sub="SNSや動画を開いたら、その時点で失敗",
         phone=dict(angle=-5, cx=0.42), call=dict(crop="card", w=0.76, cx=0.57, cy=0.63, angle=-3)),
    dict(raw=6, theme="light", head=["まずは【無料】の", "ためし釣りから"], sub="10秒で、しくみを試せます",
         pill="ためし釣りは0円",
         phone=dict(angle=0, cx=0.50), call=dict(crop="worms", w=0.92, cx=0.50, cy=0.72, angle=0)),
    dict(raw=2, theme="light", head=["やることも", "いっしょに【管理】"], sub="日付・期間・毎週・毎年から選べる",
         phone=dict(angle=-6, cx=0.40), call=dict(crop="form", w=0.70, cx=0.60, cy=0.70, angle=3)),
]


def font(path, px):
    return ImageFont.truetype(path, int(px))


def gradient(w, h, top, bottom):
    g = Image.new("RGB", (1, h))
    for y in range(h):
        t = y / max(1, h - 1)
        g.putpixel((0, y), tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return g.resize((w, h)).convert("RGBA")


def glow(canvas, cx, cy, r, color):
    """背景に、ぼんやりした光の丸を置く（奥行きを出す）"""
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(layer).ellipse([cx - r, cy - r, cx + r, cy + r], fill=color)
    canvas.alpha_composite(layer.filter(ImageFilter.GaussianBlur(r * 0.45)))


def shadow_paste(canvas, img, x, y, blur, dy, alpha):
    """影を付けて貼る（x, y は img の左上。はみ出してもよい）"""
    a = img.split()[3].point(lambda v: v * alpha // 255)
    pad = blur * 3
    sh = Image.new("L", (img.width + 2 * pad, img.height + 2 * pad), 0)
    sh.paste(a, (pad, pad))
    sh = sh.filter(ImageFilter.GaussianBlur(blur))
    black = Image.new("RGBA", sh.size, (0, 0, 0, 255))
    canvas.paste(black, (x - pad, y - pad + dy), sh)
    canvas.paste(img, (x, y), img)


def rounded(img, r):
    m = Image.new("L", img.size, 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, img.width - 1, img.height - 1], r, fill=255)
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), m)
    return out


def device(shot, W, d):
    """端末の絵（黒い縁の中に画面写真）"""
    sw = int(W * d["screen"])
    sh = round(shot.height * sw / shot.width)
    bez, ro, ri = int(W * d["bezel"]), int(W * d["r_out"]), int(W * d["r_in"])
    scr = rounded(shot.resize((sw, sh), Image.LANCZOS).convert("RGBA"), ri)
    dev = Image.new("RGBA", (sw + 2 * bez, sh + 2 * bez), (0, 0, 0, 0))
    dr = ImageDraw.Draw(dev)
    dr.rounded_rectangle([0, 0, dev.width - 1, dev.height - 1], ro, fill=(20, 20, 26, 255))
    dr.rounded_rectangle([3 * SS, 3 * SS, dev.width - 1 - 3 * SS, dev.height - 1 - 3 * SS], ro - 3 * SS,
                         outline=(78, 78, 92, 255), width=2 * SS)
    dev.paste(scr, (bez, bez), scr)
    return dev


def callout(shot, box, width, round_=False):
    """画面の一部を拡大した札（白いふち付き）"""
    c = shot.crop(box)
    h = round(c.height * width / c.width)
    c = c.resize((width, h), Image.LANCZOS).convert("RGBA")
    b = max(6, width // 60)
    W, H = width + 2 * b, h + 2 * b
    card = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dr = ImageDraw.Draw(card)
    if round_:
        dr.ellipse([0, 0, W - 1, H - 1], fill=(255, 255, 255, 255))
        m = Image.new("L", c.size, 0)
        ImageDraw.Draw(m).ellipse([0, 0, c.width - 1, c.height - 1], fill=255)
    else:
        r = width // 22
        dr.rounded_rectangle([0, 0, W - 1, H - 1], r + b, fill=(255, 255, 255, 255))
        m = Image.new("L", c.size, 0)
        ImageDraw.Draw(m).rounded_rectangle([0, 0, c.width - 1, c.height - 1], r, fill=255)
    card.paste(c, (b, b), m)
    return card


def parts(line):
    """「画面を【離れ】たら」→ [("画面を", False), ("離れ", True), ("たら", False)]"""
    out, hl = [], False
    for seg in line.replace("】", "【").split("【"):
        if seg:
            out.append((seg, hl))
        hl = not hl
    return out


def headline(dr, lines, f, cx, y, th):
    asc, desc = f.getmetrics()
    lh = int((asc + desc) * 1.22)
    for line in lines:
        ps = parts(line)
        x = cx - dr.textlength("".join(t for t, _ in ps), font=f) / 2
        xs = []
        for t, hl in ps:  # 先にマーカーを全部ひいてから、文字を書く
            w = dr.textlength(t, font=f)
            if hl and th["marker"]:
                dr.rectangle([x - asc * 0.06, y + asc * 0.62, x + w + asc * 0.06, y + asc * 1.02], fill=th["marker"])
            xs.append((x, t, hl))
            x += w
        for x, t, hl in xs:
            dr.text((x, y), t, font=f, fill=th["hl"] if hl else th["head"])
        y += lh
    return y


def pill(dr, text, f, cx, y, th):
    asc, desc = f.getmetrics()
    w = dr.textlength(text, font=f)
    px, py = asc * 0.9, asc * 0.38
    h = asc + desc + 2 * py
    dr.rounded_rectangle([cx - w / 2 - px, y, cx + w / 2 + px, y + h], h / 2, fill=th["pill_bg"])
    dr.text((cx - w / 2, y + py), text, font=f, fill=th["pill_fg"])
    return y + h


def make(kind, s, n):
    d = DEVICES[kind]
    W, H = d["size"][0] * SS, d["size"][1] * SS
    th = THEMES[s["theme"]]
    shot = Image.open(os.path.join(RAW, f"{d['raw']}_{s['raw']}.png")).convert("RGB")
    canvas = gradient(W, H, th["top"], th["bottom"])
    glow(canvas, int(W * (0.85 if n % 2 else 0.15)), int(H * 0.18), int(W * 0.55), th["glow"])
    glow(canvas, int(W * (0.1 if n % 2 else 0.9)), int(H * 0.86), int(W * 0.5), th["glow"])
    dr = ImageDraw.Draw(canvas)

    # 見出し・説明・札
    y = headline(dr, s["head"], font(F_HEAD, W * d["head"]), W / 2, H * d["top"], th)
    fs = font(F_SUB, W * d["sub"])
    y += W * 0.012
    dr.text((W / 2 - dr.textlength(s["sub"], font=fs) / 2, y), s["sub"], font=fs, fill=th["sub"])
    y += sum(fs.getmetrics())
    if s.get("pill"):
        y = pill(dr, s["pill"], font(F_SUB, W * d["pill"]), W / 2, y + W * 0.030, th)

    # 端末（少し傾けて置く。下は絵の外にはみ出してよい）
    dev = device(shot, W, d)
    ang = s["phone"]["angle"] * d["tilt"]
    rot = dev.rotate(ang, resample=Image.BICUBIC, expand=True)
    cx = W * (0.5 + (s["phone"]["cx"] - 0.5) * (0.6 if kind == "ipad" else 1.0))
    top = int(y + H * 0.045)
    shadow_paste(canvas, rot, int(cx - rot.width / 2), top, blur=W // 40, dy=W // 45, alpha=110)

    # 拡大した部分
    c = s.get("call")
    if c:
        box = CROPS[c["crop"]]["ipad" if kind == "ipad" else "iphone"]
        card = callout(shot, box, int(W * c["w"] * d["cw"]), c.get("round", False))
        if c.get("angle"):
            card = card.rotate(c["angle"] * d["tilt"], resample=Image.BICUBIC, expand=True)
        ccx = W * (0.5 + (c["cx"] - 0.5) * (0.7 if kind == "ipad" else 1.0))
        # 絵の左右の端で切れないように、内側に収める
        x = max(int(W * 0.035), min(int(ccx - card.width / 2), int(W * 0.965) - card.width))
        shadow_paste(canvas, card, x, int(H * c["cy"] - card.height / 2), blur=W // 50, dy=W // 60, alpha=120)

    out = canvas.convert("RGB").resize(d["size"], Image.LANCZOS)
    out.save(os.path.join(OUT, f"{kind}_{n}.png"), optimize=True)


def main():
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):
        if f.endswith(".png"):
            os.remove(os.path.join(OUT, f))
    for kind in DEVICES:
        for n, s in enumerate(SLIDES, 1):
            make(kind, s, n)
            print(kind, n, flush=True)


if __name__ == "__main__":
    main()
