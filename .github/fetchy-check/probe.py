"""Runs the bundled engine the way Engine.kt does, on one public post per kind.

A check for a CI runner. No cookies, no accounts; media is verified and then removed.
usage: probe.py GROUP OUT.json
"""
import hashlib, json, os, re, shutil, subprocess, sys, time, urllib.error, urllib.parse, urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
MAIN = ROOT / 'android/app/src/main'
WORK = Path(os.environ.get('RUNNER_TEMP', '/tmp')) / 'fetchy-check'
QJS = os.environ.get('QJS', 'qjs')
LATEST = os.environ.get('LATEST_YTDLP', '')
DALVIK = 'Dalvik/2.1.0 (Linux; U; Android 15; sdk_gphone64_x86_64 Build/AE3A.240806.043)'
IMAGE = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'avif', 'heic'}
AUDIO = {'mp3', 'm4a', 'opus', 'ogg', 'wav', 'flac', 'aac'}
MEDIA = IMAGE | AUDIO | {'mp4', 'webm', 'mkv', 'mov', 'ts', 'avi'}
CAP = 60 * 1024 * 1024


class Fail(Exception):
    def __init__(self, stage, text):
        super().__init__(text)
        self.stage = stage


def ext_of(url):
    return urllib.parse.urlparse(url).path.rsplit('/', 1)[-1].rpartition('.')[2].lower()


def kind_of(ext):
    return 'image' if ext in IMAGE else 'audio' if ext in AUDIO else 'video'


def load_platforms():
    text = (MAIN / 'kotlin/com/luverse/fetchy/MediaPlatforms.kt').read_text()
    rows = []
    for line in text.splitlines():
        if not line.strip().startswith('MediaPlatform("'):
            continue
        label = re.search(r'MediaPlatform\("([^"]+)"', line).group(1)
        lists = [[s.replace('\\\\', '\\').replace('\\$', '$') for s in re.findall(r'"((?:[^"\\]|\\.)*)"', part)]
                 for part in re.findall(r'listOf\(((?:"(?:[^"\\]|\\.)*"(?:, )?)+)\)', line)]
        rows.append((label, lists[0], lists[1], lists[2] if len(lists) > 2 else []))
    return rows


PLATFORMS = load_platforms()


def platform_of(url):
    u = urllib.parse.urlparse(url)
    host = (u.hostname or '').lower()
    for label, hosts, paths, short in PLATFORMS:
        if any(host == h or host.endswith('.' + h) for h in hosts):
            ok = (ext_of(url) in MEDIA or '/stories/' in u.path or (host in short and len(u.path) > 1)
                  or any(re.search(p, u.path, re.I) for p in paths))
            if not ok:
                raise Fail('app-url-rule', f'MediaPlatforms.kt rejects this address: Unsupported {label} post URL')
            return label
    return 'Web page'


def canonical(raw):
    u = urllib.parse.urlparse(raw.strip())
    host = (u.hostname or '').lower()
    q = dict(urllib.parse.parse_qsl(u.query))
    tail = f'?{u.query}' if u.query else ''
    if host in ('youtu.be', 'youtube.com') or host.endswith('.youtube.com'):
        m = re.match(r'^/(?:shorts|live|embed|v)/([^/]+)/?$', u.path)
        vid = u.path.strip('/') if host == 'youtu.be' else q.get('v') if u.path.rstrip('/') == '/watch' else m and m.group(1)
        if vid and re.fullmatch(r'[\w-]{11}', vid):
            return f'https://www.youtube.com/watch?v={vid}'
    if host == 'instagram.com' or host.endswith('.instagram.com'):
        m = re.match(r'^/(?:[^/]+/)?(?:p|reels?|tv)/([\w-]+)/?$', u.path)
        if m and '/stories/' not in u.path and not u.path.startswith('/share/'):
            return f'https://www.instagram.com/p/{m.group(1)}/'
        if u.path.startswith('/share/'):
            # Same regex as PreviewMetadata.kt: its optional first segment also matches "share".
            return f'https://www.instagram.com/p/{m.group(1)}/' if m else raw
    if host in ('x.com', 'twitter.com', 'www.x.com', 'www.twitter.com', 'mobile.twitter.com'):
        m = re.search(r'/status(?:es)?/(\d+)((?:/(?:video|photo)/\d+)?)/?$', u.path)
        if m:
            return f'https://x.com/i/status/{m.group(1)}{m.group(2)}'
    if (host == 'reddit.com' or host.endswith('.reddit.com')) and re.fullmatch(r'/gallery/[A-Za-z0-9]+/?', u.path):
        return f"https://www.reddit.com/comments/{u.path.strip('/').split('/')[1]}/{tail}"
    return raw.strip().split('#')[0]


class NoRedirectAuth(urllib.request.HTTPRedirectHandler):
    max_redirections = 5


OPENER = urllib.request.build_opener(NoRedirectAuth)


def get(url, headers=None, timeout=20):
    h = {'User-Agent': DALVIK, **(headers or {})}
    return OPENER.open(urllib.request.Request(url, headers=h), timeout=timeout)


def text_get(url, headers, timeout, limit=1048576):
    try:
        with get(url, headers, timeout) as r:
            return r.geturl(), r.read(limit).decode('utf-8', 'replace')
    except urllib.error.HTTPError as e:
        raise Fail('metadata', f'HTTP {e.code} from {urllib.parse.urlparse(url).hostname}')
    except Exception as e:
        raise Fail('metadata', f'{type(e).__name__}: {e} from {urllib.parse.urlparse(url).hostname}')


def signature_ok(b, kind):
    image = b[:3] == b'\xff\xd8\xff' or b[:8] == b'\x89PNG\r\n\x1a\n' or b[:4] == b'GIF8' or \
        (b[:4] == b'RIFF' and b[8:12] == b'WEBP') or (b[4:8] == b'ftyp' and b[8:12] in (b'avif', b'heic', b'mif1'))
    media = b[4:8] == b'ftyp' or b[:4] in (b'OggS', b'fLaC', b'\x1a\x45\xdf\xa3') or b[:3] == b'ID3' or \
        (len(b) > 1 and b[0] == 0xff and b[1] & 0xe0 == 0xe0) or (len(b) > 188 and b[0] == 0x47 and b[188] == 0x47) or \
        (b[:4] == b'RIFF' and b[8:12] in (b'WAVE', b'AVI '))
    return image if kind == 'image' else media


def direct(url, headers, path, kind):
    """Engine.direct(): plain HTTP with only the public headers."""
    host = urllib.parse.urlparse(url).hostname
    keep = {k: v for k, v in (headers or {}).items() if k.lower() in ('user-agent', 'referer', 'accept', 'origin')}
    try:
        with get(url, keep) as r, open(path, 'wb') as out:
            ctype = r.headers.get('Content-Type', '')
            total = int(r.headers.get('Content-Length') or 0)
            first = r.read(65536)
            if 'html' in ctype or 'json' in ctype or first.lstrip()[:1] in (b'<', b'{', b'['):
                raise Fail('download', f'Server returned a page instead of media ({ctype}) from {host}')
            if not signature_ok(first, kind):
                raise Fail('download', f'Unrecognized media signature ({ctype}) from {host}')
            n = len(first)
            out.write(first)
            while n < CAP and (b := r.read(262144)):
                out.write(b)
                n += len(b)
            return {'transport': 'http', 'bytes': n, 'capped': n >= CAP and n < total, 'total': total}
    except urllib.error.HTTPError as e:
        raise Fail('download', f'HTTP {e.code} from {host}')
    except (OSError, ValueError) as e:
        raise Fail('download', f'{type(e).__name__}: {e} from {host}')


def ytdlp(args, timeout, latest=False):
    env = {**os.environ, 'PYTHONNOUSERSITE': '1'}
    if latest:
        cmd = [LATEST, '--ignore-config', '--js-runtimes', f'quickjs:{QJS}']
    else:
        cmd = [sys.executable, str(MAIN / 'assets/yt-dlp'), '--ignore-config', '--no-update', '--cache-dir', str(WORK / 'cache'),
               '--plugin-dirs', str(WORK / 'plugins'), '--js-runtimes', f'quickjs:{QJS}']
    try:
        p = subprocess.run(cmd + args, capture_output=True, text=True, timeout=timeout, env=env)
    except subprocess.TimeoutExpired:
        raise Fail('timeout', f'timed out after {timeout}s')
    err = [l for l in p.stderr.splitlines() if l.startswith('ERROR:')]
    warn = [l for l in p.stderr.splitlines() if l.startswith('WARNING:')]
    return p.returncode, p.stdout, (err[-1] if err else ''), warn


def streams(f):
    v, a, ext = f.get('vcodec'), f.get('acodec'), f.get('ext', '')
    video = v != 'none' if v else ext in ('mp4', 'webm', 'mkv', 'mov', 'ts', 'avi') and (f.get('height') or 0) > 0
    audio = a != 'none' if a else (f.get('abr') or 0) > 0 or (v == 'none' and ext in AUDIO)
    return video, audio


def parse(root, platform):
    """Engine.parseExtractedMedia(), reduced to what selects and downloads one item."""
    assets = []
    for i, e in enumerate(root.get('entries') or [root]):
        if not e:
            continue
        fs, raw = [], e.get('formats') or []
        audios = [f for f in raw if streams(f) == (False, True) and not f.get('has_drm')]
        best = max(audios, key=lambda f: f.get('abr') or 0, default=None)
        for f in raw:
            if f.get('has_drm') or not f.get('format_id'):
                continue
            if e.get('fetchy_original_image') and f['format_id'] == 'fetchy-image':
                fs.append({'id': 'fetchy-image', 'kind': 'image', 'ext': f['ext'], 'url': f['url'], 'height': f.get('height') or 0,
                           'headers': f.get('http_headers') or e.get('http_headers') or {}})
                continue
            v, a = streams(f)
            if not (v or a) or not re.fullmatch(r'[\w.-]+', f['format_id']):
                continue
            merge = v and f.get('acodec') == 'none' and best is not None
            plain = platform not in ('YouTube', 'TikTok') and f.get('protocol') in ('http', 'https') and f.get('ext') in MEDIA \
                and not f.get('cookies') and not merge
            fs.append({'id': f['format_id'], 'kind': 'video' if v else 'audio', 'ext': f.get('ext'), 'height': f.get('height') or 0,
                       'selector': f"{f['format_id']}+{best['format_id']}" if merge else f['format_id'], 'merge': merge,
                       'url': f['url'] if plain else None, 'headers': f.get('http_headers') or {}, 'has_audio': a})
        if not fs and not raw and e.get('url') and (e.get('ext') or ext_of(e['url'])) in MEDIA:
            ext = e.get('ext') or ext_of(e['url'])
            fs.append({'id': 'direct', 'kind': kind_of(ext), 'ext': ext, 'url': e['url'], 'height': 0, 'headers': e.get('http_headers') or {}})
        if fs:
            assets.append({'id': str(e.get('id')), 'index': e.get('playlist_index') or i + 1 if root.get('entries') else 0, 'formats': fs,
                           'kind': fs[0]['kind'], 'subs': e.get('subtitles') or {}, 'auto': e.get('automatic_captions') or {},
                           'live': e.get('is_live')})
    if not assets:
        raw = [{k: f.get(k) for k in ('format_id', 'ext', 'vcodec', 'acodec', 'height', 'protocol')} for e in root.get('entries') or [root] if e for f in e.get('formats') or []]
        raise Fail('analyze', 'No supported original media formats (extractor returned %s; %d raw formats: %s)' % (
            root.get('extractor_key') or '?', len(raw), json.dumps(raw[:3])))
    return assets


def analyze_x(url):
    status = re.search(r'/status(?:es)?/(\d+)', url).group(1)
    _, body = text_get(f'https://api.fxtwitter.com/i/status/{status}', {'Accept': 'application/json', 'User-Agent': 'Fetchy/1.0'}, 5)
    root = json.loads(body)
    if root.get('code') != 200:
        raise Fail('metadata', f"X metadata is unavailable ({root.get('code')} {root.get('message')})")
    items = ((root['tweet'].get('media') or {}).get('all')) or []
    assets = []
    for n, item in enumerate(items):
        fs = []
        if item['type'] == 'photo':
            u = urllib.parse.urlparse(item['url'])
            if u.hostname == 'pbs.twimg.com' and u.path.startswith('/media/'):
                fs.append({'id': 'original', 'kind': 'image', 'ext': ext_of(item['url']), 'url': item['url'], 'height': item.get('height') or 0})
        elif item['type'] in ('video', 'gif'):
            urls = {v['url'] for k in ('formats', 'variants') for v in item.get(k) or []
                    if 'mp4' in (v.get('container'), ) or v.get('content_type') == 'video/mp4'} or {item.get('url', '')}
            for v in urls:
                if urllib.parse.urlparse(v).hostname == 'video.twimg.com' and ext_of(v) == 'mp4':
                    m = re.search(r'/vid/(?:[\w-]+/)?(\d+)x(\d+)/', v)
                    fs.append({'id': 'mp4', 'kind': 'video', 'ext': 'mp4', 'url': v, 'height': int(m.group(2)) if m else 0, 'has_audio': item['type'] == 'video'})
        if fs:
            assets.append({'id': f'x-{n}', 'kind': fs[0]['kind'], 'type': item['type'], 'formats': fs, 'index': 0})
    if not assets:
        raise Fail('metadata', 'No supported X media')
    return assets


def analyze_instagram(url):
    code = urllib.parse.urlparse(url).path.strip('/').split('/')[1]
    final, html = text_get(f'https://www.instagram.com/p/{code}/embed/', {'User-Agent': 'Mozilla/5.0'}, 3)
    if urllib.parse.urlparse(final).path.startswith('/accounts/login'):
        raise Fail('metadata', 'Instagram embed redirected to login')
    m = re.search(r'"contextJSON"\s*:\s*("(?:[^"\\]|\\.)*")', html)
    if not m:
        raise Fail('metadata', f'Instagram embed has no media data (page {len(html)} chars)')
    ctx = json.loads(json.loads(m.group(1)))
    media = (ctx.get('gql_data') or {}).get('shortcode_media')
    if not media:
        raise Fail('metadata', 'Instagram embed has contextJSON but no gql_data.shortcode_media')
    edges = (media.get('edge_sidecar_to_children') or {}).get('edges')
    assets = []
    for n, node in enumerate([x['node'] for x in edges] if edges else [media]):
        if node.get('is_video'):
            f = {'id': 'embed-original', 'kind': 'video', 'ext': 'mp4', 'url': node['video_url'], 'has_audio': True}
        else:
            f = {'id': 'original', 'kind': 'image', 'ext': ext_of(node['display_url']), 'url': node['display_url']}
        host = urllib.parse.urlparse(f['url']).hostname or ''
        allowed = r'instagram\.[a-z0-9-]+\.fna\.fbcdn\.net' if f['kind'] == 'image' else r'(?:.*\.cdninstagram\.com|instagram\.[a-z0-9-]+\.fna\.fbcdn\.net)'
        if not re.fullmatch(allowed, host):
            raise Fail('app-host-rule', f"Engine.kt refuses the {f['kind']} host {host}")
        f.update(height=0, headers={'Referer': 'https://www.instagram.com/'})
        assets.append({'id': f'{code}:{n}', 'kind': f['kind'], 'formats': [f], 'index': n + 1 if edges else 0})
    return assets


def is_playlist(url):
    u = urllib.parse.urlparse(url)
    if (u.hostname or '').endswith('youtube.com') or u.hostname == 'youtu.be':
        return False
    return not (re.match(r'^/stories/(?!highlights/)', u.path) and re.search(r'/\d+/?$', u.path))


def extract(url, x_post=False, api=''):
    args = ['--socket-timeout', '8', '--retries', '1', '--extractor-retries', '0', '--dump-single-json', '--skip-download']
    if not x_post:
        args.append('--ignore-no-formats-error')
    args += ['--yes-playlist', '--playlist-end', '100'] if is_playlist(url) else ['--no-playlist']
    if api:
        args += ['--extractor-args', f'twitter:api={api}']
    try:
        code, out, err, warn = ytdlp(args + [url], 30)
    except Fail as e:
        raise Fail('analyze', f'yt-dlp analysis {e} (the app stops at 30s)')
    if out.strip() == 'null':
        raise Fail('analyze', 'the extractor returned nothing: ' + ' | '.join(warn[-2:]))
    if code or not out.strip():
        raise Fail('analyze', err or f'yt-dlp exit {code}: ' + ' | '.join(warn[-2:]))
    return json.loads(out), warn


def analyze(url, notes):
    url = canonical(url)
    platform = platform_of(url)
    if (platform == 'Instagram' and '/share/' in url) or 'v.douyin.com' in url:
        final, _ = text_get(url, {'User-Agent': 'Mozilla/5.0'}, 3, 1)
        url = canonical(final)
        if '/share/' in url:
            raise Fail('metadata', 'Shared post redirect is unavailable')
    if platform == 'X (Twitter)' and re.search(r'/status(?:es)?/\d+', url):
        try:
            return url, platform, 'fxtwitter', analyze_x(url)
        except Fail as e:
            notes.append(f'fxtwitter: {e}')
        try:
            return url, platform, 'yt-dlp syndication', parse(extract(url, True, 'syndication')[0], platform)
        except Fail as e:
            notes.append(f'syndication: {e}')
        return url, platform, 'yt-dlp', parse(extract(url, True)[0], platform)
    if platform == 'Instagram' and '/stories/' not in url:
        try:
            return url, platform, 'instagram embed', analyze_instagram(url)
        except Fail as e:
            notes.append(f'embed: {e}')
        except (KeyError, ValueError, TypeError) as e:
            notes.append(f'embed: {type(e).__name__} {e}')
    root, warn = extract(url)
    if warn:
        notes.extend(w[:260] for w in warn[:5])
    return url, platform, 'yt-dlp ' + str(root.get('extractor_key') or root.get('extractor')), parse(root, platform)


def check(path, kind):
    p = subprocess.run(['ffprobe', '-v', 'error', '-show_streams', '-show_format', '-of', 'json', str(path)], capture_output=True, text=True)
    if p.returncode:
        raise Fail('verify', 'ffprobe: ' + p.stderr.strip()[-200:])
    s = json.loads(p.stdout)
    rows = s.get('streams') or []
    v = next((r for r in rows if r['codec_type'] == 'video'), None)
    a = next((r for r in rows if r['codec_type'] == 'audio'), None)
    if kind == 'audio' and not a or kind in ('video', 'image') and not v:
        raise Fail('verify', 'file does not hold the expected stream')
    d = subprocess.run(['ffmpeg', '-v', 'error', '-nostdin', '-xerror', '-i', str(path), '-t', '3', '-f', 'null', '-'], capture_output=True, text=True)
    out = {'video': v and f"{v['codec_name']} {v.get('width')}x{v.get('height')}", 'audio': a and a['codec_name'],
           'duration': round(float((s.get('format') or {}).get('duration') or 0), 1)}
    if d.returncode:
        out['decode_error'] = d.stderr.strip()[-200:]
    return out


def fetch(url, asset, want, folder):
    kind = want if want in ('video', 'audio', 'image') else asset['kind']
    fs = [f for f in asset['formats'] if f['kind'] == kind]
    convert = False
    if kind == 'audio' and not fs:
        fs, convert = [f for f in asset['formats'] if f['kind'] == 'video' and f.get('has_audio')], True
    if not fs:
        raise Fail('analyze', f"no {kind} format; the post offers {sorted({f['kind'] for f in asset['formats']})}")
    f = min(fs, key=lambda f: f['height'] or 99999)
    folder.mkdir(parents=True)
    path = folder / f"media.{f['ext']}"
    if f.get('url'):
        try:
            info = direct(f['url'], f.get('headers'), path, f['kind'])
        except Fail as e:
            if f['kind'] == 'image' and any(k.lower() == 'accept' for k in f.get('headers') or {}):
                slim = {k: v for k, v in f['headers'].items() if k.lower() != 'accept'}
                try:
                    r = direct(f['url'], slim, path, 'image')
                    raise Fail(e.stage, f"{e} | same file downloads ({r['bytes']} bytes) when the Accept header is left out")
                except Fail as again:
                    raise again if 'left out' in str(again) else e
            raise
    else:
        args = ['--socket-timeout', '20', '--retries', '3', '--extractor-retries', '3', '-f', f['selector'], '--continue', '--concurrent-fragments', '3',
                '--abort-on-unavailable-fragments', '--fragment-retries', '3', '-o', str(folder / 'media.%(ext)s'),
                '--print', 'after_move:FETCHY_FILE:%(filepath)s']
        args += ['--yes-playlist', '--playlist-items', str(asset['index'])] if asset['index'] else ['--no-playlist']
        if f.get('merge'):
            args += ['--merge-output-format', 'mkv']
        if kind == 'audio':
            args += ['--extract-audio', '--audio-format', 'm4a']
        try:
            code, out, err, _ = ytdlp(args + [url], 240)
        except Fail as e:
            got = sum(p.stat().st_size for p in folder.rglob('*') if p.is_file())
            if got > 1048576:
                return {'format': f['id'], 'transport': 'yt-dlp', 'bytes': got, 'capped': True}
            raise Fail('download', str(e))
        done = re.findall(r'^FETCHY_FILE:(.+)$', out, re.M)
        if code or not done:
            raise Fail('download', err or f'yt-dlp exit {code}, no final file')
        path = Path(done[-1])
        info = {'transport': 'yt-dlp', 'bytes': path.stat().st_size, 'capped': False}
    if not info.get('capped'):
        info.update(check(path, 'video' if convert and f.get('url') else kind))
    return {'format': f['id'], 'kind': kind, 'sha': hashlib.sha256(path.read_bytes()[:1048576]).hexdigest()[:10], **info}


def subtitles(asset):
    for name in ('subs', 'auto'):
        for lang, rows in sorted(asset.get(name, {}).items()):
            row = next((r for r in rows if r.get('ext') == 'vtt'), None)
            if row and lang != 'live_chat':
                _, body = text_get(row['url'], {}, 20)
                if 'WEBVTT' not in body[:200]:
                    raise Fail('download', 'subtitle answer is not WebVTT')
                return {'kind': 'subtitle', 'language': lang, 'automatic': name == 'auto', 'bytes': len(body),
                        'languages': len(asset['subs']), 'auto_languages': len(asset['auto'])}
    raise Fail('analyze', 'the extractor offers no subtitle')


def newest(url):
    """Second opinion: today's yt-dlp with browser impersonation and no app limits."""
    if not LATEST:
        return None
    try:
        code, out, err, _ = ytdlp(['--socket-timeout', '20', '--simulate', '--playlist-items', '1:3', '--print', '%(extractor)s %(id)s %(ext)s %(format_id)s', url], 90, True)
        return {'ok': code == 0 and bool(out.strip()), 'text': (out.strip().splitlines() or [''])[0][:200] if code == 0 else err[:500]}
    except Fail as e:
        return {'ok': False, 'text': str(e)}


def run(case, url):
    row, notes, start = {'url': url}, [], time.time()
    folder = WORK / 'media' / hashlib.md5((case['id'] + url).encode()).hexdigest()[:8]
    try:
        final, platform, provider, assets = analyze(url, notes)
        row.update(platform=platform, provider=provider, assets=[a.get('type') or a['kind'] for a in assets][:20], analysis_s=round(time.time() - start, 1))
        want = case['want']
        if want == 'subtitle':
            row['files'] = [subtitles(assets[0])]
        elif want == 'live':
            row['files'] = [{'kind': 'live', 'formats': len(assets[0]['formats']), 'is_live': assets[0].get('live')}]
        else:
            pick = [a for a in assets if want in ('each', 'audio') or any(f['kind'] == want for f in a['formats'])]
            if not pick:
                raise Fail('analyze', f"no {want} in this post; it offers {row['assets']}")
            row['files'] = [fetch(final, a, want, folder / str(n)) for n, a in enumerate(pick[:case.get('max', 1)])]
        row['ok'] = True
    except Fail as e:
        row.update(ok=False, stage=e.stage, error=str(e)[:700])
    except Exception as e:
        row.update(ok=False, stage='probe', error=f'{type(e).__name__}: {e}'[:300])
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    row.update(notes=notes, seconds=round(time.time() - start, 1))
    if '/share/' in url and not row['ok']:
        # Where the short link really leads, and whether that post itself downloads.
        try:
            final, _ = text_get(url, {'User-Agent': 'Mozilla/5.0'}, 10, 1)
            row['share_target'] = final.split('?')[0]
            if '/share/' not in final and '/login' not in final:
                row['share_target_result'] = {k: v for k, v in run(case, final.split('?')[0]).items() if k in ('ok', 'error', 'provider')}
        except Fail as e:
            row['share_target'] = str(e)
    if not row['ok']:
        row['latest_ytdlp'] = newest(url)
    return row


def main():
    group, out = sys.argv[1], Path(sys.argv[2])
    plugins = WORK / 'plugins/instagram/yt_dlp_plugins/extractor'
    plugins.mkdir(parents=True, exist_ok=True)
    shutil.copy(MAIN / 'assets/fetchy_instagram_story.py', plugins / 'fetchy_story.py')
    shutil.copy(MAIN / 'assets/fetchy_photos.py', plugins / 'fetchy_photos.py')
    results = []
    for case in json.loads((HERE / 'cases.json').read_text()):
        if case['group'] != group:
            continue
        tries = []
        for url in case['urls']:
            tries.append(run(case, url))
            t = tries[-1]
            print('ROW ' + json.dumps({'id': case['id'], **t}, ensure_ascii=False), flush=True)
            if t['ok'] and not case.get('all'):
                break
            time.sleep(2)
        results.append({**{k: case[k] for k in ('id', 'group', 'service', 'kind', 'want')}, 'ok': any(t['ok'] for t in tries), 'tries': tries})
        out.write_text(json.dumps(results, ensure_ascii=False, indent=1))
    for r in results:
        print(('PASS ' if r['ok'] else 'FAIL ') + r['id'])


if __name__ == '__main__':
    main()
