part of '../main.dart';

extension _Files on _FetchyAppState {
  Map<String, dynamic>? fileById(dynamic id) =>
      files.where((f) => f['id'] == id).firstOrNull;

  Future<void> openViewer(
    Map<String, dynamic> file,
    List<Map<String, dynamic>> within,
  ) async {
    final mime = '${file['mime']}';
    if (!RegExp('^(image|video|audio)/').hasMatch(mime)) return fileMenu(file);
    final ids = [
      for (final f in within)
        if (RegExp('^(image|video|audio)/').hasMatch('${f['mime']}')) f['id'],
    ];
    await openPage<void>(
      (context) => _ViewerPage(app: this, ids: ids, first: file['id']),
    );
  }

  Future<void> fileMenu(Map<String, dynamic> file) async {
    final action = await menuSheet('${file['title'] ?? file['name']}', [
      ('fileShare', '공유', Icons.ios_share_rounded, null),
      (
        'favorite',
        file['favorite'] == true ? '즐겨찾기 빼기' : '즐겨찾기',
        Icons.star_outline_rounded,
        null,
      ),
      ('fileMove', '다른 폴더로 옮기기', Icons.drive_file_move_outlined, null),
      ('fileRename', '이름 바꾸기', Icons.edit_outlined, null),
      ('fileOpen', '다른 앱으로 열기', Icons.open_in_new_rounded, null),
      ('fileDelete', '지우기', Icons.delete_outline_rounded, null),
    ], sub: '${file['name']} · ${sizeText((file['size'] as num?) ?? 0)}');
    if (action != null) await fileAction(action, file);
  }

  /// Returns true when the file is gone afterwards.
  Future<bool> fileAction(String action, Map<String, dynamic> stale) async {
    final file = fileById(stale['id']) ?? stale;
    final id = file['id'];
    final args = <String, dynamic>{'id': id};
    switch (action) {
      case 'favorite':
        await mutate('favorite', {
          'kind': 'files',
          'id': id,
          'value': file['favorite'] != true,
        });
        return false;
      case 'fileRename':
        final name = await askText('이름 바꾸기', '이름', initial: '${file['name']}');
        if (name == null) return false;
        args['name'] = name;
      case 'fileMove':
        final folder = await chooseFolder(
          title: '어디로 옮길까요?',
          first: '기본 저장 위치',
          current: file['folderId']?.toString() ?? '',
        );
        if (folder == null) return false;
        if (folder.isNotEmpty) args['folderId'] = folder;
      case 'fileDelete':
        final name = '${file['title'] ?? file['name']}';
        if (!await confirm(
          '이 파일을 지울까요?',
          file['missing'] == true
              ? '파일은 이미 없어요. 보관함에 남은 기록만 지워요.'
              : '‘$name’을(를) 폰에서 지워요. 되돌릴 수 없어요.',
        )) {
          return false;
        }
    }
    final done = await mutate(action, args);
    if (const {'fileMove', 'fileRename', 'fileDelete'}.contains(action)) {
      fileDetails.remove('$id');
      requestedDetails.remove('$id');
    }
    return done && action == 'fileDelete';
  }

  Future<void> fileInfo(Map<String, dynamic> stale) => openSheet<void>((
    context,
  ) {
    final file = detailFor(fileById(stale['id']) ?? stale);
    final from = serviceOf(file['platform'], file['sourceUrl']);
    final mime = '${file['mime']}';
    final width = (file['width'] as num?)?.toInt() ?? 0;
    final height = (file['height'] as num?)?.toInt() ?? 0;
    final fps = (file['fps'] as num?)?.round() ?? 0;
    final folder = folders
        .where((f) => f['id'] == file['folderId'])
        .firstOrNull;
    final date = DateTime.fromMillisecondsSinceEpoch(savedAt(file).toInt());
    final posted = (file['mediaDate'] as num?)?.toInt() ?? 0;
    String stamp(DateTime d) =>
        '${d.year}년 ${d.month}월 ${d.day}일 ${d.hour}:${d.minute.toString().padLeft(2, '0')}';
    void leave(VoidCallback next) {
      Navigator.pop(context);
      next();
    }

    return SheetFrame(
      title: '파일 정보',
      children: [
        Rows([
          for (final (label, value) in [
            ('온 곳', from.name),
            (
              '형식',
              '${kindName(mime)} · ${'${file['name']}'.split('.').last.toUpperCase()}',
            ),
            ('크기', sizeText((file['size'] as num?) ?? 0)),
            (
              '해상도',
              width <= 0 || height <= 0
                  ? ''
                  : mime.startsWith('image/')
                  ? '$width × $height'
                  : '${math.min(width, height)}p${fps > 0 ? ' ${fps}fps' : ''}',
            ),
            ('길이', durationLabel(file['duration'])),
            ('가수', '${file['artist'] ?? ''}'),
            ('앨범', '${file['album'] ?? ''}'),
            ('받은 때', savedAt(file) > 0 ? stamp(date) : ''),
            (
              '파일 날짜',
              posted > 0 && (posted - savedAt(file)).abs() > 60000
                  ? stamp(DateTime.fromMillisecondsSinceEpoch(posted))
                  : '',
            ),
          ])
            if (value.isNotEmpty) RowTile(label, value: value),
        ]),
        for (final warning in (file['warnings'] as List?) ?? const [])
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '$warning',
              style: TextStyle(fontSize: 13, color: Tone.of(context).bad),
            ),
          ),
        const SizedBox(height: 12),
        Rows([
          RowTile(
            '폴더에서 보기',
            icon: Icons.folder_outlined,
            value: folder == null ? rootName : '${folder['name']}',
            onTap: () => leave(() {
              if (folder == null) {
                invoke('fileFolder', {'id': file['id']});
                return;
              }
              showLibrary();
              redraw(() {
                byFolder = true;
                browseFolder = '${folder['id']}';
              });
            }),
          ),
          RowTile(
            '다른 앱으로 열기',
            icon: Icons.open_in_new_rounded,
            onTap: () => leave(() => fileAction('fileOpen', file)),
          ),
          if ('${file['sourceUrl'] ?? ''}'.isNotEmpty)
            RowTile(
              '원본 글 열기',
              icon: Icons.link_rounded,
              onTap: () => leave(() => openSite(file['sourceUrl'])),
            ),
          RowTile(
            '이름 바꾸기',
            icon: Icons.edit_outlined,
            onTap: () => leave(() => fileAction('fileRename', file)),
          ),
        ]),
      ],
    );
  });
}

/// One saved file on black, with the neighbours a swipe away.
class _ViewerPage extends StatefulWidget {
  const _ViewerPage({
    required this.app,
    required this.ids,
    required this.first,
  });
  final _FetchyAppState app;
  final List<dynamic> ids;
  final dynamic first;
  @override
  State<_ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<_ViewerPage> {
  late final ids = [...widget.ids];
  late int index = math.max(0, ids.indexOf(widget.first));
  late final pages = PageController(initialPage: index);
  final player = _Player();
  bool zoomed = false;

  @override
  void dispose() {
    player.dispose();
    pages.dispose();
    super.dispose();
  }

  void turn(int page) {
    player.stop();
    setState(() {
      index = page;
      zoomed = false;
    });
  }

  Future<void> remove(Map<String, dynamic> file) async {
    player.pause();
    if (!await widget.app.fileAction('fileDelete', file) || !mounted) return;
    if (ids.length == 1) return Navigator.pop(context);
    player.stop();
    setState(() {
      ids.removeAt(index);
      index = math.min(index, ids.length - 1);
    });
    pages.jumpToPage(index);
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final file = app.fileById(ids[index]);
    if (file == null) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
        ),
        body: const Center(
          child: Text('파일이 없어요', style: TextStyle(color: Colors.white)),
        ),
      );
    }
    final data = app.detailFor(file);
    final from = serviceOf(data['platform'], data['sourceUrl']);
    final moving = !'${data['mime']}'.startsWith('image/');
    Widget act(String label, IconData icon, VoidCallback onTap) => Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 4,
            children: [
              Icon(icon, color: Colors.white, size: 23),
              Text(
                label,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xff0a0b0d),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 8, 6),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: '뒤로',
                      color: Colors.white,
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 21,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${data['title'] ?? data['name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SourceLine(
                            from,
                            glyphOf(data['mime']),
                            [
                              from.name,
                              app.sizeText((data['size'] as num?) ?? 0),
                            ].where((s) => s.isNotEmpty).join(' · '),
                            color: const Color(0xffc9cdd1),
                            onDark: true,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: data['favorite'] == true ? '즐겨찾기 빼기' : '즐겨찾기',
                      color: Colors.white,
                      onPressed: () => app.fileAction('favorite', file),
                      icon: Icon(
                        data['favorite'] == true
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    PageView.builder(
                      controller: pages,
                      physics: zoomed
                          ? const NeverScrollableScrollPhysics()
                          : null,
                      onPageChanged: turn,
                      itemCount: ids.length,
                      itemBuilder: (context, i) => stageFor(i),
                    ),
                    if (!zoomed && ids.length > 1)
                      for (final next in [false, true])
                        if (next ? index < ids.length - 1 : index > 0)
                          Align(
                            alignment: next
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: IconButton(
                              tooltip: next ? '다음 파일' : '이전 파일',
                              color: Colors.white,
                              onPressed: () => pages.animateToPage(
                                index + (next ? 1 : -1),
                                duration: calm(context)
                                    ? const Duration(milliseconds: 1)
                                    : const Duration(milliseconds: 260),
                                curve: Curves.easeOut,
                              ),
                              icon: Icon(
                                next
                                    ? Icons.chevron_right_rounded
                                    : Icons.chevron_left_rounded,
                                size: 30,
                                shadows: const [
                                  Shadow(color: Colors.black, blurRadius: 4),
                                ],
                              ),
                            ),
                          ),
                  ],
                ),
              ),
              if (moving)
                ListenableBuilder(
                  listenable: player,
                  builder: (context, _) => seekBar(context, data),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: Row(
                  children: [
                    act('공유', Icons.ios_share_rounded, () {
                      player.pause();
                      app.fileAction('fileShare', file);
                    }),
                    act(
                      '이동',
                      Icons.drive_file_move_outlined,
                      () => app.fileAction('fileMove', file),
                    ),
                    act(
                      '정보',
                      Icons.info_outline_rounded,
                      () => app.fileInfo(file),
                    ),
                    act(
                      '지우기',
                      Icons.delete_outline_rounded,
                      () => remove(file),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget stageFor(int i) {
    final app = widget.app;
    final file = app.fileById(ids[i]);
    if (file == null || file['missing'] == true) {
      return const Center(
        child: Text(
          '파일이 지워졌거나 옮겨졌어요',
          style: TextStyle(color: Colors.white, fontSize: 15),
        ),
      );
    }
    app.wantDetails(file);
    final data = app.detailFor(file);
    final cover = MediaCover(
      source: app.coverOf(data),
      icon: app.fileIcon(data['mime']),
      fit: BoxFit.contain,
    );
    if ('${data['mime']}'.startsWith('image/')) {
      return _FullImage(
        key: ValueKey(data['uri'] ?? data['id']),
        bridge: app.bridge,
        id: file['id'],
        cover: cover,
        onZoom: (value) {
          if (value != zoomed) setState(() => zoomed = value);
        },
      );
    }
    final video = '${data['mime']}'.startsWith('video/');
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final here = i == index && player.file == file['id'];
        return Stack(
          fit: StackFit.expand,
          children: [
            if (!here || !video || !player.ready) cover,
            if (here)
              Opacity(
                // The view must exist to play; sound files keep their cover on top.
                opacity: video && player.ready ? 1 : 0.01,
                child: AndroidView(
                  key: ValueKey('player-${file['id']}'),
                  viewType: 'com.luverse.fetchy/player',
                  creationParams: {'id': file['id']},
                  creationParamsCodec: const StandardMessageCodec(),
                  onPlatformViewCreated: player.attach,
                  hitTestBehavior: PlatformViewHitTestBehavior.transparent,
                ),
              ),
            if (here && player.failed)
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    const Text(
                      '이 폰에서 바로 재생할 수 없는 형식이에요',
                      style: TextStyle(color: Colors.white),
                    ),
                    SizedBox(
                      width: 220,
                      child: Btn(
                        '다른 앱으로 열기',
                        () => app.fileAction('fileOpen', file),
                        look: Look.lime,
                      ),
                    ),
                  ],
                ),
              )
            else
              Center(
                child: AnimatedOpacity(
                  opacity: here && player.playing ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: Semantics(
                    button: true,
                    label: here && player.playing ? '잠깐 멈추기' : '재생',
                    child: GestureDetector(
                      onTap: () =>
                          here ? player.toggle() : player.open(file['id']),
                      child: Container(
                        width: 76,
                        height: 76,
                        decoration: const BoxDecoration(
                          color: Color(0xaa000000),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          here && player.playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 44,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget seekBar(BuildContext context, Map<String, dynamic> data) {
    final here = player.file == data['id'];
    final length = here && player.length > 0
        ? player.length
        : (((data['duration'] as num?) ?? 0) * 1000).round();
    final at = here ? player.position.clamp(0, math.max(length, 1)).toInt() : 0;
    String clock(int ms) {
      final text = durationLabel(ms / 1000);
      return text.isEmpty ? '0:00' : text;
    }

    const style = TextStyle(
      color: Colors.white,
      fontSize: 13,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          Text(clock(at), style: style),
          Expanded(
            child: SliderTheme(
              data: const SliderThemeData(
                trackHeight: 5,
                activeTrackColor: Tone.lime,
                inactiveTrackColor: Color(0x40ffffff),
                thumbColor: Tone.lime,
                overlayColor: Color(0x33d6ea33),
              ),
              child: Slider(
                value: at.toDouble(),
                max: math.max(length, 1).toDouble(),
                semanticFormatterCallback: (value) => clock(value.round()),
                onChanged: here && player.ready
                    ? (value) => player.drag(value.round())
                    : null,
                onChangeEnd: here
                    ? (value) => player.seek(value.round())
                    : null,
              ),
            ),
          ),
          Text(clock(length), style: style),
        ],
      ),
    );
  }
}

/// Talks to the Android player behind the current page.
class _Player extends ChangeNotifier {
  dynamic file;
  MethodChannel? channel;
  bool ready = false;
  bool playing = false;
  bool failed = false;
  bool dragging = false;
  bool gone = false;
  int position = 0;
  int length = 0;

  void open(dynamic id) {
    stop();
    file = id;
    notifyListeners();
  }

  void attach(int view) {
    if (gone) return;
    final line = channel = MethodChannel('com.luverse.fetchy/player/$view');
    line.setMethodCallHandler((call) async {
      if (gone || line != channel || call.method != 'state') return;
      final state = asMap(call.arguments);
      ready = state['ready'] == true;
      playing = state['playing'] == true;
      failed = state['failed'] == true;
      length = (state['length'] as num?)?.toInt() ?? length;
      if (!dragging) {
        position = (state['position'] as num?)?.toInt() ?? position;
      }
      notifyListeners();
    });
  }

  void toggle() => channel?.invokeMethod<void>(playing ? 'pause' : 'play');
  void pause() => channel?.invokeMethod<void>('pause');
  void drag(int to) {
    dragging = true;
    position = to;
    notifyListeners();
  }

  void seek(int to) {
    dragging = false;
    position = to;
    channel?.invokeMethod<void>('seek', to);
    notifyListeners();
  }

  void stop() {
    channel?.setMethodCallHandler(null);
    channel = null;
    file = null;
    ready = playing = failed = dragging = false;
    position = length = 0;
    if (!gone) notifyListeners();
  }

  @override
  void dispose() {
    gone = true;
    channel?.setMethodCallHandler(null);
    super.dispose();
  }
}

/// The preview first, then the original picture; pinch to look closer.
class _FullImage extends StatefulWidget {
  const _FullImage({
    super.key,
    required this.bridge,
    required this.id,
    required this.cover,
    required this.onZoom,
  });
  final NativeBridge bridge;
  final dynamic id;
  final Widget cover;
  final ValueChanged<bool> onZoom;
  @override
  State<_FullImage> createState() => _FullImageState();
}

class _FullImageState extends State<_FullImage> {
  final view = TransformationController();
  Uint8List? bytes;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final value = await widget.bridge.call('fileBytes', {'id': widget.id});
      if (mounted && value is Uint8List) setState(() => bytes = value);
    } catch (_) {
      // The preview stays; opening in another app is still offered.
    }
  }

  @override
  void dispose() {
    view.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
    transformationController: view,
    maxScale: 6,
    onInteractionEnd: (_) =>
        widget.onZoom(view.value.getMaxScaleOnAxis() > 1.02),
    child: bytes == null
        ? widget.cover
        : SizedBox.expand(
            child: Image.memory(
              bytes!,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              frameBuilder: (_, child, frame, _) =>
                  frame == null ? widget.cover : child,
              errorBuilder: (_, _, _) => widget.cover,
            ),
          ),
  );
}
