part of '../main.dart';

const _qualityOptions = {
  0: '최고 품질',
  2160: '2160p',
  1440: '1440p',
  1080: '1080p',
  720: '720p',
  480: '480p',
  360: '360p',
};
const _audioOptions = {'m4a': 'M4A', 'mp3': 'MP3', 'opus': 'Opus'};
const _videoOptions = {'mp4': 'MP4', 'webm': 'WebM', 'mkv': 'MKV'};
const _networkOptions = {
  'wifi': 'Wi-Fi만',
  'noCellular': '모바일 데이터 제외',
  'all': '모든 연결',
};
const _settingsLabels = {
  'download': '다운로드 기본값',
  'storage': '저장 및 정리',
  'network': '다운로드 연결',
  'accounts': '플랫폼 로그인',
  'app': '앱 및 지원',
};

extension _FetchySettings on _FetchyAppState {
  Color get settingsMuted => Theme.of(pageContext).colorScheme.onSurfaceVariant;

  String get networkMode => settings['wifiOnly'] == true
      ? 'wifi'
      : settings['mobileData'] == false
      ? 'noCellular'
      : 'all';

  Widget settingsRow(
    String title, {
    IconData? icon,
    String? value,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 22),
                const SizedBox(width: 16),
              ],
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(pageContext).textTheme.titleSmall,
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(color: settingsMuted, fontSize: 13),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, color: settingsMuted, size: 18),
            ],
          ),
        ),
      ),
    ),
  );

  Widget toggle(String key, String title) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    value: settings[key] == true,
    onChanged: (value) => mutate('settingsSet', {'key': key, 'value': value}),
  );

  Future<T?> optionSheet<T>(
    String title,
    Map<T, String> options,
    dynamic selected, {
    String? note,
  }) => showModalBottomSheet<T>(
    context: pageContext,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 6),
                child: Text(note, style: Theme.of(context).textTheme.bodySmall),
              ),
            const SizedBox(height: 8),
            for (final option in options.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(option.value),
                selected: option.key == selected,
                trailing: option.key == selected
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.pop(context, option.key),
              ),
          ],
        ),
      ),
    ),
  );

  Widget choice(
    String key,
    String title,
    Map<dynamic, String> options, {
    String? note,
  }) => settingsRow(
    title,
    value: options[settings[key]],
    onTap: () async {
      final value = await optionSheet(
        title,
        options,
        settings[key],
        note: note,
      );
      if (value == null || !mounted) return;
      if (key == 'duplicates' &&
          value == 'replace' &&
          !await confirm(
            '중복 파일 덮어쓰기',
            '같은 이름의 기존 파일이 새 파일로 교체됩니다.',
            action: '덮어쓰기',
          )) {
        return;
      }
      await mutate('settingsSet', {'key': key, 'value': value});
    },
  );

  List<Widget> settingsPage() {
    final accounts = asMaps(snapshot['cookies']);
    final saved = accounts.map((account) => '${account['platform']}').toSet();
    final needsAttention = asMaps(snapshot['loginStates'])
        .where((row) => row['state'] == 'expired' || row['state'] == 'invalid')
        .length;
    final theme = switch (settings['theme']) {
      'light' => '라이트',
      'dark' => '다크',
      _ => '시스템',
    };
    List<Widget> rows = switch (settingsSection) {
      'download' => [
        choice('quality', '기본 영상 화질', _qualityOptions),
        choice('videoFormat', '영상 형식', _videoOptions),
        choice('audioFormat', '오디오 형식', _audioOptions),
        toggle('resume', '이어받기'),
        toggle('audioMetadata', '오디오 정보 저장'),
        toggle('audioCover', '오디오 커버 저장'),
      ],
      'storage' => [
        migrationCard(),
        settingsRow('저장 위치', value: rootName, onTap: changeStorageLocation),
        toggle('platformFolders', '플랫폼별 폴더'),
        choice('nameRule', '파일 이름', {
          'title_id': '제목 + ID',
          'title': '제목',
          'date_title': '날짜 + 제목',
        }),
        choice('duplicates', '중복 파일', {
          'rename': '새 이름으로 저장',
          'skip': '건너뛰기',
          'replace': '덮어쓰기',
        }),
        choice('fileDate', '파일 날짜', {
          'download': '저장 시각',
          'source': '게시 시각',
        }, note: '게시 시각이 없으면 저장 시각을 사용합니다. 갤러리 날짜는 촬영 정보에 따라 달라질 수 있어요.'),
      ],
      'network' => [
        settingsRow(
          '연결 방식',
          value: _networkOptions[networkMode],
          onTap: () async {
            final value = await optionSheet(
              '연결 방식',
              _networkOptions,
              networkMode,
            );
            if (value != null && mounted) {
              await mutate('networkModeSet', {'mode': value});
            }
          },
        ),
        choice('concurrency', '동시 다운로드 수', {
          1: '1개',
          2: '2개',
          3: '3개',
          4: '4개',
        }),
        choice('retries', '재시도 횟수', {
          0: '사용 안 함',
          1: '1회',
          2: '2회',
          3: '3회',
          4: '4회',
          5: '5회',
        }),
      ],
      'accounts' => [
        if (addingLogin)
          for (final platform in cookiePlatforms.where(
            (p) => !saved.contains(p),
          ))
            cookieTile(platform, connected: false)
        else ...[
          for (final platform in saved) cookieTile(platform, connected: true),
          if (cookiePlatforms.any((p) => !saved.contains(p)))
            settingsRow(
              '플랫폼 추가',
              icon: Icons.add_rounded,
              onTap: () => redraw(() => addingLogin = true),
            ),
        ],
      ],
      'app' => [
        choice('theme', '화면 테마', {
          'system': '시스템',
          'light': '라이트',
          'dark': '다크',
        }),
        toggle('notifications', '다운로드 알림'),
        settingsRow(
          '문제 진단 공유',
          onTap: () async {
            if (await confirm(
              '문제 진단 공유',
              '쿠키·계정·원본 링크·제목은 공유에서 제외됩니다.',
              action: '공유',
            )) {
              await invoke('diagnosticsShare');
            }
          },
        ),
        settingsRow(
          '임시 파일 정리',
          onTap: () async {
            if (await confirm('임시 파일 정리', '사용하지 않는 임시 파일을 삭제할까요?') &&
                await mutate('cleanup')) {
              redraw(() {
                fileDetails.clear();
                requestedDetails.clear();
              });
            }
          },
        ),
        settingsRow(
          '브라우저 세션 초기화',
          onTap: () async {
            if (await confirm(
              '브라우저 세션 초기화',
              '인앱 브라우저의 모든 사이트에서 로그아웃합니다.',
              action: '초기화',
            )) {
              await mutate('browserCookiesClear');
            }
          },
        ),
        settingsRow('오픈소스 라이선스', onTap: showLicenses),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('다운로드 엔진'),
          subtitle: Text(
            asMap(snapshot['engine'])['ytDlp']?.toString() ?? '준비 중',
          ),
        ),
      ],
      _ => [
        if (asMap(snapshot['storageMigration']).isNotEmpty) migrationCard(),
        settingsRow(
          _settingsLabels['download']!,
          icon: Icons.download_outlined,
          value:
              '${_qualityOptions[settings['quality']]} · ${_videoOptions[settings['videoFormat']]}',
          onTap: () => redraw(() => settingsSection = 'download'),
        ),
        settingsRow(
          _settingsLabels['storage']!,
          icon: Icons.folder_outlined,
          value: rootName,
          onTap: () => redraw(() => settingsSection = 'storage'),
        ),
        settingsRow(
          _settingsLabels['network']!,
          icon: Icons.wifi_rounded,
          value: _networkOptions[networkMode],
          onTap: () => redraw(() => settingsSection = 'network'),
        ),
        settingsRow(
          _settingsLabels['accounts']!,
          icon: Icons.person_outline_rounded,
          value: needsAttention > 0
              ? '확인 필요 $needsAttention개'
              : saved.isNotEmpty
              ? '${saved.length}개 연결'
              : null,
          onTap: () => redraw(() => settingsSection = 'accounts'),
        ),
        settingsRow(
          _settingsLabels['app']!,
          icon: Icons.tune_rounded,
          value: theme,
          onTap: () => redraw(() => settingsSection = 'app'),
        ),
      ],
    };
    return [
      const SizedBox(height: 8),
      for (var i = 0; i < rows.length; i++) ...[
        rows[i],
        if (i < rows.length - 1) const Divider(),
      ],
    ];
  }

  Future<void> showLicenses() async {
    final text = await invoke('licenses');
    if (!mounted || text is! String) return;
    await showDialog<void>(
      context: pageContext,
      builder: (context) => AlertDialog(
        title: const Text('오픈소스 라이선스'),
        content: SizedBox(
          width: 600,
          child: SingleChildScrollView(child: SelectableText(text)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('닫기'),
          ),
        ],
      ),
    );
  }

  Set<String> get cookiePlatforms => {
    'instagram',
    'youtube',
    'tiktok',
    'x',
    ...((snapshot['cookiePlatforms'] as List?) ?? const []).map((p) => '$p'),
    ...asMaps(snapshot['cookies']).map((c) => '${c['platform']}'),
  };

  Widget cookieTile(String platform, {required bool connected}) {
    final state = asMaps(snapshot['loginStates'])
        .where((s) => s['platform'] == platform)
        .firstOrNull;
    final status = switch (state?['state']) {
      'valid' => '로그인 확인됨',
      'invalid' || 'expired' => '다시 연결 필요',
      'unknown' => '확인 불가',
      _ => '세션 저장됨',
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: PlatformMark(platform),
      title: Text(platformName(platform)),
      subtitle: connected ? Text(status) : null,
      trailing: checkingLogins.contains(platform)
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right_rounded),
      onTap: () => cookieDialog(platform, connected: connected),
    );
  }

  Future<void> cookieDialog(String platform, {required bool connected}) async {
    final action = await optionSheet(platformName(platform), {
      'cookiesLogin': '브라우저로 로그인',
      if (connected) 'cookiesCheck': '로그인 상태 확인',
      'cookiesImport': '쿠키 파일 가져오기',
      if (connected) 'cookiesDelete': '다운로드 연결 해제',
    }, null);
    if (action == null || !mounted) return;
    if (action == 'cookiesCheck') {
      if (!checkingLogins.add(platform)) return;
      redraw(() {});
      try {
        await mutate(action, {'platform': platform});
      } finally {
        redraw(() => checkingLogins.remove(platform));
      }
      return;
    }
    if (action == 'cookiesDelete' &&
        !await confirm(
          '다운로드 연결 해제',
          '${platformName(platform)}의 저장된 로그인 정보를 삭제할까요?',
        )) {
      return;
    }
    await mutate(action, {'platform': platform});
    if (action == 'cookiesImport' || action == 'cookiesLogin') {
      redraw(() => addingLogin = false);
    }
  }
}
