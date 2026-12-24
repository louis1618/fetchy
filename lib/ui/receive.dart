part of '../main.dart';

/// The link in hand: its card in the library, the sheet to change it, and the share window.
extension _Receive on _FetchyAppState {
  String sizeText(num bytes) {
    if (bytes <= 0) return '';
    final mega = bytes / 1000000;
    if (mega >= 1000) return '${(mega / 1000).toStringAsFixed(1)} GB';
    if (mega < .1) return '${math.max(1, (bytes / 1000).round())} KB';
    return '${mega < 10 ? mega.toStringAsFixed(1) : mega.round()} MB';
  }

  num get pickedBytes {
    var total = 0;
    for (final asset in choices) {
      final format = formatOf(asset);
      if (format == null) continue;
      final size = _FetchyAppState.bytesOf(asset, format);
      if (size == 0) return 0;
      total += size;
    }
    return total;
  }

  String resolution(Map<String, dynamic> format) {
    final height = _FetchyAppState.heightOf(format);
    return height > 0
        ? '${height}p'
        : format['automatic'] == true
        ? '자동'
        : '';
  }

  /// "사진 3장, 영상 2개 · 1080p · Instagram"
  String get pickedText {
    final counts = <String, int>{};
    String quality = '';
    for (final asset in choices) {
      final format = formatOf(asset);
      if (format == null) continue;
      final kind = kindOf(asset)!;
      counts.update(kind, (n) => n + 1, ifAbsent: () => 1);
      if (kind == 'video' && quality.isEmpty) quality = resolution(format);
    }
    if (counts.isEmpty) return '고른 것이 없어요';
    return [
      [
        if (counts['image'] case final n?) '사진 $n장',
        if (counts['video'] case final n?) '영상 $n개',
        if (counts['audio'] case final n?) '소리 $n개',
      ].join(', '),
      if (quality.isNotEmpty) quality,
      if (counts.containsKey('audio')) audioFormatText,
      folderLabel,
    ].where((s) => s.isNotEmpty).join(' · ');
  }

  String get audioFormatText =>
      '${formatOf(choices.first)?['ext'] ?? ''}'.toUpperCase();

  String get folderLabel {
    if (folderId != null) {
      return '${folders.where((f) => f['id'] == folderId).firstOrNull?['name'] ?? ''}';
    }
    if (settings['platformFolders'] != true) return rootName;
    return folders
            .where(
              (f) =>
                  f['platform'] != null &&
                  serviceOf(f['platform']).id == service.id &&
                  service.id.isNotEmpty,
            )
            .firstOrNull?['name']
            ?.toString() ??
        service.name;
  }

  Glyph get linkGlyph {
    if (stage == Stage.ready && choices.length > 1) return Glyph.image;
    final asset = choices.firstOrNull;
    return asset == null ? Glyph.none : glyphOf(kindOf(asset));
  }

  String get linkTitle =>
      '${analysis?['title'] ?? preview?['title'] ?? service.name}'.trim();

  String get linkHost =>
      Uri.tryParse(link)?.host.replaceFirst('www.', '') ?? '';

  Widget cover(String? source, {double radius = 0}) {
    final ticket = epoch;
    return MediaCover(
      source: source,
      radius: radius,
      icon: soundOnly ? Icons.graphic_eq_rounded : Icons.image_outlined,
      onImageReady: () {
        if (ticket != epoch || previewImageReported || watch == null) return;
        previewImageReported = true;
        debugPrint(
          'FetchyPreview image elapsedMs=${watch!.elapsedMilliseconds}',
        );
      },
    );
  }

  // --------------------------------------------------------------- library card

  Widget linkCard(BuildContext context) {
    final tone = Tone.of(context);
    Widget top(String title, String sub, Widget mark, {bool close = true}) =>
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          spacing: 12,
          children: [
            mark,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      height: 1.35,
                      letterSpacing: -.3,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: tone.muted,
                    ),
                  ),
                ],
              ),
            ),
            if (close)
              IconButton(
                tooltip: '이 링크 치우기',
                onPressed: dropLink,
                icon: const Icon(Icons.close_rounded),
              ),
          ],
        );
    final parts = switch (stage) {
      Stage.checking => [
        top(
          preview?['title']?.toString() ?? '${service.name}에서 확인하는 중',
          checkingText,
          FillDrop(service),
        ),
        SizedBox(
          height: 96,
          child: cover(preview?['thumbnail']?.toString(), radius: 16),
        ),
        if (slow) Btn('원본 열기', () => openSite(link)),
      ],
      Stage.stuck => [
        top(
          problem!.title,
          '${service.name} · $linkHost',
          Drop(service, glyph: Glyph.no),
        ),
        Text(
          problem!.detail,
          style: TextStyle(fontSize: 15, height: 1.45, color: tone.muted),
        ),
        Btn(problem!.action, () => fix(problem!), look: Look.blue),
        if (problem!.fix != Fix.original)
          Center(
            child: TextButton(
              onPressed: () => openSite(link),
              child: const Text('원본 열기'),
            ),
          ),
      ],
      Stage.ready => [
        if (copied)
          Text(
            '방금 복사한 링크예요',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tone.blue,
            ),
          ),
        top(linkTitle, linkSub, Drop(service, glyph: linkGlyph)),
        strip(context),
        InkWell(
          onTap: openReceive,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Row(
              spacing: 10,
              children: [
                Expanded(
                  child: Text(
                    pickedText,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      color: tone.muted,
                    ),
                  ),
                ),
                Text(
                  '바꾸기',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: tone.blue,
                  ),
                ),
              ],
            ),
          ),
        ),
        saveButton(context),
      ],
      _ => [
        top(
          linkTitle,
          service.name,
          Drop(service, glyph: linkGlyph),
          close: false,
        ),
        saveButton(context),
      ],
    };
    return Semantics(
      container: true,
      label: '받을 링크',
      child: Container(
        margin: const EdgeInsets.fromLTRB(20, 2, 20, 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: tone.panel,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: parts,
        ),
      ),
    );
  }

  String get checkingText => slow
      ? '사이트 답이 늦어지고 있어요. 계속 확인하고 있어요'
      : preview != null
      ? '${service.name}에서 확인하는 중'
      : linkHost;

  String get linkSub {
    final author =
        assets.firstOrNull?['creator'] ?? assets.firstOrNull?['artist'];
    return '${service.name}${author == null ? '' : ' · $author'}';
  }

  Widget strip(BuildContext context) {
    final shown = choices.isEmpty ? assets : choices;
    final row = shown.take(5).toList();
    return Semantics(
      button: true,
      label: '받을 것 고르기',
      excludeSemantics: true,
      onTap: openReceive,
      child: GestureDetector(
        onTap: openReceive,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: row.length == 1 ? 150 : 96,
            child: Row(
              spacing: 4,
              children: [
                for (final (i, asset) in row.indexed)
                  Expanded(
                    child: Opacity(
                      opacity: picked.containsKey('${asset['id']}') ? 1 : .25,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          cover(
                            asset['thumbnail']?.toString() ??
                                preview?['thumbnail']?.toString(),
                          ),
                          if (durationLabel(asset['duration']).isNotEmpty)
                            Positioned(
                              right: 5,
                              top: 5,
                              child: _TimeTag(durationLabel(asset['duration'])),
                            ),
                          if (i == 4 && shown.length > 5)
                            ColoredBox(
                              color: const Color(0x99000000),
                              child: Center(
                                child: Text(
                                  '+${shown.length - 4}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// One button from start to end: save, progress, done.
  Widget saveButton(BuildContext context) {
    if (stage == Stage.saved) {
      return Semantics(
        liveRegion: true,
        child: const _SaveBar(share: 1, label: '저장했어요', done: true),
      );
    }
    if (stage == Stage.saving) {
      final rows = batchJobs;
      final done = rows.where((j) => j['state'] == 'completed').length;
      final open = rows.where((j) => !_ended.contains(j['state'])).toList();
      final percent = (batchShare * 100).round();
      final paused =
          open.isNotEmpty && open.every((j) => j['state'] == 'paused');
      final waiting = open.isNotEmpty
          ? open.every((j) => j['state'] == 'queued')
          : rows.isEmpty;
      final label = paused
          ? '$percent%에서 멈춤'
          : waiting && percent == 0
          ? '곧 받기 시작해요'
          : '받는 중 $percent%${batchSize > 1 ? ' · $batchSize개 중 $done개 끝' : ''}';
      return _SaveBar(share: batchShare, label: label, onTap: openHistory);
    }
    final count = selections.length;
    final size = sizeText(pickedBytes);
    return Btn(
      count == 0
          ? '받을 것을 골라 주세요'
          : '${count > 1 ? '$count개 ' : ''}저장하기${size.isEmpty ? '' : ' · $size'}',
      count == 0 ? null : save,
      look: Look.lime,
    );
  }

  // -------------------------------------------------------------- receive sheet

  Future<void> openReceive() async {
    if (stage != Stage.ready) return;
    await openSheet<void>((context) => receiveSheet(context));
  }

  /// Shared by "바꾸기", the in-app browser and the window over other apps.
  Widget receiveSheet(BuildContext context, {VoidCallback? onClose}) {
    final tone = Tone.of(context);
    switch (stage) {
      case Stage.idle:
        // The save finished behind this sheet; there is nothing left to change.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted && onClose == null) {
            final route = ModalRoute.of(context);
            if (route?.isCurrent == true) Navigator.pop(context);
          }
        });
        return const SizedBox(height: 120);
      case Stage.checking:
        return SheetFrame(
          title: preview?['title']?.toString() ?? '${service.name}에서 확인하는 중',
          titleSize: 17,
          sub: checkingText,
          leading: FillDrop(service),
          onClose: onClose,
          footer: [if (slow) Btn('원본 열기', () => openSite(link))],
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: cover(preview?['thumbnail']?.toString(), radius: 18),
            ),
          ],
        );
      case Stage.stuck:
        return SheetFrame(
          title: problem!.title,
          titleSize: 17,
          sub: '${service.name} · $linkHost',
          leading: Drop(service, glyph: Glyph.no),
          onClose: onClose,
          footer: [
            Btn(problem!.action, () => fix(problem!), look: Look.blue),
            if (problem!.fix != Fix.original)
              Btn('원본 열기', () => openSite(link)),
          ],
          children: [
            Text(
              problem!.detail,
              style: TextStyle(fontSize: 15, height: 1.5, color: tone.muted),
            ),
          ],
        );
      case Stage.saving || Stage.saved:
        return SheetFrame(
          title: linkTitle,
          titleSize: 17,
          sub: stage == Stage.saving ? '창을 닫아도 계속 받아요' : service.name,
          leading: Drop(service, glyph: linkGlyph),
          onClose: onClose,
          footer: [
            saveButton(context),
            Btn('보관함 열기', () {
              if (shareMode) {
                invoke('finishShare', {'open': true});
              } else {
                showLibrary();
              }
            }),
          ],
        );
      case Stage.ready:
        return SheetFrame(
          title: linkTitle,
          titleSize: 17,
          sub: linkSub,
          leading: Drop(service, glyph: linkGlyph),
          onClose: onClose,
          footer: [saveButton(context)],
          children: choosing(context),
        );
    }
  }

  List<Widget> choosing(BuildContext context) {
    final tone = Tone.of(context);
    final list = choices;
    final videos = list
        .where((a) => kindOf(a) == 'video' && formatOf(a) != null)
        .toList();
    final levels = qualityLevels(videos);
    final formats = soundOnly
        ? formatsFor(list.firstOrNull ?? const {}, 'audio')
        : const <Map<String, dynamic>>[];
    return [
      if (assets.length == 1)
        AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              cover(
                assets.first['thumbnail']?.toString() ??
                    preview?['thumbnail']?.toString(),
                radius: 18,
              ),
              if (durationLabel(assets.first['duration']).isNotEmpty)
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: _TimeTag(durationLabel(assets.first['duration'])),
                ),
            ],
          ),
        )
      else ...[
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 150,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
          ),
          itemCount: assets.length,
          itemBuilder: (context, i) => pickTile(context, assets[i], i),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                '${list.length}개 중 ${picked.length}개 골랐어요',
                style: TextStyle(fontSize: 13, color: tone.muted),
              ),
            ),
            TextButton(
              onPressed: () => redraw(
                () => picked.length == list.length ? picked.clear() : pickAll(),
              ),
              child: Text(picked.length == list.length ? '모두 빼기' : '모두 고르기'),
            ),
          ],
        ),
      ],
      const SizedBox(height: 12),
      if (hasSound && hasPictures) ...[
        Segments(
          {
            false: assets.any((a) => visualKind(a) == 'image')
                ? assets.any((a) => visualKind(a) == 'video')
                      ? '사진·영상'
                      : '사진'
                : '영상',
            true: '소리만',
          },
          soundOnly,
          (value) => redraw(() {
            soundOnly = value;
            pickAll();
          }),
        ),
        const SizedBox(height: 12),
      ],
      if (levels.length > 1) ...[
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              for (final level in levels)
                Expanded(child: levelTile(context, level, videos)),
            ],
          ),
        ),
      ],
      if (videos.isNotEmpty &&
          videos.any((a) => formatsFor(a, 'video').length > 1))
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => qualitySheet(videos),
            child: const Text('화질 전부 보기'),
          ),
        ),
      if (videos.isEmpty) const SizedBox(height: 4),
      Rows([
        RowTile(
          '저장할 곳',
          icon: Icons.folder_outlined,
          value: folderLabel,
          onTap: () async {
            final choice = await chooseFolder(
              title: '저장할 곳',
              first: '자동으로 나눠 담기',
              current: folderId ?? '',
            );
            if (choice != null) {
              redraw(() => folderId = choice.isEmpty ? null : choice);
            }
          },
        ),
        if (soundOnly && formats.length > 1)
          RowTile(
            '소리 파일 형식',
            icon: Icons.graphic_eq_rounded,
            value: audioFormatText,
            onTap: audioFormatSheet,
          ),
        if (!more && (videos.isNotEmpty || soundOnly))
          RowTile(
            '자세히',
            icon: Icons.tune_rounded,
            value: soundOnly
                ? '제목·가수·앨범'
                : '${(outputVideoFormat ?? 'mp4').toUpperCase()}${subtitleOptions.isEmpty ? '' : ' · 자막 $subtitleText'}',
            onTap: () => redraw(() => more = true),
          ),
        if (more && videos.isNotEmpty)
          RowTile(
            '영상 파일 형식',
            icon: Icons.movie_outlined,
            value: (outputVideoFormat ?? 'mp4').toUpperCase(),
            onTap: () async {
              final value = await optionSheet(
                '영상 파일 형식',
                _videoOptions,
                outputVideoFormat,
              );
              if (value != null) redraw(() => outputVideoFormat = value);
            },
          ),
        if (more && soundOnly)
          RowTile(
            '제목·가수·앨범',
            icon: Icons.edit_note_rounded,
            value: audioTags == null ? '자동' : '고침',
            onTap: audioTagsSheet,
          ),
        if (more && subtitleOptions.isNotEmpty)
          RowTile(
            '자막',
            icon: Icons.subtitles_outlined,
            value: subtitleText,
            onTap: subtitleSheet,
          ),
      ]),
    ];
  }

  Widget pickTile(BuildContext context, Map<String, dynamic> asset, int index) {
    final kind = kindOf(asset);
    final on = kind != null && picked.containsKey('${asset['id']}');
    final number = !on
        ? 0
        : choices
                  .where((a) => picked.containsKey('${a['id']}'))
                  .toList()
                  .indexWhere((a) => a['id'] == asset['id']) +
              1;
    final duration = durationLabel(asset['duration']);
    return Semantics(
      button: true,
      selected: on,
      label: '${index + 1}번 ${kindName(kind ?? visualKind(asset) ?? 'audio')}',
      excludeSemantics: true,
      onTap: kind == null ? null : () => toggle(asset),
      child: GestureDetector(
        onTap: kind == null ? null : () => toggle(asset),
        child: Container(
          padding: EdgeInsets.all(on ? 4 : 0),
          decoration: BoxDecoration(
            color: on ? Tone.lime : null,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: on ? 1 : .45,
                child: MediaCover(
                  source: asset['thumbnail']?.toString(),
                  radius: on ? 11 : 14,
                  icon: fileIcon(kind ?? 'audio'),
                ),
              ),
              Positioned(
                right: 5,
                top: 5,
                child: Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: on ? Tone.lime : const Color(0x55000000),
                    border: Border.all(
                      color: on ? Tone.lime : Colors.white,
                      width: 2,
                    ),
                  ),
                  child: on
                      ? Text(
                          '$number',
                          textScaler: TextScaler.noScaling,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.1,
                            fontWeight: FontWeight.w800,
                            color: Tone.onLime,
                          ),
                        )
                      : null,
                ),
              ),
              if (duration.isNotEmpty)
                Positioned(left: 5, bottom: 5, child: _TimeTag(duration)),
            ],
          ),
        ),
      ),
    );
  }

  /// Up to three steps that really differ for these videos: sharpest, default, small.
  List<(int limit, int height, String hint)> qualityLevels(
    List<Map<String, dynamic>> videos,
  ) {
    if (videos.isEmpty) return const [];
    final usual = settings['quality'] as int;
    final levels = <(int, int, String)>[];
    for (final (limit, hint) in [
      (0, '가장 선명'),
      if (usual > 0) (usual, '기본') else (1080, '보통'),
      (480, '가볍게'),
    ]) {
      final height = videos
          .map(
            (a) => _FetchyAppState.heightOf(
              preferredFormat(a, 'video', quality: limit) ?? const {},
            ),
          )
          .reduce(math.max);
      if (height == 0) continue;
      final same = levels.indexWhere((level) => level.$2 == height);
      if (same < 0) {
        levels.add((limit, height, hint));
      } else if (hint == '기본') {
        levels[same] = (limit, height, hint);
      }
    }
    return levels;
  }

  Widget levelTile(
    BuildContext context,
    (int, int, String) level,
    List<Map<String, dynamic>> videos,
  ) {
    final tone = Tone.of(context);
    final (limit, height, hint) = level;
    final formats = {
      for (final a in videos) a: preferredFormat(a, 'video', quality: limit),
    };
    final on = formats.entries.every(
      (e) =>
          _FetchyAppState.heightOf(formatOf(e.key) ?? const {}) ==
          _FetchyAppState.heightOf(e.value ?? const {}),
    );
    var size = 0;
    for (final e in formats.entries) {
      final bytes = _FetchyAppState.bytesOf(e.key, e.value);
      if (bytes == 0) {
        size = 0;
        break;
      }
      size += bytes;
    }
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: tone.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            width: 2.5,
            color: on ? tone.blue : Colors.transparent,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => redraw(() {
            formats.forEach((asset, format) {
              if (format != null) {
                picked['${asset['id']}'] = '${format['id']}';
              }
            });
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            child: Column(
              children: [
                Text(
                  height >= 4320
                      ? '8K'
                      : height >= 2160
                      ? '4K'
                      : '${height}p',
                  style: TextStyle(
                    fontSize: 18,
                    height: 1.3,
                    letterSpacing: -.4,
                    fontWeight: FontWeight.w800,
                    color: on ? tone.blue : tone.ink,
                  ),
                ),
                for (final line in [hint, if (size > 0) sizeText(size)])
                  Text(
                    line,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: tone.muted,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String formatTitle(Map<String, dynamic> f) {
    final height = _FetchyAppState.heightOf(f);
    final fps = (f['fps'] as num?)?.round() ?? 0;
    if (f['automatic'] == true && height == 0) return '자동';
    final base = height > 0 ? '${height}p' : '${f['label'] ?? '원본'}';
    return '$base${fps > 0 ? ' ${fps}fps' : ''}';
  }

  Future<void> qualitySheet(List<Map<String, dynamic>> videos) => openSheet(
    (context) => SheetFrame(
      title: '화질 고르기',
      footer: [Btn('적용', () => Navigator.pop(context), look: Look.blue)],
      children: [
        for (final asset in videos) ...[
          if (videos.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                '${assets.indexWhere((a) => a['id'] == asset['id']) + 1}번 영상',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Rows([
            for (final f in formatsFor(asset, 'video'))
              RowTile(
                formatTitle(f),
                sub: [
                  '${f['ext']}'.toUpperCase(),
                  sizeText(_FetchyAppState.bytesOf(asset, f)),
                  if (f['silent'] == true) '소리 없음',
                  if (f['needsMerge'] == true) '소리를 합쳐서 저장',
                ].where((s) => s.isNotEmpty).join(' · '),
                picked: '${f['id']}' == picked['${asset['id']}'],
                onTap: () =>
                    redraw(() => picked['${asset['id']}'] = '${f['id']}'),
              ),
          ]),
        ],
      ],
    ),
  );

  Future<void> audioFormatSheet() async {
    final first = formatsFor(choices.first, 'audio');
    final value = await openSheet<String>(
      (context) => SheetFrame(
        title: '소리 파일 형식',
        children: [
          Rows([
            for (final f in first)
              RowTile(
                '${f['ext']}'.toUpperCase(),
                sub: [
                  if ('${f['label'] ?? ''}'.toUpperCase() !=
                      '${f['ext']}'.toUpperCase())
                    '${f['label'] ?? ''}',
                  sizeText(_FetchyAppState.bytesOf(choices.first, f)),
                ].where((s) => s.isNotEmpty).join(' · '),
                picked: '${f['id']}' == picked['${choices.first['id']}'],
                onTap: () => Navigator.pop(context, '${f['id']}'),
              ),
          ]),
        ],
      ),
    );
    if (value == null) return;
    final ext = first.where((f) => '${f['id']}' == value).first['ext'];
    redraw(() {
      picked['${choices.first['id']}'] = value;
      for (final asset in choices.skip(1)) {
        final same = formatsFor(
          asset,
          'audio',
        ).where((f) => f['ext'] == ext).firstOrNull;
        if (same != null && picked.containsKey('${asset['id']}')) {
          picked['${asset['id']}'] = '${same['id']}';
        }
      }
    });
  }

  // ------------------------------------------------------------ captions, tags

  List<Map<String, dynamic>> get subtitleOptions {
    final list = choices
        .where((a) => formatOf(a) != null && kindOf(a) != 'image')
        .toList();
    if (list.isEmpty) return const [];
    return asMaps(list.first['subtitles'])
        .where(
          (option) => list.every(
            (asset) => asMaps(asset['subtitles']).any(
              (s) =>
                  s['language'] == option['language'] &&
                  s['automatic'] == option['automatic'],
            ),
          ),
        )
        .toList();
  }

  String subtitleName(Map<String, dynamic> option) =>
      '${option['name'] ?? option['language']}${option['automatic'] == true ? ' (자동)' : ''}';

  String get subtitleText {
    if (subtitle == null) return '저장 안 함';
    final option = subtitleOptions
        .where(
          (o) =>
              o['language'] == subtitle!['language'] &&
              o['automatic'] == subtitle!['automatic'],
        )
        .firstOrNull;
    return option == null
        ? '저장 안 함'
        : '${subtitleName(option)} · ${'${subtitle!['format']}'.toUpperCase()}';
  }

  Future<void> subtitleSheet() async {
    final options = subtitleOptions;
    var format = subtitle?['format']?.toString() ?? 'srt';
    final result = await openSheet<Map<String, dynamic>>(
      (context) => StatefulBuilder(
        builder: (context, update) => SheetFrame(
          title: '자막',
          children: [
            Segments(
              const {'srt': 'SRT', 'vtt': 'VTT'},
              format,
              (value) => update(() => format = value),
            ),
            const SizedBox(height: 12),
            Rows([
              RowTile(
                '저장 안 함',
                picked: subtitle == null,
                onTap: () => Navigator.pop(context, <String, dynamic>{}),
              ),
              for (final option in options)
                RowTile(
                  subtitleName(option),
                  picked:
                      option['language'] == subtitle?['language'] &&
                      option['automatic'] == subtitle?['automatic'],
                  onTap: () => Navigator.pop(context, {
                    'language': option['language'],
                    'automatic': option['automatic'] == true,
                    'format': format,
                  }),
                ),
            ]),
          ],
        ),
      ),
    );
    if (result != null) redraw(() => subtitle = result.isEmpty ? null : result);
  }

  Future<void> audioTagsSheet() async {
    final asset = choices.firstOrNull ?? const {};
    String clean(dynamic text) =>
        '${text ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
    final result = await openSheet<Map<String, String>>(
      (_) => _TagSheet(
        initial: {
          'title':
              audioTags?['title'] ??
              clean(asset['track'] ?? asset['title'] ?? analysis?['title']),
          'artist':
              audioTags?['artist'] ??
              clean(asset['artist'] ?? asset['creator']),
          'album': audioTags?['album'] ?? clean(asset['album']),
        },
      ),
    );
    if (result != null) redraw(() => audioTags = result);
  }

  // -------------------------------------------------------- over another app

  Widget shareOverlay(BuildContext context) {
    void close() => invoke('finishShare');
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) close();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          fit: StackFit.expand,
          alignment: Alignment.bottomCenter,
          children: [
            Positioned.fill(
              child: Semantics(
                label: '닫기',
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: close,
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 600,
                  maxHeight: MediaQuery.sizeOf(context).height * .92,
                ),
                child: Material(
                  color: Tone.of(context).ground,
                  clipBehavior: Clip.antiAlias,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(26),
                  ),
                  child: Smooth(
                    child: stage == Stage.idle
                        ? SheetFrame(
                            title: '받을 링크가 없어요',
                            onClose: close,
                            children: const [
                              Text('공유한 내용에서 링크를 찾지 못했어요. 글의 링크를 공유해 주세요.'),
                            ],
                          )
                        : receiveSheet(context, onClose: close),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({
    required this.share,
    required this.label,
    this.done = false,
    this.onTap,
  });
  final double share;
  final String label;
  final bool done;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    final rest = tone.dark
        ? const Color(0xff6d7830)
        : Color.lerp(tone.ground, Tone.lime, .34)!;
    return Semantics(
      button: onTap != null,
      child: Material(
        color: rest,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Positioned.fill(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: share),
                  duration: calm(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 500),
                  builder: (context, value, _) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: value.clamp(0, 1),
                    child: const ColoredBox(color: Tone.lime),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        if (done)
                          const Icon(Icons.check_rounded, color: Tone.onLime),
                        Flexible(
                          child: Text(
                            label,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Tone.onLime,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TagSheet extends StatefulWidget {
  const _TagSheet({required this.initial});
  final Map<String, String> initial;
  @override
  State<_TagSheet> createState() => _TagSheetState();
}

class _TagSheetState extends State<_TagSheet> {
  late final fields = {
    for (final e in widget.initial.entries)
      e.key: TextEditingController(text: e.value),
  };
  @override
  void dispose() {
    for (final field in fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SheetFrame(
    title: '소리 파일 정보',
    footer: [
      Btn(
        '적용',
        () => Navigator.pop(
          context,
          fields.map((key, c) => MapEntry(key, c.text.trim())),
        ),
        look: Look.blue,
      ),
    ],
    children: [
      for (final (key, label) in const [
        ('title', '제목'),
        ('artist', '가수'),
        ('album', '앨범'),
      ])
        Field(
          label,
          child: TextField(
            controller: fields[key],
            maxLength: 240,
            decoration: const InputDecoration(counterText: ''),
          ),
        ),
    ],
  );
}
