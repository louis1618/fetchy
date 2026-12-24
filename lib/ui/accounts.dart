part of '../main.dart';

extension _Accounts on _FetchyAppState {
  /// none, valid, invalid, expired, unchecked or unknown.
  String loginState(String? login) => login == null
      ? 'none'
      : '${asMaps(snapshot['loginStates']).where((s) => s['platform'] == login).firstOrNull?['state'] ?? (asMaps(snapshot['cookies']).any((c) => c['platform'] == login) ? 'unchecked' : 'none')}';

  int get loginAlerts =>
      asMaps(snapshot['loginStates'])
          .where((s) => s['state'] == 'expired' || s['state'] == 'invalid')
          .length;

  (String, IconData, Color, bool) loginLook(
    BuildContext context,
    String login,
  ) {
    final tone = Tone.of(context);
    if (checkingLogins.contains(login)) {
      return ('확인하는 중', Icons.schedule_rounded, tone.muted, false);
    }
    return switch (loginState(login)) {
      'none' => ('로그인 안 함', Icons.person_outline_rounded, tone.muted, false),
      'expired' ||
      'invalid' => ('로그인이 풀렸어요', Icons.warning_amber_rounded, tone.bad, true),
      'valid' => ('로그인됨', Icons.check_rounded, tone.blue, true),
      _ => ('로그인 저장됨', Icons.check_rounded, tone.blue, true),
    };
  }

  Widget loginLine(BuildContext context, String login, {double size = 13}) {
    final (text, icon, color, strong) = loginLook(context, login);
    return Row(
      spacing: 5,
      children: [
        Icon(icon, size: size + 3, color: color),
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: size,
              height: 1.4,
              color: color,
              fontWeight: strong ? FontWeight.w600 : null,
            ),
          ),
        ),
      ],
    );
  }

  Widget accountsPage(BuildContext context) {
    final tone = Tone.of(context);
    final all = services.values.toList();
    final main = all.take(6).toList();
    final rest = all.skip(6).toList();
    // A service that needs attention must not hide behind the fold.
    final shown = allServices
        ? rest
        : [
            ...rest.take(4),
            ...rest
                .skip(4)
                .where((s) => s.login != null && loginState(s.login) != 'none'),
          ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 8, 6),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: const Text(
                    '로그인',
                    style: TextStyle(
                      fontSize: 26,
                      height: 1.7,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.9,
                    ),
                  ),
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
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              Text(
                '공개 글은 로그인 없이 받아요. 필요할 때는 받는 자리에서 바로 물어볼게요. 로그인 정보는 이 폰에만 암호화해서 보관해요.',
                style: TextStyle(fontSize: 13, height: 1.5, color: tone.muted),
              ),
              const SizedBox(height: 14),
              for (var i = 0; i < main.length; i += 2)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        for (final s in main.skip(i).take(2))
                          Expanded(child: accountTile(context, s)),
                      ],
                    ),
                  ),
                ),
              const Padding(
                padding: EdgeInsets.only(top: 10, bottom: 8),
                child: Text(
                  '다른 서비스',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              Rows([
                for (final s in shown)
                  RowTile(
                    s.name,
                    leading: ServiceMark(s, size: 30),
                    sub: s.login == null ? '로그인 없이 받아요' : null,
                    subWidget: s.login == null
                        ? null
                        : loginLine(context, s.login!),
                    onTap: () => openService(s),
                  ),
              ]),
              if (!allServices) ...[
                const SizedBox(height: 8),
                Btn(
                  '나머지 ${rest.length - shown.length}곳 보기',
                  () => redraw(() => allServices = true),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget accountTile(BuildContext context, Service s) => Semantics(
    button: true,
    child: Material(
      color: Tone.of(context).panel,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openService(s),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ServiceMark(s),
              const SizedBox(height: 10),
              Text(
                s.name,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              loginLine(context, s.login!),
            ],
          ),
        ),
      ),
    ),
  );

  /// Instagram and Pinterest open inside the app, where posts can be saved while browsing.
  Future<void> visit(Service s) async {
    if (s.id == 'instagram' || s.id == 'pinterest') {
      await openBrowser(s.home);
    } else if (s.home.isNotEmpty) {
      await openSite(s.home);
    }
  }

  Future<void> openService(Service s) => openSheet<void>((context) {
    final tone = Tone.of(context);
    final inside = s.id == 'instagram' || s.id == 'pinterest';
    final open = RowTile(
      '${s.name} ${inside ? '둘러보기' : '열기'}',
      sub: inside ? '보면서 바로 저장할 수 있어요' : null,
      icon: inside ? Icons.explore_outlined : Icons.open_in_new_rounded,
      onTap: () {
        Navigator.pop(context);
        visit(s);
      },
    );
    final login = s.login;
    if (login == null) {
      return SheetFrame(
        title: s.name,
        children: [
          Text(
            '로그인 없이 받을 수 있는 서비스예요.',
            style: TextStyle(fontSize: 15, color: tone.muted),
          ),
          const SizedBox(height: 14),
          Rows([open]),
        ],
      );
    }
    final state = loginState(login);
    final has = state != 'none';
    final broken = state == 'expired' || state == 'invalid';
    return SheetFrame(
      title: s.name,
      footer: [
        Btn(
          has && !broken
              ? '다른 계정으로 로그인'
              : broken
              ? '다시 로그인'
              : '로그인',
          () async {
            Navigator.pop(context);
            await signIn(s, fresh: has && !broken);
          },
          look: has && !broken ? Look.plain : Look.blue,
        ),
      ],
      children: [
        loginLine(context, login, size: 15),
        const SizedBox(height: 14),
        Rows([
          if (has)
            RowTile(
              '지금 확인하기',
              icon: Icons.refresh_rounded,
              onTap: () => checkLogin(login),
            ),
          open,
          RowTile(
            '쿠키 파일로 로그인',
            icon: Icons.description_outlined,
            sub: '앱 안 로그인이 막힐 때 써요',
            onTap: () => importLogin(login),
          ),
          if (has)
            RowTile(
              '로그아웃',
              icon: Icons.delete_outline_rounded,
              sub: '이 폰에 저장된 로그인만 지워요',
              danger: true,
              onTap: () async {
                if (await confirm(
                      '${s.name}에서 로그아웃할까요?',
                      '이 폰에 저장된 로그인만 지워요. 비공개 글을 받으려면 다시 로그인해야 해요.',
                      yes: '로그아웃',
                    ) &&
                    await mutate('cookiesDelete', {'platform': login})) {
                  if (context.mounted) Navigator.pop(context);
                }
              },
            ),
        ]),
        if (s.id == 'youtube')
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'Google은 앱 안에서 로그인을 막을 때가 있어요. 공개 영상은 로그인 없이 받아 보세요.',
              style: TextStyle(fontSize: 13, height: 1.45, color: tone.muted),
            ),
          ),
      ],
    );
  });

  Future<void> checkLogin(String login) async {
    if (!checkingLogins.add(login)) return;
    redraw(() {});
    await mutate('cookiesCheck', {'platform': login});
    redraw(() => checkingLogins.remove(login));
  }

  Future<bool> importLogin(String login) async {
    final before = '${asMaps(snapshot['cookies'])}';
    if (!await mutate('cookiesImport', {'platform': login})) return false;
    if ('${asMaps(snapshot['cookies'])}' == before) return false;
    await checkLogin(login);
    return true;
  }

  /// Opens the site's own login page here and comes back once the login is confirmed.
  Future<bool> signIn(
    Service s, {
    bool continuing = false,
    bool fresh = false,
  }) async {
    final login = s.login;
    if (login == null) {
      await openSite(s.home);
      return false;
    }
    final owner = services[login] ?? s;
    final done = await showModalBottomSheet<bool>(
      context: pageContext,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => _LoginSheet(
        app: this,
        service: owner,
        continuing: continuing,
        fresh: fresh || (continuing && loginState(login) == 'valid'),
      ),
    );
    await refresh();
    return done == true;
  }
}

enum _LoginStep { page, checking, done, missing, blocked, broken }

class _LoginSheet extends StatefulWidget {
  const _LoginSheet({
    required this.app,
    required this.service,
    required this.continuing,
    required this.fresh,
  });
  final _FetchyAppState app;
  final Service service;
  final bool continuing;

  /// Signs the page out first, so that another account can be used.
  final bool fresh;
  @override
  State<_LoginSheet> createState() => _LoginSheetState();
}

class _LoginSheetState extends State<_LoginSheet> {
  MethodChannel? channel;
  _LoginStep step = _LoginStep.page;
  late String host = widget.service.host;
  bool loading = true;

  @override
  void dispose() {
    channel?.setMethodCallHandler(null);
    super.dispose();
  }

  void attach(int id) {
    final line = channel = MethodChannel('com.luverse.fetchy/login/$id');
    line.setMethodCallHandler((call) async {
      if (!mounted) return;
      final data = asMap(call.arguments);
      switch (call.method) {
        case 'page':
          setState(() {
            host = '${data['host'] ?? host}'.replaceFirst('www.', '');
            loading = data['loading'] == true;
            if (data['failed'] == true && step != _LoginStep.done) {
              step = _LoginStep.broken;
            } else if (step == _LoginStep.broken ||
                step == _LoginStep.blocked) {
              step = _LoginStep.page;
            }
          });
        case 'session':
          await verify();
        case 'blocked':
          if (step != _LoginStep.done) {
            setState(() => step = _LoginStep.blocked);
          }
      }
    });
  }

  Future<void> verify({bool asked = false}) async {
    if (step == _LoginStep.checking || step == _LoginStep.done) return;
    setState(() => step = _LoginStep.checking);
    var ok = false;
    try {
      final result = asMap(
        await widget.app.bridge.call('loginVerify', {
          'platform': widget.service.login,
          'asked': asked,
        }),
      );
      ok = result['saved'] == true;
    } catch (error) {
      widget.app.showError(error);
    }
    if (!mounted) return;
    setState(
      () => step = ok
          ? _LoginStep.done
          : asked
          ? _LoginStep.missing
          : _LoginStep.page,
    );
    if (ok && widget.continuing) {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (mounted) Navigator.pop(context, true);
    }
  }

  Future<void> leave() async {
    if (step == _LoginStep.done) return Navigator.pop(context, true);
    final stay = await widget.app.openSheet<bool>(
      (context) => SheetFrame(
        title: '로그인하지 않고 나갈까요?',
        footer: [
          Btn('계속 로그인하기', () => Navigator.pop(context, true), look: Look.blue),
          Btn('나가기', () => Navigator.pop(context, false)),
        ],
        children: const [
          Text(
            '아직 로그인이 확인되지 않았어요. 지금 나가면 비공개 글은 받을 수 없어요.',
            style: TextStyle(fontSize: 15, height: 1.5),
          ),
        ],
      ),
    );
    if (stay == false && mounted) Navigator.pop(context, false);
  }

  Future<void> others() async {
    final action = await widget.app.menuSheet('다른 방법', [
      (
        'file',
        '쿠키 파일로 로그인',
        Icons.description_outlined,
        'PC 브라우저에서 내보낸 파일이 필요해요',
      ),
      ('reload', '페이지 새로고침', Icons.refresh_rounded, null),
    ]);
    if (action == 'reload') await channel?.invokeMethod<void>('reload');
    if (action == 'file' &&
        await widget.app.importLogin(widget.service.login!) &&
        mounted) {
      setState(() => step = _LoginStep.done);
      if (widget.continuing) Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    final s = widget.service;
    final (title, detail, mark) = switch (step) {
      _LoginStep.page => (
        '${s.name}에 로그인해 주세요',
        '로그인되면 자동으로 저장돼요',
        Drop(s, look: DropLook.hollow),
      ),
      _LoginStep.checking => ('로그인됐는지 확인하고 있어요', '잠깐이면 돼요', FillDrop(s)),
      _LoginStep.done => (
        '로그인을 확인했어요',
        widget.continuing ? '받던 글을 이어서 받을게요' : '이 폰에만 암호화해서 보관해요',
        Drop(s, glyph: Glyph.ok, look: DropLook.white),
      ),
      _LoginStep.missing => (
        '아직 로그인된 계정이 안 보여요',
        '로그인을 마친 뒤 다시 확인해 주세요',
        Drop(s, glyph: Glyph.no),
      ),
      _LoginStep.blocked => (
        '다른 사이트로 넘어가는 로그인은 막혀 있어요',
        '${s.name} 아이디로 직접 로그인해 주세요',
        Drop(s, glyph: Glyph.no),
      ),
      _LoginStep.broken => (
        '페이지를 열지 못했어요',
        '연결을 확인하고 새로고침해 주세요',
        Drop(s, glyph: Glyph.no),
      ),
    };
    final done = step == _LoginStep.done;
    final bad = switch (step) {
      _LoginStep.missing || _LoginStep.blocked || _LoginStep.broken => true,
      _ => false,
    };
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (!done && await channel?.invokeMethod<bool>('back') == true) return;
        if (mounted) await leave();
      },
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .94,
          child: SafeArea(
            top: false,
            bottom: !typing,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
                  child: Row(
                    spacing: 6,
                    children: [
                      IconButton(
                        tooltip: '닫기',
                        onPressed: leave,
                        icon: const Icon(Icons.close_rounded),
                      ),
                      Expanded(child: _Address(host, secure: true)),
                      IconButton(
                        tooltip: '다른 방법',
                        onPressed: done ? null : others,
                        icon: const Icon(Icons.more_vert_rounded),
                      ),
                    ],
                  ),
                ),
                Semantics(
                  liveRegion: true,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 68),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    color: done
                        ? tone.dock
                        : bad
                        ? tone.badPanel
                        : tone.panel,
                    child: Row(
                      spacing: 12,
                      children: [
                        mark,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: done
                                      ? Colors.white
                                      : bad
                                      ? tone.bad
                                      : tone.ink,
                                ),
                              ),
                              Text(
                                detail,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                  color: done
                                      ? const Color(0xffdbe5ff)
                                      : tone.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                PageLine(loading && !done),
                Expanded(
                  child: done
                      ? const SizedBox.shrink()
                      : AndroidView(
                          viewType: 'com.luverse.fetchy/login',
                          creationParams: {
                            'platform': s.login,
                            'fresh': widget.fresh,
                          },
                          creationParamsCodec: const StandardMessageCodec(),
                          onPlatformViewCreated: attach,
                          gestureRecognizers: _webGestures,
                        ),
                ),
                if (done && !widget.continuing)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                    child: Btn(
                      '완료',
                      () => Navigator.pop(context, true),
                      look: Look.blue,
                    ),
                  )
                else if (!done && !typing)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                    child: Btn(
                      '로그인했는데 그대로인가요? 확인하기',
                      step == _LoginStep.checking
                          ? null
                          : () => verify(asked: true),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
