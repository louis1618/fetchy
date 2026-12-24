import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'native_bridge.dart';
import 'ui/components.dart';
import 'ui/theme.dart';

part 'ui/screens.dart';
part 'ui/folders.dart';
part 'ui/media.dart';
part 'ui/download_extras.dart';
part 'ui/settings.dart';
part 'ui/browser.dart';

void main() => runApp(const FetchyApp());

class FetchyApp extends StatefulWidget {
  const FetchyApp({super.key});
  @override
  State<FetchyApp> createState() => _FetchyAppState();
}

class _FetchyAppState extends State<FetchyApp> {
  final bridge = NativeBridge();
  final messenger = GlobalKey<ScaffoldMessengerState>();
  final navigator = GlobalKey<NavigatorState>();
  final url = TextEditingController();
  final fileSearchController = TextEditingController();
  StreamSubscription<Map<String, dynamic>>? subscription;
  Map<String, dynamic> snapshot = {};
  Map<String, dynamic>? analysis;
  Map<String, dynamic>? preview;
  Timer? analysisWaitTimer;
  int analysisEpoch = 0;
  bool analysisDelayed = false;
  String? analysisError;
  Stopwatch? previewWatch;
  bool previewImageReported = false;
  final Set<String> selected = {};
  int tab = 0;
  String kind = 'video';
  String? outputVideoFormat;
  String? folderId;
  Map<String, dynamic>? subtitle;
  Map<String, String>? audioTags;
  final Set<String> checkingLogins = {};
  String browseFolder = '';
  String fileFilter = 'all';
  String fileSearch = '';
  bool searchVisible = false;
  bool showHistory = false;
  String? settingsSection;
  bool addingLogin = false;
  String? browserStart;
  bool browserSelection = false;
  String folderReturnFilter = 'all';
  String folderReturnSearch = '';
  bool showRecent = false;
  final Map<String, Map<String, dynamic>> fileDetails = {};
  final Set<String> requestedDetails = {};
  void redraw(VoidCallback action) {
    if (mounted) setState(action);
  }

  bool busy = false;
  bool loading = true;
  bool shareMode = false;
  String? connectionError;

  Map<String, dynamic> get settings => {
    ...defaultSettings,
    ...asMap(snapshot['settings']),
    'quality':
        int.tryParse('${asMap(snapshot['settings'])['quality'] ?? 1080}') ??
        1080,
  };

  String get rootName {
    final name = settings['rootName']?.toString() ?? '';
    return name.isEmpty ? 'Fetchy (자동)' : name;
  }

  List<Map<String, dynamic>> get folders => asMaps(snapshot['folders']);

  @override
  void initState() {
    super.initState();
    shareMode = WidgetsBinding.instance.platformDispatcher.defaultRouteName
        .contains('share');
    subscription = bridge.snapshots.listen(
      applySnapshot,
      onError: (Object e) {
        showError(e);
      },
    );
    initialize();
  }

  Future<void> initialize() async {
    final snapshotReady = refresh();
    final shared = await invoke('initialShare');
    if (!mounted) return;
    final route = WidgetsBinding.instance.platformDispatcher.defaultRouteName;
    if ((shared is String && shared.isNotEmpty) || route.contains('share')) {
      setState(() {
        shareMode = true;
        if (shared is String) url.text = shared;
      });
      if (url.text.isNotEmpty) await analyze(snapshotReady: snapshotReady);
    }
    await snapshotReady;
  }

  void applySnapshot(Map<String, dynamic> value) {
    if (!mounted) return;
    setState(() {
      snapshot = value;
      for (final id in fileDetails.keys.toList()) {
        final current = asMaps(value['files'])
            .where((f) => '${f['id']}' == id)
            .firstOrNull;
        if (current == null || current['uri'] != fileDetails[id]?['uri']) {
          fileDetails.remove(id);
          requestedDetails.remove(id);
        }
      }
      loading = false;
      connectionError = null;
      if (folderId != null && !folders.any((f) => f['id'] == folderId)) {
        folderId = null;
      }
      if (browseFolder.isNotEmpty &&
          !folders.any((f) => f['id'] == browseFolder)) {
        browseFolder = '';
      }
    });
  }

  String errorText(Object error, [String? fallback]) => switch (error) {
    PlatformException e =>
      '${e.message ?? '네이티브 작업에 실패했습니다.'}${asMap(e.details)['help'] == null ? '' : '\n${asMap(e.details)['help']}'}',
    MissingPluginException _ => 'Android 엔진에 연결할 수 없습니다. 앱을 다시 실행해 주세요.',
    _ => fallback ?? error.toString(),
  };

  void showError(Object error) {
    final message = errorText(error);
    if (!mounted) return;
    messenger.currentState?.hideCurrentSnackBar();
    messenger.currentState?.showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<dynamic> invoke(String method, [Map<String, dynamic>? args]) async {
    try {
      return await bridge.call(method, args);
    } catch (e) {
      showError(e);
      return null;
    }
  }

  Future<bool> mutate(String method, [Map<String, dynamic>? args]) async {
    try {
      await bridge.call(method, args);
      await refresh();
      return true;
    } catch (e) {
      showError(e);
      return false;
    }
  }

  Future<void> refresh() async {
    try {
      final result = await bridge.call('snapshot');
      if (result is! Map) throw const FormatException('엔진 응답 형식이 올바르지 않습니다.');
      applySnapshot(asMap(result));
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          connectionError = '엔진 연결을 확인해 주세요.';
        });
      }
      showError(e);
    }
  }

  Future<void> analyze({
    Future<void>? snapshotReady,
    bool fullFormats = false,
  }) async {
    final input =
        RegExp(r'https?://[^\s<>]+').firstMatch(url.text.trim())?.group(0) ??
        url.text.trim();
    final parsed = Uri.tryParse(input);
    if (parsed == null ||
        !['http', 'https'].contains(parsed.scheme) ||
        parsed.host.isEmpty) {
      showError(const FormatException('http 또는 https 링크를 입력해 주세요.'));
      return;
    }
    final epoch = ++analysisEpoch;
    final watch = Stopwatch()..start();
    previewWatch = watch;
    previewImageReported = false;
    final previous = fullFormats ? analysis : null;
    analysisWaitTimer?.cancel();
    setState(() {
      busy = true;
      analysis = null;
      preview = previous == null
          ? null
          : {
              ...previous,
              'thumbnail': asMaps(previous['assets']).firstOrNull?['thumbnail'],
            };
      analysisDelayed = false;
      analysisError = null;
      selected.clear();
    });
    analysisWaitTimer = Timer(const Duration(seconds: 10), () {
      if (mounted && epoch == analysisEpoch && analysis == null && busy) {
        setState(() => analysisDelayed = true);
      }
    });
    unawaited(() async {
      try {
        final result = await bridge.call('preview', {'url': input});
        if (!mounted ||
            epoch != analysisEpoch ||
            analysis != null ||
            result is! Map) {
          return;
        }
        setState(() => preview = asMap(result));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && epoch == analysisEpoch) {
            debugPrint(
              'FetchyPreview frame elapsedMs=${watch.elapsedMilliseconds}',
            );
          }
        });
      } catch (_) {
        /* Preview failure does not prevent the full extractor fallback. */
      }
    }());
    try {
      // Start extraction while the initial file/settings snapshot is still loading.
      // Apply saved quality settings before choosing defaults.
      final results = await Future.wait<dynamic>([
        bridge.call('analyze', {
          'url': input,
          if (fullFormats) 'fullFormats': true,
        }),
        ?snapshotReady,
      ]);
      final result = results.first;
      if (result is! Map) throw const FormatException('분석 결과가 올바르지 않습니다.');
      if (mounted && epoch == analysisEpoch) {
        setState(() {
          applyAnalysis(asMap(result));
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && epoch == analysisEpoch) {
            debugPrint(
              'FetchySelection frame elapsedMs=${watch.elapsedMilliseconds}',
            );
          }
        });
      }
    } catch (e) {
      if (mounted && epoch == analysisEpoch) {
        setState(() {
          analysisError = errorText(e, '분석에 실패했습니다.');
          if (previous != null) {
            analysis = previous;
            selectDefaults();
          }
        });
        // The analysis screen shows the reason itself; a snackbar would cover its retry button.
        if (previous != null) showError(e);
      }
    } finally {
      if (mounted && epoch == analysisEpoch) {
        analysisWaitTimer?.cancel();
        setState(() {
          busy = false;
        });
      }
    }
  }

  void applyAnalysis(Map<String, dynamic> result) {
    analysis = result;
    subtitle = null;
    audioTags = null;
    outputVideoFormat = settings['videoFormat']?.toString() ?? 'mp4';
    final kinds = asMaps(analysis!['assets'])
        .expand((a) => asMaps(a['formats']))
        .map((f) => f['kind'])
        .toSet();
    if (!kinds.contains(kind) && kinds.isNotEmpty) {
      kind = kinds.first.toString();
    }
    selectDefaults();
  }

  String selectionKey(dynamic asset, dynamic format) => '$asset\u0000$format';

  List<Map<String, dynamic>> formatsFor(
    Map<String, dynamic> asset,
    String mediaKind,
  ) =>
      asMaps(asset['formats'])
          .where((f) => (f['kind'] ?? asset['kind']) == mediaKind)
          .toList();

  Map<String, dynamic>? preferredFormat(
    Map<String, dynamic> asset,
    String mediaKind,
  ) {
    final formats = formatsFor(asset, mediaKind);
    if (mediaKind == 'video') {
      final automatic = formats
          .where((f) => f['automatic'] == true)
          .firstOrNull;
      if (automatic != null) return automatic;
    }
    final quality = settings['quality'] as int;
    int height(Map<String, dynamic> f) => (f['height'] as num?)?.toInt() ?? 0;
    if (mediaKind == 'video' && quality > 0) {
      final eligible = formats
          .where((f) => height(f) > 0 && height(f) <= quality)
          .toList();
      if (eligible.isNotEmpty) {
        formats.clear();
        formats.addAll(eligible);
      } else if (formats.any((f) => height(f) > 0)) {
        final smallest = formats
            .map(height)
            .where((h) => h > 0)
            .reduce((a, b) => a < b ? a : b);
        formats.removeWhere((f) => height(f) != smallest);
      }
    }
    final preferredExt =
        settings[mediaKind == 'audio' ? 'audioFormat' : 'videoFormat'];
    formats.sort((a, b) {
      if (mediaKind == 'video') {
        final resolution = height(b).compareTo(height(a));
        if (resolution != 0) return resolution;
        final audio = (a['silent'] == true ? 1 : 0).compareTo(
          b['silent'] == true ? 1 : 0,
        );
        if (audio != 0) return audio;
        final fps = ((b['fps'] as num?) ?? 0).compareTo(
          (a['fps'] as num?) ?? 0,
        );
        if (fps != 0) return fps;
        final bitrate = ((b['bitrate'] as num?) ?? 0).compareTo(
          (a['bitrate'] as num?) ?? 0,
        );
        if (bitrate != 0) return bitrate;
        final direct =
            (b.containsKey('directUrl') || b.containsKey('directSources')
                    ? 1
                    : 0)
                .compareTo(
                  a.containsKey('directUrl') || a.containsKey('directSources')
                      ? 1
                      : 0,
                );
        if (direct != 0) return direct;
      }
      final preference = (b['ext'] == preferredExt ? 1 : 0).compareTo(
        a['ext'] == preferredExt ? 1 : 0,
      );
      if (preference != 0) return preference;
      if (mediaKind == 'audio') {
        final direct = (b.containsKey('directUrl') ? 1 : 0).compareTo(
          a.containsKey('directUrl') ? 1 : 0,
        );
        if (direct != 0) return direct;
      }
      // Native order is meaningful when metadata cannot distinguish formats.
      return asMaps(asset['formats'])
          .indexWhere((f) => f['id'] == a['id'])
          .compareTo(
            asMaps(asset['formats']).indexWhere((f) => f['id'] == b['id']),
          );
    });
    return formats.firstOrNull;
  }

  void selectFormat(Map<String, dynamic> asset, String mediaKind, String? key) {
    for (final format in formatsFor(asset, mediaKind)) {
      selected.remove(selectionKey(asset['id'], format['id']));
    }
    if (key != null) selected.add(key);
  }

  void selectDefaults() {
    for (final asset in asMaps(analysis?['assets'])) {
      final formats = formatsFor(asset, kind);
      if (formats.any(
        (f) => selected.contains(selectionKey(asset['id'], f['id'])),
      )) {
        continue;
      }
      final format = preferredFormat(asset, kind);
      if (format != null) {
        selectFormat(asset, kind, selectionKey(asset['id'], format['id']));
      }
    }
  }

  List<Map<String, dynamic>> get selections => [
    for (final asset in asMaps(analysis?['assets']))
      for (final format in formatsFor(asset, kind))
        if (selected.contains(selectionKey(asset['id'], format['id'])))
          {
            'assetId': asset['id'],
            'formatId': format['id'],
            'kind': format['kind'] ?? asset['kind'],
            'ext': format['ext'],
          },
  ];

  Future<void> enqueue() async {
    if (busy || selections.isEmpty) return;
    if ((settings['rootUri']?.toString() ?? '').isEmpty) {
      if (!await mutate('ensureRoot')) return;
      if (!mounted || (settings['rootUri']?.toString() ?? '').isEmpty) return;
    }
    setState(() {
      busy = true;
    });
    final success = await mutate('enqueue', {
      'analysis': analysis,
      'selections': selections,
      'videoFormat': outputVideoFormat ?? settings['videoFormat'],
      if (subtitle != null &&
          kind != 'image' &&
          subtitleOptions.any(
            (s) =>
                s['language'] == subtitle!['language'] &&
                s['automatic'] == subtitle!['automatic'],
          ))
        'subtitle': subtitle,
      if (audioTags != null && kind == 'audio') 'audioTags': audioTags,
      if (folderId != null) 'folderId': folderId,
    });
    if (!mounted) return;
    setState(() {
      busy = false;
      if (success) {
        analysis = null;
        preview = null;
        selected.clear();
        if (browserSelection) {
          browserSelection = false;
        } else {
          url.clear();
        }
      }
    });
    if (success) {
      messenger.currentState?.showSnackBar(
        const SnackBar(content: Text('다운로드 대기열에 추가했어요.')),
      );
      if (shareMode) await invoke('finishShare');
    }
  }

  @override
  void dispose() {
    analysisWaitTimer?.cancel();
    subscription?.cancel();
    url.dispose();
    fileSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Fetchy',
    initialRoute: '/',
    debugShowCheckedModeBanner: false,
    scaffoldMessengerKey: messenger,
    navigatorKey: navigator,
    theme: fetchyTheme(Brightness.light),
    darkTheme: fetchyTheme(Brightness.dark),
    themeMode: switch (settings['theme']) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    },
    home: Builder(builder: appShell),
  );

  Widget heading(String title, String subtitle) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 8),
        Text(subtitle, style: const TextStyle(fontSize: 14, height: 1.5)),
      ],
    ),
  );

  Widget section(String text) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 10),
    child: Text(
      text,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
    ),
  );

  Widget empty(IconData icon, String title, String detail) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32),
    child: Column(
      children: [
        Icon(icon, size: 42, color: fetchyBlue),
        const SizedBox(height: 12),
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Text(detail, textAlign: TextAlign.center),
      ],
    ),
  );

  String get kindLabel => switch (kind) {
    'audio' => '오디오',
    'image' => '이미지',
    _ => '영상',
  };

  Widget jobTile(Map<String, dynamic> job) {
    final state = job['state']?.toString() ?? 'queued';
    final progress = job['progress'] is num
        ? (job['progress'] as num).toDouble()
        : -1.0;
    final label = state == 'queued' && '${job['queueReason'] ?? ''}'.isNotEmpty
        ? '${job['queueReason']}'
        : {
                'queued': '대기 중',
                'downloading': '다운로드 중',
                'running': '다운로드 중',
                'paused': '일시정지',
                'completed': '완료',
                'failed': '실패',
                'cancelled': '취소됨',
                'canceled': '취소됨',
                'merging': '병합 중',
                'analyzing': '분석 중',
                'converting': '변환 중',
                'verifying': '파일 검증 중',
                'ready': '저장 준비',
                'saving': '저장 중',
              }[state] ??
              state;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.download_rounded),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${job['title'] ?? job['fileName'] ?? '다운로드'}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '다운로드 관리',
                  onSelected: (action) async {
                    if (action == 'diagnostics') {
                      await invoke('diagnosticsShare', {'id': job['id']});
                      return;
                    }
                    if (action == 'deleteRecord' &&
                        !await confirm('기록 삭제', '다운로드 기록을 삭제할까요?')) {
                      return;
                    }
                    await mutate('command', {
                      'id': job['id'],
                      'action': action,
                    });
                  },
                  itemBuilder: (_) => [
                    if (state == 'failed')
                      const PopupMenuItem(
                        value: 'diagnostics',
                        child: Text('문제 진단 공유'),
                      ),
                    if ([
                      'queued',
                      'running',
                      'downloading',
                      'analyzing',
                      'merging',
                      'converting',
                      'verifying',
                      'ready',
                      'saving',
                    ].contains(state))
                      const PopupMenuItem(value: 'pause', child: Text('일시정지')),
                    if (state == 'paused')
                      const PopupMenuItem(
                        value: 'resume',
                        child: Text('계속 다운로드'),
                      ),
                    if (state == 'queued')
                      const PopupMenuItem(
                        value: 'resume',
                        child: Text('다시 시작'),
                      ),
                    if (['failed', 'cancelled', 'canceled'].contains(state))
                      const PopupMenuItem(value: 'retry', child: Text('다시 시도')),
                    if (![
                      'completed',
                      'failed',
                      'cancelled',
                      'canceled',
                    ].contains(state))
                      const PopupMenuItem(value: 'cancel', child: Text('취소')),
                    if ([
                      'completed',
                      'failed',
                      'canceled',
                      'cancelled',
                      'paused',
                    ].contains(state))
                      const PopupMenuItem(
                        value: 'deleteRecord',
                        child: Text('기록 삭제'),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('$label · ${job['platform'] ?? ''}'),
            if ([
              'running',
              'downloading',
              'merging',
              'queued',
              'analyzing',
              'converting',
              'verifying',
              'ready',
              'saving',
            ].contains(state))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: LinearProgressIndicator(
                  value: progress < 0 ? null : (progress / 100).clamp(0, 1),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            Text(
              '${bytesLabel(job['bytes'])} / ${bytesLabel(job['totalBytes'])}',
            ),
            if (job['error'] != null && '${job['error']}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${job['error']}',
                  style: TextStyle(
                    color: Theme.of(messenger.currentContext!)
                        .colorScheme
                        .error,
                  ),
                ),
              ),
            if ('${job['errorHelp'] ?? ''}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${job['errorHelp']}'),
              ),
            for (final warning in (job['warnings'] as List?) ?? const [])
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '$warning',
                  style: const TextStyle(color: Color(0xffb56c00)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  BuildContext get pageContext => navigator.currentState!.overlay!.context;

  Future<String?> askName(String title, [String initial = '']) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: pageContext,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 180,
          decoration: const InputDecoration(labelText: '이름'),
          onSubmitted: (value) {
            if (value.trim().isNotEmpty) Navigator.pop(context, value.trim());
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                Navigator.pop(context, controller.text.trim());
              }
            },
            child: const Text('저장'),
          ),
        ],
      ),
    );
    // Dialog exit animation can still read its controller.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    return result;
  }

  Future<bool> confirm(
    String title,
    String detail, {
    String action = '삭제',
  }) async =>
      await showDialog<bool>(
        context: pageContext,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;
}
