# To Do集中時計（iPhone アプリ）

24時間の円の時計・やることリスト・「集中釣り」（画面を離れると糸が切れて、選んだ金額がかかる）のアプリ。
作者は Dogu。App Store のアプリ ID は 6803372337、バンドル ID は `com.yoshihama.todofishclock`。

## 中身

```
www/index.html        アプリの画面と動き（この1つのファイルがアプリの本体）
www/fonts/            画面の文字の形（フォント）。tools/make_fonts.py が作る（手で直さない）
capacitor.config.json Capacitor（index.html を iPhone アプリに包む道具）の設定
tools/build_ios.sh    GitHub の Mac で iPhone アプリを作って App Store Connect に上げる
.github/workflows/ios.yml  上を GitHub Actions で動かす（手で動かす）
tools/ios.py          Windows から上を動かして待つ（--run / --status --wait / --logs / --builds）
tools/asc.py          App Store の掲載（サブタイトル・キーワード・スクショ・ビルド・審査）を API で入れる
tools/make_shots.py   App Store のスクショを作る（appstore/raw の画面写真 → appstore/shots）
tools/make_fonts.py   使う文字だけを切り出したフォントを作る（Zen Kaku Gothic New と Kiwi Maru。SIL OFL）
appstore/listing/ja.json  サブタイトル・キーワード・宣伝文・新機能の文
VERSION               アプリの版（App Store の版と同じにする）
```

サーバー（Stripe の支払い・データの引き継ぎ）は別のリポジトリ `oohare4480-glitch/tsuri-server`。

支払い（カードの登録）は、画面の中で Stripe のウェブ版（js.stripe.com）を使う。iPhone 用の Stripe の部品は入れていない。
「Appleでサインイン」は Capacitor の部品 `@capacitor-community/apple-sign-in` を、画面から
`Capacitor.Plugins.SignInWithApple` で呼ぶ（Capacitor 8 でも、部品はこの名前で画面に用意される）。

## いきさつ（2026-12-16）

8月に Mac で作っていた Xcode のプロジェクトは残っていない（その Mac はもう使えない）。
そこで、claude.ai の8/23のチャット「index.html アップロードと機能確認」に残っていた index.html をもとに、
iPhone アプリの外側（Capacitor）を GitHub の Mac で毎回作り直すようにした。

作り直しても、予定や釣った魚などの保存データは消えない。保存データの置き場所は、アプリの ID と
ページの住所（Capacitor の既定の `capacitor://localhost`）で決まり、どちらも前と同じにしているため。

## 1.2 で直したこと

- 開いた瞬間のカクカク: 文字の形（フォント）を Google Fonts からネットで読んでいたため、開いた直後に
  文字が何十回にも分けて差し替わっていた（日本語のフォントは細かく分けて配られる。1.1 では、画面の
  文字のために44個の切れはしを、開いてから1.3秒以上たってから読み始めていた）。使う文字だけを切り出した
  フォントをアプリに入れ、そろってから画面を出すようにした。時計は1秒ごとに円ぜんたいを作り直していたのを、
  針だけ動かすようにした。
- サーバー（Render の無料の枠）はしばらく使われないと眠り、最初の返事に20秒ほどかかる。その間に糸を垂らすと、
  登録ずみのカードをもう一度求めていたので、返事を待つようにした。

## 出し方

```bash
python tools/ios.py --run upload     # GitHub の Mac で作って上げる（10分ほど）
python tools/ios.py --status --wait
python tools/ios.py --builds         # App Store Connect に届いたビルド
python tools/asc.py --apply          # サブタイトル・キーワード・新機能の文
python tools/make_shots.py && python tools/asc.py --shots
python tools/asc.py --build <番号>
python tools/asc.py --check
python tools/asc.py --submit         # 審査に出す（本人の了承を得てから）
```

Apple の API キーは、アルゴリズムチェッカーと同じもの（~/.asc）。最初に `python tools/ios.py --secrets` で
GitHub の Secrets に入れる。**Claude は ~/.asc の中を読まない。**
