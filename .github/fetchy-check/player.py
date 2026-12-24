"""Can this engine still read today's public YouTube player script? No video is requested.

usage: PYTHONPATH=<engine> python player.py QJS_PATH LABEL
"""
import sys
from yt_dlp import YoutubeDL
from yt_dlp.version import __version__
from yt_dlp.extractor.youtube.jsc.provider import JsChallengeRequest, JsChallengeType, NChallengeInput, SigChallengeInput


class Log:
    def debug(self, m): pass
    info = debug
    def warning(self, m): print('  warning', m[:300])
    def error(self, m): print('  error', m[:300])


with YoutubeDL({'js_runtimes': {'quickjs': {'path': sys.argv[1]}}, 'logger': Log(), 'cachedir': False}) as y:
    ie = y.get_info_extractor('Youtube')
    ie.initialize()
    if len(sys.argv) > 3:
        url = sys.argv[3]
    else:
        page = ie._download_webpage('https://www.youtube.com/iframe_api', 'player')
        url = 'https://www.youtube.com/s/player/%s/player_ias.vflset/en_US/base.js' % ie._search_regex(r'player\\?/([0-9a-f]{8})\\?/', page, 'player id')
    print('PLAYER', sys.argv[2], __version__, url)
    try:
        code = ie._load_player('player', url)
        print('PLAYER', sys.argv[2], 'script', len(code or ''), 'sts', ie._extract_signature_timestamp('player', url))
    except Exception as e:
        print('PLAYER', sys.argv[2], 'script FAILED', str(e)[:300])
    sig = ''.join(chr(48 + i % 74) for i in range(108))
    for name, req in (('n', JsChallengeRequest(JsChallengeType.N, NChallengeInput(url, ['ZdZIqFPQK-Ty8wId']))),
                      ('sig', JsChallengeRequest(JsChallengeType.SIG, SigChallengeInput(url, [sig])))):
        try:
            got = list(ie._jsc_director.bulk_solve([req]))
            print('PLAYER', sys.argv[2], name, 'SOLVED' if got else 'NOT SOLVED', str([r.output.results for _, r in got])[:260])
        except Exception as e:
            print('PLAYER', sys.argv[2], name, 'FAILED', type(e).__name__, str(e)[:300])
