# To Do集中時計の iPhone 版を、GitHub の Mac で作って App Store Connect に上げる（.github/workflows/ios.yml）。
# Windows で動かす。Mac は要らない。
#
#   python tools/ios.py --secrets            … Apple の API キー（~/.asc。画面には出さない）を、このリポジトリの
#                                               GitHub の Secrets に入れる（最初の1回だけ）
#   python tools/ios.py --run                … GitHub の Mac で、作れるかだけ試す（convert。Apple の鍵は使わない）
#   python tools/ios.py --run upload         … 署名して App Store Connect に上げる
#   python tools/ios.py --run upload --intel … 同じことを Intel の Mac で（Apple のチップの Mac が混んでいて始まらないとき）
#   python tools/ios.py --status [--wait]    … 最近の実行の結果（--wait は終わるまで待つ）
#   python tools/ios.py --logs               … いちばん新しい実行の記録を build/ios-logs/ に取ってくる
#   python tools/ios.py --builds             … App Store Connect に届いたビルド
#
# Apple の API キーは、アルゴリズムチェッカーの tools/ios_upload.py --setup で ~/.asc に入れたものを使う。
# Claude は ~/.asc の中身を読まない（読むとキーが会話に入ってしまう）。このファイルもキーを画面に出さない。
import base64, io, json, os, re, shutil, subprocess, sys, time, zipfile
import urllib.error, urllib.parse, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_ID = "6803372337"                      # App Store Connect の To Do集中時計
BUNDLE_ID = "com.yoshihama.todofishclock"
WORKFLOW = "ios.yml"
ASC_CONF = os.path.join(os.path.expanduser("~"), ".asc", "asc.json")
UA = "todo-focus-clock-ios"


class Err(Exception):
    pass


def b64url(b):
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    # 記録のダウンロードは別のサーバーへ飛ばされる。そこへ GitHub のサインインを持って行かないよう、自分で追いかける
    def redirect_request(self, *a, **k):
        return None


def http(method, url, headers, data=None, follow=True):
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    opener = urllib.request.build_opener() if follow else urllib.request.build_opener(_NoRedirect)
    try:
        with opener.open(req, timeout=300) as r:
            return r.status, r.read(), dict(r.headers)
    except urllib.error.HTTPError as e:
        return e.code, e.read(), dict(e.headers)
    except urllib.error.URLError as e:
        raise Err(f"つながりませんでした: {url.split('?')[0]}（{e.reason}）")


# ---------- App Store Connect ----------
def load_asc():
    if not os.path.exists(ASC_CONF):
        sys.exit("Apple の API キーがありません（アルゴリズムチェッカーの python tools/ios_upload.py --setup で入れたもの）")
    c = json.load(open(ASC_CONF, encoding="utf-8"))
    return c["key_id"], c["issuer_id"], open(c["p8"], encoding="utf-8").read()


def asc_token(key_id, issuer, p8):
    # App Store Connect の API に入るための札（ES256 の JWT。20分まで有効なので10分にする）
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature
    key = serialization.load_pem_private_key(p8.encode(), password=None)
    now = int(time.time())
    head = b64url(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}, separators=(",", ":")).encode())
    body = b64url(json.dumps({"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
                             separators=(",", ":")).encode())
    r, s = decode_dss_signature(key.sign(f"{head}.{body}".encode(), ec.ECDSA(hashes.SHA256())))
    return f"{head}.{body}.{b64url(r.to_bytes(32, 'big') + s.to_bytes(32, 'big'))}"


def asc(path, key):
    st, raw, _ = http("GET", "https://api.appstoreconnect.apple.com/v1/" + path,
                      {"Authorization": "Bearer " + asc_token(*key), "Accept": "application/json", "User-Agent": UA})
    if st != 200:
        hint = "（キーか Issuer ID が違うか、キーが取り消されています）" if st == 401 else ""
        raise Err(f"App Store Connect から断られました: {path.split('?')[0]} → {st}{hint}\n"
                  + raw.decode("utf-8", "replace")[:800])
    return json.loads(raw)


# ---------- GitHub ----------
def repo():
    url = subprocess.run(["git", "-C", ROOT, "remote", "get-url", "origin"], capture_output=True, text=True).stdout.strip()
    m = re.search(r"github\.com[/:]([^/]+)/([^/]+?)(?:\.git)?$", url)
    if not m:
        sys.exit(f"GitHub のリポジトリが分かりません（origin: {url or 'なし'}）")
    return m.group(1), m.group(2)


_TOKEN = []


def gh_token():
    # git push のときに Git Credential Manager が覚えたサインインを借りる（画面には出さない）
    if not _TOKEN:
        r = subprocess.run(["git", "credential", "fill"], input="protocol=https\nhost=github.com\n\n",
                           capture_output=True, text=True, timeout=600)
        tok = next((l[9:] for l in r.stdout.splitlines() if l.startswith("password=")), "")
        if not tok:
            sys.exit("GitHub のサインインが見つかりませんでした（一度 git push が通っていれば、git が覚えています）")
        _TOKEN.append(tok)
    return _TOKEN[0]


def gh(method, path, body=None, follow=True):
    o, r = repo()
    hdr = {"Authorization": "Bearer " + gh_token(), "Accept": "application/vnd.github+json",
           "X-GitHub-Api-Version": "2022-11-28", "User-Agent": UA}
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        hdr["Content-Type"] = "application/json"
    st, raw, h = http(method, f"https://api.github.com/repos/{o}/{r}/{path}", hdr, data, follow)
    if st >= 400:
        raise Err(f"GitHub から断られました: {method} {path.split('?')[0]} → {st}\n" + raw.decode("utf-8", "replace")[:800])
    return st, raw, h


def set_secrets():
    # GitHub の決まりどおり、リポジトリの公開鍵で閉じた箱（sealed box）にしてから送る
    from nacl import encoding, public
    key_id, issuer, p8 = load_asc()
    values = {"ASC_KEY_ID": key_id, "ASC_ISSUER_ID": issuer, "ASC_KEY_P8": p8}
    _, raw, _ = gh("GET", "actions/secrets/public-key")
    pk = json.loads(raw)
    box = public.SealedBox(public.PublicKey(pk["key"].encode(), encoding.Base64Encoder()))
    for name, value in values.items():
        enc = base64.b64encode(box.encrypt(value.encode())).decode()
        gh("PUT", f"actions/secrets/{name}", {"encrypted_value": enc, "key_id": pk["key_id"]})
    _, raw, _ = gh("GET", "actions/secrets?per_page=100")
    have = {s["name"] for s in json.loads(raw).get("secrets", [])}
    miss = [n for n in values if n not in have]
    if miss:
        raise Err("GitHub の Secrets に入っていません: " + ", ".join(miss))
    print("GitHub の Secrets に Apple の API キーを入れました（ASC_KEY_ID・ASC_ISSUER_ID・ASC_KEY_P8）")


def runs(n=3):
    _, raw, _ = gh("GET", f"actions/workflows/{WORKFLOW}/runs?per_page={n}")
    return json.loads(raw).get("workflow_runs", [])


def show(r):
    done = r["status"] == "completed"
    word = {"success": "成功", "failure": "失敗", "cancelled": "取り消し"}.get(r.get("conclusion"), r.get("conclusion") or "") if done else "実行中"
    print(f"#{r['run_number']}（{r['head_branch']}）{word}  {r['created_at']}  {r['html_url']}")


def current_branch():
    return subprocess.run(["git", "-C", ROOT, "rev-parse", "--abbrev-ref", "HEAD"], capture_output=True, text=True).stdout.strip()


def run(mode, ref, runner="macos-26"):
    try:
        _, raw, _ = gh("GET", f"git/ref/heads/{ref}")
    except Err:
        sys.exit(f"GitHub にブランチ {ref} がありません。先に git push してください")
    remote = json.loads(raw)["object"]["sha"]
    local = subprocess.run(["git", "-C", ROOT, "rev-parse", ref], capture_output=True, text=True).stdout.strip()
    if local and local != remote:
        print(f"注意: GitHub の {ref} は手元と違います（GitHub にあるほうで作ります。手元の変更は git push してから）")
    before = max([r["run_number"] for r in runs(5)] or [0])
    gh("POST", f"actions/workflows/{WORKFLOW}/dispatches", {"ref": ref, "inputs": {"mode": mode, "runner": runner}})
    print(f"GitHub の Mac（{runner}）で「{mode}」を頼みました（{ref}）。10分ほどかかります", flush=True)
    for _ in range(30):  # 実行が一覧に出るまで少し待つ
        time.sleep(2)
        new = [r for r in runs(5) if r["run_number"] > before]
        if new:
            show(new[-1])
            return
    print("実行がまだ一覧に出ていません。少しあとで --status で確かめてください")


def status(wait=False):
    rs = runs()
    if wait and rs:
        end = time.time() + 45 * 60
        while rs[0]["status"] != "completed" and time.time() < end:
            time.sleep(30)
            rs = runs()
    for r in rs:
        show(r)
    if not rs:
        print("まだ一度も動かしていません")


def fetch(path, out):
    st, raw, h = gh("GET", path, follow=False)
    if st in (301, 302, 303, 307, 308):
        raw = urllib.request.urlopen(h.get("Location") or h.get("location"), timeout=300).read()
    os.makedirs(out, exist_ok=True)
    zipfile.ZipFile(io.BytesIO(raw)).extractall(out)


def logs():
    rs = runs(1)
    if not rs:
        sys.exit("まだ一度も動かしていません")
    r = rs[0]
    out = os.path.join(ROOT, "build", "ios-logs", str(r["run_number"]))
    shutil.rmtree(out, ignore_errors=True)
    fetch(f"actions/runs/{r['id']}/logs", os.path.join(out, "jobs"))
    _, raw, _ = gh("GET", f"actions/runs/{r['id']}/artifacts")
    for a in json.loads(raw).get("artifacts", []):
        fetch(f"actions/artifacts/{a['id']}/zip", os.path.join(out, a["name"]))
    show(r)
    print("記録を取ってきました:", out)


def builds():
    key = load_asc()
    q = {"filter[app]": APP_ID, "sort": "-uploadedDate", "limit": "5",
         "fields[builds]": "version,uploadedDate,processingState,expired,preReleaseVersion",
         "include": "preReleaseVersion", "fields[preReleaseVersions]": "version"}
    d = asc("builds?" + urllib.parse.urlencode(q), key)
    pre = {i["id"]: i["attributes"]["version"] for i in d.get("included", []) if i["type"] == "preReleaseVersions"}
    state = {"PROCESSING": "処理中", "VALID": "使える", "INVALID": "はじかれた", "FAILED": "失敗"}
    for b in d.get("data", []):
        rel = (b.get("relationships", {}).get("preReleaseVersion", {}) or {}).get("data") or {}
        at = b["attributes"]
        print(f"版 {pre.get(rel.get('id'), '?')}（ビルド {at['version']}）"
              f"{state.get(at['processingState'], at['processingState'])}  {at['uploadedDate']}")
    if not d.get("data"):
        print("App Store Connect には、まだビルドが届いていません")


def main():
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass
    args = sys.argv[1:]
    try:
        if "--secrets" in args:
            set_secrets()
        elif "--run" in args:
            i = args.index("--run")
            mode = args[i + 1] if i + 1 < len(args) and args[i + 1] in ("convert", "upload") else "convert"
            # --intel … Apple のチップの Mac が混んでいて始まらないときに、Intel の Mac で作る
            run(mode, current_branch() or "main", "macos-26-intel" if "--intel" in args else "macos-26")
        elif "--status" in args:
            status("--wait" in args)
        elif "--logs" in args:
            logs()
        elif "--builds" in args:
            builds()
        else:
            print(__doc__ or open(__file__, encoding="utf-8").read().split("import ")[0])
    except Err as e:
        sys.exit(str(e))


if __name__ == "__main__":
    main()
