# To Do集中時計の App Store の掲載（サブタイトル・キーワード・宣伝文・新機能・スクショ）を、App Store Connect の API で入れる。
#   python tools/asc.py                 … 今の状態を見るだけ（何も変えない）
#   python tools/asc.py --apply         … appstore/listing/ja.json と en-US.json の文章を、提出準備中の版に入れる
#                                         （無ければ VERSION の版を作る。英語のページは名前・サブタイトルも入れる。
#                                           日本語の名前・サブタイトル・キーワードは本人が決めたもので、ja.json のまま変えない）
#   python tools/asc.py --shots         … appstore/shots/ のスクショで入れ替える（tools/make_shots.py で作る）
#   python tools/asc.py --build 12      … 提出準備中の版に、そのビルドを付ける
#   python tools/asc.py --check         … 審査に出せるか確かめる（下書きの提出に入れてみるだけ。出さない）
#   python tools/asc.py --submit        … 審査に出す。**本人の了承を得てから**
#   python tools/asc.py --testflight    … 内部テストのグループを作って本人を入れる（iPhone の TestFlight で試せる。本人の了承を得てから）
# 鍵は tools/ios.py と同じ（~/.asc。画面には出さない）。
# 審査の連絡先とメモは 1.1 のものが 1.2 にも引き継がれているので、ここでは触らない。
import hashlib, json, os, sys, time, urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ios as t

ROOT = t.ROOT
APP = t.APP_ID
LISTING = os.path.join(ROOT, "appstore", "listing", "ja.json")
LISTING_EN = os.path.join(ROOT, "appstore", "listing", "en-US.json")
LIVE = ("READY_FOR_SALE", "READY_FOR_DISTRIBUTION", "REMOVED_FROM_SALE", "DEVELOPER_REMOVED_FROM_SALE")
SHOTS = os.path.join(ROOT, "appstore", "shots")
# スクショの置き場所（画面の大きさ）。ファイル名の頭で分ける。
#   iphone69_* … 6.9インチ（1290×2796）  iphone65_* … 6.5インチ（1284×2778。8月からこの枠を使っている）
#   ipad_*     … 13インチ iPad（2048×2732）
SHOT_TYPES = {"iphone69": "APP_IPHONE_67", "iphone65": "APP_IPHONE_65", "ipad": "APP_IPAD_PRO_3GEN_129"}
BASE = "https://api.appstoreconnect.apple.com/v1/"
KEY = None
OPEN = ("PREPARE_FOR_SUBMISSION", "READY_FOR_REVIEW", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY")


def req(method, path, body=None):
    """送って、返事の番号と中身を返す（断られても止まらない）"""
    st, raw, _ = t.http(method, BASE + path,
                        {"Authorization": "Bearer " + t.asc_token(*KEY), "Accept": "application/json",
                         "Content-Type": "application/json", "User-Agent": t.UA},
                        json.dumps(body).encode() if body is not None else None)
    try:
        return st, (json.loads(raw) if raw.strip() else {})
    except ValueError:
        return st, {"raw": raw.decode("utf-8", "replace")[:2000]}


def call(method, path, body=None):
    st, d = req(method, path, body)
    if st >= 300:
        raise SystemExit(f"NG {method} {path.split('?')[0]} → {st}\n" + json.dumps(d, ensure_ascii=False, indent=1)[:2500])
    return d


def get(path):
    return call("GET", path)


def version(create=False):
    """提出準備中の版（まだ審査に出していないもの）。create なら、無いときに VERSION の版を作る"""
    vs = get(f"apps/{APP}/appStoreVersions?filter[platform]=IOS&limit=10")["data"]
    open_ = [v for v in vs if v["attributes"]["appStoreState"] in OPEN]
    if open_:
        return open_[0]
    busy = [v for v in vs if v["attributes"]["appStoreState"] not in LIVE]
    if not create or busy:
        raise SystemExit("提出準備中の版がありません（" + ", ".join(f"{v['attributes']['versionString']} {v['attributes']['appStoreState']}" for v in vs) + "）")
    want = open(os.path.join(ROOT, "VERSION"), encoding="utf-8").read().strip()
    attrs = {"platform": "IOS", "versionString": want}
    if vs and vs[0]["attributes"].get("copyright"):
        attrs["copyright"] = vs[0]["attributes"]["copyright"]   # 前の版と同じ著作権の表示
    v = call("POST", "appStoreVersions", {"data": {"type": "appStoreVersions", "attributes": attrs,
             "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})["data"]
    print("新しい版を作りました:", want)
    return v


def app_info():
    """編集できるほうのアプリ情報（公開中のものではなく、次の版用のもの。版を作った直後は、出てくるまで少し待つ）"""
    for _ in range(12):
        infos = get(f"apps/{APP}/appInfos")["data"]
        open_ = [i for i in infos if i["attributes"]["state"] not in ("READY_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_INFO")]
        if open_:
            return open_[0]
        time.sleep(5)
    raise SystemExit("書き換えられるアプリ情報がありません")


def ja(path):
    for l in get(path)["data"]:
        if l["attributes"]["locale"] == "ja":
            return l
    raise SystemExit(f"日本語の情報がありません: {path}")


def apply():
    tx = json.load(open(LISTING, encoding="utf-8"))
    for k, limit in (("subtitle", 30), ("keywords", 100), ("promotionalText", 170), ("whatsNew", 4000)):
        if len(tx[k]) > limit:
            raise SystemExit(f"{k} が長すぎます（{len(tx[k])} 文字。{limit} 文字まで）")
    v = version(create=True)
    want = open(os.path.join(ROOT, "VERSION"), encoding="utf-8").read().strip()
    if v["attributes"]["versionString"] != want:
        raise SystemExit(f"提出準備中の版は {v['attributes']['versionString']} で、VERSION の {want} と違います")
    loc = ja(f"appStoreVersions/{v['id']}/appStoreVersionLocalizations")
    a = {"keywords": tx["keywords"], "promotionalText": tx["promotionalText"], "whatsNew": tx["whatsNew"]}
    if tx.get("description"):
        a["description"] = tx["description"]
    call("PATCH", f"appStoreVersionLocalizations/{loc['id']}", {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": a}})
    print("キーワード:", tx["keywords"], f"（{len(tx['keywords'])} 文字）")
    print("宣伝文:", tx["promotionalText"])
    print("新機能:", tx["whatsNew"].replace("\n", " / "))
    info = app_info()
    il = ja(f"appInfos/{info['id']}/appInfoLocalizations")
    call("PATCH", f"appInfoLocalizations/{il['id']}", {"data": {"type": "appInfoLocalizations", "id": il["id"], "attributes": {"subtitle": tx["subtitle"]}}})
    print("サブタイトル:", tx["subtitle"], f"（{len(tx['subtitle'])} 文字）")
    if os.path.exists(LISTING_EN):
        apply_en(v, loc, info, il)


def apply_en(v, ja_loc, info, ja_info):
    """英語（en-US）のページ。サポートとプライバシーポリシーの URL は、日本語のものと同じにする"""
    tx = json.load(open(LISTING_EN, encoding="utf-8"))
    for k, limit in (("name", 30), ("subtitle", 30), ("keywords", 100), ("promotionalText", 170), ("description", 4000), ("whatsNew", 4000)):
        if len(tx[k]) > limit:
            raise SystemExit(f"英語の {k} が長すぎます（{len(tx[k])} 文字。{limit} 文字まで）")
    a = {"description": tx["description"], "keywords": tx["keywords"], "promotionalText": tx["promotionalText"],
         "whatsNew": tx["whatsNew"], "supportUrl": ja_loc["attributes"].get("supportUrl")}
    have = {l["attributes"]["locale"]: l for l in get(f"appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"]}
    if "en-US" in have:
        call("PATCH", f"appStoreVersionLocalizations/{have['en-US']['id']}",
             {"data": {"type": "appStoreVersionLocalizations", "id": have["en-US"]["id"], "attributes": a}})
    else:
        call("POST", "appStoreVersionLocalizations", {"data": {"type": "appStoreVersionLocalizations",
             "attributes": {"locale": "en-US", **a},
             "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}})
    print("英語の説明:", len(tx["description"]), "文字／新機能", len(tx["whatsNew"]), "文字／キーワード", len(tx["keywords"]), "文字")
    b = {"name": tx["name"], "subtitle": tx["subtitle"], "privacyPolicyUrl": ja_info["attributes"].get("privacyPolicyUrl")}
    have = {l["attributes"]["locale"]: l for l in get(f"appInfos/{info['id']}/appInfoLocalizations")["data"]}
    if "en-US" in have:
        st, d = req("PATCH", f"appInfoLocalizations/{have['en-US']['id']}",
                    {"data": {"type": "appInfoLocalizations", "id": have["en-US"]["id"], "attributes": b}})
    else:
        st, d = req("POST", "appInfoLocalizations", {"data": {"type": "appInfoLocalizations",
                    "attributes": {"locale": "en-US", **b},
                    "relationships": {"appInfo": {"data": {"type": "appInfos", "id": info["id"]}}}}})
    if st >= 300:
        why = "; ".join(f"{e.get('title', '')} {e.get('detail', '')}".strip() for e in d.get("errors", [d]))
        raise SystemExit(f"英語の名前を入れられませんでした（{st}）: {why}")
    print("英語の名前:", tx["name"], "／サブタイトル:", tx["subtitle"])


def shots():
    v = version()
    loc = ja(f"appStoreVersions/{v['id']}/appStoreVersionLocalizations")
    sets = {s["attributes"]["screenshotDisplayType"]: s for s in get(f"appStoreVersionLocalizations/{loc['id']}/appScreenshotSets")["data"]}
    for kind, typ in SHOT_TYPES.items():
        files = sorted(f for f in os.listdir(SHOTS) if f.startswith(kind + "_") and f.endswith(".png"))
        if not files:
            raise SystemExit(f"{SHOTS} に {kind}_*.png がありません。先に python tools/make_shots.py を動かしてください")
        if typ in sets:  # 前に入れたものは消して入れ直す
            for old in get(f"appScreenshotSets/{sets[typ]['id']}/appScreenshots?limit=50")["data"]:
                call("DELETE", f"appScreenshots/{old['id']}")
            sid = sets[typ]["id"]
        else:
            sid = call("POST", "appScreenshotSets", {"data": {"type": "appScreenshotSets", "attributes": {"screenshotDisplayType": typ},
                       "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}}}})["data"]["id"]
        for f in files:
            data = open(os.path.join(SHOTS, f), "rb").read()
            r = call("POST", "appScreenshots", {"data": {"type": "appScreenshots", "attributes": {"fileName": f, "fileSize": len(data)},
                     "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": sid}}}}})["data"]
            for op in r["attributes"]["uploadOperations"]:
                part = data[op["offset"]:op["offset"] + op["length"]]
                st, raw, _ = t.http(op["method"], op["url"], {h["name"]: h["value"] for h in op.get("requestHeaders", [])}, part)
                if st >= 300:
                    raise SystemExit(f"スクショの送信に失敗: {f} → {st} {raw[:300]!r}")
            call("PATCH", f"appScreenshots/{r['id']}", {"data": {"type": "appScreenshots", "id": r["id"],
                 "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
            print("スクショ:", typ, f, flush=True)
    # 届いた絵の処理が終わるまで待つ
    states = []
    for _ in range(40):
        states = []
        for s in get(f"appStoreVersionLocalizations/{loc['id']}/appScreenshotSets")["data"]:
            for sc in get(f"appScreenshotSets/{s['id']}/appScreenshots?limit=50")["data"]:
                states.append((sc["attributes"]["fileName"], (sc["attributes"].get("assetDeliveryState") or {}).get("state")))
        if all(s == "COMPLETE" for _, s in states):
            print("スクショの処理が終わりました:", len(states), "枚")
            return
        if any(s == "FAILED" for _, s in states):
            raise SystemExit(f"スクショが受け付けられませんでした: {states}")
        time.sleep(5)
    print("まだ処理中:", states)


def attach_build(num):
    v = version()
    q = {"filter[app]": APP, "filter[version]": str(num), "filter[preReleaseVersion.version]": v["attributes"]["versionString"]}
    bs = get("builds?" + urllib.parse.urlencode(q))["data"]
    if not bs:
        raise SystemExit(f"ビルド {num}（版 {v['attributes']['versionString']}）が見つかりません")
    if bs[0]["attributes"]["processingState"] != "VALID":
        raise SystemExit(f"ビルド {num} はまだ使えません（{bs[0]['attributes']['processingState']}）")
    call("PATCH", f"appStoreVersions/{v['id']}/relationships/build", {"data": {"type": "builds", "id": bs[0]["id"]}})
    print("ビルドを付けました:", v["attributes"]["versionString"], num)


def draft():
    """まだ出していない下書きの提出。なければ作る（画面の「審査用に追加」と同じ。これだけでは審査に出ない）"""
    q = urllib.parse.urlencode({"filter[app]": APP, "filter[platform]": "IOS", "filter[state]": "READY_FOR_REVIEW"})
    have = get("reviewSubmissions?" + q)["data"]
    if have:
        return have[0]
    return call("POST", "reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
                "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})["data"]


def add_item(sub, v):
    """下書きに版を入れる。足りないものがあると断られるので、その理由を返す"""
    items = get(f"reviewSubmissions/{sub['id']}/items?include=appStoreVersion")["data"]
    if any(((it.get("relationships") or {}).get("appStoreVersion", {}).get("data") or {}).get("id") == v["id"] for it in items):
        return []
    st, d = req("POST", "reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub["id"]}},
        "appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}})
    if st < 300:
        return []
    out = []
    for e in d.get("errors", [d]):
        out.append(f"{e.get('title', '')} {e.get('detail', '')}".strip())
        for where, errs in ((e.get("meta") or {}).get("associatedErrors") or {}).items():
            for x in errs:
                out.append(f"  - {where.split('/')[2] if where.count('/') > 2 else where}: {x.get('detail') or x.get('title')}")
    return out


def check():
    v = version()
    errs = add_item(draft(), v)
    if errs:
        print("まだ審査に出せません。足りないもの:")
        print("\n".join(errs))
    else:
        print("審査に出せる状態です（下書きの提出に入りました。まだ出していません）")


def submit():
    v = version()
    sub = draft()
    errs = add_item(sub, v)
    if errs:
        raise SystemExit("審査に出せませんでした。足りないもの:\n" + "\n".join(errs))
    call("PATCH", f"reviewSubmissions/{sub['id']}", {"data": {"type": "reviewSubmissions", "id": sub["id"], "attributes": {"submitted": True}}})
    print("審査に出しました:", v["attributes"]["versionString"])


def testflight():
    """iPhone の TestFlight アプリで試せるようにする。
    内部テストのグループ「自分のテスト」（届いたビルドをすべて自動で配る）を作り、テスターを入れる。
    テスターは、App Store Connect のアカウントの持ち主（本人）。内部テストのテスターは、App Store Connect の
    利用者と同じアドレスで登録する決まりなので、持ち主のアドレスを API で読んでそのまま渡す（画面には出さない）。
    （ほかのアプリのテスターの登録を、このグループに移すのは「Tester(s) cannot be assigned」で断られた）
    入れると、Apple から本人に TestFlight の招待のメールが届く。"""
    gs = get(f"apps/{APP}/betaGroups?limit=20")["data"]
    g = next((x for x in gs if x["attributes"].get("isInternalGroup")), None)
    if not g:
        g = call("POST", "betaGroups", {"data": {"type": "betaGroups",
                 "attributes": {"name": "自分のテスト", "isInternalGroup": True, "hasAccessToAllBuilds": True},
                 "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})["data"]
        print("内部テストのグループを作りました:", g["attributes"]["name"])
    have = get(f"betaGroups/{g['id']}/betaTesters?limit=50")["data"]
    if have:
        print(f"グループ「{g['attributes']['name']}」のテスター: {len(have)}人（もう入っています）")
        return
    users = get("users?limit=50&fields[users]=username,firstName,lastName,roles")["data"]
    holder = next((u for u in users if "ACCOUNT_HOLDER" in (u["attributes"].get("roles") or [])), None)
    if not holder:
        raise SystemExit("App Store Connect のアカウントの持ち主が見つかりません")
    a = holder["attributes"]
    st, d = req("POST", "betaTesters", {"data": {"type": "betaTesters",
                "attributes": {"email": a["username"], "firstName": a.get("firstName") or "", "lastName": a.get("lastName") or ""},
                "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": g["id"]}]}}}})
    if st >= 300:
        why = "; ".join(f"{e.get('code')} {e.get('detail') or e.get('title')}" for e in d.get("errors", []))
        raise SystemExit(f"テスターを入れられませんでした（{st}）: " + why.replace(a["username"], "（本人のアドレス）"))
    print(f"グループ「{g['attributes']['name']}」に本人をテスターとして入れました（Apple から招待のメールが届きます）")


def show():
    v = get(f"apps/{APP}/appStoreVersions?filter[platform]=IOS&limit=1")["data"][0]  # いちばん新しい版
    print("版:", v["attributes"]["versionString"], v["attributes"]["appStoreState"])
    for l in get(f"appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"]:
        a = l["attributes"]
        sets = get(f"appStoreVersionLocalizations/{l['id']}/appScreenshotSets")["data"]
        n = {s["attributes"]["screenshotDisplayType"]: len(get(f"appScreenshotSets/{s['id']}/appScreenshots?limit=50")["data"]) for s in sets}
        print(f"  {a['locale']}: キーワード「{a.get('keywords')}」")
        print(f"      新機能「{(a.get('whatsNew') or '').replace(chr(10), ' / ')}」 スクショ {n}")
    for i in get(f"apps/{APP}/appInfos")["data"]:
        for l in get(f"appInfos/{i['id']}/appInfoLocalizations")["data"]:
            print(f"  アプリ情報（{i['attributes']['state']}）{l['attributes']['locale']}: 名前「{l['attributes'].get('name')}」 サブタイトル「{l['attributes'].get('subtitle')}」")
    b = get(f"appStoreVersions/{v['id']}/build").get("data")
    print("ビルド:", b["attributes"]["version"] if b else "なし")
    q = urllib.parse.urlencode({"filter[app]": APP, "filter[platform]": "IOS"})
    for r in get("reviewSubmissions?" + q)["data"][:3]:
        print("提出:", r["attributes"].get("state"), (r["attributes"].get("submittedDate") or "")[:16])


if __name__ == "__main__":
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass
    KEY = t.load_asc()
    args = sys.argv[1:]
    if "--apply" in args:
        apply()
    elif "--shots" in args:
        shots()
    elif "--build" in args:
        attach_build(args[args.index("--build") + 1])
    elif "--check" in args:
        check()
    elif "--submit" in args:
        submit()
    elif "--testflight" in args:
        testflight()
    show()
