import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'native_bridge.dart';
import 'problems.dart';
import 'ui/components.dart';
import 'ui/theme.dart';

part 'ui/library.dart';
part 'ui/receive.dart';
part 'ui/history.dart';
part 'ui/folders.dart';
part 'ui/viewer.dart';
part 'ui/settings.dart';
part 'ui/accounts.dart';
part 'ui/browser.dart';

void main() => runApp(const FetchyApp());

class FetchyApp extends StatefulWidget {
  const FetchyApp({super.key});
  @override
  State<FetchyApp> createState() => _FetchyAppState();
}

/// Where the link in hand stands: nothing, being checked, stuck, ready, or being saved.
enum Stage { idle, checking, stuck, ready, saving, saved }

const _ended = {'completed', 'failed', 'canceled', 'cancelled'};

class _FetchyAppState extends State<FetchyApp> with WidgetsBindingObserver {
  final bridge = NativeBridge();
  final messenger = GlobalKey<ScaffoldMessengerState>();
  final navigator = GlobalKey<NavigatorState>();
  final search = TextEditingController();
  final libraryScroll = ScrollController();

  /// Pages and sheets live in their own routes, so they listen for state changes here.
  final changed = ValueNotifier(0);
  StreamSubscription<Map<String, dynamic>>? subscription;
  Map<String, dynamic> snapshot = {};
  bool loading = true;
  bool shareMode = false;
  String? connectionError;

  // The link in hand.
  Stage stage = Stage.idle;
  String link = '';
  bool copied = false;
  bool slow = false;
  Map<String, dynamic>? preview;
  Map<String, dynamic>? analysis;
  Problem? problem;
  bool soundOnly = false;
  final Map<String, String> picked = {};
  String? folderId;
  String? outputVideoFormat;
  Map<String, dynamic>? subtitle;
  Map<String, String>? audioTags;
  bool more = false;
  List<String> batch = [];
  final Set<String> batchSeen = {};
  int batchSize = 0;
  int epoch = 0;
  Timer? slowTimer;
  Timer? savedTimer;
  Stopwatch? watch;
  bool previewImageReported = false;

  // The library.
  int tab = 0;
  bool byFolder = false;
  String filter = 'all';
  bool searching = false;
  String query = '';
  String browseFolder = '';
  bool allServices = false;
  final Map<String, Map<String, dynamic>> fileDetails = {};
  final Set<String> requestedDetails = {};
  final Set<String> checkingLogins = {};

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    changed.value++;
  }

  void redraw(VoidCallback action) {
    if (mounted) setState(action);
  }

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
  List<Map<String, dynamic>> get files => asMaps(snapshot['files']);
  List<Map<String, dynamic>> get jobs => asMaps(snapshot['jobs']);
  List<Map<String, dynamic>> get activeJobs =>
      jobs.where((j) => !_ended.contains(j['state'])).toList();
  List<Map<String, dynamic>> get failedJobs =>
      jobs.where((j) => j['state'] == 'failed').toList();

  Service get service =>
      serviceOf(analysis?['platform'] ?? preview?['platform'], link);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    shareMode = WidgetsBinding.instance.platformDispatcher.defaultRouteName
        .contains('share');
    subscription = bridge.snapshots.listen(applySnapshot, onError: showError);
    bridge.onShared((text) {
      if (!mounted) return;
      navigator.currentState?.popUntil((route) => route.isFirst);
      dropLink();
      unawaited(check(text));
    });
    initialize();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !loading) {
      unawaited(offerCopied());
    }
  }

  Future<void> initialize() async {
    final snapshotReady = refresh();
    final shared = await invoke('initialShare');
    if (!mounted) return;
    if ((shared is String && shared.isNotEmpty) || shareMode) {
      setState(() => shareMode = true);
      if (shared is String) await check(shared, after: snapshotReady);
      await snapshotReady;
      return;
    }
    await snapshotReady;
    await offerCopied();
  }

  /// Prepares a link that was copied elsewhere, so opening the app is enough.
  Future<void> offerCopied() async {
    if (shareMode || settings['onboarded'] == false || stage != Stage.idle) {
      return;
    }
    try {
      final copiedLink = await bridge.call('copiedLink');
      if (!mounted || stage != Stage.idle || copiedLink is! String) return;
      if (copiedLink.isEmpty) return;
      await check(copiedLink, fromClipboard: true);
    } catch (_) {
      // Reading the clipboard is a shortcut only; pasting still works.
    }
  }

  void applySnapshot(Map<String, dynamic> value) {
    if (!mounted) return;
    setState(() {
      snapshot = value;
      for (final id in fileDetails.keys.toList()) {
        final current = files.where((f) => '${f['id']}' == id).firstOrNull;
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
    if (stage == Stage.saving) followBatch();
  }

  void showError(Object error) {
    final text = switch (error) {
      PlatformException e => problemFor(
        e.code,
        service,
        message: e.message,
      ).title,
      MissingPluginException _ => 'Android 기능에 연결하지 못했어요. 앱을 다시 열어 주세요.',
      FormatException e => e.message,
      _ => '$error',
    };
    say(text);
  }

  void say(String text, {String? action, VoidCallback? onAction}) {
    if (!mounted) return;
    messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          action: action == null
              ? null
              : SnackBarAction(label: action, onPressed: onAction!),
          persist: false,
        ),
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
      if (result is! Map) throw const FormatException('앱 정보를 읽지 못했어요.');
      applySnapshot(asMap(result));
    } catch (e) {
      redraw(() {
        loading = false;
        connectionError = '앱 정보를 읽지 못했어요';
      });
      showError(e);
    }
  }

  Future<void> openSite(dynamic target) =>
      invoke('openUrl', {'url': '$target'});

  // ---------------------------------------------------------------- checking

  Future<void> check(
    String input, {
    Future<void>? after,
    bool fromClipboard = false,
  }) async {
    final address = RegExp(r'https?://[^\s<>]+').firstMatch(input)?.group(0);
    final parsed = Uri.tryParse(address ?? '');
    if (address == null || parsed == null || parsed.host.isEmpty) {
      say('https://로 시작하는 링크를 넣어 주세요.');
      return;
    }
    final ticket = ++epoch;
    final clock = watch = Stopwatch()..start();
    previewImageReported = false;
    slowTimer?.cancel();
    savedTimer?.cancel();
    setState(() {
      stage = Stage.checking;
      link = address;
      copied = fromClipboard;
      slow = false;
      preview = analysis = problem = null;
      picked.clear();
      folderId = null;
      batch = [];
    });
    if (!shareMode && libraryScroll.hasClients) libraryScroll.jumpTo(0);
    slowTimer = Timer(const Duration(seconds: 10), () {
      if (ticket == epoch) redraw(() => slow = true);
    });
    unawaited(() async {
      try {
        final result = await bridge.call('preview', {'url': address});
        if (ticket != epoch || analysis != null || result is! Map) return;
        redraw(() => preview = asMap(result));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          debugPrint(
            'FetchyPreview frame elapsedMs=${clock.elapsedMilliseconds}',
          );
        });
      } catch (_) {
        // The full check still decides; a preview is only an early picture.
      }
    }());
    try {
      // Start checking while the first snapshot loads; apply saved settings to the result.
      final results = await Future.wait<dynamic>([
        bridge.call('analyze', {'url': address}),
        ?after,
      ]);
      if (results.first is! Map) throw const FormatException('결과를 읽지 못했어요.');
      if (!mounted || ticket != epoch) return;
      setState(() => offer(asMap(results.first)));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        debugPrint(
          'FetchySelection frame elapsedMs=${clock.elapsedMilliseconds}',
        );
      });
    } catch (error) {
      if (!mounted || ticket != epoch) return;
      setState(() {
        stage = Stage.stuck;
        problem = describe(error);
      });
    } finally {
      if (ticket == epoch) slowTimer?.cancel();
    }
  }

  Problem describe(Object error) => problemFor(
    error is PlatformException ? error.code : 'operation',
    service,
    message: error is PlatformException ? error.message : null,
    signedIn: loginState(service.login) == 'valid',
  );

  void dropLink() {
    if (stage == Stage.checking) unawaited(invoke('cancelAnalysis'));
    epoch++;
    slowTimer?.cancel();
    savedTimer?.cancel();
    redraw(() {
      stage = Stage.idle;
      preview = analysis = problem = null;
      picked.clear();
      batch = [];
    });
  }

  // ---------------------------------------------------------------- choosing

  void offer(Map<String, dynamic> result) {
    analysis = result;
    stage = Stage.ready;
    subtitle = null;
    audioTags = null;
    more = false;
    outputVideoFormat = settings['videoFormat']?.toString() ?? 'mp4';
    soundOnly = !assets.any((a) => visualKind(a) != null);
    pickAll();
  }

  List<Map<String, dynamic>> get assets => asMaps(analysis?['assets']);

  String? visualKind(Map<String, dynamic> asset) =>
      formatsFor(asset, 'video').isNotEmpty
      ? 'video'
      : formatsFor(asset, 'image').isNotEmpty
      ? 'image'
      : null;

  /// The kind this item would be saved as right now, or null when it is left out.
  String? kindOf(Map<String, dynamic> asset) => soundOnly
      ? (formatsFor(asset, 'audio').isNotEmpty ? 'audio' : null)
      : visualKind(asset);

  List<Map<String, dynamic>> get choices =>
      assets.where((a) => kindOf(a) != null).toList();
  bool get hasSound => assets.any((a) => formatsFor(a, 'audio').isNotEmpty);
  bool get hasPictures => assets.any((a) => visualKind(a) != null);

  List<Map<String, dynamic>> formatsFor(
    Map<String, dynamic> asset,
    String mediaKind,
  ) =>
      asMaps(asset['formats'])
          .where((f) => (f['kind'] ?? asset['kind']) == mediaKind)
          .toList();

  void pickAll() {
    picked.clear();
    for (final asset in choices.take(100)) {
      final format = preferredFormat(asset, kindOf(asset)!);
      if (format != null) picked['${asset['id']}'] = '${format['id']}';
    }
  }

  void toggle(Map<String, dynamic> asset) => redraw(() {
    if (picked.remove('${asset['id']}') != null) return;
    final format = preferredFormat(asset, kindOf(asset)!);
    if (format != null) picked['${asset['id']}'] = '${format['id']}';
  });

  Map<String, dynamic>? formatOf(Map<String, dynamic> asset) {
    final kind = kindOf(asset);
    if (kind == null) return null;
    return formatsFor(
      asset,
      kind,
    ).where((f) => '${f['id']}' == picked['${asset['id']}']).firstOrNull;
  }

  static int heightOf(Map<String, dynamic> format) =>
      (format['height'] as num?)?.toInt() ?? 0;

  /// [quality] is an explicit choice; without it the saved default applies.
  Map<String, dynamic>? preferredFormat(
    Map<String, dynamic> asset,
    String mediaKind, {
    int? quality,
  }) {
    final formats = formatsFor(asset, mediaKind);
    // Sound matters more than size, but only when a version is known to have it.
    if (formats.any((f) => f['sound'] == true)) {
      formats.removeWhere((f) => f['silent'] == true);
    }
    if (mediaKind == 'video' && quality == null) {
      final automatic = formats
          .where((f) => f['automatic'] == true)
          .firstOrNull;
      if (automatic != null) return automatic;
    }
    if (quality != null && formats.any((f) => heightOf(f) > 0)) {
      formats.removeWhere((f) => f['automatic'] == true);
    }
    final limit = quality ?? settings['quality'] as int;
    if (mediaKind == 'video' && limit > 0) {
      final eligible = formats
          .where((f) => heightOf(f) > 0 && heightOf(f) <= limit)
          .toList();
      if (eligible.isNotEmpty) {
        formats
          ..clear()
          ..addAll(eligible);
      } else if (formats.any((f) => heightOf(f) > 0)) {
        final smallest = formats
            .map(heightOf)
            .where((h) => h > 0)
            .reduce(math.min);
        formats.removeWhere((f) => heightOf(f) != smallest);
      }
    }
    final preferredExt =
        settings[mediaKind == 'audio' ? 'audioFormat' : 'videoFormat'];
    int more(num? a, num? b) => (b ?? 0).compareTo(a ?? 0);
    int flag(bool a, bool b) => (b ? 1 : 0).compareTo(a ? 1 : 0);
    bool direct(Map<String, dynamic> f) =>
        f.containsKey('directUrl') || f.containsKey('directSources');
    final order = asMaps(asset['formats']).map((f) => f['id']).toList();
    formats.sort((a, b) {
      final steps = [
        if (mediaKind == 'video') ...[
          more(heightOf(a), heightOf(b)),
          flag(a['silent'] != true, b['silent'] != true),
          more(a['fps'] as num?, b['fps'] as num?),
          more(a['bitrate'] as num?, b['bitrate'] as num?),
          flag(direct(a), direct(b)),
        ],
        flag(a['ext'] == preferredExt, b['ext'] == preferredExt),
        if (mediaKind == 'audio') flag(direct(a), direct(b)),
        // The native order is meaningful when metadata cannot tell formats apart.
        order.indexOf(a['id']).compareTo(order.indexOf(b['id'])),
      ];
      return steps.firstWhere((step) => step != 0, orElse: () => 0);
    });
    return formats.firstOrNull;
  }

  List<Map<String, dynamic>> get selections => [
    for (final asset in choices)
      if (formatOf(asset) case final format?)
        {
          'assetId': asset['id'],
          'formatId': format['id'],
          'kind': format['kind'] ?? asset['kind'],
          'ext': format['ext'],
        },
  ];

  /// Size the site announced, or one worked out from bitrate and length; 0 when unknown.
  static int bytesOf(Map<String, dynamic> asset, Map<String, dynamic>? format) {
    final known = (format?['sizeBytes'] as num?)?.toInt() ?? 0;
    if (known > 0) return known;
    final bits = (format?['bitrate'] as num?) ?? 0;
    final seconds = (asset['duration'] as num?) ?? 0;
    return format?['kind'] == 'video' ? (bits * seconds / 8).round() : 0;
  }

  // ---------------------------------------------------------------- saving

  Future<void> save() async {
    final chosen = selections;
    if (stage != Stage.ready || chosen.isEmpty) return;
    setState(() => stage = Stage.saving);
    if ((settings['rootUri']?.toString() ?? '').isEmpty) {
      await mutate('ensureRoot');
      if (!mounted) return;
      if ((settings['rootUri']?.toString() ?? '').isEmpty) {
        setState(() => stage = Stage.ready);
        return;
      }
    }
    try {
      final ids = await bridge.call('enqueue', {
        'analysis': analysis,
        'selections': chosen,
        'videoFormat': outputVideoFormat ?? settings['videoFormat'],
        if (subtitle != null &&
            subtitleOptions.any(
              (s) =>
                  s['language'] == subtitle!['language'] &&
                  s['automatic'] == subtitle!['automatic'],
            ))
          'subtitle': subtitle,
        if (audioTags != null && soundOnly) 'audioTags': audioTags,
        'folderId': ?folderId,
      });
      if (!mounted) return;
      setState(() {
        batch = [for (final id in ids is List ? ids : const []) '$id'];
        batchSeen.clear();
        batchSize = chosen.length;
      });
      await refresh();
    } catch (error) {
      if (!mounted) return;
      setState(() => stage = Stage.ready);
      showError(error);
    }
  }

  List<Map<String, dynamic>> get batchJobs =>
      jobs.where((j) => batch.contains('${j['id']}')).toList();

  /// Share of the current save that is on the phone, weighted by size where sizes are known.
  double get batchShare {
    final rows = batchJobs;
    if (rows.isEmpty) return 0;
    final sized = rows.every((j) => ((j['totalBytes'] as num?) ?? 0) > 0);
    var total = 0.0;
    var done = 0.0;
    for (final job in rows) {
      final weight = sized ? (job['totalBytes'] as num).toDouble() : 1.0;
      total += weight;
      done += weight * shareOf(job);
    }
    return total == 0 ? 0 : done / total;
  }

  static double shareOf(Map<String, dynamic> job) => job['state'] == 'completed'
      ? 1
      : (((job['progress'] as num?) ?? 0) / 100).clamp(0.0, 1.0).toDouble();

  void followBatch() {
    final rows = batchJobs;
    batchSeen.addAll(rows.map((j) => '${j['id']}'));
    if (batch.isEmpty || rows.any((j) => !_ended.contains(j['state']))) return;
    // An older snapshot can still arrive; a record that vanished later was deleted.
    if (!batch.every(batchSeen.contains)) return;
    if (!rows.any((j) => j['state'] == 'completed')) {
      final failed = rows.where((j) => j['state'] == 'failed').firstOrNull;
      if (failed == null) {
        dropLink();
      } else {
        setState(() {
          stage = Stage.stuck;
          problem = problemOf(failed);
        });
      }
      return;
    }
    setState(() => stage = Stage.saved);
    savedTimer = Timer(const Duration(milliseconds: 1600), () {
      if (stage != Stage.saved) return;
      if (shareMode) {
        unawaited(invoke('finishShare'));
      } else {
        dropLink();
      }
    });
  }

  Problem problemOf(Map<String, dynamic> job) => problemFor(
    '${job['errorCode'] ?? ''}',
    serviceOf(job['platform'], job['sourceUrl']),
    message: job['error']?.toString(),
    signedIn:
        loginState(serviceOf(job['platform'], job['sourceUrl']).login) ==
        'valid',
    share: shareOf(job),
    saving: true,
  );

  /// Does what the button under a problem promises.
  Future<void> fix(Problem what, {Map<String, dynamic>? job}) async {
    final source = job?['sourceUrl'] ?? link;
    final from = job == null
        ? service
        : serviceOf(job['platform'], job['sourceUrl']);
    Future<void> again() async {
      if (job == null) {
        // A download that failed keeps its choices; only the record starts again.
        final failed = batchJobs.where((j) => j['state'] == 'failed').toList();
        if (failed.isEmpty) return check('$source');
        setState(() => stage = Stage.saving);
        for (final row in failed) {
          await mutate('command', {'id': row['id'], 'action': 'retry'});
        }
      } else {
        await mutate('command', {'id': job['id'], 'action': 'retry'});
      }
    }

    switch (what.fix) {
      case Fix.retry:
        await again();
      case Fix.login:
        if (await signIn(from, continuing: true)) await again();
      case Fix.original:
        await openSite(source);
      case Fix.site:
        await visit(from);
      case Fix.repick:
        navigator.currentState?.popUntil((route) => route.isFirst);
        redraw(() {
          tab = 0;
          browseFolder = '';
          byFolder = false;
        });
        await check('$source');
      case Fix.storage:
        await changeStorageLocation();
      case Fix.report:
        await shareReport(id: job?['id']);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    slowTimer?.cancel();
    savedTimer?.cancel();
    subscription?.cancel();
    search.dispose();
    libraryScroll.dispose();
    changed.dispose();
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
    builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        statusBarIconBrightness: Tone.of(context).dark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: child!,
    ),
    home: Builder(builder: shell),
  );

  BuildContext get pageContext => navigator.currentState!.overlay!.context;

  Future<T?> openPage<T>(WidgetBuilder builder) =>
      navigator.currentState!.push<T>(
        MaterialPageRoute(
          builder: (_) => ListenableBuilder(
            listenable: changed,
            builder: (context, _) => builder(context),
          ),
        ),
      );

  Future<T?> openSheet<T>(WidgetBuilder builder) => showModalBottomSheet<T>(
    context: pageContext,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => ListenableBuilder(
      listenable: changed,
      builder: (context, _) => builder(context),
    ),
  );

  Future<T?> optionSheet<T>(
    String title,
    Map<T, String> options,
    dynamic selected, {
    String? note,
  }) => openSheet<T>(
    (context) => SheetFrame(
      title: title,
      children: [
        Rows([
          for (final option in options.entries)
            RowTile(
              option.value,
              picked: option.key == selected,
              onTap: () => Navigator.pop(context, option.key),
            ),
        ]),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              note,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: Tone.of(context).muted,
              ),
            ),
          ),
      ],
    ),
  );

  Future<String?> menuSheet(
    String title,
    List<(String, String, IconData, String?)> actions, {
    String? sub,
  }) => openSheet<String>(
    (context) => SheetFrame(
      title: title,
      sub: sub,
      children: [
        Rows([
          for (final (id, label, icon, note) in actions)
            RowTile(
              label,
              icon: icon,
              sub: note,
              danger: icon == Icons.delete_outline_rounded,
              onTap: () => Navigator.pop(context, id),
            ),
        ]),
      ],
    ),
  );

  Future<bool> confirm(
    String title,
    String detail, {
    String yes = '지우기',
    String no = '그대로 두기',
    bool danger = true,
  }) async =>
      await openSheet<bool>(
        (context) => SheetFrame(
          title: title,
          footer: [
            Row(
              spacing: 8,
              children: [
                Expanded(child: Btn(no, () => Navigator.pop(context, false))),
                Expanded(
                  child: Btn(
                    yes,
                    () => Navigator.pop(context, true),
                    look: danger ? Look.red : Look.main,
                  ),
                ),
              ],
            ),
          ],
          children: [
            Text(
              detail,
              style: TextStyle(
                fontSize: 15,
                height: 1.5,
                color: Tone.of(context).muted,
              ),
            ),
          ],
        ),
      ) ??
      false;

  Future<String?> askText(
    String title,
    String label, {
    String initial = '',
    String action = '저장',
  }) => openSheet<String>(
    (_) =>
        TextSheet(title: title, label: label, initial: initial, action: action),
  );
}

/// One text field with its own button; keeps its text while the app redraws.
class TextSheet extends StatefulWidget {
  const TextSheet({
    super.key,
    required this.title,
    required this.label,
    this.initial = '',
    this.action = '저장',
  });
  final String title;
  final String label;
  final String initial;
  final String action;
  @override
  State<TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<TextSheet> {
  late final input = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void done() {
    if (input.text.trim().isNotEmpty) Navigator.pop(context, input.text.trim());
  }

  @override
  Widget build(BuildContext context) => SheetFrame(
    title: widget.title,
    footer: [Btn(widget.action, done, look: Look.main)],
    children: [
      Field(
        widget.label,
        child: TextField(
          controller: input,
          autofocus: true,
          maxLength: 180,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => done(),
          decoration: const InputDecoration(counterText: ''),
        ),
      ),
    ],
  );
}

class Field extends StatelessWidget {
  const Field(this.label, {super.key, required this.child});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        child,
      ],
    ),
  );
}
