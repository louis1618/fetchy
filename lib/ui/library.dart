part of '../main.dart';

const _filters = {
  'all': '전체',
  'video': '영상',
  'image': '사진',
  'audio': '소리',
  'favorite': '즐겨찾기',
};

extension _Library on _FetchyAppState {
  Widget shell(BuildContext context) {
    if (shareMode) return shareOverlay(context);
    if (!loading && settings['onboarded'] == false) return hello(context);
    final nested = tab == 0 && browseFolder.isNotEmpty;
    return PopScope(
      canPop: !nested && tab == 0 && !searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        redraw(() {
          if (tab != 0) {
            tab = 0;
          } else if (nested) {
            leaveFolder();
          } else {
            closeSearch();
          }
        });
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: loading
                  ? const SizedBox.expand()
                  : tab == 1
                  ? accountsPage(context)
                  : nested
                  ? folderPage(context)
                  : libraryPage(context),
            ),
          ),
        ),
        bottomNavigationBar: dock(context),
      ),
    );
  }

  Widget hello(BuildContext context) {
    final tone = Tone.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Expanded(
              child: Center(child: FittedBox(child: DropArt(size: 240))),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FetchyMark(size: 52),
                  const SizedBox(height: 20),
                  const Text(
                    '링크만 넣으면\n내 폰에 저장돼요',
                    style: TextStyle(
                      fontSize: 30,
                      height: 1.28,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.9,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '영상, 사진, 소리를 원본 그대로 받아요.',
                    style: TextStyle(
                      color: tone.muted,
                      fontSize: 16,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 32),
                  Btn('시작하기', () async {
                    if (await mutate('settingsSet', {
                      'key': 'onboarded',
                      'value': true,
                    })) {
                      await offerCopied();
                    }
                  }, look: Look.main),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------- dock

  Widget dock(BuildContext context) {
    final tone = Tone.of(context);
    // While a link waits above, its own button is the one to press.
    final quiet = tab == 0 && stage != Stage.idle && stage != Stage.saved;
    Widget place(String label, IconData icon, int index, {bool mark = false}) {
      final on = tab == index;
      return Semantics(
        selected: on,
        button: true,
        child: InkResponse(
          radius: 36,
          onTap: () {
            if (tab == index && index == 0 && libraryScroll.hasClients) {
              libraryScroll.animateTo(
                0,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut,
              );
            }
            redraw(() {
              if (tab == index) browseFolder = '';
              tab = index;
            });
          },
          child: SizedBox(
            width: 64,
            height: 52,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Badge(
                  isLabelVisible: mark,
                  smallSize: 7,
                  backgroundColor: tone.bad,
                  child: Icon(
                    icon,
                    size: 24,
                    color: on ? tone.ink : tone.muted,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.2,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                    color: on ? tone.ink : tone.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final front = quiet ? tone.ink : Colors.white;
    return Material(
      color: tone.ground,
      shape: Border(top: BorderSide(color: tone.line)),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          systemNavigationBarColor: tone.ground,
          systemNavigationBarIconBrightness: tone.dark
              ? Brightness.light
              : Brightness.dark,
          systemNavigationBarContrastEnforced: false,
        ),
        child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(
                  spacing: 8,
                  children: [
                    place('보관함', Icons.grid_view_rounded, 0),
                    Expanded(
                      child: Material(
                        color: quiet ? tone.panel2 : Tone.main,
                        borderRadius: BorderRadius.circular(25),
                        clipBehavior: Clip.antiAlias,
                        child: SizedBox(
                          height: 50,
                          child: Row(
                            children: [
                              Expanded(
                                child: Semantics(
                                  button: true,
                                  child: InkWell(
                                    onTap: paste,
                                    child: Padding(
                                      padding: const EdgeInsets.only(left: 18),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          '링크 붙여넣기',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: -.2,
                                            color: front,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 48,
                                height: 50,
                                child: IconButton(
                                  tooltip: '링크 직접 입력, 최근 링크',
                                  onPressed: typeLink,
                                  icon: Icon(
                                    Icons.keyboard_outlined,
                                    size: 21,
                                    color: front.withValues(alpha: .85),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    place(
                      '로그인',
                      Icons.person_outline_rounded,
                      1,
                      mark: loginAlerts > 0,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return say('복사한 링크가 없어요. 받을 글에서 링크를 복사해 주세요.');
    showLibrary();
    await check(text);
  }

  void showLibrary() {
    navigator.currentState?.popUntil((route) => route.isFirst);
    redraw(() {
      tab = 0;
      browseFolder = '';
      byFolder = false;
      closeSearch();
    });
  }

  Future<void> typeLink() async {
    final recent = asMaps(snapshot['recentLinks']).take(30).toList();
    final address = await openSheet<String>(
      (context) => _LinkSheet(recent: recent),
    );
    if (address == null) return;
    showLibrary();
    await check(address);
  }

  // ----------------------------------------------------------------- library

  void closeSearch() {
    searching = false;
    query = '';
    search.clear();
  }

  Widget libraryPage(BuildContext context) {
    final tone = Tone.of(context);
    Widget view(String label, bool folder) => Semantics(
      button: true,
      selected: byFolder == folder,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => redraw(() => byFolder = folder),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 24,
                letterSpacing: -.7,
                fontWeight: byFolder == folder
                    ? FontWeight.w700
                    : FontWeight.w500,
                color: byFolder == folder ? tone.ink : tone.muted,
              ),
            ),
          ),
        ),
      ),
    );
    final failed = failedJobs;
    final showLink = !byFolder && query.isEmpty;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 8, 6),
          child: Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    children: [
                      view('보관함', false),
                      const SizedBox(width: 14),
                      view('폴더', true),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: '이름으로 찾기',
                onPressed: () => redraw(() {
                  searching ? closeSearch() : searching = true;
                }),
                icon: const Icon(Icons.search_rounded),
              ),
              IconButton(
                tooltip: '받기 기록',
                onPressed: openHistory,
                icon: Badge(
                  isLabelVisible: failed.isNotEmpty,
                  smallSize: 7,
                  backgroundColor: tone.bad,
                  child: const Icon(Icons.schedule_rounded),
                ),
              ),
              IconButton(
                tooltip: '설정',
                onPressed: openSettings,
                icon: const Icon(Icons.tune_rounded),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: refresh,
            child: CustomScrollView(
              controller: libraryScroll,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (searching) SliverToBoxAdapter(child: searchField()),
                if (connectionError != null)
                  SliverToBoxAdapter(
                    child: bar(
                      context,
                      connectionError!,
                      '눌러서 다시 읽어 주세요.',
                      '다시 읽기',
                      refresh,
                    ),
                  ),
                if (asMap(snapshot['storageMigration']).isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: migrationCard(context),
                    ),
                  ),
                if (showLink)
                  SliverToBoxAdapter(
                    child: Smooth(
                      child: stage == Stage.idle
                          ? const SizedBox(width: double.infinity)
                          : linkCard(context),
                    ),
                  ),
                if (showLink && failed.isNotEmpty)
                  SliverToBoxAdapter(
                    child: bar(
                      context,
                      '${failed.length}개를 못 받았어요',
                      problemOf(failed.first).title,
                      '해결하기',
                      openHistory,
                    ),
                  ),
                if (byFolder)
                  ...folderCards(context, '')
                else ...[
                  if (files.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Chips(
                        _filters,
                        filter,
                        (value) => redraw(() => filter = value),
                      ),
                    ),
                  ...libraryGrid(context),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget searchField() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
    child: TextField(
      controller: search,
      autofocus: true,
      onChanged: (value) => redraw(() => query = value.trim().toLowerCase()),
      decoration: InputDecoration(
        hintText: '파일 이름',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: IconButton(
          tooltip: '찾기 닫기',
          onPressed: () => redraw(closeSearch),
          icon: const Icon(Icons.close_rounded),
        ),
      ),
    ),
  );

  Widget bar(
    BuildContext context,
    String title,
    String detail,
    String action,
    VoidCallback onTap,
  ) {
    final tone = Tone.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Semantics(
        button: true,
        child: Material(
          color: tone.panel,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                spacing: 12,
                children: [
                  Icon(Icons.error_outline_rounded, color: tone.bad, size: 22),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          detail,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: tone.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    action,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: tone.blue,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  num savedAt(Map<String, dynamic> file) =>
      (file['savedAt'] as num?) ?? (file['createdAt'] as num?) ?? 0;

  bool matches(Map<String, dynamic> item) =>
      query.isEmpty ||
      '${item['name']} ${item['title'] ?? ''}'.toLowerCase().contains(query);

  List<Map<String, dynamic>> get libraryFiles =>
      files
          .where(
            (f) =>
                matches(f) &&
                switch (filter) {
                  'all' => true,
                  'favorite' => f['favorite'] == true,
                  _ => '${f['mime']}'.startsWith('$filter/'),
                },
          )
          .toList()
        ..sort((a, b) => savedAt(b).compareTo(savedAt(a)));

  String dayLabel(num at) {
    final now = DateTime.now();
    final date = DateTime.fromMillisecondsSinceEpoch(at.toInt());
    final days = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(date.year, date.month, date.day)).inHours;
    if (days <= 1) return '오늘';
    if (days <= 25) return '어제';
    final day = '${date.month}월 ${date.day}일';
    return date.year == now.year ? day : '${date.year}년 $day';
  }

  List<Widget> libraryGrid(BuildContext context) {
    final list = libraryFiles;
    final running = filter == 'all' && query.isEmpty
        ? activeJobs
        : const <Map<String, dynamic>>[];
    if (list.isEmpty && running.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: files.isEmpty && query.isEmpty
              ? (stage == Stage.idle && failedJobs.isEmpty
                    ? emptyLibrary(context)
                    : const Nothing('', '저장하면 여기에 쌓여요.'))
              : query.isNotEmpty
              ? Nothing('‘${search.text.trim()}’ 파일이 없어요', '다른 이름으로 찾아보세요.')
              : const Nothing('여기에 넣은 파일이 없어요', '다른 종류를 골라 보세요.'),
        ),
      ];
    }
    final days = <String, List<Map<String, dynamic>>>{
      if (running.isNotEmpty) '오늘': [],
    };
    for (final file in list) {
      days.putIfAbsent(dayLabel(savedAt(file)), () => []).add(file);
    }
    return [
      for (final (index, day) in days.entries.indexed) ...[
        SliverToBoxAdapter(child: Head(day.key)),
        grid(
          jobs: index == 0 ? running : const [],
          files: day.value,
          within: list,
        ),
      ],
    ];
  }

  Widget grid({
    List<Map<String, dynamic>> jobs = const [],
    required List<Map<String, dynamic>> files,
    required List<Map<String, dynamic>> within,
  }) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    sliver: SliverGrid.builder(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 150,
        mainAxisSpacing: 5,
        crossAxisSpacing: 5,
      ),
      itemCount: jobs.length + files.length,
      itemBuilder: (context, i) => ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: i < jobs.length
            ? jobTile(context, jobs[i])
            : fileTile(context, files[i - jobs.length], within),
      ),
    ),
  );

  Widget emptyLibrary(BuildContext context) => const Column(
    children: [
      SizedBox(height: 36),
      DropArt(size: 176),
      Nothing('첫 링크를 넣어 보세요', '링크를 복사하고 Fetchy를 열면\n바로 저장할 수 있게 준비돼 있어요.'),
    ],
  );

  IconData fileIcon(dynamic mime) => switch ('$mime'.split('/').first) {
    'audio' => Icons.graphic_eq_rounded,
    'image' => Icons.image_outlined,
    'video' => Icons.movie_outlined,
    _ => Icons.description_outlined,
  };

  String kindName(dynamic mime) => switch ('$mime'.split('/').first) {
    'audio' => '소리',
    'image' => '사진',
    'video' => '영상',
    _ => '문서',
  };

  Widget fileTile(
    BuildContext context,
    Map<String, dynamic> file,
    List<Map<String, dynamic>> within,
  ) {
    wantDetails(file);
    final data = detailFor(file);
    final from = serviceOf(data['platform'], data['sourceUrl']);
    final duration = durationLabel(data['duration']);
    return Semantics(
      button: true,
      label:
          '${data['title'] ?? data['name']}, ${from.name} ${kindName(data['mime'])}',
      excludeSemantics: true,
      onTap: () => openViewer(file, within),
      onLongPress: () => fileMenu(file),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openViewer(file, within),
        onLongPress: () => fileMenu(file),
        child: Stack(
          fit: StackFit.expand,
          children: [
            MediaCover(source: coverOf(data), icon: fileIcon(data['mime'])),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: TileFoot(
                service: from,
                text: duration,
                plain: coverOf(data) == null,
              ),
            ),
            if (data['favorite'] == true)
              const Positioned(
                right: 6,
                top: 6,
                child: Icon(
                  Icons.star_rounded,
                  color: Colors.white,
                  size: 18,
                  shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
                ),
              ),
            if (data['missing'] == true)
              const ColoredBox(
                color: Color(0x99000000),
                child: Center(
                  child: Text(
                    '파일이 없어요',
                    style: TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String? coverOf(Map<String, dynamic> data) =>
      data['previewPath']?.toString() ?? data['thumbnail']?.toString();

  Map<String, dynamic> detailFor(Map<String, dynamic> file) => {
    ...file,
    ...?fileDetails['${file['id']}'],
    'name': file['name'],
    'uri': file['uri'],
    'folderId': file['folderId'],
    'favorite': file['favorite'],
  };

  void wantDetails(Map<String, dynamic> file) {
    final id = '${file['id']}';
    final path = fileDetails[id]?['previewPath']?.toString();
    if (path != null && path.startsWith('/') && !File(path).existsSync()) {
      fileDetails.remove(id);
      requestedDetails.remove(id);
    }
    if (file['missing'] == true || requestedDetails.contains(id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) loadDetails(file);
    });
  }

  Future<void> loadDetails(Map<String, dynamic> file) async {
    final id = '${file['id']}';
    if (!requestedDetails.add(id)) return;
    try {
      final value = await bridge.call('fileInfo', {'id': id});
      if (value is Map) redraw(() => fileDetails[id] = asMap(value));
    } catch (_) {
      requestedDetails.remove(id);
    }
  }

  // --------------------------------------------------------- running downloads

  String jobLabel(Map<String, dynamic> job) => switch (job['state']) {
    'queued' => '기다림',
    'paused' => '멈춤',
    'analyzing' => '확인하는 중',
    'merging' => '소리 합치는 중',
    'converting' => '바꾸는 중',
    'verifying' || 'ready' || 'saving' => '저장하는 중',
    'completed' => '저장했어요',
    'failed' => '못 받았어요',
    'canceled' || 'cancelled' => '취소했어요',
    _ =>
      _FetchyAppState.shareOf(job) > 0
          ? '${(_FetchyAppState.shareOf(job) * 100).round()}%'
          : '받는 중',
  };

  String? jobCover(Map<String, dynamic> job) =>
      asMap(job['asset'])['thumbnail']?.toString();

  Widget jobTile(BuildContext context, Map<String, dynamic> job) {
    final tone = Tone.of(context);
    final from = serviceOf(job['platform'], job['sourceUrl']);
    final waiting = job['state'] == 'queued';
    final label = jobLabel(job);
    final cover = MediaCover(
      source: jobCover(job),
      icon: fileIcon(job['kind']),
    );
    return Semantics(
      button: true,
      label: '${job['title']}, ${from.name}, $label',
      excludeSemantics: true,
      onTap: () => openJob(job),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openJob(job),
        child: ColoredBox(
          color: tone.panel2,
          child: LayoutBuilder(
            builder: (context, box) => TweenAnimationBuilder<double>(
              tween: Tween(end: _FetchyAppState.shareOf(job)),
              duration: calm(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 900),
              builder: (context, share, _) => Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.hardEdge,
                children: [
                  Opacity(
                    opacity: .35,
                    child: ColorFiltered(
                      colorFilter: const ColorFilter.matrix([
                        .2126, .7152, .0722, 0, 0, //
                        .2126, .7152, .0722, 0, 0, //
                        .2126, .7152, .0722, 0, 0, //
                        0, 0, 0, 1, 0,
                      ]),
                      child: cover,
                    ),
                  ),
                  RisingClip(share: share, child: cover),
                  if (!waiting) ...[
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: box.maxHeight * share - 8,
                      height: 16,
                      child: WaveLine(
                        color: Colors.white,
                        moving: job['state'] != 'paused',
                      ),
                    ),
                    _FallingDrop(
                      key: ValueKey('fall-${job['id']}'),
                      child: const Drop(color: Colors.white, width: 18),
                    ),
                  ],
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: TileFoot(service: from, text: label, strong: true),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TimeTag extends StatelessWidget {
  const _TimeTag(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    decoration: BoxDecoration(
      color: const Color(0x99000000),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
      style: const TextStyle(
        color: Colors.white,
        fontSize: 12,
        height: 1.1,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// The drop falls once into a tile that has just started.
class _FallingDrop extends StatefulWidget {
  const _FallingDrop({super.key, required this.child});
  final Widget child;
  @override
  State<_FallingDrop> createState() => _FallingDropState();
}

class _FallingDropState extends State<_FallingDrop>
    with SingleTickerProviderStateMixin {
  late final fall = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );
  bool started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (started) return;
    started = true;
    calm(context) ? fall.value = 1 : fall.forward();
  }

  @override
  void dispose() {
    fall.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: fall,
    builder: (context, child) {
      if (fall.isCompleted) return const SizedBox.shrink();
      final t = const Cubic(.55, 0, .9, .6).transform(fall.value);
      return Center(
        child: FractionalTranslation(
          translation: Offset(0, -.9 + 2.4 * t),
          child: Opacity(
            opacity: t < .85 ? 1 : ((1 - t) / .15).clamp(0, 1),
            child: child,
          ),
        ),
      );
    },
    child: widget.child,
  );
}

class _LinkSheet extends StatefulWidget {
  const _LinkSheet({required this.recent});
  final List<Map<String, dynamic>> recent;
  @override
  State<_LinkSheet> createState() => _LinkSheetState();
}

class _LinkSheetState extends State<_LinkSheet> {
  final input = TextEditingController();
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void done() {
    final text = input.text.trim();
    if (text.isEmpty) return;
    Navigator.pop(context, text.contains('://') ? text : 'https://$text');
  }

  @override
  Widget build(BuildContext context) => SheetFrame(
    title: '링크 넣기',
    footer: [Btn('확인하기', done, look: Look.main)],
    children: [
      Field(
        '주소',
        child: TextField(
          controller: input,
          keyboardType: TextInputType.url,
          autocorrect: false,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => done(),
          decoration: const InputDecoration(hintText: 'https://'),
        ),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text(
          '최근 링크',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      if (widget.recent.isEmpty)
        Text('최근 링크가 없어요.', style: TextStyle(color: Tone.of(context).muted))
      else
        Rows([
          for (final item in widget.recent)
            RowTile(
              '${item['title']}',
              leading: SizedBox.square(
                dimension: 44,
                child: MediaCover(
                  source: item['thumbnail']?.toString(),
                  radius: 11,
                ),
              ),
              sub: serviceOf(item['platform'], item['sourceUrl']).name,
              onTap: () => Navigator.pop(context, '${item['sourceUrl']}'),
            ),
        ]),
    ],
  );
}
