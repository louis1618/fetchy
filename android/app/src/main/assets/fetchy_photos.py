"""Original photos from one post. Never infer downloadable media from OG/poster images."""
import re
from urllib.parse import parse_qs, urlencode, urlparse

from yt_dlp.extractor.bluesky import BlueskyIE as BaseBlueskyIE
from yt_dlp.extractor.common import InfoExtractor
from yt_dlp.extractor.naver import NaverIE as BaseNaverIE
from yt_dlp.extractor.pinterest import PinterestIE as BasePinterestIE
from yt_dlp.extractor.reddit import RedditIE as BaseRedditIE
from yt_dlp.extractor.tiktok import TikTokIE as BaseTikTokIE
from yt_dlp.extractor.twitter import TwitterIE as BaseTwitterIE
from yt_dlp.utils import (
    ExtractorError, determine_ext, float_or_none, int_or_none, mimetype2ext, parse_iso8601, unescapeHTML, unified_timestamp,
    url_or_none, variadic,
)
from yt_dlp.utils.traversal import traverse_obj


def original_photo(identifier, url, width=None, height=None, title=None, ext=None):
    if not isinstance(url, str) or urlparse(url).scheme != 'https':
        return None
    return {
        'id': str(identifier), 'title': title or str(identifier), 'thumbnail': url,
        'fetchy_original_image': True,
        # Some hosts answer a browser-like Accept header with a page around the photo.
        'http_headers': {'Accept': '*/*'},
        'formats': [{'format_id': 'fetchy-image', 'url': url, 'width': width, 'height': height,
                     'ext': (ext or determine_ext(url, default_ext='jpg')).lower(), 'vcodec': 'none', 'acodec': 'none'}],
    }


class TikTokIE(BaseTikTokIE, plugin_name='fetchy-photo-posts'):
    def _parse_aweme_video_web(self, data, webpage_url, video_id, extract_flat=False):
        photos = traverse_obj(data, ('imagePost', 'images', ..., {dict}))
        if not photos or extract_flat:
            return BaseTikTokIE._parse_aweme_video_web(self, data, webpage_url, video_id, extract_flat)
        entries = []
        for index, photo in enumerate(photos):
            urls = traverse_obj(photo, ('imageURL', 'urlList', ..., {str}))
            if urls:
                # displayImage/thumbnail fields are deliberately ignored.
                entry = original_photo(f'{video_id}-photo-{index + 1}', urls[0], photo.get('imageWidth'),
                                       photo.get('imageHeight'), data.get('desc'), ext='jpg')
                if entry:
                    entry['http_headers'] = {'Referer': webpage_url}
                    entries.append(entry)
        music = traverse_obj(data, ('music', 'playUrl', {str}))
        if music:
            entries.append({'id': f'{video_id}-audio', 'title': data.get('desc') or video_id,
                            'formats': [{'format_id': 'photo-audio', 'url': music,
                                         'ext': determine_ext(music, default_ext='mp3'), 'vcodec': 'none', 'acodec': 'mp3'}],
                            'http_headers': {'Referer': webpage_url}})
        if not entries:
            raise ExtractorError('No original photos found in this post', expected=True)
        return self.playlist_result(entries, video_id, data.get('desc'))


class TikTokPhotoIE(BaseTikTokIE):
    # A separate route is necessary: the upstream lazy extractor retains its video-only regex.
    _VALID_URL = r'https?://(?:www\.)?tiktok\.com/@(?P<user_id>[\w.-]+)/photo/(?P<id>\d+)'
    _parse_aweme_video_web = TikTokIE._parse_aweme_video_web


class PinterestIE(BasePinterestIE, plugin_name='fetchy-original-pins'):
    def _extract_video(self, data, extract_formats=True):
        info = super()._extract_video(data, extract_formats)
        if info.get('formats') or info.get('_type') or data.get('videos') or data.get('story_pin_data'):
            return info
        image = traverse_obj(data, ('images', 'orig', {dict}))
        if image and (photo := original_photo(data['id'], image.get('url'), image.get('width'), image.get('height'), info.get('title'))):
            info.update(photo)
        return info


def naver_clip(ie, video_id, media_id, service):
    """Naver TV pages became clip viewer pages; their public card lists the original MP4 files."""
    body = ie._download_json(
        'https://creatorhub-api.naver.com/api/v9.0/clipviewer/card', video_id, headers={'Referer': 'https://m.naver.com/'},
        query={'seedType': 'SPECIFIC', 'serviceType': service, 'seedMediaId': media_id, 'mediaType': 'SHORT_FORM',
               'deviceType': 'html5_mo'}, expected_status=403)
    content = traverse_obj(body, ('body', 'card', 'content', {dict})) or {}
    if (content.get('mediaId') or '').upper() != media_id.upper():
        return None
    formats = []
    # Each quality is offered both as one MP4 and as stream pieces; only the MP4 is the original file.
    for item in traverse_obj(content, (
            'vod', 'playback', 'MPD', ..., 'Period', ..., 'AdaptationSet',
            lambda _, v: v['@mimeType'] == 'video/mp4', 'Representation', ..., {dict})):
        if url := traverse_obj(item, ('BaseURL', 0, {url_or_none})):
            codecs = (item.get('@codecs') or '').split(',')
            formats.append({
                'format_id': item.get('@id'), 'url': url, 'ext': 'mp4',
                'width': int_or_none(item.get('@width')), 'height': int_or_none(item.get('@height')),
                'fps': float_or_none(item.get('@frameRate')), 'tbr': float_or_none(item.get('@bandwidth'), scale=1000),
                'vcodec': codecs[0] or None, 'acodec': codecs[1] if len(codecs) > 1 else None,
            })
    if not formats:
        return None
    return {
        'id': video_id, 'title': (content.get('title') or content.get('description') or video_id).strip(),
        'formats': formats, 'description': content.get('description'),
        'thumbnail': url_or_none(content.get('thumbnailImageUrl')),
        'duration': float_or_none(traverse_obj(content, ('videoQuality', 'duration'))),
        'timestamp': parse_iso8601(content.get('publishedTime')),
        'uploader': traverse_obj(content, ('channel', 'channelName'), ('profile', 'nickname')),
        'uploader_url': traverse_obj(content, ('channel', 'homePcUrl'), ('profile', 'endUrl')),
    }


class NaverIE(BaseNaverIE, plugin_name='fetchy-clip-viewer'):
    def _real_extract(self, url):
        video_id = self._match_id(url)
        page = self._request_webpage(f'https://tv.naver.com/v/{video_id}', video_id)
        query = parse_qs(urlparse(page.url).query)
        if media_id := traverse_obj(query, ('seedMediaId', 0)):
            if info := naver_clip(self, video_id, media_id, traverse_obj(query, ('serviceType', 0)) or 'NTV'):
                return info
        # A missing video stays on its own page without being sent to a viewer.
        raise ExtractorError('Naver video not found or unavailable', expected=True)


class NaverClipIE(InfoExtractor):
    _VALID_URL = r'https?://(?:clip\.naver\.com/contents|m\.naver\.com/shorts)(?:/(?P<id>[0-9A-Fa-f]{20,}))?/?(?:\?|$)'

    def _real_extract(self, url):
        query = parse_qs(urlparse(url).query)
        media_id = self._match_valid_url(url).group('id') or traverse_obj(query, (('seedMediaId', 'mediaId'), 0), get_all=False)
        if not media_id or not re.fullmatch(r'[0-9A-Fa-f]{20,}', media_id):
            raise ExtractorError('Naver clip ID not found', expected=True)
        for service in filter(None, dict.fromkeys((traverse_obj(query, ('serviceType', 0)), 'CLIP', 'NTV'))):
            if info := naver_clip(self, media_id, media_id, service):
                return info
        raise ExtractorError('Naver clip not found or unavailable', expected=True)


class BlueskyIE(BaseBlueskyIE, plugin_name='fetchy-post-photos'):
    def _extract_videos(self, root, video_id, embed_path='embed', record_path='record', record_subpath='embed'):
        entries = super()._extract_videos(root, video_id, embed_path, record_path, record_subpath)
        embed_path = variadic(embed_path, (str, bytes, dict, set))
        record_path = variadic(record_path, (str, bytes, dict, set))
        record_subpath = variadic(record_subpath, (str, bytes, dict, set))
        images = traverse_obj(root, (*record_path, *record_subpath, 'images', ..., {dict}))
        did = traverse_obj(root, ('author', 'did', {str}))
        if not images or not did:
            return entries
        endpoint = self._get_service_endpoint(did, video_id)
        title = traverse_obj(root, (*record_path, 'text', {str}))
        for image in images:
            cid = traverse_obj(image, ('image', 'ref', '$link', {str}))
            ext = traverse_obj(image, ('image', 'mimeType', {mimetype2ext}))
            if not cid or ext not in ('jpg', 'jpeg', 'png', 'webp', 'gif', 'avif'):
                continue
            uri = self._BLOB_URL_TMPL.format(endpoint) + '?' + urlencode({'did': did, 'cid': cid})
            photo = original_photo(f'{video_id}-{cid}', uri, title=title, ext=ext)
            if photo:
                entries.append(photo)
        return entries


class RedditIE(BaseRedditIE, plugin_name='fetchy-post-photos'):
    def _real_initialize(self):
        # The visitor session costs a request and is only needed when the embed has nothing.
        pass

    def _download_json(self, *args, **kwargs):
        result = super()._download_json(*args, **kwargs)
        if isinstance(result, list):
            self._fetchy_post = traverse_obj(result, (0, 'data', 'children', 0, 'data', {dict}))
        return result

    def _real_extract(self, url):
        # The embed is one quick page and still answers where Reddit refuses its API to visitors.
        if not self._get_cookies('https://www.reddit.com/').get('reddit_session') and (post := self._embed(url)):
            return post
        self._fetchy_post = None
        try:
            super()._real_initialize()
            info = super()._real_extract(url)
        except ExtractorError:
            if not self._photos():
                if self._refused:
                    # Not a private post: Reddit turned this network away before looking at it.
                    raise ExtractorError('Reddit wants to confirm you are not a bot', expected=True)
                raise
            info = None
        photos = self._photos()
        if not photos:
            return info
        if info and info.get('formats'):
            photos.insert(0, info)
        elif info and info.get('_type') == 'playlist':
            photos.extend(info.get('entries') or [])
        return self.playlist_result(photos, self._fetchy_post['id'], self._fetchy_post.get('title'))

    _refused = False

    def _embed(self, url):
        slug, post_id = self._match_valid_url(url).group('slug', 'id')
        # Any community name finds the post, but one has to be there.
        slug = slug if '/comments/' in slug else f'r/reddit/{slug}'
        for _ in range(2):
            page, response = self._download_webpage_handle(
                f'https://embed.reddit.com/{slug}/', post_id, fatal=False, expected_status=403) or ('', None)
            self._refused = bool(response) and response.status == 403
            if '<h1' in page:
                break
        title = unescapeHTML(self._search_regex(
            (r'<a[^>]+slot="title"[^>]*>\s*([^<]+)', r'<h[12][^>]*>\s*([^<]+)', r'\bpost-title="([^"]+)'), page, 'title', default='')).strip() or post_id
        if video := self._search_regex(r'https://(?:cf\.)?v\.redd\.it/([a-z0-9]+)/HLSPlaylist', page, 'video', default=None):
            formats = self._extract_m3u8_formats(f'https://v.redd.it/{video}/HLSPlaylist.m3u8', post_id, 'mp4', m3u8_id='hls', fatal=False)
            formats += self._extract_mpd_formats(f'https://v.redd.it/{video}/DASHPlaylist.mpd', post_id, mpd_id='dash', fatal=False)
            packaged = self._parse_json(unescapeHTML(self._search_regex(
                r'packaged-media-json="([^"]+)', page, 'files', default='{}')), post_id, fatal=False)
            for item in traverse_obj(packaged, ('playbackMp4s', 'permutations', ..., 'source', {dict})):
                size = item.get('dimensions') or {}
                formats.append({'format_id': f'mp4-{size.get("height")}', 'url': item['url'], 'ext': 'mp4', 'width': size.get('width'),
                                'height': size.get('height'), 'tbr': float_or_none(item.get('bitrateBps'), 1000)})
            if formats:
                return {'id': post_id, 'title': title, 'formats': formats,
                        'thumbnail': unescapeHTML(self._search_regex(
                            r'<img[^>]+src="([^"]+)"[^>]+slot="poster"', page, 'thumbnail', default='')) or None,
                        'duration': traverse_obj(packaged, ('playbackMp4s', 'duration'))}
        names = re.findall(r'src="https://(?:(?:cf\.)?preview|i)\.redd\.it/(?:[^"/?]*-v0-)?([a-z0-9]{10,}\.(?:jpe?g|png|gif|webp))', page)
        photos = [original_photo(name.split('.')[0], f'https://i.redd.it/{name}', title=title) for name in dict.fromkeys(names)]
        return self.playlist_result(photos, post_id, title) if photos else None

    def _photos(self):
        data = self._fetchy_post or {}
        entries = []
        for item in traverse_obj(data, ('gallery_data', 'items', ..., {dict})):
            key = item.get('media_id')
            media = (data.get('media_metadata') or {}).get(key) or {}
            if media.get('status') != 'valid' or media.get('e') not in ('Image', 'AnimatedImage'):
                continue
            source = media.get('s') or {}
            url = source.get('gif') if media.get('e') == 'AnimatedImage' else source.get('u')
            if url and (entry := original_photo(key, unescapeHTML(url), source.get('x'), source.get('y'), data.get('title'))):
                entries.append(entry)
        if not entries and data.get('post_hint') == 'image' and urlparse(data.get('url') or '').hostname == 'i.redd.it':
            if entry := original_photo(data['id'], data['url'], title=data.get('title')):
                entries.append(entry)
        return entries


class TwitterIE(BaseTwitterIE, plugin_name='fetchy-post-photos'):
    """Public posts are read elsewhere; this serves protected ones that the signed-in account may see."""

    def _extract_status(self, twid):
        status = super()._extract_status(twid)
        if not self.is_logged_in and not traverse_obj(status, 'id_str', 'full_text', 'text'):
            # X answers visitors with an empty placeholder for sensitive posts.
            self.raise_login_required('X shows this post only to signed-in accounts')
        quoted = status.get('quoted_status')
        if quoted and not status.get('card') and not traverse_obj(status, ('extended_entities', 'media')):
            status = {**quoted, 'user': status.get('user') or {}}
        self._fetchy_status = status
        return status

    def _real_extract(self, url):
        twid = self._match_valid_url(url).group('id')
        status = self._extract_status(twid)
        media = traverse_obj(status, ('extended_entities', 'media', ..., {dict}))
        photos = {}
        name = traverse_obj(status, ('user', 'name', {str}))
        text = re.sub(r'\s*https?://\S+', '', traverse_obj(status, 'full_text', 'text', expected_type=str) or '').strip()
        title = ' - '.join(filter(None, (name, text))) or twid
        for item in media:
            source = urlparse(item.get('media_url_https') or '')
            if item.get('type') != 'photo' or source.hostname != 'pbs.twimg.com' or '.' not in source.path:
                continue
            path, _, ext = source.path.rpartition('.')
            size = item.get('original_info') or {}
            photos[item.get('id_str')] = original_photo(
                item.get('id_str'), f'https://pbs.twimg.com{path}?format={ext}&name=orig', size.get('width'), size.get('height'), title, ext)
        if not photos:
            return super()._real_extract(url)
        entries = []
        if len(photos) < len(media):
            info = super()._real_extract(url)
            entries = list(info['entries']) if info.get('_type') == 'playlist' else [info]
        found = {**photos, **{e.get('id'): e for e in entries}}
        order = [item.get('id_str') for item in media]
        entries = sorted(found.values(), key=lambda e: order.index(e['id']) if e['id'] in order else len(order))
        return self.playlist_result(entries, twid, title, timestamp=unified_timestamp(status.get('created_at')))
