part of '../main.dart';

extension _FetchyBrowser on _FetchyAppState {
  void openBrowser(String start) {
    FocusManager.instance.primaryFocus?.unfocus();
    redraw(() {
      browserStart = start;
      browserSelection = false;
    });
  }

  Widget browserShell(BuildContext context) {
    final selecting = browserSelection;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (selecting && !didPop && !busy) closeBrowserSelection();
      },
      child: IndexedStack(
        index: selecting ? 1 : 0,
        sizing: StackFit.expand,
        children: [
          _BrowserPage(
            initialUrl: browserStart!,
            active: !selecting,
            inspect: (post) async => asMap(
              await bridge.call('analyze', {'url': post, 'remember': false}),
            ),
            cancel: () => unawaited(invoke('cancelAnalysis')),
            onExternal: (target) => invoke('openUrl', {'url': target}),
            onLogin: (platform) => invoke('cookiesLogin', {
              'platform': platform,
              'returnResult': true,
            }),
            onChoose: (result) => redraw(() {
              folderId = null;
              applyAnalysis(result);
              browserSelection = true;
            }),
            onClose: () => redraw(() => browserStart = null),
          ),
          if (selecting)
            Scaffold(
              appBar: AppBar(
                leading: BackButton(
                  onPressed: busy ? null : closeBrowserSelection,
                ),
                title: const Text('저장하기'),
              ),
              body: SafeArea(
                bottom: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                      children: [selectionBody(context)],
                    ),
                  ),
                ),
              ),
              bottomNavigationBar: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: saveButton(),
                ),
              ),
            )
          else
            const SizedBox.shrink(),
        ],
      ),
    );
  }

  void closeBrowserSelection() => redraw(() {
    browserSelection = false;
    analysis = null;
    selected.clear();
  });
}

class _BrowserPage extends StatefulWidget {
  const _BrowserPage({
    required this.initialUrl,
    required this.active,
    required this.inspect,
    required this.cancel,
    required this.onExternal,
    required this.onLogin,
    required this.onChoose,
    required this.onClose,
  });

  final String initialUrl;
  final bool active;
  final Future<Map<String, dynamic>> Function(String) inspect;
  final VoidCallback cancel;
  final Future<dynamic> Function(String) onExternal;
  final Future<dynamic> Function(String) onLogin;
  final ValueChanged<Map<String, dynamic>> onChoose;
  final VoidCallback onClose;

  @override
  State<_BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<_BrowserPage> {
  MethodChannel? channel;
  Timer? debounce;
  String? page;
  String? post;
  String? error;
  bool needsLogin = false;
  bool loading = true;
  bool pageFailed = false;
  bool detecting = false;
  int revision = 0;
  Map<String, dynamic>? result;

  Future<void> attach(int id) async {
    final view = channel = MethodChannel('com.luverse.fetchy/browser/$id');
    view.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'page') {
        final state = asMap(call.arguments);
        final candidate = state['post'] as String?;
        final current = state['url'] as String?;
        setState(() {
          page = current ?? page;
          loading = state['loading'] == true;
          pageFailed = state['failed'] == true;
        });
        if (candidate != post) {
          replacePost(candidate);
        }
      } else if (call.method == 'external' && call.arguments is String) {
        await offerExternal(call.arguments as String);
      }
    });
    await view.invokeMethod<bool>('load', widget.initialUrl);
  }

  void replacePost(String? candidate) {
    final ticket = ++revision;
    debounce?.cancel();
    if (detecting) widget.cancel();
    setState(() {
      post = candidate;
      result = null;
      error = null;
      needsLogin = false;
      detecting = candidate != null;
    });
    if (candidate == null) return;
    debounce = Timer(const Duration(milliseconds: 360), () async {
      try {
        final value = await widget.inspect(candidate);
        if (!mounted || ticket != revision) return;
        setState(() => result = value);
      } on PlatformException catch (failure) {
        if (!mounted || ticket != revision) return;
        setState(() {
          needsLogin = const {
            'login_required',
            'bot_check',
          }.contains(failure.code);
          error = failure.message ?? '미디어를 확인하지 못했어요.';
        });
      } catch (_) {
        if (!mounted || ticket != revision) return;
        setState(() => error = '미디어를 확인하지 못했어요.');
      } finally {
        if (mounted && ticket == revision) setState(() => detecting = false);
      }
    });
  }

  Future<void> back() async {
    if (await channel?.invokeMethod<bool>('back') != true && mounted) {
      widget.onClose();
    }
  }

  Future<void> offerExternal(String target) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('외부에서 열기'),
        content: Text(Uri.tryParse(target)?.host ?? ''),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('열기'),
          ),
        ],
      ),
    );
    if (accepted == true && mounted) await widget.onExternal(target);
  }

  Future<void> connectLogin() async {
    final host = Uri.tryParse(page ?? widget.initialUrl)?.host ?? '';
    final platform = host == 'instagram.com' || host.endsWith('.instagram.com')
        ? 'instagram'
        : 'pinterest';
    if (await widget.onLogin(platform) != true || !mounted) return;
    if (post != null) {
      replacePost(post);
    } else {
      await channel?.invokeMethod<void>('reload');
    }
  }

  Future<void> changeAddress() async {
    var input = page ?? widget.initialUrl;
    final target = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            MediaQuery.viewInsetsOf(context).bottom + 16,
          ),
          child: TextFormField(
            initialValue: input,
            autofocus: true,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onChanged: (value) => input = value,
            onFieldSubmitted: (value) => Navigator.pop(context, value.trim()),
            decoration: InputDecoration(
              labelText: '주소',
              suffixIcon: IconButton(
                tooltip: '열기',
                onPressed: () => Navigator.pop(context, input.trim()),
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
            ),
          ),
        ),
      ),
    );
    if (target == null || !mounted) return;
    final address = target.contains('://') ? target : 'https://$target';
    final uri = Uri.tryParse(address);
    if (uri == null ||
        uri.host.isEmpty ||
        !{'http', 'https'}.contains(uri.scheme)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('올바른 주소를 입력해 주세요.')));
      return;
    }
    if (await channel?.invokeMethod<bool>('load', address) != true && mounted) {
      await offerExternal(address);
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    if (detecting) widget.cancel();
    channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = page ?? widget.initialUrl;
    final host = Uri.tryParse(current)?.host ?? '';
    final assets = asMaps(result?['assets']);
    int total(String kind) => assets
        .where(
          (asset) =>
              asMaps(asset['formats'])
                  .any((format) => (format['kind'] ?? asset['kind']) == kind),
        )
        .length;
    final photos = total('image');
    final videos = total('video');
    final count = [
      if (photos > 0) '사진 $photos장',
      if (videos > 0) '영상 $videos개',
    ].join(' · ');
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.active) unawaited(back());
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          leading: BackButton(onPressed: back),
          title: InkWell(
            onTap: changeAddress,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.language_rounded, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      host,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            PopupMenuButton<String>(
              tooltip: '브라우저 메뉴',
              onSelected: (action) async {
                if (action == 'close') {
                  widget.onClose();
                } else if (action == 'copy') {
                  await Clipboard.setData(ClipboardData(text: current));
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(const SnackBar(content: Text('링크를 복사했어요.')));
                  }
                } else if (action == 'login') {
                  await connectLogin();
                } else if (action == 'reload') {
                  await channel?.invokeMethod<void>('reload');
                } else {
                  await widget.onExternal(current);
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'login', child: Text('로그인 연결')),
                PopupMenuItem(value: 'reload', child: Text('새로고침')),
                PopupMenuItem(value: 'copy', child: Text('링크 복사')),
                PopupMenuItem(value: 'external', child: Text('외부에서 열기')),
                PopupMenuItem(value: 'close', child: Text('브라우저 닫기')),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            if (loading) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: AndroidView(
                viewType: 'com.luverse.fetchy/browser',
                onPlatformViewCreated: attach,
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          minimum: EdgeInsets.fromLTRB(
            18,
            post == null && !pageFailed ? 0 : 8,
            18,
            8,
          ),
          child: count.isNotEmpty && !detecting && error == null
              ? FilledButton.icon(
                  onPressed: () => widget.onChoose(result!),
                  icon: const Icon(Icons.download_outlined, size: 20),
                  label: Text(count),
                )
              : detecting
              ? const ListTile(
                  leading: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  title: Text('미디어 확인 중'),
                )
              : error != null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error!, textAlign: TextAlign.center),
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        if (needsLogin)
                          TextButton(
                            onPressed: connectLogin,
                            child: const Text('로그인 연결'),
                          ),
                        TextButton(
                          onPressed: () => replacePost(post),
                          child: const Text('다시 확인'),
                        ),
                      ],
                    ),
                  ],
                )
              : pageFailed
              ? OutlinedButton(
                  onPressed: () => channel?.invokeMethod<void>('reload'),
                  child: const Text('페이지 다시 열기'),
                )
              : post != null
              ? const ListTile(
                  title: Text('저장할 미디어가 없어요', textAlign: TextAlign.center),
                )
              : const SizedBox.shrink(),
        ),
      ),
    );
  }
}
