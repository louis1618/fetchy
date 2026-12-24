"""Posts of sites that yt-dlp has no extractor for, or whose photos it skips. Only files the post itself lists."""
import json
import re
from urllib.parse import parse_qs, urlparse

from yt_dlp.extractor.common import InfoExtractor
from yt_dlp.extractor.flickr import FlickrIE as BaseFlickrIE
from yt_dlp.extractor.naver import NaverBaseIE
from yt_dlp.extractor.rumble import RumbleIE as BaseRumbleIE
from yt_dlp.extractor.telegram import TelegramEmbedIE as BaseTelegramIE
from yt_dlp.utils import (
    ExtractorError, clean_html, float_or_none, int_or_none, parse_iso8601, unescapeHTML, unified_timestamp, url_or_none,
)
from yt_dlp.utils.traversal import traverse_obj

from .fetchy_photos import original_photo

PAGE = {'Accept': 'text/html,application/xhtml+xml,*/*;q=0.8', 'Sec-Fetch-Mode': 'navigate',
        'Sec-Fetch-Dest': 'document', 'Sec-Fetch-Site': 'none'}


def dicts(value):
    """Every dictionary inside a JSON value, in page order."""
    if isinstance(value, dict):
        yield value
    for item in value.values() if isinstance(value, dict) else value if isinstance(value, list) else ():
        yield from dicts(item)


class Post(InfoExtractor):
    def _post(self, entries, post_id, title=None, **extra):
        entries = [e for e in entries if e]
        if not entries:
            raise ExtractorError('No photos or videos found in this post', expected=True)
        for entry in entries:
            entry.update({k: v for k, v in extra.items() if v is not None and k not in entry})
        return self.playlist_result(entries, post_id, title)


class ThreadsPostIE(Post):
    _VALID_URL = r'https?://(?:www\.)?threads\.(?:com|net)/(?:@[^/?#]+/post|t)/(?P<id>[\w-]+)'

    def _real_extract(self, url):
        code = self._match_id(url)
        page = self._download_webpage(f'https://www.threads.com/t/{code}', code, headers=PAGE)
        post = None
        for block in re.findall(r'<script type="application/json"[^>]*>(.*?)</script>', page, re.DOTALL):
            if code in block and 'image_versions2' in block:
                post = next((d for d in dicts(self._parse_json(block, code, fatal=False))
                             if d.get('code') == code and 'image_versions2' in d), None)
            if post:
                break
        if not post:
            self.raise_login_required('This Threads post is private or needs an account')
        title = (traverse_obj(post, ('caption', 'text', {str})) or '').strip()[:300] or \
            'Threads · ' + (traverse_obj(post, ('user', 'username', {str})) or code)
        linked = traverse_obj(post, ('text_post_app_info', 'linked_inline_media', {dict}))
        items = post.get('carousel_media') or [post]
        if linked and not any(self._has_media(i) for i in items):
            items = linked.get('carousel_media') or [linked]
        return self._post([self._item(i, f'{code}-{n}', title) for n, i in enumerate(items, 1)], code, title,
                          timestamp=int_or_none(post.get('taken_at')), uploader=traverse_obj(post, ('user', 'username')))

    @staticmethod
    def _has_media(item):
        return bool(item.get('video_versions') or traverse_obj(item, ('image_versions2', 'candidates', 0)))

    @staticmethod
    def _item(item, identifier, title):
        width, height = int_or_none(item.get('original_width')), int_or_none(item.get('original_height'))
        images = sorted(traverse_obj(item, ('image_versions2', 'candidates', lambda _, v: url_or_none(v['url']))),
                        key=lambda v: (v.get('width') or 0) * (v.get('height') or 0), reverse=True)
        formats = {}
        for video in traverse_obj(item, ('video_versions', lambda _, v: url_or_none(v['url']))):
            wide = int_or_none(video.get('width')) or width
            formats.setdefault(urlparse(video['url']).path, {
                'format_id': f'mp4-{video.get("type")}', 'url': video['url'], 'ext': 'mp4', 'width': wide,
                'height': int_or_none(video.get('height')) or (round(wide * height / width) if wide and width and height else None),
                'acodec': 'none' if item.get('has_audio') is False else None})
        if formats:
            return {'id': identifier, 'title': title, 'formats': list(formats.values()),
                    'duration': float_or_none(item.get('video_duration')), 'thumbnail': images[0]['url'] if images else None}
        if images:
            return original_photo(identifier, images[0]['url'], images[0].get('width'), images[0].get('height'), title)


class NaverBlogIE(NaverBaseIE, Post):
    def _download_json(self, url_or_request, *args, **kwargs):
        # The player API refuses the plain address that yt-dlp still uses.
        return super()._download_json(re.sub(r'^http://play\.', 'https://play.', url_or_request), *args, **kwargs)

    _VALID_URL = r'''(?x)https?://(?:m\.)?blog\.naver\.com/(?:
        (?P<blog>[\w-]+)/(?P<id>\d+)|Post(?:View|List)\.(?:naver|nhn)\?(?=(?:[^#]*&)?logNo=(?P<id2>\d+)))'''

    def _real_extract(self, url):
        match, query = self._match_valid_url(url), parse_qs(urlparse(url).query)
        post_id = match.group('id') or match.group('id2')
        blog = match.group('blog') or traverse_obj(query, ('blogId', 0))
        # Naver now and then refuses one of its two sites for a moment. Both carry the same post.
        for host in ('blog.naver.com', 'm.blog.naver.com'):
            page = self._download_webpage(f'https://{host}/PostView.naver', post_id, fatal=host.startswith('m.'),
                                          query={'blogId': blog, 'logNo': post_id}, headers=PAGE)
            if page:
                break
        title = self._og_search_title(page, default=None) or post_id
        # Neighbouring posts are on the page too; everything of this one is inside its own frame.
        start = page.find(f'post-view{post_id}')
        body = page[max(start, 0):]
        entries = []
        for match in re.finditer(r'data-linkdata=\'([^\']+)\'|data-module(?:-v2)?=\'([^\']+)\'|(<img[^>]+class="[^"]*_photoImage[^>]*>)', body):
            link, module, image = match.groups()
            if link or module:
                data = self._parse_json(unescapeHTML(link or module), post_id, fatal=False) or {}
            if module and 'video' in str(data.get('type')).lower():
                data = data.get('data') or {}
                if (vid := data.get('vid')) and (key := data.get('inkey')) and vid not in [e['id'] for e in entries]:
                    video = self._extract_video_info(vid, vid, key)
                    entries.append({**video, 'title': traverse_obj(data, ('mediaMeta', 'title', {str})) or video['title'] or title})
            elif link:
                entries.append(self._photo(data.get('src'), post_id, title, data.get('originalWidth'), data.get('originalHeight')))
            elif image:
                entries.append(self._photo(unescapeHTML(self._search_regex(r'\ssrc="([^"]+)"', image, 'photo', default='')), post_id, title))
        unique = {e['id']: e for e in entries if e}
        return self._post(list(unique.values()), post_id, title, uploader=blog)

    @staticmethod
    def _photo(url, post_id, title, width=None, height=None):
        # The blog shows resized copies from "postfiles"; "blogfiles" holds the file as it was uploaded.
        parts = urlparse(url or '')
        if parts.hostname not in ('postfiles.pstatic.net', 'blogfiles.pstatic.net', 'mblogthumb-phinf.pstatic.net'):
            return None
        name = parts.path.strip('/').split('/')
        return original_photo(f'{post_id}-{name[1][:40] if len(name) > 1 else name[0]}', f'https://blogfiles.pstatic.net{parts.path}',
                              int_or_none(width), int_or_none(height), title)


class TelegramIE(BaseTelegramIE, plugin_name='fetchy-photos'):
    def _real_extract(self, url):
        channel, message = self._match_valid_url(url).group('channel_id', 'id')
        single = 'single' in parse_qs(urlparse(url).query, keep_blank_values=True)
        page = self._download_webpage(f'https://t.me/{channel}/{message}', message, query={'embed': 1, 'mode': 'tme'})
        text = re.search(r'<div class="tgme_widget_message_text js-message_text[^>]*>(.*?)</div>', page, re.DOTALL)
        title = (clean_html(text.group(1)) if text else '').replace('\n', ' ').strip()[:300] or f'{channel} {message}'
        entries = []
        for tag in re.finditer(r'<a class="tgme_widget_message_(photo_wrap|video_player)[^>]*>', page):
            number = self._search_regex(r'href="https://t\.me/[^"]*?/(\d+)', tag.group(), 'message', default=message)
            if single and number != message:
                continue
            if tag.group(1) == 'photo_wrap':
                image = self._search_regex(r"background-image:url\('([^']+)'", tag.group(), 'photo', default=None)
                entries.append(original_photo(number, image, title=title))
                continue
            block = page[tag.end():page.find('</a>', tag.end())]
            source = unescapeHTML(self._search_regex(r'<video[^>]+src="([^"]+)"', block, 'video', default=None))
            if source:
                entries.append({
                    'id': number, 'title': title, 'formats': [{'format_id': 'mp4', 'url': source, 'ext': 'mp4'}],
                    'thumbnail': self._search_regex(r"video_thumb\"[^>]+url\('([^']+)'", block, 'thumbnail', default=None)})
        entries = [e for e in entries if e]
        if not entries:
            raise ExtractorError('No public photos or videos in this Telegram message', expected=True)
        date = unified_timestamp(self._search_regex(r'<time[^>]+datetime="([^"]+)"', page, 'date', default=None))
        for entry in entries:
            entry['timestamp'] = date
        return self.playlist_result(entries, f'{channel}-{message}', title)


class ImgurPostIE(Post):
    _VALID_URL = r'https?://(?:www\.|m\.)?imgur\.com/(?P<kind>a/|gallery/|t(?:opic)?/[^/?#]+/|r/[^/?#]+/)?(?:[^/?#]+-)?(?P<id>[a-zA-Z0-9]{5,})/?(?:[?#]|$)'

    def _real_extract(self, url):
        kind, post_id = self._match_valid_url(url).group('kind', 'id')
        for endpoint in ('albums', 'media') if kind else ('media', 'albums'):
            data = self._download_json(f'https://api.imgur.com/post/v1/{endpoint}/{post_id}', post_id, query={
                'client_id': '546c25a59c58ad7', 'include': 'media'}, expected_status=404, fatal=False) or {}
            if data.get('media'):
                break
        title = (data.get('title') or '').strip() or post_id
        entries = []
        for item in traverse_obj(data, ('media', lambda _, v: url_or_none(v['url']))):
            name = traverse_obj(item, ('metadata', 'title', {str.strip})) or title
            width, height, ext = int_or_none(item.get('width')), int_or_none(item.get('height')), item.get('ext')
            animated = item.get('type') != 'video' and traverse_obj(item, ('metadata', 'is_animated'))
            if item.get('type') == 'video' or animated:
                entries.append({'id': item['id'], 'title': name, 'http_headers': {'Accept': '*/*'}, 'duration': float_or_none(traverse_obj(item, ('metadata', 'duration'))),
                                'thumbnail': f'https://i.imgur.com/{item["id"]}h.jpg', 'formats': [{
                                    'format_id': 'mp4', 'url': f'https://i.imgur.com/{item["id"]}.mp4', 'ext': 'mp4', 'width': width, 'height': height,
                                    'filesize': None if animated else int_or_none(item.get('size')),
                                    'acodec': None if traverse_obj(item, ('metadata', 'has_sound')) else 'none'}]})
            else:
                entries.append(original_photo(item['id'], item['url'], width, height, name, ext))
        return self._post(entries, post_id, title, timestamp=parse_iso8601(data.get('created_at')))


class FlickrIE(BaseFlickrIE, plugin_name='fetchy-photos'):
    def _real_extract(self, url):
        photo_id = self._match_id(url)
        page = self._download_webpage(url, photo_id, headers=PAGE)
        models = self._search_json(r'modelExport:\s*', page, 'photo', photo_id, default={})
        info = next((d for d in dicts(traverse_obj(models, ('main', 'photo-models'))) if d.get('id') == photo_id and d.get('sizes')), None)
        if not info or info.get('mediaType') == 'video':
            return super()._real_extract(url)
        sizes = [d for d in dicts(info['sizes']) if d.get('width') and str(d.get('url')).startswith('//')]
        best = max(sizes, key=lambda d: int_or_none(d['width']) or 0, default=None)
        if not best:
            raise ExtractorError('The owner does not offer this photo', expected=True)
        return original_photo(photo_id, 'https:' + best['url'], int_or_none(best['width']), int_or_none(best.get('height')),
                              unescapeHTML(info.get('title') or photo_id))


class RumbleIE(BaseRumbleIE, plugin_name='fetchy-embed'):
    def _real_extract(self, url):
        # Rumble's watch pages turn away anything but a full browser; its public embed carries the same files.
        page_id = self._match_id(url)
        card = self._download_json('https://rumble.com/api/Media/oembed.json', page_id, query={'url': url}, fatal=False) or {}
        embed = self._search_regex(r'(https://rumble\.com/embed/\w+)', card.get('html') or '', 'embed', default=None)
        page = embed and self._download_webpage(f'{embed}/', page_id, headers=PAGE, fatal=False)
        files = self._search_json(r'"ua"\s*:', page or '', 'files', page_id, default={})
        formats = [{
            'format_id': f'{kind}-{quality}', 'url': item['url'], 'ext': kind, 'width': traverse_obj(item, ('meta', 'w', {int_or_none})),
            'height': traverse_obj(item, ('meta', 'h', {int_or_none})), 'tbr': traverse_obj(item, ('meta', 'bitrate', {int_or_none})),
            'filesize': traverse_obj(item, ('meta', 'size', {int_or_none})),
        } for kind in ('webm', 'mp4') for quality, item in (files.get(kind) or {}).items() if url_or_none(traverse_obj(item, 'url'))]
        if not formats:
            return super()._real_extract(url)
        return {'id': page_id, 'title': card.get('title') or page_id, 'formats': formats, 'uploader': card.get('author_name'),
                'duration': int_or_none(card.get('duration')), 'thumbnail': url_or_none(card.get('thumbnail_url'))}


class WordPressPostIE(Post):
    _VALID_URL = r'https?://(?P<site>[\w.-]+\.wordpress\.com)/(?:\d{4}/\d{2}/\d{2}/)?(?P<id>[^/?#]+)/?(?:[?#]|$)'

    def _real_extract(self, url):
        site, slug = self._match_valid_url(url).group('site', 'id')
        data = self._download_json(f'https://public-api.wordpress.com/rest/v1.1/sites/{site}/posts/slug:{slug}', slug)
        content, title = data.get('content') or '', unescapeHTML(data.get('title') or slug)
        entries = []
        for item in sorted((data.get('attachments') or {}).values(), key=lambda a: a.get('ID') or 0):
            link, kind = url_or_none(item.get('URL')), (item.get('mime_type') or '').split('/')[0]
            # Site-wide uploads such as logos are attached to posts as well; keep what the post shows.
            if not link or not (urlparse(link).path in unescapeHTML(content) or link == data.get('featured_image')):
                continue
            if kind == 'image':
                entries.append(original_photo(item['ID'], link, item.get('width'), item.get('height'), title, item.get('extension')))
            elif kind in ('video', 'audio'):
                entries.append({'id': str(item['ID']), 'title': item.get('title') or title, 'formats': [{
                    'format_id': 'file', 'url': link, 'ext': item.get('extension'), 'width': item.get('width'), 'height': item.get('height'),
                    'vcodec': 'none' if kind == 'audio' else None}]})
        return self._post(entries, slug, title, timestamp=parse_iso8601(data.get('date')))


class NaverCafeIE(Post):
    _VALID_URL = r'''(?x)https?://(?:m\.)?cafe\.naver\.com/(?:
        (?:ca-fe/)?(?:web/)?cafes/(?P<club>\d+)/articles/(?P<id>\d+)|f-e/cafes/(?P<club2>\d+)/articles/(?P<id2>\d+)|
        (?P<name>[\w-]+)/(?P<id3>\d+))'''

    def _real_extract(self, url):
        groups = self._match_valid_url(url).groupdict()
        article = groups['id'] or groups['id2'] or groups['id3']
        club = groups['club'] or groups['club2']
        if not club:
            page = self._download_webpage(f'https://cafe.naver.com/{groups["name"]}', article, headers=PAGE)
            club = self._search_regex(r'(?:g_sClubId\s*=\s*"|clubid=|cafes/)(\d+)', page, 'cafe id')
        data = self._download_json(
            f'https://apis.naver.com/cafe-web/cafe-articleapi/v2.1/cafes/{club}/articles/{article}', article,
            query={'query': '', 'useCafeId': 'true', 'requestFrom': 'A'},
            headers={'Referer': 'https://cafe.naver.com/', 'X-Cafe-Product': 'pc'}, expected_status=(400, 401, 403, 404))
        post = traverse_obj(data, ('result', 'article', {dict}))
        if not post:
            self.raise_login_required('This Naver Cafe article is only shown to members')
        title = post.get('subject') or article
        entries = {}
        for source in re.findall(r'<img[^>]+src="([^"]+)"', post.get('contentHtml') or ''):
            parts = urlparse(unescapeHTML(source))
            if (parts.hostname or '').endswith('cafeptthumb-phinf.pstatic.net') or (parts.hostname or '').startswith('cafefiles.'):
                entries.setdefault(parts.path, original_photo(
                    f'{article}-{len(entries) + 1}', f'https://{parts.hostname}{parts.path}', title=title))
        return self._post(list(entries.values()), article, title, timestamp=float_or_none(post.get('writeDate'), 1000))
