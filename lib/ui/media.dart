part of '../main.dart';

extension _FetchyMedia on _FetchyAppState {
  Widget fileScroll(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final nested = browseFolder.isNotEmpty;
    final filter = nested ? 'all' : fileFilter;
    final query = fileSearch.trim().toLowerCase();
    bool matches(Map<String, dynamic> item) =>
        query.isEmpty || '${item['name']}'.toLowerCase().contains(query);
    final allFolders = folders;
    final allFiles = asMaps(snapshot['files']);
    final parents = {
      for (final folder in allFolders)
        '${folder['id']}': folder['parentId']?.toString() ?? '',
    };
    final counts = <String, int>{};
    for (final file in allFiles) {
      var parent = file['folderId']?.toString() ?? '';
      final seen = <String>{};
      while (parent.isNotEmpty && seen.add(parent)) {
        counts.update(parent, (count) => count + 1, ifAbsent: () => 1);
        parent = parents[parent] ?? '';
      }
    }
    final visibleFolders =
        allFolders
            .where(
              (f) =>
                  matches(f) &&
                  switch (filter) {
                    'favorite' => f['favorite'] == true,
                    'recent' => false,
                    _ => (f['parentId']?.toString() ?? '') == browseFolder,
                  },
            )
            .toList()
          ..sort(
            (a, b) => '${a['name']}'.toLowerCase().compareTo(
              '${b['name']}'.toLowerCase(),
            ),
          );
    final finished = {
      for (final job in asMaps(snapshot['jobs']))
        if (job['completedAt'] is num)
          '${job['id']}': job['completedAt'] as num,
    };
    num savedAt(Map<String, dynamic> f) =>
        (f['savedAt'] as num?) ??
        finished['${f['id']}'] ??
        (f['createdAt'] as num?) ??
        0;
    final visibleFiles =
        allFiles
            .where(
              (f) =>
                  matches(f) &&
                  switch (filter) {
                    'favorite' => f['favorite'] == true,
                    'recent' => true,
                    _ => (f['folderId']?.toString() ?? '') == browseFolder,
                  },
            )
            .toList()
          ..sort((a, b) => savedAt(b).compareTo(savedAt(a)));
    Widget header(String label) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 10),
      child: Text(label, style: theme.textTheme.titleSmall),
    );
    SliverPadding padded(Widget sliver) => SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: sliver,
    );
    return CustomScrollView(
      key: PageStorageKey('files:$browseFolder:$filter'),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (!nested)
          padded(
            SliverToBoxAdapter(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: scheme.outlineVariant),
                  ),
                ),
                child: Row(
                  children: [
                    for (final (value, title) in [
                      ('all', '폴더'),
                      ('recent', '최근 저장'),
                      ('favorite', '즐겨찾기'),
                    ])
                      Expanded(
                        child: Semantics(
                          selected: filter == value,
                          child: InkWell(
                            onTap: () => redraw(() => fileFilter = value),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 48),
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    width: 2,
                                    color: filter == value
                                        ? scheme.primary
                                        : Colors.transparent,
                                  ),
                                ),
                              ),
                              child: Text(
                                title,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: filter == value
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                  fontWeight: filter == value
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (nested)
          if (allFolders
                  .where(
                    (f) => f['id'] == browseFolder && f['parentId'] != null,
                  )
                  .firstOrNull
              case final folder?)
            padded(
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  child: Text(
                    folderPath(folder),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
        if (searchVisible)
          padded(
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: TextField(
                  controller: fileSearchController,
                  onChanged: (value) => redraw(() => fileSearch = value),
                  decoration: const InputDecoration(
                    hintText: '이름으로 검색',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
              ),
            ),
          ),
        if (connectionError != null)
          padded(
            SliverToBoxAdapter(
              child: settingsRow(
                connectionError!,
                value: '재연결',
                onTap: refresh,
              ),
            ),
          ),
        if (visibleFolders.isNotEmpty) ...[
          if (visibleFiles.isNotEmpty || nested || filter == 'favorite')
            padded(SliverToBoxAdapter(child: header('폴더')))
          else
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
          padded(
            SliverList.builder(
              itemCount: visibleFolders.length,
              itemBuilder: (context, index) {
                final folder = visibleFolders[index];
                return Column(
                  children: [
                    folderRow(folder, counts['${folder['id']}'] ?? 0),
                    if (index + 1 < visibleFolders.length) const Divider(),
                  ],
                );
              },
            ),
          ),
        ],
        if (visibleFiles.isNotEmpty) ...[
          if (visibleFolders.isNotEmpty)
            padded(SliverToBoxAdapter(child: header('파일')))
          else
            const SliverToBoxAdapter(child: SizedBox(height: 14)),
          padded(
            SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 210,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.18,
              ),
              itemCount: visibleFiles.length,
              itemBuilder: (context, index) => mediaTile(visibleFiles[index]),
            ),
          ),
        ],
        if (visibleFolders.isEmpty && visibleFiles.isEmpty)
          padded(
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 54),
                child: Column(
                  children: [
                    Icon(
                      query.isNotEmpty
                          ? Icons.search_off_rounded
                          : filter == 'favorite'
                          ? Icons.star_outline_rounded
                          : Icons.folder_open_outlined,
                      size: 32,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      query.isNotEmpty
                          ? '검색 결과가 없어요'
                          : switch (filter) {
                              'favorite' => '즐겨찾기가 없어요',
                              'recent' => '저장한 파일이 없어요',
                              _ => '이 폴더가 비어 있어요',
                            },
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 100)),
      ],
    );
  }

  Widget folderRow(Map<String, dynamic> folder, int count) => ListTile(
    contentPadding: EdgeInsets.zero,
    minTileHeight: 64,
    leading: folder['platform'] == null
        ? folderIcon(folder, size: 24)
        : SizedBox.square(
            dimension: 36,
            child: Center(child: PlatformMark('${folder['platform']}')),
          ),
    title: Text(
      '${folder['name']}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: Text('$count개'),
    trailing: IconButton(
      tooltip: '${folder['name']} 폴더 관리',
      onPressed: () => folderMenu(folder),
      icon: const Icon(Icons.more_horiz_rounded),
    ),
    onLongPress: () => folderMenu(folder),
    onTap: () => redraw(() {
      if (browseFolder.isEmpty) {
        folderReturnFilter = fileFilter;
        folderReturnSearch = fileSearch;
      }
      browseFolder = '${folder['id']}';
      fileFilter = 'all';
      fileSearch = '';
      fileSearchController.clear();
    }),
  );

  Future<void> loadDetails(Map<String, dynamic> file) async {
    final id = '${file['id']}';
    if (!requestedDetails.add(id)) return;
    try {
      final value = await bridge.call('fileInfo', {'id': id});
      if (mounted && value is Map) redraw(() => fileDetails[id] = asMap(value));
    } catch (_) {
      requestedDetails.remove(id);
    }
  }

  Map<String, dynamic> detailFor(Map<String, dynamic> file) => {
    ...file,
    ...?fileDetails['${file['id']}'],
    'name': file['name'],
    'uri': file['uri'],
    'folderId': file['folderId'],
    'favorite': file['favorite'],
  };
  Widget mediaTile(Map<String, dynamic> file) {
    final path = fileDetails['${file['id']}']?['previewPath']?.toString();
    if (path != null && path.startsWith('/') && !File(path).existsSync()) {
      fileDetails.remove('${file['id']}');
      requestedDetails.remove('${file['id']}');
    }
    if (file['missing'] != true &&
        !requestedDetails.contains('${file['id']}')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) loadDetails(file);
      });
    }
    final data = detailFor(file);
    final duration = durationLabel(data['duration']);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => fileDetail(file),
        onLongPress: () => fileMenu(file),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MediaCover(
                    source:
                        data['previewPath']?.toString() ??
                        data['thumbnail']?.toString(),
                    icon: '${file['mime']}'.startsWith('audio')
                        ? Icons.audio_file_outlined
                        : Icons.image_outlined,
                  ),
                  if (duration.isNotEmpty)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: .65),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          duration,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                  if (file['favorite'] == true)
                    const Positioned(
                      left: 6,
                      top: 6,
                      child: Icon(Icons.star, color: Colors.amber, size: 18),
                    ),
                  if (file['missing'] == true)
                    const Center(
                      child: Icon(Icons.warning_amber, color: Colors.orange),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
              child: Text(
                '${file['name']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(pageContext).textTheme.labelMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> fileMenu(Map<String, dynamic> file) async {
    file =
        asMaps(snapshot['files'])
            .where((f) => f['id'] == file['id'])
            .firstOrNull ??
        file;
    final data = detailFor(file);
    final action = await actionSheet(
      title: '${file['name']}',
      subtitle: '${file['mime']} · ${bytesLabel(file['size'])}',
      icon: SizedBox(
        width: 56,
        height: 50,
        child: MediaCover(
          source:
              data['previewPath']?.toString() ?? data['thumbnail']?.toString(),
        ),
      ),
      actions: [
        if ('${file['mime']}'.startsWith('video/') ||
            '${file['mime']}'.startsWith('audio/'))
          ('filePlay', '앱에서 재생', Icons.play_circle_outline),
        ('fileOpen', '열기', Icons.open_in_new),
        ('fileFolder', '폴더에서 보기', Icons.folder_outlined),
        ('fileShare', '공유', Icons.ios_share),
        ('fileRename', '이름 변경', Icons.edit_outlined),
        ('fileMove', '이동', Icons.drive_file_move_outlined),
        (
          'favorite',
          file['favorite'] == true ? '즐겨찾기 해제' : '즐겨찾기',
          Icons.star_outline,
        ),
        ('fileDelete', '삭제', Icons.delete_outline),
      ],
    );
    if (action != null) await fileAction(action, file);
  }

  Future<void> fileAction(String action, Map<String, dynamic> file) async {
    file =
        asMaps(snapshot['files'])
            .where((f) => f['id'] == file['id'])
            .firstOrNull ??
        file;
    final args = <String, dynamic>{'id': file['id']};
    if (action == 'favorite') {
      await mutate('favorite', {
        'kind': 'files',
        'id': file['id'],
        'value': file['favorite'] != true,
      });
      return;
    }
    if (action == 'fileRename') {
      final name = await askName('파일 이름 변경', '${file['name']}');
      if (name == null) return;
      args['name'] = name;
    }
    if (action == 'fileMove') {
      final folder = await chooseFolder(
        initial: file['folderId']?.toString(),
        title: '이동할 폴더',
      );
      if (folder == null) return;
      if (folder.isNotEmpty) args['folderId'] = folder;
    }
    if (action == 'fileDelete' &&
        !await confirm(
          '파일 삭제',
          file['missing'] == true
              ? '이미 삭제된 파일의 앱 기록을 삭제할까요?'
              : '이 파일을 기기에서 삭제할까요?',
        )) {
      return;
    }
    await mutate(action, args);
    if (['fileMove', 'fileRename', 'fileDelete'].contains(action)) {
      fileDetails.remove('${file['id']}');
      requestedDetails.remove('${file['id']}');
    }
  }

  Future<void> fileDetail(Map<String, dynamic> file) async {
    await loadDetails(file);
    if (!mounted) return;
    await Navigator.of(pageContext).push(
      MaterialPageRoute<void>(
        builder: (context) => _FileDetailPage(
          file: () => detailFor(
            asMaps(snapshot['files'])
                    .where((f) => f['id'] == file['id'])
                    .firstOrNull ??
                file,
          ),
          folderName: () =>
              folders
                  .where(
                    (f) =>
                        f['id'] ==
                        (asMaps(snapshot['files'])
                                .where((item) => item['id'] == file['id'])
                                .firstOrNull ??
                            file)['folderId'],
                  )
                  .firstOrNull?['name']
                  ?.toString() ??
              '기본 저장 위치',
          action: (action) => fileAction(action, file),
          menu: () async {
            await fileMenu(file);
            final current = asMaps(snapshot['files'])
                .where((f) => f['id'] == file['id'])
                .firstOrNull;
            if (current == null) {
              if (mounted) navigator.currentState?.pop();
            } else {
              await loadDetails(current);
            }
          },
          openSource: (url) => invoke('openUrl', {'url': url}),
        ),
      ),
    );
  }
}

class _FileDetailPage extends StatefulWidget {
  const _FileDetailPage({
    required this.file,
    required this.folderName,
    required this.action,
    required this.menu,
    required this.openSource,
  });
  final Map<String, dynamic> Function() file;
  final String Function() folderName;
  final Future<void> Function(String) action;
  final Future<void> Function() menu;
  final Future<dynamic> Function(String) openSource;
  @override
  State<_FileDetailPage> createState() => _FileDetailPageState();
}

class _FileDetailPageState extends State<_FileDetailPage> {
  @override
  Widget build(BuildContext context) {
    final file = widget.file();
    final duration = durationLabel(file['duration']);
    final width = (file['width'] as num?)?.toInt() ?? 0;
    final height = (file['height'] as num?)?.toInt() ?? 0;
    final resolution = width > 0 && width < height ? width : height;
    final created = (file['mediaDate'] as num? ?? file['createdAt'] as num?)
        ?.toInt();
    final date = created == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(created);
    final format = '${file['name']}'.split('.').last.toUpperCase();
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '뒤로',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.chevron_left),
        ),
        actions: [
          IconButton(
            tooltip: '파일 관리',
            onPressed: () async {
              await widget.menu();
              if (mounted) setState(() {});
            },
            icon: const Icon(Icons.more_vert),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                MediaCover(
                  source:
                      file['previewPath']?.toString() ??
                      file['thumbnail']?.toString(),
                  height: 230,
                  icon: Icons.audio_file_outlined,
                ),
                if ('${file['mime']}'.startsWith('video/') ||
                    '${file['mime']}'.startsWith('audio/'))
                  IconButton.filledTonal(
                    tooltip: '앱에서 재생',
                    onPressed: () => widget.action('filePlay'),
                    icon: const Icon(Icons.play_arrow, size: 38),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              '${file['title'] ?? file['name']}',
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              '${platformName(file['platform'])} · $format · ${bytesLabel(file['size'])}',
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final a in [
                  ('fileOpen', '열기', Icons.open_in_new),
                  ('fileFolder', '폴더에서 보기', Icons.folder_outlined),
                  ('fileShare', '공유', Icons.ios_share),
                ])
                  Column(
                    children: [
                      IconButton(
                        tooltip: a.$2,
                        onPressed: () => widget.action(a.$1),
                        icon: Icon(a.$3),
                      ),
                      Text(a.$2, style: const TextStyle(fontSize: 12)),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 24),
            for (final key in ['artist', 'album'])
              if ('${file[key] ?? ''}'.isNotEmpty)
                property(key == 'artist' ? '아티스트' : '앨범', '${file[key]}'),
            for (final warning in (file['warnings'] as List?) ?? const [])
              Text('$warning'),
            property(
              '저장 위치',
              widget.folderName(),
              onTap: () => widget.action('fileFolder'),
            ),
            if (date != null)
              property(
                '저장 날짜',
                '${date.year}년 ${date.month}월 ${date.day}일 ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}',
              ),
            if ('${file['sourceUrl'] ?? ''}'.isNotEmpty)
              property(
                '원본 링크',
                '${file['sourceUrl']}',
                onTap: () => widget.openSource('${file['sourceUrl']}'),
              ),
            property('파일 크기', bytesLabel(file['size'])),
            if ((file['height'] as num? ?? 0) > 0)
              property(
                '해상도',
                '${file['mime']}'.startsWith('image/')
                    ? '${file['width']} × ${file['height']}'
                    : '${resolution}p${(file['fps'] as num? ?? 0) > 0 ? ' ${(file['fps'] as num).round()}fps' : ''}',
              ),
            if (duration.isNotEmpty) property('재생 시간', duration),
          ],
        ),
      ),
    );
  }

  Widget property(String title, String value, {VoidCallback? onTap}) => Column(
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        trailing: SizedBox(
          width: 200,
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurface
                  .withValues(alpha: .6),
            ),
          ),
        ),
        onTap: onTap,
      ),
      const Divider(),
    ],
  );
}
