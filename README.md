# To Do集中時計（iPhone アプリ）

24時間の円の時計・やることリスト・「集中釣り」（画面を離れると糸が切れて、選んだ金額がかかる）のアプリ。
作者は Dogu。App Store のアプリ ID は 6803372337、バンドル ID は `com.yoshihama.todofishclock`。

## 中身

```
www/index.html        アプリの画面と動き（この1つのファイルがアプリの本体）
capacitor.config.json Capacitor（index.html を iPhone アプリに包む道具）の設定
tools/build_ios.sh    GitHub の Mac で iPhone アプリを作って App Store Connect に上げる
.github/workflows/ios.yml  上を GitHub Actions で動かす（手で動かす）
tools/ios.py          Windows から上を動かして待つ（--run / --status --wait / --logs / --builds）
tools/asc.py          App Store の掲載（サブタイトル・キーワード・スクショ・ビルド・審査）を API で入れる
tools/make_shots.py   App Store のスクショを作る（appstore/raw の画面写真 → appstore/shots）
appstore/listing/ja.json  サブタイトル・キーワード・宣伝文・新機能の文
VERSION               アプリの版（App Store の版と同じにする）
```

サーバー（Stripe の支払い・データの引き継ぎ）は別のリポジトリ `oohare4480-glitch/tsuri-server`。

## いきさつ（2026-12-16）

8月に Mac で作っていた Xcode のプロジェクトは残っていない（その Mac はもう使えない）。
そこで、claude.ai の8/23のチャット「index.html アップロードと機能確認」に残っていた index.html をもとに、
iPhone アプリの外側（Capacitor）を GitHub の Mac で毎回作り直すようにした。

作り直しても、予定や釣った魚などの保存データは消えない。保存データの置き場所は、アプリの ID と
ページの住所（Capacitor の既定の `capacitor://localhost`）で決まり、どちらも前と同じにしているため。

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
