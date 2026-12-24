part of '../main.dart';

extension _History on _FetchyAppState {
  void openHistory() => openPage<void>(historyPage);

  Widget historyPage(BuildContext context) {
    final failed = failedJobs;
    final running = activeJobs;
    final ended = jobs
        .where((j) => _ended.contains(j['state']) && j['state'] != 'failed')
        .toList();
    return Scaffold(
      appBar: pageBar(
        context,
        '받기 기록',
        actions: [
          if (failed.length + ended.length > 1)
            IconButton(
              tooltip: '기록 정리',
              onPressed: () => tidyHistory(failed, ended),
              icon: const Icon(Icons.cleaning_services_outlined),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: jobs.isEmpty
            ? const Nothing('아직 받은 게 없어요', '링크를 넣으면 진행과 결과가 여기에 남아요.')
            : CustomScrollView(
                slivers: [
                  SliverList.builder(
                    itemCount: failed.length,
                    itemBuilder: (context, i) => failedCard(context, failed[i]),
                  ),
                  if (running.isNotEmpty)
                    const SliverToBoxAdapter(child: Head('받는 중')),
                  SliverList.builder(
                    itemCount: running.length,
                    itemBuilder: (context, i) =>
                        runningRow(context, running[i]),
                  ),
                  if (ended.isNotEmpty)
                    const SliverToBoxAdapter(child: Head('받은 것')),
                  SliverList.builder(
                    itemCount: ended.length,
                    itemBuilder: (context, i) => endedRow(context, ended[i]),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              ),
      ),
    );
  }

  PreferredSizeWidget pageBar(
    BuildContext context,
    String title, {
    List<Widget> actions = const [],
  }) => AppBar(
    backgroundColor: Tone.of(context).ground,
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
    titleSpacing: 0,
    toolbarHeight: 60,
    leading: IconButton(
      tooltip: '뒤로',
      onPressed: () => Navigator.maybePop(context),
      icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 21),
    ),
    title: Text(
      title,
      style: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w700,
        letterSpacing: -.3,
        color: Tone.of(context).ink,
      ),
    ),
    actions: [...actions, const SizedBox(width: 8)],
  );

  Widget jobThumb(Map<String, dynamic> job) => SizedBox.square(
    dimension: 58,
    child: MediaCover(
      source:
          fileDetails['${job['id']}']?['previewPath']?.toString() ??
          jobCover(job),
      radius: 13,
      icon: fileIcon(job['kind']),
    ),
  );

  Widget failedCard(BuildContext context, Map<String, dynamic> job) {
    final tone = Tone.of(context);
    final from = serviceOf(job['platform'], job['sourceUrl']);
    final what = problemOf(job);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
        decoration: BoxDecoration(
          color: tone.badPanel,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              spacing: 12,
              children: [
                jobThumb(job),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${job['title'] ?? '제목 없음'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SourceLine(
                        from,
                        glyphOf(job['kind']),
                        '${from.name} · ${what.brief}',
                        color: tone.ink,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '더보기',
                  onPressed: () => failedMenu(job),
                  icon: const Icon(Icons.more_vert_rounded),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Btn(
                what.action,
                () => fix(what, job: job),
                look: Look.blue,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget runningRow(BuildContext context, Map<String, dynamic> job) {
    final tone = Tone.of(context);
    final from = serviceOf(job['platform'], job['sourceUrl']);
    final paused = job['state'] == 'paused';
    return InkWell(
      onTap: () => openJob(job),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
        child: Row(
          spacing: 12,
          children: [
            jobThumb(job),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${job['title'] ?? '제목 없음'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 7),
                  LinearProgressIndicator(
                    value: _FetchyAppState.shareOf(job),
                    minHeight: 7,
                    borderRadius: BorderRadius.circular(4),
                    backgroundColor: tone.panel2,
                    color: tone.blue,
                  ),
                  const SizedBox(height: 4),
                  SourceLine(
                    from,
                    glyphOf(job['kind']),
                    '${from.name} · ${waitText(job) ?? jobLabel(job)}',
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: paused ? '계속 받기' : '잠깐 멈추기',
              onPressed: () => command(job, paused ? 'resume' : 'pause'),
              icon: Icon(
                paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              ),
            ),
            IconButton(
              tooltip: '받기 취소',
              onPressed: () => command(job, 'cancel'),
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      ),
    );
  }

  /// Why a queued job has not started, when there is something to know.
  String? waitText(Map<String, dynamic> job) {
    if (job['state'] != 'queued') return null;
    final reason = '${job['queueReason'] ?? ''}';
    return reason.isEmpty ? '기다림' : reason;
  }

  Widget endedRow(BuildContext context, Map<String, dynamic> job) {
    final from = serviceOf(job['platform'], job['sourceUrl']);
    final file = files.where((f) => f['id'] == job['id']).firstOrNull;
    if (file != null) wantDetails(file);
    final canceled = job['state'] != 'completed';
    final warnings = ((job['warnings'] as List?) ?? const []).join('\n');
    return InkWell(
      onTap: file == null
          ? () => endedMenu(job, null)
          : () => openViewer(file, [file]),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
        child: Row(
          spacing: 12,
          children: [
            jobThumb(job),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${job['title'] ?? job['fileName'] ?? '제목 없음'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SourceLine(
                    from,
                    glyphOf(job['kind']),
                    [
                      from.name,
                      if (canceled)
                        '취소했어요'
                      else if (file == null)
                        '파일을 지웠어요'
                      else ...[
                        sizeText((file['size'] as num?) ?? 0),
                        dayLabel(savedAt(file)),
                      ],
                    ].where((s) => s.isNotEmpty).join(' · '),
                  ),
                  if (warnings.isNotEmpty)
                    Text(
                      warnings,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: Tone.of(context).bad,
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: '더보기',
              onPressed: () => endedMenu(job, file),
              icon: const Icon(Icons.more_vert_rounded),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> command(Map<String, dynamic> job, String action) =>
      mutate('command', {'id': job['id'], 'action': action});

  Future<void> failedMenu(Map<String, dynamic> job) async {
    final action = await menuSheet('${job['title'] ?? '받기'}', [
      ('retry', '다시 시도', Icons.refresh_rounded, null),
      ('repick', '화질 다시 고르기', Icons.tune_rounded, null),
      ('open', '원본 열기', Icons.open_in_new_rounded, null),
      ('report', '진단 파일 보내기', Icons.description_outlined, '계정, 링크, 제목은 빠져요'),
      ('deleteRecord', '기록 지우기', Icons.delete_outline_rounded, null),
    ], sub: problemOf(job).detail);
    switch (action) {
      case 'open':
        await openSite(job['sourceUrl']);
      case 'report':
        await shareReport(id: job['id']);
      case 'repick':
        await fix(const Problem('', '', Fix.repick, ''), job: job);
      case final String command_:
        await command(job, command_);
    }
  }

  Future<void> endedMenu(
    Map<String, dynamic> job,
    Map<String, dynamic>? file,
  ) async {
    final action = await menuSheet('${job['title'] ?? '받기'}', [
      if (file != null) ('view', '파일 보기', Icons.image_outlined, null),
      if (file == null) ('again', '다시 받기', Icons.refresh_rounded, null),
      ('open', '원본 열기', Icons.open_in_new_rounded, null),
      (
        'deleteRecord',
        '기록 지우기',
        Icons.delete_outline_rounded,
        file == null ? null : '파일은 지우지 않아요',
      ),
    ]);
    switch (action) {
      case 'view':
        await openViewer(file!, [file]);
      case 'again':
        await fix(const Problem('', '', Fix.repick, ''), job: job);
      case 'open':
        await openSite(job['sourceUrl']);
      case 'deleteRecord':
        await command(job, 'deleteRecord');
    }
  }

  Future<void> tidyHistory(
    List<Map<String, dynamic>> failed,
    List<Map<String, dynamic>> ended,
  ) async {
    final choice = await menuSheet('기록 정리', [
      if (failed.isNotEmpty)
        (
          'failed',
          '못 받은 기록 모두 지우기',
          Icons.delete_outline_rounded,
          '${failed.length}개',
        ),
      if (ended.isNotEmpty)
        (
          'ended',
          '받은 기록 모두 지우기',
          Icons.delete_outline_rounded,
          '${ended.length}개 · 파일은 지우지 않아요',
        ),
    ]);
    if (choice == null) return;
    for (final job in choice == 'failed' ? failed : ended) {
      if (await _quietly('command', {
        'id': job['id'],
        'action': 'deleteRecord',
      })) {
        continue;
      }
      break;
    }
    await refresh();
  }

  Future<bool> _quietly(String method, Map<String, dynamic> args) async {
    try {
      await bridge.call(method, args);
      return true;
    } catch (error) {
      showError(error);
      return false;
    }
  }

  Future<void> openJob(Map<String, dynamic> first) => openSheet<void>((
    context,
  ) {
    final job = jobs.where((j) => j['id'] == first['id']).firstOrNull;
    if (job == null || _ended.contains(job['state'])) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context);
        }
      });
      return const SizedBox(height: 120);
    }
    final from = serviceOf(job['platform'], job['sourceUrl']);
    final paused = job['state'] == 'paused';
    final total = (job['totalBytes'] as num?) ?? 0;
    return SheetFrame(
      title: '${job['title'] ?? '받는 중'}',
      footer: [
        Row(
          spacing: 8,
          children: [
            Expanded(child: Btn('받기 취소', () => command(job, 'cancel'))),
            Expanded(
              child: paused || job['state'] == 'queued'
                  ? Btn(
                      paused ? '계속 받기' : '지금 받기',
                      () => command(job, 'resume'),
                      look: Look.blue,
                    )
                  : Btn('잠깐 멈추기', () => command(job, 'pause'), look: Look.blue),
            ),
          ],
        ),
      ],
      children: [
        LinearProgressIndicator(
          value: _FetchyAppState.shareOf(job),
          minHeight: 7,
          borderRadius: BorderRadius.circular(4),
        ),
        const SizedBox(height: 6),
        SourceLine(
          from,
          glyphOf(job['kind']),
          [
            waitText(job) ?? jobLabel(job),
            sizeText(total),
            from.name,
          ].where((s) => s.isNotEmpty).join(' · '),
        ),
      ],
    );
  });
}
