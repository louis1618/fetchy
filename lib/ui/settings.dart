part of '../main.dart';

const _qualityOptions = {
  0: '가장 선명하게',
  2160: '2160p',
  1440: '1440p',
  1080: '1080p',
  720: '720p',
  480: '480p',
  360: '360p',
};
const _audioOptions = {'m4a': 'M4A', 'mp3': 'MP3', 'opus': 'Opus'};
const _videoOptions = {'mp4': 'MP4', 'webm': 'WebM', 'mkv': 'MKV'};

extension _Settings on _FetchyAppState {
  void openSettings() => openPage<void>(settingsPage);

  Widget settingsPage(BuildContext context) {
    final tone = Tone.of(context);
    final signedIn = asMaps(snapshot['loginStates'])
        .where((s) => s['state'] != 'none')
        .length;
    final alerts = loginAlerts;
    Widget group(String? title, List<Widget> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) Head(title),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Rows(rows),
        ),
      ],
    );
    final engine = asMap(snapshot['engine']);
    final version = engine['ytDlp']?.toString();
    return Scaffold(
      appBar: pageBar(context, '설정'),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 6, bottom: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: migrationCard(context),
              ),
              group(null, [
                RowTile(
                  '로그인한 서비스',
                  icon: Icons.person_outline_rounded,
                  sub: alerts > 0 ? null : '비공개 글을 받을 때 필요해요',
                  subWidget: alerts > 0
                      ? Text(
                          '$alerts곳은 다시 로그인해야 해요',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tone.bad,
                          ),
                        )
                      : null,
                  value: '$signedIn곳',
                  onTap: () {
                    showLibrary();
                    redraw(() => tab = 1);
                  },
                ),
              ]),
              group('받을 때', [
                option('quality', '기본 화질', _qualityOptions),
                option('videoFormat', '영상 파일 형식', _videoOptions),
                option('audioFormat', '소리 파일 형식', _audioOptions),
                RowTile(
                  '받을 수 있는 연결',
                  value: _connections[anyNetwork],
                  onTap: () async {
                    final value = await optionSheet(
                      '받을 수 있는 연결',
                      _connections,
                      anyNetwork,
                    );
                    if (value != null) {
                      await mutate('networkModeSet', {
                        'mode': value ? 'all' : 'wifi',
                      });
                    }
                  },
                ),
                option('concurrency', '한 번에 받는 개수', {
                  for (var n = 1; n <= 4; n++) n: '$n개',
                }),
                option('retries', '실패하면 다시 시도', {
                  0: '안 함',
                  for (var n = 1; n <= 5; n++) n: '$n번까지',
                }),
                toggleRow('resume', '끊긴 곳부터 이어받기'),
              ]),
              group('저장할 때', [
                RowTile(
                  '저장할 곳',
                  sub: ownFolder ? '앱을 지우면 파일도 함께 지워져요' : null,
                  value: rootName,
                  onTap: changeStorageLocation,
                ),
                toggleRow('platformFolders', '서비스별 폴더에 나눠 담기'),
                option('nameRule', '파일 이름', const {
                  'title_id': '제목 + ID',
                  'title': '제목',
                  'date_title': '날짜 + 제목',
                }),
                option('duplicates', '같은 파일이 있을 때', const {
                  'rename': '새 이름으로 저장',
                  'skip': '건너뛰기',
                  'replace': '덮어쓰기',
                }),
                option('fileDate', '파일 날짜', const {
                  'download': '저장한 시각',
                  'source': '글이 올라온 시각',
                }, note: '올라온 시각을 모르면 저장한 시각을 써요.'),
                toggleRow('audioMetadata', '소리 파일에 제목·가수·앨범 넣기'),
                toggleRow('audioCover', '소리 파일에 커버 넣기'),
              ]),
              group('앱', [
                option('theme', '화면 밝기', const {
                  'system': '시스템 설정 따라가기',
                  'light': '밝게',
                  'dark': '어둡게',
                }),
                toggleRow('notifications', '받기 알림', sub: '진행 상황과 끝난 것을 알려 줘요'),
              ]),
              group('문제가 있을 때', [
                RowTile(
                  '진단 파일 보내기',
                  sub: '계정, 링크, 제목은 빠져요',
                  onTap: shareReport,
                ),
                RowTile('임시 파일 비우기', onTap: clearTemporary),
                RowTile('앱 안 브라우저 초기화', onTap: resetBrowser),
                RowTile(
                  '받기 엔진',
                  sub: version == null ? '기기 안에서 실행돼요' : 'yt-dlp $version',
                  value: engine['status'] == 'unavailable'
                      ? '문제가 있어요'
                      : version == null
                      ? '준비하는 중'
                      : '준비됨',
                ),
                RowTile('오픈소스 라이선스', onTap: showLicenses),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  static const _connections = {true: 'Wi-Fi와 모바일 데이터', false: 'Wi-Fi에서만'};
  bool get anyNetwork =>
      settings['wifiOnly'] != true && settings['mobileData'] != false;

  bool get ownFolder =>
      RegExp(r'^content://com\.luverse\.fetchy(\.trial)?\.documents/')
          .hasMatch('${settings['rootUri']}');

  Widget toggleRow(String key, String title, {String? sub}) => SwitchRow(
    title,
    settings[key] == true,
    (value) => mutate('settingsSet', {'key': key, 'value': value}),
    sub: sub,
  );

  Widget option(
    String key,
    String title,
    Map<dynamic, String> options, {
    String? note,
  }) => RowTile(
    title,
    value: options[settings[key]] ?? options.values.first,
    onTap: () async {
      final value = await optionSheet(
        title,
        options,
        settings[key] ?? options.keys.first,
        note: note,
      );
      if (value == null || !mounted) return;
      if (key == 'duplicates' &&
          value == 'replace' &&
          !await confirm(
            '있던 파일을 덮어쓸까요?',
            '이름이 같으면 예전 파일이 새 파일로 바뀌어요. 되돌릴 수 없어요.',
            yes: '덮어쓰기',
          )) {
        return;
      }
      await mutate('settingsSet', {'key': key, 'value': value});
    },
  );

  Future<void> shareReport({dynamic id}) async {
    if (await confirm(
      '진단 파일을 보낼까요?',
      '문제를 찾는 데 필요한 기록만 담아요. 계정, 쿠키, 링크, 제목은 빠져요.',
      yes: '보내기',
      no: '취소',
      danger: false,
    )) {
      await invoke('diagnosticsShare', {'id': ?id});
    }
  }

  Future<void> clearTemporary() async {
    if (!await confirm(
      '임시 파일을 비울까요?',
      '받다가 남은 조각만 지워요. 보관함 파일은 그대로예요.',
      yes: '비우기',
      no: '취소',
      danger: false,
    )) {
      return;
    }
    if (await mutate('cleanup')) {
      redraw(() {
        fileDetails.clear();
        requestedDetails.clear();
      });
      say('임시 파일을 비웠어요.');
    }
  }

  Future<void> resetBrowser() async {
    if (await confirm(
          '앱 안 브라우저를 초기화할까요?',
          '브라우저에 남은 방문 기록과 로그인을 지워요. 받기에 쓰는 로그인은 그대로예요.',
          yes: '초기화',
          no: '취소',
        ) &&
        await mutate('browserCookiesClear')) {
      say('브라우저를 초기화했어요.');
    }
  }

  Future<void> showLicenses() async {
    final text = await invoke('licenses');
    if (!mounted || text is! String) return;
    await openPage<void>(
      (context) => Scaffold(
        appBar: pageBar(context, '오픈소스 라이선스'),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: SelectableText(
              text,
              style: const TextStyle(fontSize: 12, height: 1.5),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> changeStorageLocation() async {
    final choice = await menuSheet('저장할 곳', [
      ('new', '새로 받는 것부터 바꾸기', Icons.folder_outlined, '받아 둔 파일은 지금 자리에 있어요'),
      ('move', '받아 둔 파일도 옮기기', Icons.drive_file_move_outlined, '하나씩 확인하면서 옮겨요'),
    ], sub: ownFolder ? '지금 폴더의 파일은 앱을 지우면 함께 지워져요' : null);
    if (choice != null) {
      await mutate('chooseRoot', {'migrate': choice == 'move'});
    }
  }

  Widget migrationCard(BuildContext context) {
    final tone = Tone.of(context);
    final migration = asMap(snapshot['storageMigration']);
    final completed = asMap(settings['lastMigration']);
    final now = migration.isNotEmpty;
    if (!now && completed.isEmpty) return const SizedBox.shrink();
    final failed = migration['state'] == 'failed';
    final done = (migration['done'] as num?)?.toInt() ?? 0;
    final total = (migration['total'] as num?)?.toInt() ?? 0;
    final missing = (completed['missing'] as num?)?.toInt() ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: failed ? tone.badPanel : tone.panel,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Text(
            now
                ? failed
                      ? '파일을 다 옮기지 못했어요'
                      : '파일을 옮기는 중이에요'
                : '파일을 모두 옮겼어요',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          Text(
            now
                ? [
                    '$total개 중 $done개를 ‘${migration['destinationName'] ?? '새 폴더'}’로 옮겼어요.',
                    if (failed) '${migration['error'] ?? ''}',
                  ].where((s) => s.isNotEmpty).join('\n')
                : missing > 0
                ? '찾을 수 없는 파일 $missing개는 예전 자리의 기록으로 남겨 두었어요.'
                : '‘${completed['destinationName'] ?? '새 폴더'}’에 있어요.',
            style: TextStyle(fontSize: 14, height: 1.45, color: tone.muted),
          ),
          if (failed)
            Btn('이어서 옮기기', () => mutate('migrationRetry'), look: Look.main)
          else if (now)
            LinearProgressIndicator(
              value: total == 0 ? 0 : done / total,
              minHeight: 4,
              borderRadius: BorderRadius.circular(4),
            ),
        ],
      ),
    );
  }
}
