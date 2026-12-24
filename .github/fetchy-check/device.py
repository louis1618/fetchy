"""Drives the released, unmodified app on an emulator through its own share screen.

Reads the outcome from the app's own database. No cookies, no accounts.
usage: device.py OUTDIR LINK_SET
"""
import json, re, shlex, subprocess, sys, time
from pathlib import Path
import xml.etree.ElementTree as ET

OUT = Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)
PKG = 'com.luverse.fetchy'
DONE = {'completed', 'failed', 'canceled'}
W3 = 'https://www.w3schools.com/html/'
SETS = {
    'files': [('direct-video', W3 + 'mov_bbb.mp4'), ('direct-image', W3 + 'pic_trulli.jpg')],
    'x': [('x-video', 'https://x.com/perrypumas/status/1065692031626829824'), ('x-photos', 'https://x.com/perrypumas/status/894001459754180609')],
    'instagram': [('ig-reel', 'https://www.instagram.com/reel/DaupWjVARQ_/'), ('ig-photo', 'https://www.instagram.com/p/BoHk1haB5tM/')],
    'engine': [('youtube-video', 'https://www.youtube.com/watch?v=jNQXAC9IVRw'), ('streamable', 'https://streamable.com/dnd1')],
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


def ui():
    sh('rm -f /sdcard/ui.xml; uiautomator dump --compressed /sdcard/ui.xml', 25)
    raw = sh('cat /sdcard/ui.xml')
    try:
        root = ET.fromstring(raw[raw.index('<?xml'):])
    except (ValueError, ET.ParseError):
        return []
    rows = []
    for n in root.iter('node'):
        text = (n.get('text') or n.get('content-desc') or '').strip()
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
    if b := find(rows, 'Allow', '허용', 'While using'):
        tap(b)
        return True


def media(job, case):
    name = job.get('fileName')
    path = sh(f"find /data/data/{PKG} /data/media/0/Android/media/{PKG} /data/media/0/Android/data/{PKG} -type f -name {shlex.quote(name)} 2>/dev/null | head -1").strip()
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
    sh('am force-stop ' + PKG) if case.startswith('cold-') else None
    start = time.time()
    sh(f"am start -W -n {PKG}/.ShareActivity -a android.intent.action.SEND -t text/plain --es android.intent.extra.TEXT {shlex.quote(url)}")
    row = {'id': case, 'url': url, 'step': 'analysis', 'ok': False}
    texts = []
    while time.time() - start < 75:
        rows = ui()
        if dialogs(rows):
            continue
        texts = [r['text'].replace('\n', ' / ')[:90] for r in rows if r['pkg'] == PKG] or texts
        if b := find(rows, '저장하기'):
            row.update(step='enqueue', analysis_s=round(time.time() - start, 1))
            shot(case + '-choices')
            tap(b)
            break
        if any(t.startswith('다시 시도') for t in texts) and '확인하고 있어요' not in ' '.join(texts) and '지연' not in ' '.join(texts):
            row['screen'] = texts
            shot(case + '-failed')
            sh('input keyevent BACK')
            row['log'] = logs()
            return row
        time.sleep(1)
    else:
        row['screen'] = texts
        shot(case + '-stuck')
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
    row['log'] = logs()
    return row


def logs():
    pid = sh('pidof ' + PKG).strip().split(' ')[0]
    text = adb('logcat', '-d', '-v', 'time')
    keep = [l for l in text.splitlines() if re.search(r'Fetchy|AndroidRuntime|FATAL|youtubedl|avc: +denied.*fetchy|linker|libpython', l) and (not pid or pid in l or 'Fetchy' in l or 'fetchy' in l)]
    return [re.sub(r'https?://\S+', '[URL]', l)[:260] for l in keep][-25:]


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
        if find(rows, '홈', '링크'):
            break
        time.sleep(2)
    shot('home')
    print('home', [r['text'][:40] for r in ui()][:14], flush=True)
    sh('input keyevent HOME')
    results = []
    for case, url in SETS[sys.argv[2]]:
        r = one(case, url)
        results.append(r)
        print('DEV ' + json.dumps(r, ensure_ascii=False), flush=True)
        (OUT / 'device.json').write_text(json.dumps(results, ensure_ascii=False, indent=1))
    print('settings', json.dumps({k: v for s in records('settings') for k, v in s.items()}, ensure_ascii=False))
    print('engine-files', sh(f'ls -la /data/data/{PKG}/no_backup /data/data/{PKG}/no_backup/youtubedl-android /data/data/{PKG}/no_backup/youtubedl-android/yt-dlp')[:1500])
    (OUT / 'logcat.txt').write_text('\n'.join(logs()))


main()
