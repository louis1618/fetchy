"""Resolve story collections and retain explicitly identified Instagram photos."""
import re
from urllib.parse import parse_qs, urlsplit

from yt_dlp.extractor.instagram import InstagramStoryIE as BaseInstagramStoryIE, InstagramIE as BaseInstagramIE
from yt_dlp.networking.exceptions import HTTPError
from yt_dlp.utils import ExtractorError, determine_ext, traverse_obj


def _best_photo(photos):
    def quality(photo):
        transform = parse_qs(urlsplit(photo['url']).query).get('stp', [''])[0]
        cropped = re.search(r'(?:^|_)c\d', transform) is not None
        size = re.search(r'(?:^|_)[sp](\d+)x(\d+)(?:_|$)', transform)
        width = photo.get('width') or (int(size[1]) if size else 0)
        height = photo.get('height') or (int(size[2]) if size else 0)
        # Logged-out responses sometimes omit dimensions even for the untouched photo.
        unscaled = not size and transform.startswith(('dst-jpg', 'dst-webp'))
        return not cropped, unscaled, width * height

    return max(photos, key=quality)


class InstagramStoryIE(BaseInstagramStoryIE, plugin_name='fetchy-story-images'):
    def _real_extract(self, url):
        username, story_id = self._match_valid_url(url).group('user', 'id')
        display_id = story_id or username
        options = {'impersonate': self._can_impersonate and self._is_web_app}
        headers = {**self._api_headers, 'Referer': url}
        single = username != 'highlights' and story_id and not self._yes_playlist(username, story_id)
        if single and self._is_logged_in:
            item = traverse_obj(self._download_json(
                f'{self._API_BASE_URL}/media/{story_id}/info/', display_id, 'Downloading story info',
                fatal=False, headers=headers, **options), ('items', 0, {dict})) or {}
            owner = traverse_obj(item, ('user', 'username', {str}), default='')
            if str(item.get('pk', '')).split('_')[0] == story_id and owner.lower() == username.lower():
                return self._extract_product(item, get_comments=False)
        if username == 'highlights':
            reel_id = f'highlight:{story_id}'
        else:
            webpage = self._download_webpage(url, display_id, fatal=False, **options) or ''
            user = next((user for match in re.finditer(r'"user":\s*(?=\{)', webpage)
                         if (user := self._search_json(r'', webpage[match.end():], 'story owner',
                                                       display_id, default={}))
                         and str(user.get('username', '')).lower() == username.lower()), {})
            user_id = user.get('pk') or user.get('id')
            if not str(user_id).isdigit():
                user_id = traverse_obj(self._download_json(
                    'https://www.instagram.com/api/v1/users/web_profile_info/', display_id,
                    'Finding story owner', fatal=False, headers=self._api_headers,
                    query={'username': username}, **options), ('data', 'user', 'id'))
            if not str(user_id).isdigit():
                self.raise_login_required('Instagram did not expose this story owner')
            reel_id = str(user_id)

        try:
            response = self._download_json(
                f'{self._API_BASE_URL}/feed/reels_media/', display_id, 'Downloading story media',
                headers=headers, query={'reel_ids': reel_id}, **options)
        except ExtractorError as error:
            if isinstance(error.cause, HTTPError) and error.cause.status in (401, 403):
                self.raise_login_required('You need to log in to access this story')
            raise
        reel = traverse_obj(response, ('reels', reel_id, {dict}))
        if not reel:
            if self._is_logged_in and response.get('status') == 'ok':
                raise ExtractorError('Story not found or expired', expected=True)
            self.raise_login_required('You need to log in to access this story')
        user = traverse_obj(reel, ('user', {dict})) or {}
        items = traverse_obj(reel, ('items', ..., {dict}))
        if wanted := parse_qs(urlsplit(url).query).get('story_media_id', [''])[0].split('_')[0]:
            # A shared highlight link names the one item that was on screen.
            items = [item for item in items if str(item.get('pk', '')).split('_')[0] == wanted] or items
        if single:
            items = [item for item in items if str(item.get('pk', '')).split('_')[0] == story_id]
        if not items:
            raise ExtractorError('Story not found or expired', expected=True)
        entries = [self._extract_product({**item, 'user': item.get('user') or user}, get_comments=False)
                   for item in items]
        if single:
            return entries[0]
        return self.playlist_result(entries, story_id or reel_id, reel.get('title') or f'Story by {username}')

    def _extract_product(self, product_info, *args, **kwargs):
        info = super()._extract_product(product_info, *args, **kwargs)
        # image_versions2 is original media only when the API says media_type=1.
        # Video posters never become downloadable photos.
        if product_info.get('media_type') == 1 and not info.get('formats'):
            photos = info.get('thumbnails') or []
            if photos:
                photo = _best_photo(photos)
                info['formats'] = [{
                    **photo, 'format_id': 'fetchy-story-image',
                    'ext': determine_ext(photo['url'], default_ext='jpg'),
                    'vcodec': 'none', 'acodec': 'none',
                }]
                info['fetchy_story_image'] = True
        return info


class InstagramIE(BaseInstagramIE, plugin_name='fetchy-post-images'):
    def _extract_product_media(self, media):
        info = super()._extract_product_media(media)
        if media.get('media_type') == 1 and not info.get('formats') and info.get('thumbnails'):
            photo = _best_photo(info['thumbnails'])
            info.update(fetchy_original_image=True, formats=[{
                **photo, 'format_id': 'fetchy-image', 'ext': determine_ext(photo['url'], default_ext='jpg'),
                'vcodec': 'none', 'acodec': 'none',
            }])
        return info
