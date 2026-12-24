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

  Widget hello(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      backgroundColor: Tone.hello,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Expanded(child: HelloArt()),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FetchyMark(),
                  const SizedBox(height: 18),
                  const Text(
                    '링크만 넣으면\n내 폰에 저장돼요',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 38,
                      height: 1.16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.4,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '영상, 사진, 소리를 원본 그대로 받아요.',
                    style: TextStyle(color: Color(0xffe6edff), fontSize: 16),
                  ),
                  const SizedBox(height: 26),
                  Btn('시작하기', () async {
                    if (await mutate('settingsSet', {
                      'key': 'onboarded',
                      'value': true,
                    })) {
                      await offerCopied();
                    }
                  }, look: Look.lime),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  // -------------------------------------------------------------------- dock

  Widget dock(BuildContext context) {
    final tone = Tone.of(context);
    // While a link waits above, its own button is the one to press.
    final quiet = tab == 0 && stage != Stage.idle && stage != Stage.saved;
    final alert = loginAlerts > 0;
    Widget place(String label, IconData icon, int index, {bool mark = false}) {
      final on = tab == index;
      return Semantics(
        selected: on,
        button: true,
        child: Material(
          color: on ? Colors.white.withValues(alpha: .15) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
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
              width: 62,
              height: 54,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Badge(
                    isLabelVisible: mark,
                    label: const Text(
                      '!',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    backgroundColor: Tone.lime,
                    textColor: Tone.onLime,
                    child: Icon(icon, size: 24, color: Colors.white),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.1,
                      fontWeight: FontWeight.w600,
                      color: on ? Colors.white : const Color(0xffdbe5ff),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final front = quiet ? Colors.white : Tone.onLime;
    return Material(
      color: tone.dock,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          systemNavigationBarColor: tone.dock,
          systemNavigationBarIconBrightness: Brightness.light,
          systemNavigationBarContrastEnforced: false,
        ),
        child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
                child: Row(
                  spacing: 6,
                  children: [
                    place('보관함', Icons.grid_view_rounded, 0),
                    Expanded(
                      child: Material(
                        color: quiet
                            ? Colors.white.withValues(alpha: .15)
                            : Tone.lime,
                        borderRadius: BorderRadius.circular(28),
                        clipBehavior: Clip.antiAlias,
                        child: SizedBox(
                          height: 56,
                          child: Row(
                            children: [
                              Expanded(
                                child: Semantics(
                                  button: true,
                                  child: InkWell(
                                    onTap: paste,
                                    child: Padding(
                                      padding: const EdgeInsets.only(left: 8),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.link_rounded,
                                              color: front,
                                            ),
                                            const SizedBox(width: 9),
                                            Text(
                                              '링크 붙여넣기',
                                              style: TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: -.3,
                                                color: front,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Container(
                                width: 1.5,
                                color: front.withValues(alpha: .18),
                              ),
                              SizedBox(
                                width: 50,
                                height: 56,
                                child: IconButton(
                                  tooltip: '링크 직접 입력, 최근 링크',
                                  onPressed: typeLink,
                                  icon: Icon(
                                    Icons.keyboard_outlined,
                                    color: front,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    place('로그인', Icons.person_outline_rounded, 1, mark: alert),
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
                fontSize: 26,
                letterSpacing: -.9,
                fontWeight: byFolder == folder
                    ? FontWeight.w800
                    : FontWeight.w600,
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
                      const SizedBox(width: 16),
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
                  smallSize: 9,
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
          color: tone.badPanel,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                spacing: 12,
                children: [
                  Icon(Icons.warning_amber_rounded, color: tone.bad),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          detail,
                          style: const TextStyle(fontSize: 13, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    action,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: tone.bad,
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
          lead: index == 0 && running.isNotEmpty
              ? running.length != 2
              : day.value.length > 2 && stage == Stage.idle,
        ),
      ],
    ];
  }

  Widget grid({
    List<Map<String, dynamic>> jobs = const [],
    required List<Map<String, dynamic>> files,
    required List<Map<String, dynamic>> within,
    required bool lead,
  }) => SliverLayoutBuilder(
    builder: (context, box) => SliverGrid.builder(
      gridDelegate: _LeadGrid(
        columns: (box.crossAxisExtent / 150).floor().clamp(3, 6),
        lead: lead,
      ),
      itemCount: jobs.length + files.length,
      itemBuilder: (context, i) => i < jobs.length
          ? jobTile(context, jobs[i], big: lead && i == 0)
          : fileTile(context, files[i - jobs.length], within),
    ),
  );

  Widget emptyLibrary(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: const AspectRatio(
            aspectRatio: 1.2,
            child: HelloArt(wide: true),
          ),
        ),
      ),
      const Nothing(
        '첫 링크를 넣어 보세요',
        '링크를 복사하고 Fetchy를 열면\n바로 저장할 수 있게 준비돼 있어요.',
      ),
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
            if (data['favorite'] == true)
              const Positioned(
                left: 6,
                top: 6,
                child: Icon(
                  Icons.star_rounded,
                  color: Colors.white,
                  size: 20,
                  shadows: [Shadow(color: Colors.black87, blurRadius: 4)],
                ),
              ),
            if (duration.isNotEmpty)
              Positioned(right: 6, top: 6, child: _TimeTag(duration)),
            if (data['missing'] == true)
              const Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0xb3000000),
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    child: Text(
                      '파일이 없어요',
                      style: TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 5,
              right: 5,
              bottom: 5,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SourceBadge(from, glyphOf(data['mime'])),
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

  Widget jobTile(
    BuildContext context,
    Map<String, dynamic> job, {
    bool big = false,
  }) {
    final tone = Tone.of(context);
    final from = serviceOf(job['platform'], job['sourceUrl']);
    final glyph = glyphOf(job['kind']);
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
                    opacity: .3,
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
                  if (!waiting)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: box.maxHeight * share - 8,
                      height: 16,
                      child: WaveLine(
                        color: from.deep && tone.dark
                            ? const Color(0xfff3f4f1)
                            : from.color,
                        moving: job['state'] != 'paused',
                      ),
                    ),
                  if (waiting)
                    Center(
                      child: Drop(from, glyph: glyph, width: big ? 58 : 36),
                    )
                  else
                    _FallingDrop(
                      key: ValueKey('fall-${job['id']}'),
                      child: Drop(from, glyph: glyph, width: big ? 58 : 36),
                    ),
                  Positioned(
                    left: 8,
                    top: 8,
                    right: 8,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: tone.ground,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          label,
                          maxLines: 2,
                          style: TextStyle(
                            fontSize: big ? 20 : 14,
                            height: 1.25,
                            letterSpacing: -.3,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 5,
                    right: 5,
                    bottom: 5,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SourceBadge(from, glyph),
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
}

class _TimeTag extends StatelessWidget {
  const _TimeTag(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    decoration: BoxDecoration(
      color: const Color(0xaa000000),
      borderRadius: BorderRadius.circular(7),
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

/// Square cells; the first one can take two by two.
class _LeadGrid extends SliverGridDelegate {
  const _LeadGrid({required this.columns, required this.lead});
  final int columns;
  final bool lead;
  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      _LeadGridLayout(columns, lead, constraints.crossAxisExtent);
  @override
  bool shouldRelayout(_LeadGrid old) =>
      old.columns != columns || old.lead != lead;
}

class _LeadGridLayout extends SliverGridLayout {
  const _LeadGridLayout(this.columns, this.lead, this.width);
  final int columns;
  final bool lead;
  final double width;
  static const gap = 3.0;

  double get cell => (width - gap * (columns - 1)) / columns;
  double get step => cell + gap;

  /// Cells the big first tile adds to the count before every later item.
  (int, int) place(int index) {
    if (!lead) return (index ~/ columns, index % columns);
    if (index == 0) return (0, 0);
    final beside = columns - 2;
    if (index <= beside * 2) {
      return ((index - 1) ~/ beside, 2 + (index - 1) % beside);
    }
    final rest = index - 1 - beside * 2;
    return (2 + rest ~/ columns, rest % columns);
  }

  @override
  double computeMaxScrollOffset(int childCount) {
    if (childCount == 0) return 0;
    var rows = place(childCount - 1).$1 + 1;
    if (lead) rows = math.max(rows, 2);
    return rows * step - gap;
  }

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final (row, column) = place(index);
    final size = lead && index == 0 ? cell * 2 + gap : cell;
    return SliverGridGeometry(
      scrollOffset: row * step,
      crossAxisOffset: column * step,
      mainAxisExtent: size,
      crossAxisExtent: size,
    );
  }

  int firstOf(int row) {
    if (!lead) return row * columns;
    if (row <= 1) return 0;
    return 1 + (columns - 2) * 2 + (row - 2) * columns;
  }

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) =>
      firstOf(math.max(0, (scrollOffset / step).floor()));

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) {
    final row = math.max(0, (scrollOffset / step).ceil());
    return math.max(0, firstOf(lead ? math.max(row, 2) : row) - 1);
  }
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
    footer: [Btn('확인하기', done, look: Look.lime)],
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
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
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
