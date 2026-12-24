"""Drives a built app on an emulator through its own share screen.

Reads the outcome from the app's own database. No cookies, no accounts.
usage: device.py OUTDIR LINK_SET APK
"""
import json, os, re, shlex, subprocess, sys, time
from pathlib import Path
import xml.etree.ElementTree as ET

OUT = Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)
PKG = 'com.luverse.fetchy'
DONE = {'completed', 'failed', 'canceled'}
W3 = 'https://www.w3schools.com/html/'
SETS = {
    'social': [('tiktok-video', 'https://www.tiktok.com/@memezar/video/7449708266168274208'), ('facebook-reel', 'https://www.facebook.com/reel/1195289147628387'),
               ('pinterest-photo', 'https://www.pinterest.com/pin/858146903966145189/'), ('bluesky-photo', 'https://bsky.app/profile/bsky.app/post/3kh5rarr3gn2n'),
               ('linkedin-video', 'https://www.linkedin.com/posts/the-mathworks_2_what-is-mathworks-cloud-center-activity-7151241570371948544-4Gu7'),
               ('naver-tv', 'https://tv.naver.com/v/67838091')],
    'posts': [('threads-photos', 'https://www.threads.com/@zuck/post/DhD-7YKEjlC'), ('threads-video', 'https://www.threads.com/@zuck/post/Dgps-VkkfXs'),
              ('naver-blog', 'https://m.blog.naver.com/naverofficial/224499872449'), ('naver-cafe', 'https://cafe.naver.com/joonggonara/1140019999'),
              ('reddit-video', 'https://www.reddit.com/r/videos/comments/6rrwyj/that_small_heart_attack/'), ('reddit-gallery', 'https://www.reddit.com/gallery/hrrh23'),
              ('telegram-photo', 'https://t.me/telegram/458'), ('imgur', 'https://imgur.com/A61SaA1'), ('rumble', 'https://rumble.com/vdmum1-moose-the-dog-helps-girls-dig-a-snow-fort.html')],
    # The sign-in pages are opened first, without signing in.
    'login': [('x-video', 'https://x.com/perrypumas/status/1065692031626829824'), ('ig-reel', 'https://www.instagram.com/reel/DaupWjVARQ_/'),
                        ('ig-photo', 'https://www.instagram.com/p/BoHk1haB5tM/'), ('tiktok-video', 'https://www.tiktok.com/@memezar/video/7449708266168274208'),
                        ('facebook-reel', 'https://www.facebook.com/reel/1195289147628387')],
    'files': [('direct-video', W3 + 'mov_bbb.mp4'), ('direct-image', W3 + 'pic_trulli.jpg')],
    'x': [('x-video', 'https://x.com/perrypumas/status/1065692031626829824'), ('x-photos', 'https://x.com/perrypumas/status/894001459754180609'),
          ('x-gif', 'https://x.com/GrimboGrim/status/1839019491835129889'), ('x-mixed-video2', 'https://x.com/carrotsprout_/status/1577924293023133696/video/2')],
    'instagram': [('ig-reel', 'https://www.instagram.com/reel/DaupWjVARQ_/'), ('ig-photo', 'https://www.instagram.com/p/BoHk1haB5tM/'),
                  ('ig-share', 'https://www.instagram.com/share/reel/BARSSL4rTu')],
    'engine': [('youtube-video', 'https://www.youtube.com/watch?v=jNQXAC9IVRw'), ('youtube-long', 'https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
               ('youtube-short', 'https://www.youtube.com/shorts/tPEE9ZwTmy0'), ('streamable', 'https://streamable.com/dnd1')],
    'basic': [
        ('direct-video', W3 + 'mov_bbb.mp4'),
        ('direct-image', W3 + 'pic_trulli.jpg'),
        ('youtube-video', 'https://www.youtube.com/watch?v=jNQXAC9IVRw'),
        ('x-video', 'https://x.com/perrypumas/status/1065692031626829824'),
        ('x-photos', 'https://x.com/perrypumas/status/894001459754180609'),
        ('ig-reel', 'https://www.instagram.com/reel/DaupWjVARQ_/'),
        ('ig-photo', 'https://www.instagram.com/p/BoHk1haB5tM/'),
        ('streamable', 'https://streamable.com/dnd1'),
    ],
}


def adb(*args, timeout=60, binary=False):
    try:
        p = subprocess.run(['adb', *args], capture_output=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return b'' if binary else 'TIMEOUT'
    return p.stdout if binary else (p.stdout + p.stderr).decode('utf-8', 'replace')


def sh(cmd, timeout=60):
    return adb('shell', cmd, timeout=timeout)


def shot(name):
    (OUT / f'{name}.png').write_bytes(adb('exec-out', 'screencap', '-p', binary=True))


LAST = {}


def picture(name):
    # Small copy in the log: only public test pages are ever on this screen.
    src = OUT / f'{name}.png'
    p = subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', str(src), '-vf', 'scale=300:-1', '-q:v', '12', '/tmp/s.jpg'], capture_output=True)
    if p.returncode == 0:
        import base64
        print(f'PIC {name} ' + base64.b64encode(Path('/tmp/s.jpg').read_bytes()).decode(), flush=True)


def ui():
    LAST['dump'] = sh('rm -f /sdcard/ui.xml; uiautomator dump --compressed /sdcard/ui.xml', 25).strip()
    raw = sh('cat /sdcard/ui.xml')
    try:
        root = ET.fromstring(raw[raw.index('<?xml'):])
    except (ValueError, ET.ParseError):
        return []
    rows = []
    for n in root.iter('node'):
        text = (n.get('text') or n.get('content-desc') or '').strip()
        if not text and n.get('class') == 'android.widget.EditText':
            text = '[field]'
        b = list(map(int, re.findall(r'\d+', n.get('bounds') or '')))
        if text and len(b) == 4:
            rows.append({'text': text, 'enabled': n.get('enabled') == 'true', 'x': (b[0] + b[2]) // 2, 'y': (b[1] + b[3]) // 2, 'pkg': n.get('package')})
    return rows


def tap(row):
    sh(f"input tap {row['x']} {row['y']}")


def find(rows, *words):
    return next((r for r in rows for w in words if r['text'].startswith(w) and r['enabled']), None)


def records(kind):
    # The app's database, read as root on the test image.
    out = sh(f"sqlite3 /data/data/{PKG}/databases/fetchy.db \"select hex(json) from records where kind='{kind}' order by rowid;\"")
    rows = []
    for line in out.split():
        try:
            rows.append(json.loads(bytes.fromhex(line)))
        except ValueError:
            pass
    return rows


def dialogs(rows):
    if b := next((r for r in rows if r['text'] in ('Allow', '허용')), None):
        tap(b)
        return True


def media(job, case):
    name = job.get('fileName')
    path = sh(f"find /data/data/{PKG} /data/media/0/Android/media/{PKG} /data/media/0/Android/data/{PKG} -type f -name {shlex.quote(re.sub(r'([][*?\\])', r'\\\1', name))} 2>/dev/null | head -1").strip()
    local = Path('/tmp') / f'{case}.bin'
    if not path:
        return {'saved_file': 'not found on disk'}
    adb('pull', path, str(local), timeout=120)
    p = subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'stream=codec_name,width,height', '-of', 'json', str(local)], capture_output=True, text=True)
    size = local.stat().st_size if local.exists() else 0
    local.unlink(missing_ok=True)
    folder = path.rsplit('/', 2)[-2]
    return {'saved_file': f'{folder}/…' + path[-8:], 'size': size, 'streams': [' '.join(str(v) for v in s.values()) for s in json.loads(p.stdout or '{}').get('streams', [])]}


def one(case, url):
    before = {j['id'] for j in records('jobs')}
    adb('logcat', '-c')
    start = time.time()
    started = sh(f"am start -W -n {PKG}/.ShareActivity -a android.intent.action.SEND -t text/plain --es android.intent.extra.TEXT {shlex.quote(url)}")
    row = {'id': case, 'url': url, 'step': 'analysis', 'ok': False}
    row['started'] = ' '.join(started.split())[-160:]
    texts = []
    while time.time() - start < 110:
        rows = ui()
        if dialogs(rows):
            continue
        texts = [r['text'].replace('\n', ' / ')[:90] for r in rows if r['pkg'] == PKG] or texts
        if b := next((r for r in rows if r['enabled'] and re.match(r'(\d+개 )?저장하기', r['text'])), None):
            row.update(step='enqueue', analysis_s=round(time.time() - start, 1))
            shot(case + '-choices')
            tap(b)
            break
        if any(re.match('다시 (시도|해보기)|로그인하고|원본|오류', t) for t in texts) and '확인' not in ' '.join(texts):
            row['screen'] = texts
            shot(case + '-failed')
            picture(case + '-failed')
            sh('input keyevent BACK')
            row['log'] = logs()
            return row
        time.sleep(1)
    else:
        row['screen'] = texts
        row['dump'] = LAST['dump'][-160:]
        row['focus'] = sh('dumpsys activity activities | grep -E "topResumedActivity|ResumedActivity" | head -2').strip()
        shot(case + '-stuck')
        picture(case + '-stuck')
        row['log'] = logs()
        return row
    limit = time.time() + 150
    while time.time() < limit:
        dialogs(ui())
        jobs = [j for j in records('jobs') if j['id'] not in before]
        if jobs:
            row['step'] = 'queue'
            row['jobs'] = [{k: j.get(k) for k in ('state', 'kind', 'progress', 'bytes', 'error', 'errorCode', 'attempts', 'ext')} | {'label': (j.get('selection') or {}).get('label')} for j in jobs]
            if all(j['state'] in DONE for j in jobs):
                break
        time.sleep(2)
    row['total_s'] = round(time.time() - start, 1)
    if jobs and all(j['state'] == 'completed' for j in jobs):
        row.update(ok=True, step='saved', files=[media(j, case) for j in jobs])
    else:
        shot(case + '-end')
        picture(case + '-end')
    row['log'] = logs()
    for line in row['log']:
        if m := re.search(r'FetchySelection frame elapsedMs=(\d+)', line):
            row['analysis_s'] = round(int(m.group(1)) / 1000, 1)
    return row


def step(name, rows=None):
    shot(name)
    picture(name)
    print('SCREEN ' + name, [r['text'].replace('\n', ' / ')[:60] for r in (rows or ui())][:12], flush=True)


def wait_for(*words, limit=25):
    end = time.time() + limit
    while time.time() < end:
        rows = ui()
        if dialogs(rows):
            continue
        if b := next((r for r in rows for w in words if w in r['text']), None):
            return b
        time.sleep(1)


def login_pages():
    for site in ('Instagram', 'X', 'TikTok', 'Facebook', 'YouTube'):
        sh('am force-stop ' + PKG)
        sh(f'am start -W -n {PKG}/.MainActivity')
        for word in ('로그인', site):
            time.sleep(1)
            rows = ui()
            if b := next((r for r in rows if r['text'].split('\n')[0].split(',')[0] == word), None):
                tap(b)
        time.sleep(1)
        if (b := next((r for r in ui() if r['text'] in ('로그인하기', '로그인')), None)) and not wait_for('에 로그인해 주세요', limit=2):
            tap(b)
        opened = wait_for('에 로그인해 주세요') is not None
        time.sleep(8)
        step('login-' + site)
        answer = None
        if b := wait_for('그대로인가요', limit=5):
            tap(b)
            answer = wait_for('안 보여요', '확인했어요')
        print('LOGIN ' + json.dumps({'site': site, 'opened': opened, 'without_account': answer and answer['text'][:60]}, ensure_ascii=False), flush=True)
    sh('am force-stop ' + PKG)


def library():
    sh('am force-stop ' + PKG)
    sh(f'am start -W -n {PKG}/.MainActivity')
    if not (b := wait_for(' 영상')):
        return step('library-empty')
    step('library')
    tap(b)
    if b := wait_for('재생', limit=15):
        tap(b)
        time.sleep(12)
        # Reading the screen takes seconds here, so look once the ten-second clip has ended: position, then length.
        times = [r['text'] for r in ui() if re.fullmatch(r'\d+:\d\d', r['text'])]
        step('playing')
        print('PLAY ' + json.dumps({'clock': times, 'played': bool(times) and '0:00' not in times}), flush=True)


def copied():
    # A link copied inside the app's own field stands in for one copied elsewhere.
    sh('am force-stop ' + PKG)
    sh(f'am start -W -n {PKG}/.MainActivity')
    if b := wait_for('링크 직접 입력'):
        tap(b)
        if b := wait_for('[field]', limit=10):
            tap(b)
        time.sleep(1)
        sh("input text 'https://x.com/carrotsprout_/status/1577924293023133696'")
        time.sleep(1)
        # Hardware shortcuts do not reach this field, so use its own menu: hold, select all, copy.
        if b := wait_for('x.com/carrotsprout_', limit=10):
            sh(f"input swipe {b['x']} {b['y']} {b['x']} {b['y']} 900")
        for words in (('Select all', '전체 선택', '모두 선택'), ('Copy', '복사')):
            if b := wait_for(*words, limit=10):
                print('CLIP tap', b['text'], flush=True)
                tap(b)
                time.sleep(1)
        step('copying')
    sh('am force-stop ' + PKG)
    sh(f'am start -W -n {PKG}/.MainActivity')
    print('COPIED ' + json.dumps({'offered': wait_for('방금 복사한', limit=20) is not None}), flush=True)
    step('copied')


def logs():
    pid = sh('pidof ' + PKG).strip().split(' ')[0]
    text = adb('logcat', '-d', '-v', 'time')
    keep = [l for l in text.splitlines() if 'avc:' not in l and 'AppsList' not in l and 'MediaProvider' not in l and re.search(r'Fetchy(?!$)|AndroidRuntime|FATAL|youtubedl|avc: +denied.*fetchy|linker|libpython', l) and (not pid or pid in l or 'Fetchy' in l or 'fetchy' in l)]
    return [re.sub(r'https?://\S+', '[URL]', l)[:260] for l in keep][-25:]


def block(host):
    import socket
    for address in sorted({a[4][0] for a in socket.getaddrinfo(host, 443)}):
        table = 'ip6tables' if ':' in address else 'iptables'
        print('block', host, sh(f'{table} -I OUTPUT -d {address} -j REJECT; {table} -S OUTPUT | grep -c REJECT').strip(), flush=True)


def main():
    print('start', time.strftime('%X'), flush=True)
    print('device', sh('getprop ro.build.version.sdk; getprop ro.product.cpu.abi').split(), flush=True)
    adb('root'); time.sleep(3); adb('wait-for-device')
    print(adb('install', '-r', sys.argv[3], timeout=240).strip(), flush=True)
    print(sh(f'dumpsys package {PKG} | grep -E "versionName|versionCode"').strip(), flush=True)
    sh(f'am start -W -n {PKG}/.MainActivity')
    for _ in range(25):
        rows = ui()
        if b := find(rows, '시작하기'):
            tap(b); time.sleep(3); break
        if find(rows, '보관함', '링크'):
            break
        time.sleep(2)
    shot('home')
    print('home', [r['text'][:40] for r in ui()][:14], flush=True)
    sh('input keyevent HOME')
    if sys.argv[2] == 'login':
        login_pages()
    results = []
    for n, (case, url) in enumerate(SETS[sys.argv[2]]):
        # Every link starts from a closed app, so one stuck screen cannot spoil the next.
        if n:
            sh('am force-stop ' + PKG); time.sleep(2)
        r = one(case, url)
        results.append(r)
        print('DEV ' + json.dumps(r, ensure_ascii=False), flush=True)
        (OUT / 'device.json').write_text(json.dumps(results, ensure_ascii=False, indent=1))
    # The same direct file twice without closing the app in between.
    if sys.argv[2] == 'files':
        r = one('second-share-open-app', W3 + 'pic_trulli.jpg')
        print('DEV ' + json.dumps(r, ensure_ascii=False), flush=True)
        library()
        copied()
    # Some phones cannot reach the first X lookup. The second one must save the post as well.
    if sys.argv[2] == 'x':
        block('api.fxtwitter.com')
        sh('am force-stop ' + PKG); time.sleep(2)
        r = one('x-first-lookup-blocked', 'https://x.com/i/status/1001551623938805763')
        results.append(r)
        print('DEV ' + json.dumps(r, ensure_ascii=False), flush=True)
    # What the app's own diagnostics recorded, already stripped of links and IDs.
    for f in records('failureLog'):
        print('FAILURE ' + json.dumps({k: v for k, v in f.items() if k != 'id'}, ensure_ascii=False), flush=True)
    if summary := os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(summary, 'a') as out:
            out.write('| 링크 | 결과 | 단계 | 파일 |\n|---|---|---|---|\n')
            for r in results:
                files = '; '.join(', '.join(f.get('streams', [])) or f['saved_file'] for f in r.get('files', []))
                out.write(f"| {r['id']} | {'저장됨' if r['ok'] else '실패'} | {r['step']} | {files} |\n")
    print('settings', json.dumps({k: v for s in records('settings') for k, v in s.items()}, ensure_ascii=False))
    print('engine-files', sh(f'ls -la /data/data/{PKG}/no_backup /data/data/{PKG}/no_backup/youtubedl-android /data/data/{PKG}/no_backup/youtubedl-android/yt-dlp')[:1500])
    (OUT / 'logcat.txt').write_text('\n'.join(logs()))


main()
