#!/usr/bin/env python3
"""アプリで使う文字の形（フォント）を、アプリの中に入れる分だけ作る。

1.1 までは Google Fonts からネットで読み込んでいた。日本語のフォントは細かく
分けて配られるので、アプリを開いた直後に、文字が何回にも分けて後から差し替わり、
画面がガタつく（カクカクする）原因になっていた。ネットが無いと形も変わっていた。

そこで、使う文字だけを切り出した小さなフォントを www/fonts/ に置き、
アプリの中から読むようにする。

  python tools/make_fonts.py

もとのフォント（Google の fonts リポジトリにあるもの。SIL Open Font License）は
build/fonts-src/ に落としてから使う。ライセンスの文も www/fonts/ に一緒に置く。
"""
import argparse
import pathlib
import sys
import urllib.request

from fontTools import subset

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "build" / "fonts-src"
OUT = ROOT / "www" / "fonts"
PAGE = ROOT / "www" / "index.html"
BASE_URL = "https://raw.githubusercontent.com/google/fonts/main/ofl/"

# (できあがりの名前, もとのファイル, 広く入れるか)
# 「広く」は、自分で打った文字（予定の名前・やること など）を表示する太さ。
# それ以外の太さは、アプリに書いてある文字（見出し・数字など）しか出ないので、その分だけ入れる。
FACES = [
    ("zen-kaku-gothic-new-400", "zenkakugothicnew/ZenKakuGothicNew-Regular.ttf", True),
    ("zen-kaku-gothic-new-500", "zenkakugothicnew/ZenKakuGothicNew-Medium.ttf", False),
    ("zen-kaku-gothic-new-700", "zenkakugothicnew/ZenKakuGothicNew-Bold.ttf", False),
    ("kiwi-maru-400", "kiwimaru/KiwiMaru-Regular.ttf", True),
    ("kiwi-maru-500", "kiwimaru/KiwiMaru-Medium.ttf", False),
]
LICENSES = [
    ("OFL-zen-kaku-gothic-new.txt", "zenkakugothicnew/OFL.txt"),
    ("OFL-kiwi-maru.txt", "kiwimaru/OFL.txt"),
]


def chars_in(*pairs):
    return {chr(c) for a, b in pairs for c in range(a, b + 1)}


# 英数字・記号・ひらがな・カタカナ・全角の英数字など。どの太さにも入れる。
BASE = chars_in(
    (0x20, 0x7E), (0xA0, 0xFF),            # 英数字、¥ × · など
    (0x2010, 0x2027), (0x2030, 0x203B),    # ダッシュ、引用符、… ‥ ※
    (0x2190, 0x2199), (0x2212, 0x2212),    # 矢印、マイナス
    (0x2460, 0x2473),                      # ①〜⑳
    (0x25A0, 0x25FF), (0x2600, 0x266F),    # ▾ ● ○ ★ ☆ ♪ など
    (0x3000, 0x303F),                      # 、。「」〜 など
    (0x3041, 0x309F), (0x30A0, 0x30FF),    # ひらがな、カタカナ
    (0x31F0, 0x31FF),                      # 小さいカタカナ
    (0xFF01, 0xFF9F), (0xFFE0, 0xFFE6),    # 全角の英数字、半角カタカナ、￥
)


def jis_rows(rows):
    """JIS の文字の表（JIS X 0208）の、指定した行の文字。16〜47行目が「第1水準」の漢字。"""
    out = set()
    for row in rows:
        for cell in range(1, 95):
            try:
                out.add(bytes([0xA0 + row, 0xA0 + cell]).decode("euc_jp"))
            except UnicodeDecodeError:
                pass
    return out


def page_chars():
    """index.html に書いてある文字（画面の言葉・魚やワームの名前など）。"""
    return {c for c in PAGE.read_text(encoding="utf-8") if c >= " "}


def fetch(rel):
    dst = SRC / pathlib.Path(rel).name.replace("OFL.txt", f"OFL-{rel.split('/')[0]}.txt")
    if not dst.exists():
        SRC.mkdir(parents=True, exist_ok=True)
        print("  取得:", rel)
        with urllib.request.urlopen(BASE_URL + rel, timeout=120) as r:
            dst.write_bytes(r.read())
    return dst


def make(src, dst, chars):
    opts = subset.Options()
    opts.flavor = "woff2"
    opts.hinting = False                     # iPhone はヒントを使わないので外して軽くする
    opts.layout_features = list(opts.layout_features) + ["tnum"]   # 時計などで数字の幅をそろえる
    opts.notdef_outline = True
    font = subset.load_font(str(src), opts)
    sub = subset.Subsetter(opts)
    sub.populate(text="".join(sorted(chars)))
    sub.subset(font)
    subset.save_font(font, str(dst), opts)
    return len(font.getGlyphOrder())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--level2", action="store_true", help="第2水準の漢字も入れる（大きくなる）")
    a = ap.parse_args()

    page = page_chars()
    narrow = BASE | page
    kanji_rows = range(16, 85) if a.level2 else range(16, 48)
    wide = narrow | jis_rows(range(1, 9)) | jis_rows(kanji_rows)
    print(f"文字の数: 広い {len(wide)} ／ 狭い {len(narrow)}（画面に書いてある文字 {len(page)}）")

    OUT.mkdir(parents=True, exist_ok=True)
    total = 0
    for name, rel, is_wide in FACES:
        dst = OUT / f"{name}.woff2"
        glyphs = make(fetch(rel), dst, wide if is_wide else narrow)
        size = dst.stat().st_size
        total += size
        print(f"  {dst.name:30} {size/1024:7.0f} KB  形 {glyphs}")
    for name, rel in LICENSES:
        (OUT / name).write_bytes(fetch(rel).read_bytes())
    print(f"合計 {total/1024:.0f} KB → {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    main()
