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
plutil -replace NSAlarmKitUsageDescription -string "設定した時刻に目覚ましを鳴らすために使います" "$PL"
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
s = s.replace("import Capacitor\n", "import Capacitor\nimport WebKit\nimport SwiftUI\nimport UserNotifications\n"
              "#if canImport(AlarmKit)\nimport AlarmKit\n#endif\n")
s = s.replace(old, "window?.rootViewController = BounceViewController()")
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
        webView?.configuration.userContentController.add(ReadyHandler { [weak self] in self?.hideCover() }, name: "appReady")
        perform(#selector(hideCoverLate), with: nil, afterDelay: 4)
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
    ]

    override public func load() {
        // アプリを開いているあいだに届いた通知も、画面の上に出す
        bridge?.notificationRouter.localNotificationHandler = self
    }

    public func willPresent(notification: UNNotification) -> UNNotificationPresentationOptions {
        return [.banner, .list, .sound]
    }

    public func didReceive(response: UNNotificationResponse) {}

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
            c.sound = .default
            var when = DateComponents()
            when.hour = NoticePlugin.num(o["h"])
            when.minute = NoticePlugin.num(o["mi"])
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
            let stop = call.getString("stop") ?? "Stop"
            Task { @MainActor in
                let n = await WakeAlarms.replace(items, stop: stop)
                call.resolve(["count": n])
            }
            return
        }
        #endif
        call.resolve(["count": 0])
    }
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
struct WakeMeta: AlarmMetadata {}

// 目覚まし（AlarmKit）。入れた目覚ましの中身を覚えておき（wakeAlarmSigs）、変わったものだけ入れ直す
// （鳴っている目覚ましを、アプリを開いただけで止めてしまわないように）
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

    static func replace(_ items: [JSObject], stop: String) async -> Int {
        let m = AlarmManager.shared
        let have = Set(((try? m.alarms) ?? []).map { $0.id })
        let sigs = (UserDefaults.standard.dictionary(forKey: "wakeAlarmSigs") as? [String: String]) ?? [:]
        var want: [UUID: JSObject] = [:]
        for o in items {
            if let s = o["id"] as? String, let id = UUID(uuidString: s) { want[id] = o }
        }
        for id in have where want[id] == nil { try? m.cancel(id: id) }
        let week: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        var kept: [String: String] = [:]
        var n = 0
        for (id, o) in want {
            let h = NoticePlugin.num(o["h"]) ?? 7
            let mi = NoticePlugin.num(o["mi"]) ?? 0
            let days = ((o["days"] as? JSArray) ?? []).compactMap { NoticePlugin.num($0) }.filter { (0..<7).contains($0) }
            let title = (o["title"] as? String) ?? ""
            let sig = [String(h), String(mi), days.map { String($0) }.joined(separator: ","), title, stop].joined(separator: "|")
            if have.contains(id) && sigs[id.uuidString] == sig {
                kept[id.uuidString] = sig
                n += 1
                continue
            }
            if have.contains(id) { try? m.cancel(id: id) }
            let rec: Alarm.Schedule.Relative.Recurrence = days.isEmpty ? .never : .weekly(days.map { week[$0] })
            let rule = Alarm.Schedule.Relative(time: Alarm.Schedule.Relative.Time(hour: h, minute: mi), repeats: rec)
            let alert = AlarmPresentation.Alert(title: LocalizedStringResource(String.LocalizationValue(title)),
                                                stopButton: AlarmButton(text: LocalizedStringResource(String.LocalizationValue(stop)),
                                                                        textColor: .white, systemImageName: "stop.circle"))
            let attrs = AlarmAttributes<WakeMeta>(presentation: AlarmPresentation(alert: alert),
                                                  tintColor: Color(red: 0x7F / 255.0, green: 0x70 / 255.0, blue: 0xF2 / 255.0))
            let config = AlarmManager.AlarmConfiguration<WakeMeta>.alarm(schedule: .relative(rule), attributes: attrs)
            do {
                _ = try await m.schedule(id: id, configuration: config)
                kept[id.uuidString] = sig
                n += 1
            } catch {
                print("目覚ましを入れられませんでした:", error)
            }
        }
        UserDefaults.standard.set(kept, forKey: "wakeAlarmSigs")
        return n
    }
}
#endif
"""
open(path, "w", encoding="utf-8").write(s)
print("弾むスクロール・起動のロゴ・通知と目覚ましの部品を入れました（SceneDelegate.swift）")
SWIFTPATCH
cp "$APPDIR/SceneDelegate.swift" "$LOGS/SceneDelegate.swift"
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
for K in CFBundleIdentifier CFBundleDisplayName CFBundleShortVersionString CFBundleVersion MinimumOSVersion ITSAppUsesNonExemptEncryption NSAlarmKitUsageDescription; do
  echo "  $K = $(/usr/libexec/PlistBuddy -c "Print :$K" "$APP/Info.plist" 2>/dev/null || echo '(なし)')"
done | tee "$LOGS/info.txt"
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")" = "$BUNDLE_ID" ] || { echo "アプリの ID が違います"; exit 1; }
# 署名せずにビルドしたので、このままでは「Appleでサインイン」の権限がアプリに付いていない。
# 書き出し（5.）は、アプリに付いている権限を見て本番の署名をするので、先に仮の署名（ad hoc）で権限を付けておく。
# 中の部品（フレームワーク）から先に署名する（外側だけ署名すると、中が署名されていないと言われる）
find "$APP" -depth \( -name "*.framework" -o -name "*.dylib" \) -print0 | while IFS= read -r -d '' F; do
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
} | tee "$LOGS/check.txt"
if grep -q "^NG " "$LOGS/check.txt"; then
  echo "署名の中身がおかしいので、上げずに止めます（logs/check.txt を見てください）"; exit 1
fi

echo "== 6. App Store Connect に上げる"
export_archive upload || { echo "アップロードに失敗しました（logs/upload.log を見てください）"; exit 1; }
echo "== 上げました。App Store Connect の TestFlight に出るまで、処理に数分〜数十分かかります"
