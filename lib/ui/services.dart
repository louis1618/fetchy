import 'package:flutter/painting.dart';

/// One site Fetchy knows: its name, its colour, and where to open or sign in.
class Service {
  const Service(
    this.id,
    this.name,
    this.color, {
    this.home = '',
    this.login,
    this.logo = false,
    this.deep = false,
  });
  final String id;
  final String name;
  final Color color;
  final String home;

  /// Key of the native login store, or null when public posts need no login.
  final String? login;
  final bool logo;

  /// Near-black colours that must turn light on a dark ground.
  final bool deep;

  String get host => Uri.tryParse(home)?.host.replaceFirst('www.', '') ?? '';
}

Service _own(
  String id,
  String name,
  int color,
  String home, {
  bool logo = false,
  bool deep = false,
}) => Service(
  id,
  name,
  Color(0xff000000 | color),
  home: home,
  login: id,
  logo: logo,
  deep: deep,
);

/// Listed in the order people see them on the login screen.
final services = <String, Service>{
  for (final s in [
    _own(
      'youtube',
      'YouTube',
      0xc4302b,
      'https://www.youtube.com/',
      logo: true,
    ),
    _own(
      'instagram',
      'Instagram',
      0xb83280,
      'https://www.instagram.com/',
      logo: true,
    ),
    _own('x', 'X', 0x17181b, 'https://x.com/', logo: true, deep: true),
    _own('tiktok', 'TikTok', 0x0f7c80, 'https://www.tiktok.com/', logo: true),
    _own(
      'facebook',
      'Facebook',
      0x2b5cb8,
      'https://www.facebook.com/',
      logo: true,
    ),
    _own(
      'threads',
      'Threads',
      0x3a3d42,
      'https://www.threads.com/',
      deep: true,
    ),
    _own('reddit', 'Reddit', 0xc4481c, 'https://www.reddit.com/', logo: true),
    _own(
      'pinterest',
      'Pinterest',
      0xa81f35,
      'https://www.pinterest.com/',
      logo: true,
    ),
    _own('naver', '네이버', 0x1f7a45, 'https://tv.naver.com/'),
    _own('soop', 'SOOP', 0x2a62a8, 'https://www.sooplive.com/'),
    _own('twitch', 'Twitch', 0x6a45b0, 'https://www.twitch.tv/'),
    _own('vimeo', 'Vimeo', 0x24789c, 'https://vimeo.com/'),
    _own('soundcloud', 'SoundCloud', 0xb85414, 'https://soundcloud.com/'),
    _own('bilibili', 'Bilibili', 0x2583a3, 'https://www.bilibili.com/'),
    _own('douyin', 'Douyin', 0x2d2f33, 'https://www.douyin.com/', deep: true),
    _own('weibo', 'Weibo', 0xb5382c, 'https://weibo.com/'),
    _own('kakao', '카카오', 0x8a6d00, 'https://tv.kakao.com/'),
    _own('vk', 'VK', 0x2f68b0, 'https://vk.com/'),
    _own('ok', 'OK.ru', 0xb8620c, 'https://ok.ru/'),
    _own('bandcamp', 'Bandcamp', 0x37798a, 'https://bandcamp.com/'),
    _own('mixcloud', 'Mixcloud', 0x5a3fa8, 'https://www.mixcloud.com/'),
    const Service(
      'chzzk',
      '치지직',
      Color(0xff17774f),
      home: 'https://chzzk.naver.com/',
      login: 'naver',
    ),
    const Service(
      'bluesky',
      'Bluesky',
      Color(0xff1f6fd0),
      home: 'https://bsky.app/',
    ),
    const Service(
      'linkedin',
      'LinkedIn',
      Color(0xff2a5f9e),
      home: 'https://www.linkedin.com/',
    ),
    const Service(
      'rumble',
      'Rumble',
      Color(0xff4b7d20),
      home: 'https://rumble.com/',
    ),
    const Service('kick', 'Kick', Color(0xff2f8020), home: 'https://kick.com/'),
    const Service(
      'streamable',
      'Streamable',
      Color(0xff2a6fb5),
      home: 'https://streamable.com/',
    ),
  ])
    s.id: s,
};

const _aliases = {
  'twitter': 'x',
  'x (twitter)': 'x',
  'naver tv': 'naver',
  'naver blog': 'naver',
  'naver cafe': 'naver',
  'naver band': 'naver',
  'kakaotv': 'kakao',
  'kakaostory': 'kakao',
  'ok.ru': 'ok',
};
const _labels = {
  'naver tv': '네이버 TV',
  'naver blog': '네이버 블로그',
  'naver cafe': '네이버 카페',
  'naver band': '네이버 밴드',
  'kakaotv': '카카오TV',
  'kakaostory': '카카오스토리',
};
const _hosts = {
  'youtube.com': 'youtube',
  'youtu.be': 'youtube',
  'instagram.com': 'instagram',
  'x.com': 'x',
  'twitter.com': 'x',
  't.co': 'x',
  'tiktok.com': 'tiktok',
  'facebook.com': 'facebook',
  'fb.watch': 'facebook',
  'threads.com': 'threads',
  'threads.net': 'threads',
  'reddit.com': 'reddit',
  'redd.it': 'reddit',
  'pinterest.com': 'pinterest',
  'pin.it': 'pinterest',
  'chzzk.naver.com': 'chzzk',
  'naver.com': 'naver',
  'naver.me': 'naver',
  'sooplive.com': 'soop',
  'afreecatv.com': 'soop',
  'twitch.tv': 'twitch',
  'vimeo.com': 'vimeo',
  'soundcloud.com': 'soundcloud',
  'bilibili.com': 'bilibili',
  'b23.tv': 'bilibili',
  'douyin.com': 'douyin',
  'weibo.com': 'weibo',
  'weibo.cn': 'weibo',
  'kakao.com': 'kakao',
  'vk.com': 'vk',
  'vkvideo.ru': 'vk',
  'ok.ru': 'ok',
  'bandcamp.com': 'bandcamp',
  'mixcloud.com': 'mixcloud',
  'bsky.app': 'bluesky',
  'linkedin.com': 'linkedin',
  'rumble.com': 'rumble',
  'kick.com': 'kick',
  'streamable.com': 'streamable',
};

const _plain = Color(0xff1d4ed8);

/// The service behind a native platform label, or behind the link itself.
Service serviceOf(dynamic platform, [dynamic url]) {
  final label = platform == null ? '' : '$platform'.trim();
  final key = label.toLowerCase();
  final known = services[_aliases[key] ?? key];
  if (known != null) {
    final name = _labels[key];
    return name == null
        ? known
        : Service(
            known.id,
            name,
            known.color,
            home: known.home,
            login: known.login,
          );
  }
  final host = Uri.tryParse('${url ?? ''}')?.host.toLowerCase() ?? '';
  if (label.isEmpty || key == 'web page' || key == 'other') {
    final site = _hosts.entries
        .where((e) => host == e.key || host.endsWith('.${e.key}'))
        .firstOrNull;
    if (site != null) return services[site.value]!;
    final name = host.replaceFirst(RegExp(r'^(www|m)\.'), '');
    return Service(
      '',
      name.isEmpty ? '웹 페이지' : name,
      _plain,
      home: host.isEmpty ? '' : 'https://$host/',
    );
  }
  return Service('', label, _plain, home: host.isEmpty ? '' : 'https://$host/');
}
