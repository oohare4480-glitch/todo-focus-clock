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
- 画面の端で弾むスクロール（SNS のアプリのような、ばねの手ごたえ）: Capacitor は画面（webView）を弾まないように
  している（`scrollView.bounces = false`）。build_ios.sh が SceneDelegate.swift に小さな部品（BounceViewController）を
  足し、画面を作り終わったところで弾むように戻す（中身が短い画面でも、引っぱると弾む）。横には弾ませない
  （index.html の `overscroll-behavior-x`）。Windows のブラウザでは確かめられないので、iPhone の TestFlight で確かめる。
- 集中の記録: つりのページに「集中した時間」と「守ったお金」（釣りあげて、払わずにすんだ金額）と「失ったお金」
  （糸が切れて払った金額。0円のときは目立たせない）を出す。集中した時間には、糸が切れた回の切れるまでの時間も入る
  （なので ¥6,000 守って 9時間48分、のように、守ったお金とはそろわない。釣りあげた分だけにする案もあったが、
  2026-12-17 に本人が「このままでよい」と決めた）。今日・7日間・
  これまでで切り替えられ、この7日の棒グラフ、つづけた日数、次の目標（合計1・3・5・10…時間）、「たとえると 映画2本ぶん・
  ラーメン5杯ぶん」も出す。お金をかけた釣り1回ごとに localStorage の `tsuriLog` に残す（ためし釣りは残さない）。
  それより前の釣りは魚の名前しか残っていないので、記録は 1.2 から。サインイン中は、ほかの記録と一緒にサーバーへ送る
  （SYNC_KEYS。サーバーはデータをそのまま預かるので、サーバーは直していない）。
- ダークモード: iPhone がダークモードのときは、暗い色で表示する（index.html の `prefers-color-scheme: dark`。
  名前のついた色 `--kami` などを置きかえ、直接書いた色だけ上書きする）。明るいときの色は 1.2 のビルド 15 と1つも
  変わっていない（全部の部品の色を、変える前と後でくらべた）。起動画面にもダーク用の無地（appstore/splash-2732-dark.png）を
  足し、読み込み中の背景も BounceViewController で同じ暗い色（#17151F）にする。この3つの色はそろえておくこと。
  カード番号の欄（Stripe の枠の中）には、ダークのときだけ明るい文字の色を渡す。
- 画面に新しい文字を足したら、`python tools/make_fonts.py` でフォントを作り直す（入っていない字は、太字などで別の
  フォントになってしまう）。

## 1.3 で足したこと

- 起動のロゴ: SNS のアプリのように、開いた瞬間はまん中にロゴ（アイコンの時計の輪と針）を出し、準備ができたら
  ロゴが大きくなりながら消えて、中身が少しだけ寄ってくるように出る。読み込みの途中のガタつきは見えない。
  - 起動画面の絵（appstore/splash-2732.png と -dark.png）は `python tools/make_splash.py` で作る（ロゴの形は
    アイコンを測った値で描き直し、色だけアイコンから取る。暗い背景でふちが白く光らないように）。
  - iPhone の側（build_ios.sh が SceneDelegate.swift に足す BounceViewController）が、起動画面と同じ絵を
    ページの上にかぶせておき、ページ（index.html の reveal）から `appReady` の知らせが来たら消す。
    知らせが来なくても4秒で消す。「視差効果を減らす」の設定なら、大きくせずに消すだけ。
  - ブラウザで開いたときは、知らせる先がないので今までどおり（ロゴは出ない）。
  - しばらくバックグラウンドにいたあとに開くと、一瞬白く固まって見えた（iPhone がページの中身を片づけ、Capacitor が
    読み込み直していた）。読み込み直すときも同じロゴを出して同じ動きで消すようにし（WKWebView の loading を見張る
    `LoadWatcher`）、読み込み中の背景も白ではなくアプリの色にした（`isOpaque = false`）。
- タブの「つり」を「集中釣り」にした（英語は Focus Fishing）。
- 月表示: 「やること」に「月表示」を足した。壁かけのカレンダーのような1か月の表（日曜・祝日は赤、土曜は青、
  前後の月の日は薄く、古い月の名前（師走など）も出す）。日を押すと、その日のやることが下に出て、そこから足せる。
  左右にすべらせると前後の月へ。祝日は index.html の `holidaysOf` が法律の決まりから計算する（振替休日・国民の休日も。
  2026・2027年の35日で合っているのを確かめた）。
  今までの「カレンダー」（予定のある日を月ごとに並べる一覧）は、本人が便利と言うのでそのまま残す（2026-12-17）。
  本人の希望で、月表示は「カレンダー」の中の切り替え（一覧｜月表示）にした。えらんだほうを `calMode` に覚える。
- メモ: 「やること」に3つ目の切り替え「メモ」を足した（iPhone のメモのように、一覧・検索・タイトルと本文・2回押して削除）。
  localStorage の `memo`。サインイン中は SYNC_KEYS で引き継ぐ（同じメモは、あとで書き直したほうを残す）。
- 目覚ましと通知: 「とけい・よてい」に「目覚まし」と「通知」を足した。iPhone 側の部品（build_ios.sh が SceneDelegate.swift に
  足す `NoticePlugin`。ページからは `Capacitor.Plugins.Notice`）が受け持つ。
  - 目覚ましは iOS 26 からの AlarmKit を使う（マナーモードでも鳴り、時計アプリのアラームと同じ画面で止める）。
    許可を聞く文は Info.plist の `NSAlarmKitUsageDescription`。iOS 26 より前の iPhone では、通知の音で代わりに知らせる。
  - 通知は「よていが始まるとき」（毎日）と「やることがある日」（決めた時刻に、その日のやることを並べる）。どちらも最初はオフ。
    「やることがある日」の設定は、本人の希望で「やること」の画面の下に置いた（2026-12-18。メモの画面では隠す）。
    iPhone は通知の予約を64件までしか持てないので、ページが60件までにして渡す。
  - 目覚ましと通知の設定は、その iPhone だけのもの（`mezamashi` と `tsuuchi`。サインインしても引き継がない）。
  - ブラウザで開いたときは部品がないので、「iPhone のアプリで使えます」と出す。
  - スヌーズ: 目覚ましごとに「なし・5・9・10・15分」から選ぶ（はじめは9分。前からある目覚ましも9分）。
    AlarmKit の「待ってからもう一度鳴る」ボタン（secondaryButtonBehavior の countdown と postAlert）を使う。
    待っているあいだはロック画面とダイナミックアイランドに残り時間が出る。これを出す部品（WakeWidget。
    app extension、ID は com.yoshihama.todofishclock.WakeWidget）が無いと、目覚ましが途中で消えることがあると
    Apple の説明にあるので、build_ios.sh が Ruby の xcodeproj でプロジェクトに足す。
    鳴っている最中やスヌーズ中にアプリを開いても止めないよう、iPhone 側は鳴っている目覚ましを入れ直さず、
    終わったばかりの「1回だけ」の目覚まし（2時間以内）も `soft` として残す。iOS 26 より前（通知で代わりに知らせる）はスヌーズなし。
- 動き: ボタンは押すと少し縮み、離すとばねのように戻る（iPhone は touchstart を聞いていないと :active を付けないので、
  何もしない受け手を置いた）。スイッチは丸が伸びてすべる。メモは右からすべって開き、右へ戻る（左の端から引いても戻る）。
  切り替えた画面は下からふわっと出て、足した目覚ましは出てきて、消した目覚ましはたたまれる。
  iPhone では、スイッチや円をつかんだときに小さな手ごたえ（`Notice.tap`）を返す。「視差効果を減らす」なら動かさない。
- 円の時計: 指では、少し長押し（0.28秒）してから回すようにした（スクロールしようとして、まちがえて回していたため）。
  長押しの前に指が動いたら、ふつうのスクロールにする。マウスは今までどおり、押したらすぐ回せる。
  ビルド 24 では、長押しのあとに回すとページが指といっしょに動き、円がカクカクしか回らなかった（iPhone では、指を置いて
  少したつと、ページの側の preventDefault ではスクロールを止められない）。つかんでいるあいだは iPhone の側で
  スクロールを止める（`Notice.lockScroll`。WKWebView の scrollView.isScrollEnabled）ようにし、描き直しも1コマに1回にまとめた。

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
python tools/asc.py --testflight     # TestFlight の内部テスト「自分のテスト」を作って本人を入れる（一度だけ）
```

GitHub の Mac（Apple のチップ）が混んでいて始まらないときは `--run upload --intel`（Intel の Mac。Xcode は同じ）。
**2つを同時に動かさない。** 両方が上がると、ビルドが2つできる（2026-12-16 に 13 と 14 ができ、14 は期限切れにした）。

## 今の状況（2026-12-17）

**1.2（ビルド 18）を 2026-12-17 11:04 に審査に出した**（本人の了承ずみ。WAITING_FOR_REVIEW）。
ビルド 18 には、カクカクの直し・弾むスクロール・集中の記録（失ったお金つき）・ダークモードが入っている
（13・15 は途中のビルド、17 は途中で取り消して Apple には届いていない）。「この版の新機能」は ja.json の whatsNew の6行。

**1.3（ビルド 19。起動のロゴ）を TestFlight に上げた**（2026-12-17 15:10）。1.2 が審査中なので、版を 1.3 にした。
本人が iPhone で試して、起動のロゴは「いいね」で決まった（2026-12-17）。
**1.3（ビルド 21）を TestFlight に上げた**（2026-12-17 21:07）。月表示・メモ・目覚ましと通知・「集中釣り」への名前の変更が入った。
ビルド 20 は、今までのカレンダーを消してしまっていた途中のもの（iPhone 側の目覚ましと通知の部品が組み立てられるかの確かめに使った）。
審査に出すのは 21 以降。目覚まし（AlarmKit）は iPhone で本当に鳴るかを、本人に試してもらってから。
**1.3（ビルド 24）を TestFlight に上げた**（2026-12-18 1:16 ごろ）。目覚ましのスヌーズ（残り時間を出す WakeWidget 入り）、
ボタン・スイッチ・メモの動き、円の時計は長押しで回す、月表示はカレンダーの中、しばらくぶりに開いたときの白い画面をロゴで隠す、が入った。
22 と 23 は、GitHub の Apple のチップの Mac が混んでいて始まらなかった実行の番号（ビルドはない）。24 は Intel の Mac（`--intel`）で作った。
スヌーズが本当に動くか（もう一度鳴るか、ロック画面に残り時間が出るか）は、まだ iPhone で確かめていない。
1.2 が公開されたあとで 1.3 の版を App Store Connect に作り（asc.py にはまだ
版を作る機能がない）、ja.json の whatsNew を1.3 用（「・アプリを開いたとき、ロゴが出てから、なめらかに立ち上がるように
しました」など）にして `--apply`、`--build 19`、`--check`、本人の了承を得てから `--submit`。
TestFlight 版も本番のサーバーと Stripe につながっている（お金をかけて失敗すると、本当に請求される）。

Apple の API キーは、アルゴリズムチェッカーと同じもの（~/.asc）。最初に `python tools/ios.py --secrets` で
GitHub の Secrets に入れる。**Claude は ~/.asc の中を読まない。**
