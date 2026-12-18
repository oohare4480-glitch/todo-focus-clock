#!/bin/bash
# To Do集中時計の iPhone アプリを、GitHub が貸してくれる Mac（GitHub Actions）の上で作り、
# 必要なら App Store Connect（TestFlight）に上げる。Windows では動かない。
#
# アプリの中身は www/index.html（画面も動きもこの1つのファイル）。それを Capacitor で iPhone アプリに包む。
# 8月に Mac で作ったときの Xcode のプロジェクトは残っていないので、毎回ここで作り直す（2026-12-16）。
# 作り直しても、予定や釣った魚などの保存データは消えない。保存データの置き場所は、アプリの ID と
# ページの住所（Capacitor の既定の capacitor://localhost）で決まり、どちらも前と同じにしているため。
#
# 使い方:
#   bash tools/build_ios.sh convert … 署名なしでビルドできるかだけ試す（Apple の鍵は要らない）
#   bash tools/build_ios.sh upload  … 上に加えて、署名して中身を確かめ、App Store Connect に上げる
#
# upload のときに要る環境変数（App Store Connect の API キー。GitHub の Secrets から渡す）:
#   ASC_KEY_ID / ASC_ISSUER_ID / ASC_KEY_PATH（.p8 ファイルの場所）
set -euo pipefail

MODE="${1:-convert}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/build"       # 作業場所（毎回作り直す）
LOGS="$WORK/logs"        # あとで GitHub からダウンロードできるように、記録はここにまとめる
BUNDLE_ID="com.yoshihama.todofishclock"
DISPLAY_NAME="To Do集中時計"
# 英語（日本語以外）の iPhone で、ホーム画面に出る名前（アイコンの下に収まる長さ）
DISPLAY_NAME_EN="Focus Clock"
ALARM_WHY_JA="設定した時刻に目覚ましを鳴らすために使います"
ALARM_WHY_EN="Used to ring your alarms at the times you set."
TEAM_ID="42U2S5J3MT"
VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
# ビルド番号は GitHub の実行番号＋10（8月に使った 1〜4 とぶつからないように）
BUILD_NUMBER=$(( ${GITHUB_RUN_NUMBER:-0} + 10 ))
ICON="$ROOT/appstore/app-icon-1024.png"      # App Store 用のアイコン（1024px・透明な部分なし。公開中のものと同じ絵）
SPLASH="$ROOT/appstore/splash-2732.png"      # 起動した瞬間に出る画面。アプリの背景と同じ色の無地にする
SPLASH_DARK="$ROOT/appstore/splash-2732-dark.png"   # ダークモードのときの起動画面（ページの暗い背景 #17151F の無地）

case "$MODE" in convert|upload) ;; *) echo "使い方: build_ios.sh convert|upload"; exit 2;; esac
rm -rf "$WORK" "$ROOT/ios"; mkdir -p "$LOGS"
cd "$ROOT"

[ -s www/index.html ] || { echo "www/index.html がありません"; exit 1; }
[ -s "$ICON" ] || { echo "アイコンがありません: $ICON"; exit 1; }
sips -g pixelWidth -g pixelHeight -g hasAlpha "$ICON" | tee "$LOGS/icon.txt"
grep -q "hasAlpha: no" "$LOGS/icon.txt" || { echo "アイコンに透明な部分（アルファ）があります"; exit 1; }
echo "版: ${VERSION}（ビルド番号 ${BUILD_NUMBER}）"

echo "== 1. 使う道具"
xcodebuild -version | tee "$LOGS/xcode-version.txt"
node --version | tee "$LOGS/node-version.txt"

echo "== 2. Capacitor を入れて、iPhone のプロジェクトを作る"
export CAPACITOR_TELEMETRY=false   # Capacitor に使用状況を送らない
# 「Appleでサインイン」の部品は Capacitor 7 向けと書いてあるが、8 でも動く（Capacitor が自動で書きかえる）ので、
# 版の食い違いで止めない（--legacy-peer-deps）
npm install --no-audit --no-fund --legacy-peer-deps > "$LOGS/npm.log" 2>&1 || { tail -40 "$LOGS/npm.log"; exit 1; }
npx cap telemetry off > /dev/null 2>&1 || true
npx cap add ios > "$LOGS/cap-add.log" 2>&1 || { tail -60 "$LOGS/cap-add.log"; echo "iPhone のプロジェクトを作れませんでした"; exit 1; }
npx cap sync ios > "$LOGS/cap-sync.log" 2>&1 || { tail -60 "$LOGS/cap-sync.log"; echo "画面のファイルを入れられませんでした"; exit 1; }
APPDIR="$ROOT/ios/App/App"
PROJ="$ROOT/ios/App/App.xcodeproj"
[ -d "$PROJ" ] || { echo "プロジェクトができていません（logs/cap-add.log を見てください）"; exit 1; }
cmp -s www/index.html "$APPDIR/public/index.html" || { echo "index.html がアプリの中に入っていません"; exit 1; }
# 入った部品（プラグイン）の一覧。「Appleでサインイン」が入っているか
# （支払いは画面の中の Stripe（ウェブ版）で行うので、iPhone 用の Stripe の部品は入れない。
#  1.1 のアプリも 3.5MB ほどで、入っていなかった）
grep -E "Found [0-9]+ Capacitor plugin|@capacitor" "$LOGS/cap-sync.log" | head -20 || true
for P in CapacitorCommunityAppleSignIn; do
  grep -q "$P" "$ROOT/ios/App/CapApp-SPM/Package.swift" || { cat "$ROOT/ios/App/CapApp-SPM/Package.swift"; echo "部品 $P が入っていません"; exit 1; }
done

echo "== 3. アイコン・起動画面・名前などをそろえる"
SET="$APPDIR/Assets.xcassets/AppIcon.appiconset"
rm -f "$SET"/*
cp "$ICON" "$SET/app-icon-1024.png"
cat > "$SET/Contents.json" <<'JSON'
{
  "images" : [
    { "filename" : "app-icon-1024.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
JSON
# 起動画面は Capacitor の見本の絵が入っているので、アプリの背景色の無地に差し替える
for F in "$APPDIR"/Assets.xcassets/Splash.imageset/*.png; do cp "$SPLASH" "$F"; done
# ダークモードのときの起動画面も足す（明るい白っぽい画面が一瞬出ないように）。
# 一覧（Contents.json）の画像それぞれに「ダークのとき用」の対を作る
python3 - "$APPDIR/Assets.xcassets/Splash.imageset" "$SPLASH_DARK" <<'DARKSPLASH'
import json, pathlib, shutil, sys
box, dark = pathlib.Path(sys.argv[1]), sys.argv[2]
c = json.loads((box / "Contents.json").read_text(encoding="utf-8"))
imgs = c.get("images", [])
if not imgs or any("filename" not in i or "appearances" in i for i in imgs):
    sys.exit("起動画面の画像の作りが変わっていて、ダークモード用を足せません:\n" + json.dumps(c, ensure_ascii=False, indent=1))
out = []
for i in imgs:
    name = pathlib.Path(i["filename"]).stem + "-dark.png"
    shutil.copy(dark, box / name)
    out += [i, dict(i, filename=name, appearances=[{"appearance": "luminosity", "value": "dark"}])]
c["images"] = out
(box / "Contents.json").write_text(json.dumps(c, indent=2), encoding="utf-8")
print("ダークモードの起動画面を足しました:", ", ".join(x["filename"] for x in out))
DARKSPLASH
cp "$APPDIR/Assets.xcassets/Splash.imageset/Contents.json" "$LOGS/Splash-Contents.json"
PL="$APPDIR/Info.plist"
# ホーム画面の名前（名前に空白があるので、plutil で入れる）
plutil -replace CFBundleDisplayName -string "$DISPLAY_NAME" "$PL"
# 輸出の決まりの質問（「暗号化を使っているか」）に「使っていない（HTTPS だけ）」と答えておく
plutil -replace ITSAppUsesNonExemptEncryption -bool NO "$PL"
# 目覚まし（iOS 26 からの AlarmKit）を使うときに、iPhone が許可を聞く文（無いと目覚ましを入れられない）
plutil -replace NSAlarmKitUsageDescription -string "$ALARM_WHY_JA" "$PL"
# 日本語と英語に対応していると書いておく（ほかの言語の iPhone では英語になる。ページの中と同じ）
plutil -replace CFBundleLocalizations -json '["ja","en"]' "$PL"
# 窓を複数持てる作りにする（iPad で釣りのあいだ「この窓を前に出して」と頼むため。1つの窓のままだと
# 「複数のシーンに対応していません」と断られた）。2つ目の窓は、開いたらすぐ閉じる（SceneDelegate の isExtra）
plutil -replace UIApplicationSceneManifest.UIApplicationSupportsMultipleScenes -bool YES "$PL"
# 「Appleでサインイン」の権限（App Store Connect のアプリ ID でも有効になっている）。
# Xcode が署名するときに使うよう、プロジェクトにも書いておく
ENT="$ROOT/appstore/App.entitlements"
cp "$ENT" "$APPDIR/App.entitlements"
python3 - "$PROJ/project.pbxproj" <<'PY'
import re, sys
path = sys.argv[1]
s = open(path, encoding="utf-8").read()
n = 0
def add(m):
    global n
    block = m.group(0)
    if "PRODUCT_BUNDLE_IDENTIFIER = com.yoshihama.todofishclock;" in block and "CODE_SIGN_ENTITLEMENTS" not in block:
        n += 1
        return block.replace("buildSettings = {", "buildSettings = {\n\t\t\t\tCODE_SIGN_ENTITLEMENTS = App/App.entitlements;", 1)
    return block
s = re.sub(r"buildSettings = \{.*?\n\t\t\t\};", add, s, flags=re.S)
open(path, "w", encoding="utf-8").write(s)
print(f"権限のファイルを {n} か所の設定に書きました")
if n == 0:
    sys.exit("アプリの設定（PRODUCT_BUNDLE_IDENTIFIER）が見つかりません")
PY
# 画面の端までスクロールしたとき、止まらずに弾むようにする（SNS のアプリのような、ばねの手ごたえ）。
# Capacitor は画面（webView）を作るときに弾まないようにしている（CAPBridgeViewController の
# scrollView.bounces = false）ので、作り終わったところ（capacitorDidLoad）で元に戻す小さな部品を足し、
# アプリの画面にそれを使う。Capacitor 8 の見本では、画面は SceneDelegate.swift の中で作っている。
# 部品の名前をまちがえると Xcode が止まるので、動かしてから気づくことはない
python3 - "$APPDIR/SceneDelegate.swift" <<'SWIFTPATCH'
import sys
path = sys.argv[1]
s = open(path, encoding="utf-8").read()
old = "window?.rootViewController = CAPBridgeViewController()"
if s.count(old) != 1 or s.count("import Capacitor\n") != 1:
    sys.exit("SceneDelegate.swift の作りが変わっていて、弾むスクロールを入れられません:\n" + s)
s = s.replace("import Capacitor\n", "import Capacitor\nimport WebKit\nimport SwiftUI\nimport UserNotifications\nimport AVFoundation\n"
              "#if canImport(AlarmKit)\nimport AlarmKit\nimport AppIntents\n#endif\n")
s = s.replace(old, "if let ws = window?.windowScene, BounceViewController.isExtra(ws) { return }   // 窓は1つだけ（2つ目はすぐ閉じる）\n"
                  "        window?.rootViewController = BounceViewController()")
s += """
// 画面の端までスクロールしたとき、止まらずに弾むようにする（build_ios.sh が足したもの）。
// alwaysBounceVertical … 中身が短くて動かない画面でも、引っぱると弾むようにする
// 読み込み中の背景の色は、iPhone がダークモードかどうかで変える（ページの --kami と同じ色）。
// capacitor.config.json の backgroundColor には明るい色1つしか書けないので、ここで上書きする。
// （読み込んだあと、引っぱったときに見える所の色は、WebKit がページの背景から決めてくれる）
//
// 起動のロゴ: 起動画面と同じ絵（まん中にロゴ。appstore/splash-2732*.png）を、ページの準備ができるまで
// 上にかぶせておく。ページ（index.html の reveal）から「準備できた」（appReady）と知らせが来たら、
// ロゴを少し大きくしながら消す。読み込みの途中のガタつきを見せず、なめらかに立ち上がるようにするため。
// 知らせが来なくても、4秒たったら消す
class BounceViewController: CAPBridgeViewController {
    private var cover: UIImageView?

    // もうアプリの窓があるのに、iPad で2つ目の窓が開かれたら、その窓はすぐ閉じる（ページが2つ動かないように）
    static func isExtra(_ ws: UIWindowScene) -> Bool {
        let other = UIApplication.shared.connectedScenes.contains { sc in
            sc !== ws && ((sc as? UIWindowScene)?.windows.contains { $0.rootViewController is BounceViewController } ?? false)
        }
        if other { UIApplication.shared.requestSceneSessionDestruction(ws.session, options: nil, errorHandler: nil) }
        return other
    }

    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        bridge?.registerPluginInstance(NoticePlugin())   // 通知と目覚まし（下の NoticePlugin）
        webView?.scrollView.bounces = true
        webView?.scrollView.alwaysBounceVertical = true
        let paper = UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0x17 / 255.0, green: 0x15 / 255.0, blue: 0x1F / 255.0, alpha: 1)
                : UIColor(red: 0xF1 / 255.0, green: 0xEF / 255.0, blue: 0xF7 / 255.0, alpha: 1)
        }
        webView?.backgroundColor = paper
        webView?.scrollView.backgroundColor = paper
        // 読み込みの途中で、白い紙（WebKit のいつもの背景）を出さず、上の色を見せる
        webView?.isOpaque = false
        view.backgroundColor = paper

        showCover()
        webView?.configuration.userContentController.add(ReadyHandler { [weak self] in self?.hideCover() }, name: "appReady")
        // ページが読み込み直されたときも、ロゴを出す。長くバックグラウンドにいると、iPhone がページの中身を
        // 片づけることがあり、戻ったときに Capacitor が読み込み直す。そのあいだ白く固まって見えていたので、
        // 起動のときと同じロゴを出し、準備ができたら同じ動きで消す（サインインのあとの読み込み直しも同じ）
        if let wv = webView {
            let w = LoadWatcher { [weak self] in self?.reloading() }
            wv.addObserver(w, forKeyPath: "loading", options: [.new], context: nil)
            watcher = w
        }
    }

    private var watcher: LoadWatcher?

    deinit {
        if let w = watcher { webView?.removeObserver(w, forKeyPath: "loading") }
    }

    // 起動画面と同じ絵を、ページの上にかぶせる（4秒たっても知らせが来なければ消す）
    private func showCover() {
        if cover != nil { return }
        let c = UIImageView(image: UIImage(named: "Splash"))
        c.contentMode = .scaleAspectFill      // 起動画面（LaunchScreen.storyboard）と同じ出し方
        c.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(c)
        NSLayoutConstraint.activate([
            c.topAnchor.constraint(equalTo: view.topAnchor),
            c.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            c.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            c.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        cover = c
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(hideCoverLate), object: nil)
        perform(#selector(hideCoverLate), with: nil, afterDelay: 4)
    }

    // アプリの中のページ（capacitor://localhost）を読み込み始めたとき
    private func reloading() {
        guard let wv = webView, wv.isLoading, wv.url?.host == "localhost" else { return }
        showCover()
    }

    @objc private func hideCoverLate() { hideCover() }

    private func hideCover() {
        guard let c = cover else { return }
        cover = nil
        // 「視差効果を減らす」の設定なら、大きくせずに消すだけ
        let calm = UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: calm ? 0.25 : 0.42, delay: 0, options: [.curveEaseInOut]) {
            c.alpha = 0
            if !calm { c.transform = CGAffineTransform(scaleX: 1.6, y: 1.6) }
        } completion: { _ in
            c.removeFromSuperview()
        }
    }
}

// ページからの知らせを受ける係（WKUserContentController は受け手をつかんだまま離さないので、画面とは別にする）
class ReadyHandler: NSObject, WKScriptMessageHandler {
    let onReady: () -> Void
    init(_ onReady: @escaping () -> Void) { self.onReady = onReady }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        onReady()
    }
}

// ページの読み込みが始まったかを見張る係（画面とは別にする。WKWebView の loading の変化を受ける）
class LoadWatcher: NSObject {
    let onChange: () -> Void
    init(_ onChange: @escaping () -> Void) { self.onChange = onChange }
    override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                               change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        let f = onChange
        DispatchQueue.main.async { f() }
    }
}

// ── 通知と目覚まし（build_ios.sh が足したもの）─────────────────
// ページ（index.html の「目覚まし」「通知」）から Capacitor.Plugins.Notice として呼ぶ。
//  status     … 通知と目覚ましが許可されているか、目覚まし（AlarmKit）が使える iPhone か
//  setNotices … 通知の予約を、渡された一覧と同じにする（前の予約はいったん全部消す。iPhone は64件まで）
//  setAlarms  … 目覚まし。iOS 26 からの「アラーム」の機能（AlarmKit）を使うので、マナーモードでも鳴り、
//               時計アプリのアラームと同じ画面で止める。それより前の iOS では、ページが通知で代わりに知らせる
// Swift の文字の中に値を入れる書き方（逆スラッシュ）は、このファイルを足す Python の中で別の意味になるので使わない
@objc(NoticePlugin)
public class NoticePlugin: CAPPlugin, CAPBridgedPlugin, NotificationHandlerProtocol {
    public let identifier = "NoticePlugin"
    public let jsName = "Notice"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "status", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "askNotify", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setNotices", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "askAlarm", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setAlarms", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "snoozes", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "dropSnoozes", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "wakeLog", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "wakeNow", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "screenInfo", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "bringFront", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "wakeAct", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "tap", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "lockScroll", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "hideKeyboard", returnType: CAPPluginReturnPromise),
    ]

    // 円の時計を指で回しているあいだだけ、ページのスクロールを止める。
    // iPhone では、指を置いてから少したつと、ページ（JavaScript）の側からはスクロールを止められない
    // （長押しのあとに回すと、ページが指といっしょに動いて、円がカクカクしか回らなかった）
    // キーボードを下げる。カードの欄（Stripe の枠。別のサイトの部品）は、ページの側からは確実に離れられないので、
    // カードの画面を閉じるときに、iPhone の側で入力を終わらせる（入力が残ると、ほかのボタンが効かなくなることがあった）
    @objc func hideKeyboard(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            self.bridge?.webView?.endEditing(true)
            self.bridge?.webView?.scrollView.isScrollEnabled = true
            call.resolve()
        }
    }

    @objc func lockScroll(_ call: CAPPluginCall) {
        let lock = call.getBool("lock") ?? false
        DispatchQueue.main.async {
            self.bridge?.webView?.scrollView.isScrollEnabled = !lock
            call.resolve()
        }
    }

    // スイッチを切りかえたときなどに、指に小さな手ごたえ（ブルッ）を返す
    @objc func tap(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            let g = UIImpactFeedbackGenerator(style: call.getString("kind") == "grab" ? .medium : .light)
            g.impactOccurred()
            call.resolve()
        }
    }

    override public func load() {
        // アプリを開いているあいだに届いた通知も、画面の上に出す
        bridge?.notificationRouter.localNotificationHandler = self
        NoticePlugin.makeQuietSound()
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            Task { @MainActor in WakeWatch.start(self) }
        }
        #endif
    }

    public func willPresent(notification: UNNotification) -> UNNotificationPresentationOptions {
        return [.banner, .list, .sound]
    }

    public func didReceive(response: UNNotificationResponse) {}

    // 無音の目覚まし用の「音の無い音」を、Library/Sounds に作っておく（1秒の無音。通知の音は、ここに置いたものも使える）
    static let quietName = "shizuka.wav"
    static func makeQuietSound() {
        let fm = FileManager.default
        guard let lib = fm.urls(for: .libraryDirectory, in: .userDomainMask).first else { return }
        let dir = lib.appendingPathComponent("Sounds", isDirectory: true)
        let url = dir.appendingPathComponent(quietName)
        if fm.fileExists(atPath: url.path) { return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let rate: UInt32 = 8000
        let size: UInt32 = rate * 2          // 1秒（16ビット・1チャンネル）
        var b = [UInt8]()
        func put32(_ v: UInt32) { for i in 0..<4 { b.append(UInt8((v >> UInt32(8 * i)) & 0xff)) } }
        func put16(_ v: UInt16) { b.append(UInt8(v & 0xff)); b.append(UInt8(v >> 8)) }
        b += Array("RIFF".utf8); put32(36 + size); b += Array("WAVE".utf8)
        b += Array("fmt ".utf8); put32(16); put16(1); put16(1); put32(rate); put32(rate * 2); put16(2); put16(16)
        b += Array("data".utf8); put32(size)
        b += [UInt8](repeating: 0, count: Int(size))
        try? Data(b).write(to: url)
    }

    static func num(_ v: JSValue?) -> Int? {
        return (v as? NSNumber)?.intValue
    }

    static func word(_ s: UNAuthorizationStatus) -> String {
        switch s {
        case .authorized, .provisional, .ephemeral: return "granted"
        case .denied: return "denied"
        default: return "prompt"
        }
    }

    @objc func status(_ call: CAPPluginCall) {
        Task { @MainActor in
            let s = await UNUserNotificationCenter.current().notificationSettings()
            var r: [String: Any] = ["notify": NoticePlugin.word(s.authorizationStatus), "alarmKit": false, "alarm": "none"]
            #if canImport(AlarmKit)
            if #available(iOS 26.0, *) {
                r["alarmKit"] = true
                r["alarm"] = WakeAlarms.state()
            }
            #endif
            call.resolve(r)
        }
    }

    @objc func askNotify(_ call: CAPPluginCall) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            call.resolve(["granted": ok])
        }
    }

    @objc func setNotices(_ call: CAPPluginCall) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        var n = 0
        for v in (call.getArray("items") ?? []).prefix(60) {
            guard let o = v as? JSObject, let id = o["id"] as? String else { continue }
            let c = UNMutableNotificationContent()
            c.title = (o["title"] as? String) ?? ""
            c.body = (o["body"] as? String) ?? ""
            // 無音の目覚ましは、音の無い音（shizuka.wav）を鳴らす。音は出ないが、iPhone の「触覚」の設定どおりに震える
            c.sound = (o["quiet"] as? Bool) == true
                ? UNNotificationSound(named: UNNotificationSoundName(NoticePlugin.quietName)) : .default
            if let th = o["thread"] as? String { c.threadIdentifier = th }   // 同じ目覚ましの通知はまとめる
            var when = DateComponents()
            when.hour = NoticePlugin.num(o["h"])
            when.minute = NoticePlugin.num(o["mi"])
            when.second = NoticePlugin.num(o["s"]) ?? 0   // 無音の目覚ましは、20秒おきに3回震わせる
            var repeats = true
            if let y = NoticePlugin.num(o["y"]), let mo = NoticePlugin.num(o["mo"]), let d = NoticePlugin.num(o["d"]) {
                when.year = y
                when.month = mo
                when.day = d
                repeats = false          // その日だけ
            } else if let wd = NoticePlugin.num(o["wd"]) {
                when.weekday = wd        // 毎週（1 が日曜）
            }                            // どちらもなければ毎日
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: repeats)
            center.add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
            n += 1
        }
        call.resolve(["count": n])
    }

    @objc func askAlarm(_ call: CAPPluginCall) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            Task { @MainActor in
                let ok = await WakeAlarms.ask()
                call.resolve(["granted": ok])
            }
            return
        }
        #endif
        call.resolve(["granted": false])
    }

    @objc func setAlarms(_ call: CAPPluginCall) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let items = (call.getArray("items") ?? []).compactMap { $0 as? JSObject }
            let soft = Set((call.getArray("soft") ?? []).compactMap { ($0 as? String).flatMap { UUID(uuidString: $0) } })
            let words = WakeWords(stop: call.getString("stop") ?? "Stop",
                                  snooze: call.getString("snooze") ?? "Snooze",
                                  snoozing: call.getString("snoozing") ?? "Snoozing")
            Task { @MainActor in
                let n = await WakeAlarms.replace(items, soft: soft, words: words)
                call.resolve(["count": n])
            }
            return
        }
        #endif
        call.resolve(["count": 0])
    }

    // 目覚ましの記録（不具合を調べるため。ページの「目覚まし」の見出しを5回続けて押すと出る）。ビルド番号もつける
    @objc func wakeLog(_ call: CAPPluginCall) {
        let lines = (UserDefaults.standard.array(forKey: "wakeLog") as? [String]) ?? []
        let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "?"
        let ver = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?"
        var arr = JSArray()
        for l in lines { arr.append(l) }
        call.resolve(["build": ver + " (" + build + ")", "lines": arr])
    }

    // アプリが画面いっぱいに出ているか（iPad で、ほかのアプリと並べたり、小さい窓にしたりしていないか）。
    // 集中釣りは、iPad では画面いっぱいのときだけにする（並べていると、釣りの途中でもほかのアプリを使えてしまうため）
    @objc func screenInfo(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            let pad = UIDevice.current.userInterfaceIdiom == .pad
            guard let win = self.bridge?.viewController?.view.window, let scene = win.windowScene else {
                call.resolve(["full": true, "pad": pad])
                return
            }
            let w = win.bounds.size
            let sc = scene.screen.bounds.size
            let full = abs(w.width - sc.width) < 2 && abs(w.height - sc.height) < 30
            call.resolve(["full": full, "pad": pad, "w": Double(w.width), "h": Double(w.height),
                          "sw": Double(sc.width), "sh": Double(sc.height)])
        }
    }

    // このアプリの窓を、いちばん前に出してもらう（iPad で、釣りの途中にスライドオーバーで重ねたほかのアプリを、
    // 下のアプリを指で押したときと同じように引っこめられないか、ためすため。効くかどうかは iPad で確かめる）。
    // 断られたときの理由は、次に呼ばれたときに返す
    static var frontErr = ""
    static var frontCount = 0
    @objc func bringFront(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard let scene = self.bridge?.viewController?.view.window?.windowScene else {
                call.resolve(["ok": false, "err": "窓が見つからない"])
                return
            }
            NoticePlugin.frontCount += 1
            // 新しい呼び方（activateSceneSession）もあるが、どちらも同じ「いまある窓を前に出す」。確かめずに使える古いほうにする
            UIApplication.shared.requestSceneSessionActivation(scene.session, userActivity: nil, options: nil) { err in
                NoticePlugin.frontErr = err.localizedDescription
            }
            call.resolve(["ok": true, "err": NoticePlugin.frontErr, "count": NoticePlugin.frontCount])
        }
    }

    // いま鳴っている目覚まし（アプリを開いているあいだに鳴ったら、ページが「鳴っています」の画面を出す）
    @objc func wakeNow(_ call: CAPPluginCall) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            Task { @MainActor in
                WakeWatch.update((try? AlarmManager.shared.alarms) ?? [])
                call.resolve(["alarms": WakeWatch.list()])
            }
            return
        }
        #endif
        call.resolve(["alarms": JSArray()])
    }

    // 「鳴っています」の画面のボタン。act が "snooze" ならスヌーズ、ほかは止める
    @objc func wakeAct(_ call: CAPPluginCall) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let ids = (call.getArray("ids") ?? []).compactMap { $0 as? String }
            let snooze = call.getString("act") == "snooze"
            Task { @MainActor in
                WakeLog.add("アプリの画面で" + (snooze ? "スヌーズ " : "止める ") + String(ids.count) + "件")
                for id in ids { await WakeWatch.act(id, snooze: snooze) }
                call.resolve()
            }
            return
        }
        #endif
        call.resolve()
    }

    // 待っているスヌーズの一覧（アプリの目覚ましの欄に「スヌーズ中」と出して、そこから止められるようにする）
    @objc func snoozes(_ call: CAPPluginCall) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            Task { @MainActor in
                call.resolve(["items": WakeAlarms.waiting()])
            }
            return
        }
        #endif
        call.resolve(["items": JSArray()])
    }

    // アプリの「スヌーズ中」の「止める」。ids のスヌーズを消す（ids が無ければ全部）。鳴っている最中のものは、目覚ましのボタンで止める
    @objc func dropSnoozes(_ call: CAPPluginCall) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let ids = call.getArray("ids").map { Set($0.compactMap { $0 as? String }) }
            Task { @MainActor in
                call.resolve(["count": WakeAlarms.dropSnoozes(ids)])
            }
            return
        }
        #endif
        call.resolve(["count": 0])
    }
}

#if canImport(AlarmKit)
// 目覚ましの付け足しの情報（中身はない）。ロック画面に出す部品（WakeWidget）にも、同じ名前で同じものがある
@available(iOS 26.0, *)
struct WakeMeta: AlarmMetadata {}

// 目覚ましのボタンなどの文字（ページが日本語か英語かで渡してくる）
struct WakeWords {
    let stop: String
    let snooze: String
    let snoozing: String
}

// 本体のボタン（音量・電源）で止められたときや、画面の「スヌーズ」を押したとき（AlarmKit の stopIntent）。
// AlarmKit では、本体のボタンは目覚ましを「止める」と決まっていて変えられない（Apple の AlarmKit FAQ の Q7）。
// 止められたら、この知らせが来る（同じ FAQ の Q4）ので、それを合図に、決めた分だけあとにもう一度鳴らす
@available(iOS 26.0, *)
struct WakeSnoozeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Snooze"
    static let isDiscoverable = false
    @Parameter(title: "Alarm") var me: String
    @Parameter(title: "Parent") var parent: String
    @Parameter(title: "Label") var label: String
    @Parameter(title: "Minutes") var minutes: Int
    @Parameter(title: "Stop") var stopText: String
    @Parameter(title: "Snooze") var snoozeText: String
    @Parameter(title: "Snoozing") var snoozingText: String
    init() {
        self.me = ""
        self.parent = ""
        self.label = ""
        self.minutes = 9
        self.stopText = "Stop"
        self.snoozeText = "Snooze"
        self.snoozingText = "Snoozing"
    }
    init(me: String, parent: String, label: String, minutes: Int, stopText: String, snoozeText: String, snoozingText: String) {
        self.me = me
        self.parent = parent
        self.label = label
        self.minutes = minutes
        self.stopText = stopText
        self.snoozeText = snoozeText
        self.snoozingText = snoozingText
    }
    func perform() async throws -> some IntentResult {
        await WakeAlarms.snoozeLater(me: me, parent: parent, title: label, minutes: minutes,
                                     words: WakeWords(stop: stopText, snooze: snoozeText, snoozing: snoozingText))
        return .result()
    }
}

// 画面の「止める」（本当に止める）。鳴っているその目覚ましだけを止める（ほかに待っているスヌーズは残す）
@available(iOS 26.0, *)
struct WakeEndIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop"
    static let isDiscoverable = false
    @Parameter(title: "Alarm") var alarm: String
    @Parameter(title: "Parent") var parent: String
    init() {
        self.alarm = ""
        self.parent = ""
    }
    init(alarm: String, parent: String) {
        self.alarm = alarm
        self.parent = parent
    }
    func perform() async throws -> some IntentResult {
        await WakeAlarms.end(alarm: alarm, parent: parent)
        return .result()
    }
}

// 目覚まし（AlarmKit）。入れた目覚ましの中身を覚えておき（wakeAlarmSigs）、変わったものだけ入れ直す
// （鳴っている目覚ましを、アプリを開いただけで止めてしまわないように）
// スヌーズありの目覚ましのボタン: 本体のボタンでも同じことになる「止める」の側を「スヌーズ」にし、
// 本当に止めるのは、もう1つのボタン（「止める」）にする。スヌーズは、決めた分だけあとに鳴る1回だけの目覚ましを
// 入れて行う（覚えておく場所は wakeSnoozes。もとの目覚ましを切ったり消したりしたら、待っているスヌーズも消す）
// 目覚ましの記録（新しいものから60行まで。時刻と、何が起きたか）
enum WakeLog {
    static func add(_ text: String) {
        var a = (UserDefaults.standard.array(forKey: "wakeLog") as? [String]) ?? []
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MM/dd HH:mm:ss"
        a.append(f.string(from: Date()) + " " + text)
        if a.count > 150 { a.removeFirst(a.count - 150) }
        UserDefaults.standard.set(a, forKey: "wakeLog")
    }
    static func short(_ s: String) -> String { return String(s.prefix(4)).uppercased() }
    @available(iOS 26.0, *)
    static func stateName(_ st: Alarm.State?) -> String {
        guard let st = st else { return "なし" }
        switch st {
        case .scheduled: return "待ち"
        case .countdown: return "スヌーズ待ち"
        case .paused: return "一時停止"
        case .alerting: return "鳴っている"
        @unknown default: return "?"
        }
    }
    @MainActor static func appState() -> String {
        switch UIApplication.shared.applicationState {
        case .active: return "前"
        case .inactive: return "切りかえ中"
        default: return "裏"
        }
    }
}

// スヌーズを入れるあいだ、アプリを動かしておくための札（終わったら返す）
final class WakeBg: @unchecked Sendable {
    var id = UIBackgroundTaskIdentifier.invalid
    @MainActor func end() {
        if id != .invalid { UIApplication.shared.endBackgroundTask(id); id = .invalid }
    }
}

@available(iOS 26.0, *)
@MainActor
enum WakeAlarms {
    static func state() -> String {
        switch AlarmManager.shared.authorizationState {
        case .authorized: return "granted"
        case .denied: return "denied"
        default: return "prompt"
        }
    }

    static func ask() async -> Bool {
        if AlarmManager.shared.authorizationState == .authorized { return true }
        let s = (try? await AlarmManager.shared.requestAuthorization()) ?? .denied
        return s == .authorized
    }

    static func text(_ s: String) -> LocalizedStringResource {
        return LocalizedStringResource(String.LocalizationValue(s))
    }

    // me … この目覚ましの id。parent … もとの目覚まし（ページで足したもの）の id。スヌーズで入れたものも、もとの id を持つ
    // wait … スヌーズで入れるとき、鳴るまでの秒（そのあいだ、ロック画面とダイナミックアイランドに残り時間が出る）
    static func config(title: String, snooze: Int, words: WakeWords, me: UUID, parent: String,
                       schedule: Alarm.Schedule?, wait: Int = 0) -> AlarmManager.AlarmConfiguration<WakeMeta> {
        saveInfo(me: me, parent: parent, title: title, snooze: snooze, words: words)
        let tint = Color(red: 0x7F / 255.0, green: 0x70 / 255.0, blue: 0xF2 / 255.0)
        if snooze > 0 {
            let snoozeButton = AlarmButton(text: text(words.snooze), textColor: .white, systemImageName: "zzz")
            let endButton = AlarmButton(text: text(words.stop), textColor: .white, systemImageName: "stop.circle")
            let alert = AlarmPresentation.Alert(title: text(title), stopButton: snoozeButton,
                                                secondaryButton: endButton, secondaryButtonBehavior: .custom)
            var presentation = AlarmPresentation(alert: alert)
            var countdown: Alarm.CountdownDuration? = nil
            if wait > 0 {
                presentation = AlarmPresentation(alert: alert,
                                                 countdown: AlarmPresentation.Countdown(title: text(words.snoozing), pauseButton: nil),
                                                 paused: nil)
                countdown = Alarm.CountdownDuration(preAlert: TimeInterval(wait), postAlert: nil)
            }
            let attrs = AlarmAttributes<WakeMeta>(presentation: presentation, tintColor: tint)
            return AlarmManager.AlarmConfiguration<WakeMeta>(
                countdownDuration: countdown, schedule: schedule, attributes: attrs,
                stopIntent: WakeSnoozeIntent(me: me.uuidString, parent: parent, label: title, minutes: snooze, stopText: words.stop,
                                             snoozeText: words.snooze, snoozingText: words.snoozing),
                secondaryIntent: WakeEndIntent(alarm: me.uuidString, parent: parent))
        }
        let stopButton = AlarmButton(text: text(words.stop), textColor: .white, systemImageName: "stop.circle")
        let attrs = AlarmAttributes<WakeMeta>(presentation: AlarmPresentation(alert: AlarmPresentation.Alert(title: text(title), stopButton: stopButton)),
                                              tintColor: tint)
        return AlarmManager.AlarmConfiguration<WakeMeta>(countdownDuration: nil, schedule: schedule, attributes: attrs)
    }

    // 目覚ましごとの中身 { id: もとの目覚まし・名前・スヌーズの分・ボタンの文字 }。
    // アプリを開いているあいだに鳴ったとき、アプリの側でスヌーズや止めるをするために使う
    static func saveInfo(me: UUID, parent: String, title: String, snooze: Int, words: WakeWords) {
        var d = (UserDefaults.standard.dictionary(forKey: "wakeInfo") as? [String: [String: Any]]) ?? [:]
        d[me.uuidString] = ["parent": parent, "title": title, "snooze": snooze,
                            "stop": words.stop, "snz": words.snooze, "snzing": words.snoozing]
        UserDefaults.standard.set(d, forKey: "wakeInfo")
    }
    static func info(_ id: String) -> [String: Any] {
        let d = (UserDefaults.standard.dictionary(forKey: "wakeInfo") as? [String: [String: Any]]) ?? [:]
        return d[id] ?? [:]
    }
    static func words(_ i: [String: Any]) -> WakeWords {
        return WakeWords(stop: (i["stop"] as? String) ?? "Stop", snooze: (i["snz"] as? String) ?? "Snooze",
                         snoozing: (i["snzing"] as? String) ?? "Snoozing")
    }
    // iPhone の中にもう無い目覚ましの中身は捨てる
    static func pruneInfo(_ keep: Set<String>) {
        let d = (UserDefaults.standard.dictionary(forKey: "wakeInfo") as? [String: [String: Any]]) ?? [:]
        UserDefaults.standard.set(d.filter { keep.contains($0.key) }, forKey: "wakeInfo")
    }

    // スヌーズで入れた目覚まし { その id: "もとの目覚ましの id|いつまで覚えておくか（1970年からの秒）" }
    static func snoozes() -> [String: String] {
        return (UserDefaults.standard.dictionary(forKey: "wakeSnoozes") as? [String: String]) ?? [:]
    }
    static func saveSnoozes(_ f: [String: String]) {
        UserDefaults.standard.set(f, forKey: "wakeSnoozes")
    }

    // 本体のボタンや「スヌーズ」で止められたあと。決めた分だけあとに、同じ目覚ましをもう一度鳴らす
    static func snoozeLater(me: String, parent: String, title: String, minutes: Int, words: WakeWords) async {
        let now = Date().timeIntervalSince1970
        // その目覚ましで「止める」を押した直後（止める側で印を付けている）なら、もう鳴らさない。
        // ビルド 34 までに入れた目覚ましは me を持たないので、もとの目覚ましの id で見る
        let key = "wakeEnded." + (me.isEmpty ? parent : me)
        WakeLog.add("スヌーズの合図 me=" + WakeLog.short(me) + " もと=" + WakeLog.short(parent) + " アプリ=" + WakeLog.appState())
        if now - UserDefaults.standard.double(forKey: key) < 30 { WakeLog.add("  止めた直後なので入れない"); return }
        let once = "wakeSnoozed." + (me.isEmpty ? parent : me)
        if now - UserDefaults.standard.double(forKey: once) < 60 { WakeLog.add("  もう入れたので入れない"); return }
        UserDefaults.standard.set(now, forKey: once)
        // アプリを開いたまま本体のボタンを押すと、画面が消えてアプリがすぐに止められ、スヌーズを入れ終わらないことがある。
        // 入れ終わるまで少しのあいだ動いていられるよう、iPhone に頼んでおく
        let bg = WakeBg()
        bg.id = UIApplication.shared.beginBackgroundTask(withName: "wakeSnooze") { MainActor.assumeIsolated { bg.end() } }
        defer { bg.end() }
        let mins = min(max(minutes, 1), 60)
        let at = Date().addingTimeInterval(TimeInterval(mins * 60))
        let id = UUID()
        let cfg = config(title: title, snooze: mins, words: words, me: id, parent: parent, schedule: nil, wait: mins * 60)
        let entry = parent + "|" + String(Int(at.timeIntervalSince1970) + 900)
        var f0 = snoozes()
        f0[id.uuidString] = entry
        saveSnoozes(f0)
        do {
            _ = try await AlarmManager.shared.schedule(id: id, configuration: cfg)
            // 入れているあいだに「止める」が押されていたら、入れたスヌーズを消す
            if Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: key) < 30 {
                try? AlarmManager.shared.cancel(id: id)
                var f = snoozes()
                f[id.uuidString] = nil
                saveSnoozes(f)
                WakeLog.add("  入れている間に止められたので消した")
                return
            }
            var f = snoozes()
            f[id.uuidString] = entry
            saveSnoozes(f)
            WakeLog.add("  スヌーズを入れた id=" + WakeLog.short(id.uuidString) + " " + String(mins) + "分後")
        } catch {
            var f = snoozes()
            f[id.uuidString] = nil
            saveSnoozes(f)
            WakeLog.add("  スヌーズを入れられない: " + String(describing: error))
        }
    }

    // 待っているスヌーズ（鳴っている最中のものはのぞく）。at は鳴る時刻（1970年からのミリ秒）
    static func waiting() -> JSArray {
        let all = (try? AlarmManager.shared.alarms) ?? []
        var out = JSArray()
        for (k, v) in snoozes() {
            guard let u = UUID(uuidString: k), let a = all.first(where: { $0.id == u }), a.state != .alerting else { continue }
            let parts = v.split(separator: "|").map { String($0) }
            let until = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
            var o = JSObject()
            o["id"] = k
            o["parent"] = parts.first ?? ""
            o["at"] = (until - 900) * 1000
            out.append(o)
        }
        return out
    }

    // 待っているスヌーズを消す（only が無ければ全部）。消した数を返す
    static func dropSnoozes(_ only: Set<String>?) -> Int {
        let m = AlarmManager.shared
        let all = (try? m.alarms) ?? []
        var f = snoozes()
        var n = 0
        for (k, _) in f {
            if let only = only, !only.contains(k) { continue }
            guard let u = UUID(uuidString: k), let a = all.first(where: { $0.id == u }) else {
                f[k] = nil
                continue
            }
            if a.state == .alerting { continue }
            try? m.cancel(id: u)
            f[k] = nil
            n += 1
        }
        saveSnoozes(f)
        if n > 0 { WakeLog.add("アプリの「止める」でスヌーズを消した " + String(n) + "件") }
        return n
    }

    // 「止める」。鳴っているその目覚ましだけを止める（ほかに待っているスヌーズは消さない。消すのはアプリの「スヌーズ中」から）
    static func end(alarm: String, parent: String) async {
        let now = Date().timeIntervalSince1970
        WakeLog.add("止めるの合図 id=" + WakeLog.short(alarm) + " アプリ=" + WakeLog.appState())
        UserDefaults.standard.set(now, forKey: "wakeEnded." + alarm)
        UserDefaults.standard.set(now, forKey: "wakeEnded." + parent)   // ビルド 34 までに入れた目覚まし用
        if let u = UUID(uuidString: alarm) { try? AlarmManager.shared.stop(id: u) }
        var f = snoozes()
        f[alarm] = nil
        saveSnoozes(f)
    }

    // soft … ページの上ではもう終わった「1回だけ」の目覚まし。鳴っている最中やスヌーズ中なら、止めずに残す
    static func replace(_ items: [JSObject], soft: Set<UUID>, words: WakeWords) async -> Int {
        let m = AlarmManager.shared
        let all = (try? m.alarms) ?? []
        let have = Set(all.map { $0.id })
        WakeLog.add("合わせ直し（目覚まし " + String(items.count) + "件・iPhone の中 " + String(all.count) + "件） アプリ=" + WakeLog.appState())
        // 鳴っている・スヌーズで待っている目覚まし
        let busy = Set(all.filter { $0.state == .alerting || $0.state == .countdown || $0.state == .paused }.map { $0.id })
        let sigs = (UserDefaults.standard.dictionary(forKey: "wakeAlarmSigs") as? [String: String]) ?? [:]
        var want: [UUID: JSObject] = [:]
        for o in items {
            if let s = o["id"] as? String, let id = UUID(uuidString: s) { want[id] = o }
        }
        // スヌーズで入れた目覚ましは、もとの目覚ましがまだあれば（終わったばかりの「1回だけ」も）残す
        var snz = snoozes()
        let known = Set(snz.keys)
        WakeLog.add("  ページ: オン=" + want.keys.map { WakeLog.short($0.uuidString) }.sorted().joined(separator: ",")
                    + " 終わったばかり=" + soft.map { WakeLog.short($0.uuidString) }.sorted().joined(separator: ","))
        WakeLog.add("  iPhone: " + all.map { a -> String in
            let par = snz[a.id.uuidString].flatMap { $0.split(separator: "|").first.map { String($0) } }
            return WakeLog.short(a.id.uuidString) + "=" + WakeLog.stateName(a.state) + (par.map { "(もと" + WakeLog.short($0) + ")" } ?? "")
        }.joined(separator: " "))
        let nowS = Int(Date().timeIntervalSince1970)
        var keepSnooze: Set<UUID> = []
        for (k, v) in snz {
            let parts = v.split(separator: "|").map { String($0) }
            let par = parts.first.flatMap { UUID(uuidString: $0) }
            let until = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
            let alive = par.map { want[$0] != nil || soft.contains($0) } ?? false
            if let u = UUID(uuidString: k), alive, until > nowS, have.contains(u) {
                keepSnooze.insert(u)
            } else {
                snz[k] = nil
            }
        }
        saveSnoozes(snz)
        for id in have where want[id] == nil {
            if keepSnooze.contains(id) { continue }
            if soft.contains(id) && busy.contains(id) { continue }
            // 鳴っている目覚ましは消さない。アプリを開いたまま鳴ると、鳴り始めや音量ボタンを押したときにアプリが前に戻り、
            // この合わせ直しが走って、鳴っている目覚ましを消してしまっていた（スヌーズにもならなかった）。止めるのは鳴っている画面から
            let st = all.first(where: { $0.id == id })?.state
            if st == .alerting {
                WakeLog.add("合わせ直し: 鳴っているので残した id=" + WakeLog.short(id.uuidString))
                continue
            }
            // スヌーズの一覧にない、待っているだけの目覚まし（入れたばかりのスヌーズのことがある）は消さない
            if st == .countdown && !known.contains(id.uuidString) {
                WakeLog.add("合わせ直し: 一覧にないスヌーズを残した id=" + WakeLog.short(id.uuidString))
                continue
            }
            try? m.cancel(id: id)
            WakeLog.add("合わせ直しで消した id=" + WakeLog.short(id.uuidString) + " 状態=" + WakeLog.stateName(st))
        }
        let week: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        var kept: [String: String] = [:]
        var n = 0
        for (id, o) in want {
            let h = NoticePlugin.num(o["h"]) ?? 7
            let mi = NoticePlugin.num(o["mi"]) ?? 0
            let days = ((o["days"] as? JSArray) ?? []).compactMap { NoticePlugin.num($0) }.filter { (0..<7).contains($0) }
            let title = (o["title"] as? String) ?? ""
            let snooze = min(max(NoticePlugin.num(o["snooze"]) ?? 0, 0), 60)   // スヌーズの分（0 ならスヌーズなし）
            let sig = [String(h), String(mi), days.map { String($0) }.joined(separator: ","), title, String(snooze),
                       words.stop, words.snooze, words.snoozing, "hw1"].joined(separator: "|")
            if have.contains(id) && sigs[id.uuidString] == sig {
                kept[id.uuidString] = sig
                n += 1
                continue
            }
            // 鳴っている最中やスヌーズ中は入れ直さない（止まってしまうので）。次に開いたときに入れ直す
            if busy.contains(id) {
                if let old = sigs[id.uuidString] { kept[id.uuidString] = old }
                n += 1
                continue
            }
            if have.contains(id) { try? m.cancel(id: id) }
            let rec: Alarm.Schedule.Relative.Recurrence = days.isEmpty ? .never : .weekly(days.map { week[$0] })
            let rule = Alarm.Schedule.Relative(time: Alarm.Schedule.Relative.Time(hour: h, minute: mi), repeats: rec)
            let cfg = config(title: title, snooze: snooze, words: words, me: id, parent: id.uuidString, schedule: .relative(rule))
            // 消した直後に同じ番号で入れ直すと、断られることがあるので、少し待って3回まで試す
            for i in 0..<3 {
                do {
                    _ = try await m.schedule(id: id, configuration: cfg)
                    kept[id.uuidString] = sig
                    n += 1
                    break
                } catch {
                    print("目覚ましを入れられませんでした:", error)
                    try? await Task.sleep(nanoseconds: UInt64(400_000_000 * (i + 1)))
                }
            }
        }
        UserDefaults.standard.set(kept, forKey: "wakeAlarmSigs")
        pruneInfo(Set(((try? m.alarms) ?? []).map { $0.id.uuidString }).union(snoozes().keys))
        return n
    }
}

// アプリを開いているあいだに目覚ましが鳴ったとき（ビルド 46）。
// アプリを開いたまま鳴ると、音量ボタンを押しても、iPhone がアプリに知らせてこなかった（記録に、合図が1度も来ていない）。
// そこで、アプリが動いているあいだは、鳴っている目覚ましをアプリ自身が見張り、
// ・ページに「鳴っています」の画面（スヌーズ・止める）を出させる
// ・音量ボタンが押されたら（音の大きさが変わったら）スヌーズにする
// ・合図が来ないまま鳴り止んだら（そのあいだアプリがずっと動いていたときだけ）スヌーズにする
@available(iOS 26.0, *)
@MainActor
enum WakeWatch {
    static weak var plugin: NoticePlugin?
    static var alerting: [String] = []
    static var seenAt: [String: Double] = [:]   // 鳴っているのを見つけた時刻
    static var bgAt: Double = 0                   // 最後にアプリが裏に回った時刻
    static var volObs: NSKeyValueObservation?
    static var started = false

    static func start(_ p: NoticePlugin) {
        plugin = p
        if started { return }
        started = true
        Task { @MainActor in
            for await all in AlarmManager.shared.alarmUpdates { update(all) }
        }
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { update((try? AlarmManager.shared.alarms) ?? []) }
        }
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                bgAt = Date().timeIntervalSince1970
                stopVolume()
            }
        }
    }

    // いま鳴っている目覚まし（ページに渡す形）
    static func list() -> JSArray {
        var out = JSArray()
        for id in alerting {
            let i = WakeAlarms.info(id)
            var o = JSObject()
            o["id"] = id
            o["title"] = (i["title"] as? String) ?? ""
            o["snooze"] = (i["snooze"] as? Int) ?? 0
            out.append(o)
        }
        return out
    }

    static func update(_ all: [Alarm]) {
        let cur = all.filter { $0.state == .alerting }.map { $0.id.uuidString }.sorted()
        let prev = Set(alerting)
        let now = Date().timeIntervalSince1970
        for id in cur where !prev.contains(id) {
            seenAt[id] = now
            WakeLog.add("鳴り始め id=" + WakeLog.short(id) + " アプリ=" + WakeLog.appState())
        }
        for id in prev where !cur.contains(id) {
            let st = all.first(where: { $0.id.uuidString == id })?.state
            WakeLog.add("鳴り止んだ id=" + WakeLog.short(id) + " いま=" + WakeLog.stateName(st) + " アプリ=" + WakeLog.appState())
            let seen = seenAt[id] ?? 0
            seenAt[id] = nil
            // 鳴っているのを見てから、アプリが一度も裏に回っていない（＝鳴り止んだのをその場で見ている）ときだけ
            if seen > 0 && bgAt < seen && now - seen < 600 && UIApplication.shared.applicationState != .background {
                Task { @MainActor in await silentStop(id) }
            }
        }
        let changed = Set(cur) != prev
        alerting = cur
        if changed { plugin?.notifyListeners("wakeAlert", data: ["alarms": list()]) }
        if alerting.isEmpty { stopVolume() }
        else if UIApplication.shared.applicationState != .background { startVolume() }
    }

    // 合図が来ないまま鳴り止んだ。少し待っても「止める」「スヌーズ」の印が無ければ、スヌーズにする
    static func silentStop(_ id: String) async {
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        let now = Date().timeIntervalSince1970
        let d = UserDefaults.standard
        let i = WakeAlarms.info(id)
        let par = (i["parent"] as? String) ?? id
        let mins = (i["snooze"] as? Int) ?? 0
        if mins <= 0 { return }
        if now - d.double(forKey: "wakeEnded." + id) < 30 || now - d.double(forKey: "wakeEnded." + par) < 30 { return }
        if now - d.double(forKey: "wakeSnoozed." + id) < 60 { return }
        WakeLog.add("合図が来ないまま鳴り止んだので、スヌーズにする id=" + WakeLog.short(id))
        await WakeAlarms.snoozeLater(me: id, parent: par, title: (i["title"] as? String) ?? "", minutes: mins, words: WakeAlarms.words(i))
    }

    // 音量ボタンを見張る（鳴っているあいだだけ。ほかの音は止めない）
    static func startVolume() {
        if volObs != nil { return }
        let s = AVAudioSession.sharedInstance()
        do {
            try s.setCategory(.ambient, options: [.mixWithOthers])
            try s.setActive(true)
        } catch {
            WakeLog.add("音量ボタンを見張れない: " + String(describing: error))
            return
        }
        volObs = s.observe(\\.outputVolume, options: [.new]) { _, _ in
            Task { @MainActor in volumePressed() }
        }
        WakeLog.add("音量ボタンを見張りはじめた アプリ=" + WakeLog.appState())
    }
    static func stopVolume() {
        guard let o = volObs else { return }
        o.invalidate()
        volObs = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }
    static func volumePressed() {
        let ids = alerting
        WakeLog.add("音量ボタン（鳴っている " + String(ids.count) + "件） アプリ=" + WakeLog.appState())
        if ids.isEmpty { return }
        Task { @MainActor in
            for id in ids { await act(id, snooze: true) }
        }
    }

    // スヌーズ（snooze が true でも、スヌーズなしの目覚ましは止める）か、止める
    static func act(_ id: String, snooze: Bool) async {
        guard let u = UUID(uuidString: id) else { return }
        let i = WakeAlarms.info(id)
        let par = (i["parent"] as? String) ?? id
        let mins = (i["snooze"] as? Int) ?? 0
        if snooze && mins > 0 {
            try? AlarmManager.shared.stop(id: u)
            await WakeAlarms.snoozeLater(me: id, parent: par, title: (i["title"] as? String) ?? "", minutes: mins, words: WakeAlarms.words(i))
        } else {
            await WakeAlarms.end(alarm: id, parent: par)
        }
    }
}
#endif
"""
open(path, "w", encoding="utf-8").write(s)
print("弾むスクロール・起動のロゴ・通知と目覚ましの部品を入れました（SceneDelegate.swift）")
SWIFTPATCH
cp "$APPDIR/SceneDelegate.swift" "$LOGS/SceneDelegate.swift"

# 目覚ましのスヌーズで待っているあいだ、ロック画面とダイナミックアイランドに残り時間を出す部品（WakeWidget）。
# iPhone の決まりで、スヌーズ（待ってからもう一度鳴る）を使う目覚ましには、この部品が要る
# （無いと、目覚ましが途中で消えて鳴らないことがある、と Apple の説明にある）。
# Capacitor が作るプロジェクトには無いので、ここで「アプリの中に入れる部品」（app extension）として足す。
# 足すのは Ruby の xcodeproj（CocoaPods と同じ道具。GitHub の Mac に入っている）
WIDGET_ID="$BUNDLE_ID.WakeWidget"
WDIR="$ROOT/ios/App/WakeWidget"
mkdir -p "$WDIR"
cat > "$WDIR/WakeWidget.swift" <<'SWIFT'
// 目覚ましのスヌーズで待っているあいだ、ロック画面とダイナミックアイランドに出すもの（build_ios.sh が足したもの）。
// 中身は iPhone（AlarmKit）が決める。ここは見た目だけ
import WidgetKit
import SwiftUI
import ActivityKit
import AlarmKit

// アプリの中の WakeMeta と同じ名前・同じ形にする（ちがうと、iPhone がこの部品を使ってくれない）
struct WakeMeta: AlarmMetadata {}

@main
struct WakeWidgets: WidgetBundle {
    var body: some Widget {
        WakeActivity()
    }
}

struct WakeActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<WakeMeta>.self) { context in
            HStack(spacing: 14) {
                Image(systemName: "zzz")
                    .font(.title2)
                    .foregroundStyle(context.attributes.tintColor)
                VStack(alignment: .leading, spacing: 2) {
                    WakeLabel(attributes: context.attributes)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    WakeLeft(state: context.state)
                        .font(.system(size: 36, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "zzz")
                        .font(.title2)
                        .foregroundStyle(context.attributes.tintColor)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WakeLeft(state: context.state)
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    WakeLabel(attributes: context.attributes)
                        .font(.subheadline)
                }
            } compactLeading: {
                Image(systemName: "zzz")
                    .foregroundStyle(context.attributes.tintColor)
            } compactTrailing: {
                WakeLeft(state: context.state)
                    .monospacedDigit()
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: "zzz")
                    .foregroundStyle(context.attributes.tintColor)
            }
            .keylineTint(context.attributes.tintColor)
        }
    }
}

// 「スヌーズ中」と、目覚ましの名前
struct WakeLabel: View {
    let attributes: AlarmAttributes<WakeMeta>
    var body: some View {
        HStack(spacing: 6) {
            if let c = attributes.presentation.countdown {
                Text(c.title)
            }
            Text(attributes.presentation.alert.title)
                .lineLimit(1)
        }
    }
}

// もう一度鳴るまでの残り時間（iPhone が1秒ごとに数え直してくれる）
struct WakeLeft: View {
    let state: AlarmPresentationState
    var body: some View {
        switch state.mode {
        case .countdown(let c):
            Text(c.fireDate, style: .timer)
                .multilineTextAlignment(.trailing)
        case .paused(let p):
            Text(Duration.seconds(max(0, p.totalCountdownDuration - p.previouslyElapsedDuration))
                    .formatted(.time(pattern: .minuteSecond)))
        default:
            Image(systemName: "alarm")
        }
    }
}
SWIFT
cat > "$WDIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>\$(DEVELOPMENT_LANGUAGE)</string>
  <key>CFBundleDisplayName</key><string>$DISPLAY_NAME</string>
  <key>CFBundleExecutable</key><string>\$(EXECUTABLE_NAME)</string>
  <key>CFBundleIdentifier</key><string>\$(PRODUCT_BUNDLE_IDENTIFIER)</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>\$(PRODUCT_NAME)</string>
  <key>CFBundlePackageType</key><string>\$(PRODUCT_BUNDLE_PACKAGE_TYPE)</string>
  <key>CFBundleShortVersionString</key><string>\$(MARKETING_VERSION)</string>
  <key>CFBundleVersion</key><string>\$(CURRENT_PROJECT_VERSION)</string>
  <key>NSExtension</key>
  <dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
  </dict>
</dict>
</plist>
PLIST
plutil -lint "$WDIR/Info.plist"
# アプリが「ロック画面に残り時間を出す」ものを使うと書いておく
plutil -replace NSSupportsLiveActivities -bool YES "$PL"
if ! ruby -e 'require "xcodeproj"' 2>/dev/null; then
  gem install --no-document --install-dir "$WORK/gems" xcodeproj > "$LOGS/gem.log" 2>&1 || { tail -30 "$LOGS/gem.log"; exit 1; }
  export GEM_PATH="$WORK/gems:${GEM_PATH:-}"
fi
ruby - "$PROJ" "$TEAM_ID" "$WIDGET_ID" <<'RUBY' | tee "$LOGS/widget.txt"
require "xcodeproj"
path, team, wid = ARGV
proj = Xcodeproj::Project.open(path)
app = proj.targets.find { |t| t.name == "App" } or abort("アプリの部品（App）が見つかりません")
abort("WakeWidget がもうあります") if proj.targets.any? { |t| t.name == "WakeWidget" }
ext = proj.new_target(:app_extension, "WakeWidget", :ios, "26.0", nil, :swift)
grp = proj.main_group.new_group("WakeWidget", "WakeWidget")
src = grp.new_reference("WakeWidget.swift")
grp.new_reference("Info.plist")
ext.add_file_references([src])
ext.build_configurations.each do |c|
  s = c.build_settings
  s["PRODUCT_BUNDLE_IDENTIFIER"] = wid
  s["PRODUCT_NAME"] = "$(TARGET_NAME)"
  s["INFOPLIST_FILE"] = "WakeWidget/Info.plist"
  s["GENERATE_INFOPLIST_FILE"] = "NO"
  s["IPHONEOS_DEPLOYMENT_TARGET"] = "26.0"
  s["SWIFT_VERSION"] = "5.0"
  s["TARGETED_DEVICE_FAMILY"] = "1,2"
  s["DEVELOPMENT_TEAM"] = team
  s["CODE_SIGN_STYLE"] = "Automatic"
  s["SKIP_INSTALL"] = "YES"
  s["APPLICATION_EXTENSION_API_ONLY"] = "YES"
  s["LD_RUNPATH_SEARCH_PATHS"] = ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"]
end
app.add_dependency(ext)
phase = app.copy_files_build_phases.find { |p| p.name == "Embed Foundation Extensions" } ||
        app.new_copy_files_build_phase("Embed Foundation Extensions")
phase.symbol_dst_subfolder_spec = :plug_ins
bf = phase.add_file_reference(ext.product_reference, true)
bf.settings = { "ATTRIBUTES" => ["RemoveHeadersOnCopy"] }
proj.save
puts "スヌーズの残り時間を出す部品（WakeWidget・#{wid}）をプロジェクトに足しました"
RUBY
grep -q "WakeWidget.appex" "$PROJ/project.pbxproj" || { echo "WakeWidget をプロジェクトに足せませんでした"; exit 1; }
# アプリの ID が App Store Connect のものと同じか
grep -q "PRODUCT_BUNDLE_IDENTIFIER = $BUNDLE_ID;" "$PROJ/project.pbxproj" || { echo "アプリの ID が $BUNDLE_ID になっていません"; exit 1; }
grep -o "IPHONEOS_DEPLOYMENT_TARGET = [0-9.]*" "$PROJ/project.pbxproj" | sort -u | tee "$LOGS/deploy-target.txt"
cp "$PL" "$LOGS/Info.plist"
# あとで中身を確かめられるように、できたプロジェクトを固めておく（入っている部品は除く）
( cd "$ROOT" && zip -qry "$LOGS/ios-project.zip" ios -x "ios/App/App/public/*" )

echo "== 4. ビルドする（archive）"
# ここでは署名しない。署名は 5. の書き出しのときに、Apple のクラウドにある配布用の証明書でする
ARCHIVE="$WORK/App.xcarchive"
if ! xcodebuild archive -project "$PROJ" -scheme App -configuration Release \
    -destination "generic/platform=iOS" -archivePath "$ARCHIVE" \
    MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" DEVELOPMENT_TEAM="$TEAM_ID" \
    CODE_SIGNING_ALLOWED=NO > "$LOGS/archive.log" 2>&1; then
  grep -E "error:" "$LOGS/archive.log" | head -40 || true
  tail -60 "$LOGS/archive.log"
  echo "ビルドに失敗しました（logs/archive.log を見てください）"; exit 1
fi
grep -E "\*\* ARCHIVE" "$LOGS/archive.log" || true
APP=$(find "$ARCHIVE/Products/Applications" -maxdepth 1 -name "*.app" -print -quit)
[ -n "$APP" ] || { echo "archive の中にアプリがありません"; exit 1; }
for K in CFBundleIdentifier CFBundleDisplayName CFBundleShortVersionString CFBundleVersion MinimumOSVersion ITSAppUsesNonExemptEncryption NSAlarmKitUsageDescription UIApplicationSceneManifest:UIApplicationSupportsMultipleScenes; do
  echo "  $K = $(/usr/libexec/PlistBuddy -c "Print :$K" "$APP/Info.plist" 2>/dev/null || echo '(なし)')"
done | tee "$LOGS/info.txt"
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")" = "$BUNDLE_ID" ] || { echo "アプリの ID が違います"; exit 1; }
# スヌーズの残り時間を出す部品が、アプリの中に入っているか
APPEX="$APP/PlugIns/WakeWidget.appex"
[ -d "$APPEX" ] || { ls -la "$APP" "$APP/PlugIns" 2>&1 | head -40; echo "WakeWidget.appex がアプリに入っていません"; exit 1; }
for K in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion MinimumOSVersion; do
  echo "  WakeWidget $K = $(/usr/libexec/PlistBuddy -c "Print :$K" "$APPEX/Info.plist" 2>/dev/null || echo '(なし)')"
done | tee -a "$LOGS/info.txt"
# ホーム画面の名前と、目覚ましの許可を聞く文を、iPhone の言語に合わせる（日本語と英語）。署名の前に入れる
for L in ja en; do
  mkdir -p "$APP/$L.lproj"
  if [ "$L" = ja ]; then NAME="$DISPLAY_NAME"; WHY="$ALARM_WHY_JA"; else NAME="$DISPLAY_NAME_EN"; WHY="$ALARM_WHY_EN"; fi
  printf '"CFBundleDisplayName" = "%s";\n"NSAlarmKitUsageDescription" = "%s";\n' "$NAME" "$WHY" > "$APP/$L.lproj/InfoPlist.strings"
  plutil -convert binary1 "$APP/$L.lproj/InfoPlist.strings" || { echo "$L.lproj/InfoPlist.strings を作れませんでした"; exit 1; }
  echo "  $L.lproj: $(plutil -p "$APP/$L.lproj/InfoPlist.strings" | tr '\n' ' ')" | tee -a "$LOGS/info.txt"
done
# 署名せずにビルドしたので、このままでは「Appleでサインイン」の権限がアプリに付いていない。
# 書き出し（5.）は、アプリに付いている権限を見て本番の署名をするので、先に仮の署名（ad hoc）で権限を付けておく。
# 中の部品（フレームワーク）から先に署名する（外側だけ署名すると、中が署名されていないと言われる）
find "$APP" -depth \( -name "*.framework" -o -name "*.dylib" -o -name "*.appex" \) -print0 | while IFS= read -r -d '' F; do
  codesign --force --sign - --timestamp=none "$F" >> "$LOGS/adhoc.log" 2>&1
done
codesign --force --sign - --timestamp=none --entitlements "$ENT" "$APP" >> "$LOGS/adhoc.log" 2>&1 \
  || { cat "$LOGS/adhoc.log"; echo "仮の署名に失敗しました"; exit 1; }
codesign -d --entitlements - --xml "$APP" > "$LOGS/entitlements-archive.plist" 2>/dev/null || true
grep -q "com.apple.developer.applesignin" "$LOGS/entitlements-archive.plist" \
  || { echo "仮の署名に「Appleでサインイン」の権限が入っていません"; exit 1; }

if [ "$MODE" = "convert" ]; then
  echo "== 署名なしのビルドまでできました（convert）"; exit 0
fi

echo "== 5. 署名して書き出す"
: "${ASC_KEY_ID:?ASC_KEY_ID がありません（GitHub の Secrets を確かめてください）}"
: "${ASC_ISSUER_ID:?ASC_ISSUER_ID がありません（GitHub の Secrets を確かめてください）}"
: "${ASC_KEY_PATH:?ASC_KEY_PATH がありません}"
[ -s "$ASC_KEY_PATH" ] || { echo "API キーのファイルが空です（Secrets の ASC_KEY_P8 を確かめてください）"; exit 1; }
export_archive() {
  local DEST="$1"
  cat > "$WORK/ExportOptions-$DEST.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$DEST</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST
  if ! xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$WORK/ExportOptions-$DEST.plist" \
      -exportPath "$WORK/$DEST" -allowProvisioningUpdates \
      -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" \
      -authenticationKeyIssuerID "$ASC_ISSUER_ID" > "$LOGS/$DEST.log" 2>&1; then
    tail -120 "$LOGS/$DEST.log"
    return 1
  fi
  tail -30 "$LOGS/$DEST.log"
}
export_archive export || { echo "署名に失敗しました（logs/export.log を見てください）"; exit 1; }
IPA=$(find "$WORK/export" -maxdepth 1 -name "*.ipa" -print -quit)
[ -n "$IPA" ] || { echo ".ipa ができていません"; exit 1; }
mkdir -p "$WORK/ipa"; ditto -x -k "$IPA" "$WORK/ipa"
SIGNED_APP=$(find "$WORK/ipa/Payload" -maxdepth 1 -name "*.app" -print -quit)
[ -n "$SIGNED_APP" ] || { echo ".ipa の中にアプリがありません"; exit 1; }
# 署名した人・アプリの名札・開発用でないことを確かめる。おかしいところがあれば行頭に「NG」を付けて書く
codesign -dvv "$SIGNED_APP" > "$LOGS/sign.txt" 2>&1 || true
codesign -d --entitlements - --xml "$SIGNED_APP" > "$LOGS/entitlements.plist" 2>/dev/null || true
GOT=$(plutil -extract application-identifier raw -o - "$LOGS/entitlements.plist" 2>/dev/null || echo "(なし)")
DEBUG=$(plutil -extract get-task-allow raw -o - "$LOGS/entitlements.plist" 2>/dev/null || echo "(なし)")
{
  echo "$(grep -m1 '^Authority=' "$LOGS/sign.txt" || echo 'Authority=(なし)') / application-identifier=$GOT / get-task-allow=$DEBUG"
  codesign --verify --strict "$SIGNED_APP" 2>>"$LOGS/verify.txt" || echo "NG 署名が正しくありません"
  [ "$GOT" = "$TEAM_ID.$BUNDLE_ID" ] || echo "NG application-identifier は $TEAM_ID.$BUNDLE_ID のはずです"
  [ "$DEBUG" != "true" ] || echo "NG 開発用の署名になっています"
  grep -q "com.apple.developer.applesignin" "$LOGS/entitlements.plist" \
    || echo "NG 「Appleでサインイン」の権限（com.apple.developer.applesignin）が入っていません"
  # スヌーズの残り時間を出す部品も、同じチームで署名されているか
  SIGNED_APPEX="$SIGNED_APP/PlugIns/WakeWidget.appex"
  if [ -d "$SIGNED_APPEX" ]; then
    codesign -d --entitlements - --xml "$SIGNED_APPEX" > "$LOGS/entitlements-widget.plist" 2>/dev/null || true
    WGOT=$(plutil -extract application-identifier raw -o - "$LOGS/entitlements-widget.plist" 2>/dev/null || echo "(なし)")
    echo "WakeWidget application-identifier=$WGOT"
    [ "$WGOT" = "$TEAM_ID.$WIDGET_ID" ] || echo "NG WakeWidget の application-identifier は $TEAM_ID.$WIDGET_ID のはずです"
  else
    echo "NG WakeWidget.appex が入っていません"
  fi
} | tee "$LOGS/check.txt"
if grep -q "^NG " "$LOGS/check.txt"; then
  echo "署名の中身がおかしいので、上げずに止めます（logs/check.txt を見てください）"; exit 1
fi

echo "== 6. App Store Connect に上げる"
export_archive upload || { echo "アップロードに失敗しました（logs/upload.log を見てください）"; exit 1; }
echo "== 上げました。App Store Connect の TestFlight に出るまで、処理に数分〜数十分かかります"
