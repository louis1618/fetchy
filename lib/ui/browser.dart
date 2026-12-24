part of '../main.dart';

/// Lets a web page inside a sheet take its own drags.
final _webGestures = <Factory<OneSequenceGestureRecognizer>>{
  Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
};

extension _Browser on _FetchyAppState {
  Future<void> openBrowser(String start) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await openPage<void>((context) => _BrowserPage(app: this, start: start));
  }
}

class _Address extends StatelessWidget {
  const _Address(this.host, {this.onTap, this.secure = false});
  final String host;
  final VoidCallback? onTap;
  final bool secure;
  @override
  Widget build(BuildContext context) => Material(
    color: Tone.of(context).panel,
    borderRadius: BorderRadius.circular(14),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 13),
        child: Row(
          spacing: 7,
          children: [
            Icon(
              secure ? Icons.lock_outline_rounded : Icons.public_rounded,
              size: 16,
            ),
            Expanded(
              child: Text(
                host,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Browse Instagram or Pinterest; the bar below offers whatever post is open.
class _BrowserPage extends StatefulWidget {
  const _BrowserPage({required this.app, required this.start});
  final _FetchyAppState app;
  final String start;
  @override
  State<_BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<_BrowserPage> {
  MethodChannel? channel;
  Timer? debounce;
  String? page;
  String? post;
  Problem? problem;
  bool loading = true;
  bool pageFailed = false;
  bool detecting = false;
  int revision = 0;
  Map<String, dynamic>? result;

  _FetchyAppState get app => widget.app;
  Service get service => serviceOf(null, page ?? widget.start);

  Future<void> attach(int id) async {
    final view = channel = MethodChannel('com.luverse.fetchy/browser/$id');
    view.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'page') {
        final state = asMap(call.arguments);
        final candidate = state['post'] as String?;
        setState(() {
          page = state['url'] as String? ?? page;
          loading = state['loading'] == true;
          pageFailed = state['failed'] == true;
        });
        if (candidate != post) inspect(candidate);
      } else if (call.method == 'external' && call.arguments is String) {
        await offerExternal(call.arguments as String);
      }
    });
    await view.invokeMethod<bool>('load', widget.start);
  }

  void inspect(String? candidate) {
    final ticket = ++revision;
    debounce?.cancel();
    if (detecting) unawaited(app.invoke('cancelAnalysis'));
    setState(() {
      post = candidate;
      result = null;
      problem = null;
      detecting = candidate != null;
    });
    if (candidate == null) return;
    debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final value = asMap(
          await app.bridge.call('analyze', {
            'url': candidate,
            'remember': false,
          }),
        );
        if (mounted && ticket == revision) setState(() => result = value);
      } catch (error) {
        if (!mounted || ticket != revision) return;
        setState(
          () => problem = problemFor(
            error is PlatformException ? error.code : 'operation',
            service,
            message: error is PlatformException ? error.message : null,
            signedIn: app.loginState(service.login) == 'valid',
          ),
        );
      } finally {
        if (mounted && ticket == revision) setState(() => detecting = false);
      }
    });
  }

  Future<void> back() async {
    if (await channel?.invokeMethod<bool>('back') != true && mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> offerExternal(String target) async {
    if (await app.confirm(
          '다른 앱으로 열까요?',
          Uri.tryParse(target)?.host ?? '',
          yes: '열기',
          no: '취소',
          danger: false,
        ) &&
        mounted) {
      await app.openSite(target);
    }
  }

  Future<void> signIn() async {
    if (!await app.signIn(service, continuing: post != null) || !mounted) {
      return;
    }
    await channel?.invokeMethod<void>('reload');
    if (post != null) inspect(post);
  }

  Future<void> changeAddress() async {
    final text = await app.askText(
      '주소 바꾸기',
      '주소',
      initial: page ?? widget.start,
      action: '열기',
    );
    if (text == null || !mounted) return;
    final address = text.contains('://') ? text : 'https://$text';
    final uri = Uri.tryParse(address);
    if (uri == null ||
        uri.host.isEmpty ||
        !{'http', 'https'}.contains(uri.scheme)) {
      return app.say('주소를 다시 확인해 주세요.');
    }
    if (await channel?.invokeMethod<bool>('load', address) != true && mounted) {
      await offerExternal(address);
    }
  }

  Future<void> menu() async {
    final current = page ?? widget.start;
    final action = await app.menuSheet(service.name, [
      ('login', '로그인', Icons.person_outline_rounded, null),
      ('reload', '새로고침', Icons.refresh_rounded, null),
      ('address', '주소 바꾸기', Icons.edit_outlined, null),
      ('copy', '주소 복사', Icons.copy_rounded, null),
      ('external', '다른 앱으로 열기', Icons.open_in_new_rounded, null),
    ]);
    switch (action) {
      case 'login':
        await signIn();
      case 'reload':
        await channel?.invokeMethod<void>('reload');
      case 'address':
        await changeAddress();
      case 'copy':
        await Clipboard.setData(ClipboardData(text: current));
        app.say('주소를 복사했어요.');
      case 'external':
        await app.openSite(current);
    }
  }

  Future<void> choose() async {
    app.redraw(() {
      app.epoch++;
      app.link = post!;
      app.copied = false;
      app.folderId = null;
      app.preview = app.problem = null;
      app.batch = [];
      app.offer(result!);
    });
    await app.openReceive();
    // Closing without saving leaves no card behind in the library.
    if (app.stage == Stage.ready) app.dropLink();
  }

  @override
  void dispose() {
    debounce?.cancel();
    if (detecting) unawaited(app.invoke('cancelAnalysis'));
    channel?.setMethodCallHandler(null);
    super.dispose();
  }

  String get found {
    final assets = asMaps(result?['assets']);
    int total(String kind) => assets
        .where(
          (a) =>
              asMaps(a['formats']).any((f) => (f['kind'] ?? a['kind']) == kind),
        )
        .length;
    final photos = total('image');
    final videos = total('video');
    return [
      if (photos > 0) '사진 $photos장',
      if (videos > 0) '영상 $videos개',
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    final host = (Uri.tryParse(page ?? widget.start)?.host ?? '').replaceFirst(
      'www.',
      '',
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(back());
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                child: Row(
                  spacing: 6,
                  children: [
                    IconButton(
                      tooltip: '브라우저 닫기',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                    Expanded(child: _Address(host, onTap: changeAddress)),
                    IconButton(
                      tooltip: '더보기',
                      onPressed: menu,
                      icon: const Icon(Icons.more_vert_rounded),
                    ),
                  ],
                ),
              ),
              PageLine(loading),
              Expanded(
                child: AndroidView(
                  viewType: 'com.luverse.fetchy/browser',
                  onPlatformViewCreated: attach,
                  gestureRecognizers: _webGestures,
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: ColoredBox(
          color: tone.ground,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: status(context),
            ),
          ),
        ),
      ),
    );
  }

  Widget status(BuildContext context) {
    final tone = Tone.of(context);
    Widget line(Widget mark, String title, [String? detail]) => Row(
      spacing: 12,
      children: [
        mark,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (detail != null)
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
      ],
    );
    if (detecting) return line(FillDrop(service), '이 글을 확인하는 중');
    if (problem case final what?) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          line(Drop(service, glyph: Glyph.no), what.title, what.detail),
          Btn(
            what.fix == Fix.login ? what.action : '다시 확인',
            () => what.fix == Fix.login ? signIn() : inspect(post),
            look: Look.blue,
          ),
        ],
      );
    }
    if (found.isNotEmpty) {
      return Btn(
        '$found 저장하기',
        choose,
        look: Look.lime,
        icon: Icons.arrow_downward_rounded,
      );
    }
    if (pageFailed) {
      return Btn('페이지 다시 열기', () => channel?.invokeMethod<void>('reload'));
    }
    return line(
      Drop(service, look: DropLook.hollow, width: 20),
      post == null ? '글을 열면 여기에서 바로 저장할 수 있어요' : '이 글에는 저장할 것이 없어요',
    );
  }
}
