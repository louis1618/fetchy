"""Follow-ups: (1) photo sizes Instagram offers signed out, (2) does an expired sign-in break public posts?

The cookies are made up here, in the shape Cookies.kt saves after a WebView sign-in. They belong to nobody.
"""
import json, sys, tempfile
sys.argv = ['probe', 'none', '/tmp/none.json']
import probe

probe.main()
root, _ = probe.extract('https://www.instagram.com/p/C6q-XdvsU5v/')
for e in root.get('entries') or [root]:
    print('SIZES', [(t.get('width'), t.get('height'), t['url'].split('?')[0][-24:], 'stp=' + (t['url'].split('stp=')[1].split('&')[0] if 'stp=' in t['url'] else '-')) for t in e.get('thumbnails') or []])
    print('CHOSEN', [(f.get('format_id'), f.get('width'), f.get('height')) for f in e.get('formats') or []])

HOSTS = {
    'Facebook': (['www.facebook.com', 'm.facebook.com', 'facebook.com'], {'c_user': '100000000000001', 'xs': 'made-up'}, 'https://www.facebook.com/reel/1195289147628387'),
    'Instagram': (['www.instagram.com', 'instagram.com'], {'sessionid': 'made-up', 'ds_user_id': '1', 'csrftoken': 'madeup'}, 'https://www.instagram.com/reel/Chunk8-jurw/'),
    'TikTok': (['www.tiktok.com', 'tiktok.com'], {'sessionid': 'made-up', 'sid_tt': 'madeup'}, 'https://www.tiktok.com/@memezar/video/7449708266168274208'),
    'X': (['x.com', 'api.x.com', 'twitter.com'], {'auth_token': 'madeup', 'ct0': 'madeup'}, 'https://x.com/i/status/1065692031626829824'),
    'Vimeo': (['vimeo.com', 'www.vimeo.com'], {'vimeo': 'madeup'}, 'https://vimeo.com/76979871'),
}
for name, (hosts, pairs, url) in HOSTS.items():
    with tempfile.NamedTemporaryFile('w', suffix='.txt') as f:
        f.write('# Netscape HTTP Cookie File\n' + ''.join(f'#HttpOnly_{h}\tFALSE\t/\tTRUE\t0\t{k}\t{v}\n' for h in hosts for k, v in pairs.items()))
        f.flush()
        base = ['--socket-timeout', '8', '--retries', '1', '--extractor-retries', '0', '--simulate', '--print', '%(extractor)s %(id)s %(format_id)s']
        for label, extra in (('signed out', []), ('expired sign-in', ['--cookies', f.name])):
            try:
                code, out, err, warn = probe.ytdlp(base + extra + [url], 40)
                print('LOGIN', name, '|', label, '|', 'OK' if code == 0 else 'NO', out.strip()[:100] or err[:300], '|', [w[:140] for w in warn][:3], flush=True)
            except probe.Fail as e:
                print('LOGIN', name, '|', label, '| NO', e, flush=True)
