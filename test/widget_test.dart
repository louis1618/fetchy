import 'dart:async';

import 'package:fetchy/main.dart';
import 'package:fetchy/native_bridge.dart';
import 'package:fetchy/problems.dart';
import 'package:fetchy/ui/components.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const link = 'https://example.com/video';

Map<String, dynamic> post(
  List<Map<String, dynamic>> assets, {
  String platform = 'youtube',
}) => {
  'sourceUrl': link,
  'platform': platform,
  'title': '여행 기록',
  'assets': assets,
};

final clip = {
  'id': 'asset',
  'title': '바다',
  'kind': 'video',
  'formats': [
    {
      'id': 'v1',
      'label': '1080p',
      'height': 1080,
      'kind': 'video',
      'ext': 'mp4',
      'sizeBytes': 24000000,
      'needsMerge': true,
    },
    {'id': 'v2', 'label': '720p', 'height': 720, 'kind': 'video', 'ext': 'mp4'},
    {'id': 'a1', 'label': '오디오', 'kind': 'audio', 'ext': 'm4a'},
  ],
};

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  /// Answers that differ from "nothing"; an [Exception] is thrown instead.
  final answers = <String, dynamic>{};
  late Map<String, dynamic> snapshot;

  setUp(() {
    calls.clear();
    // Drops and waves loop forever; the app holds them still for this setting.
    binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    snapshot = {
      'jobs': [],
      'folders': [],
      'files': [],
      'recentLinks': [],
      'cookies': [],
      'cookiePlatforms': [],
      'loginStates': [],
      'storageMigration': {},
      'engine': {},
      'settings': {
        'rootUri': 'content://test/root',
        'rootName': 'Fetchy',
        'onboarded': true,
      },
    };
    answers
      ..clear()
      ..addAll({
        'analyze': post([clip]),
        'enqueue': ['j1'],
        'folderCreate': {'id': 'created-folder'},
      });
    messenger.setMockMethodCallHandler(NativeBridge.methods, (call) async {
      calls.add(call);
      if (call.method == 'snapshot') {
        final gate = answers['snapshot'];
        if (gate is Completer) await gate.future;
        return snapshot;
      }
      if (call.method == 'ensureRoot' && answers['ensureRoot'] == null) {
        snapshot['settings'] = {
          ...asMap(snapshot['settings']),
          'rootUri': 'content://com.luverse.fetchy.documents/tree/fetchy',
        };
      }
      final answer = answers[call.method];
      if (answer is Exception) throw answer;
      return answer is Completer ? answer.future : answer;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.luverse.fetchy/events'),
      (_) async => null,
    );
  });

  tearDown(() {
    binding.platformDispatcher.clearAccessibilityFeaturesTestValue();
    messenger.setMockMethodCallHandler(NativeBridge.methods, null);
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.luverse.fetchy/events'),
      null,
    );
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Map<String, dynamic> sent(String method) =>
      asMap(calls.lastWhere((c) => c.method == method).arguments);
  int count(String method) => calls.where((c) => c.method == method).length;
  Map<String, dynamic> selected() =>
      asMaps(sent('enqueue')['selections']).single;

  void screen(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  Future<void> start(WidgetTester tester) async {
    screen(tester, const Size(400, 1000));
    await tester.pumpWidget(const FetchyApp());
    await tester.pumpAndSettle();
  }

  Future<void> publish(WidgetTester tester, Map<String, dynamic> change) async {
    snapshot.addAll(change);
    await messenger.handlePlatformMessage(
      'com.luverse.fetchy/events',
      const StandardMethodCodec().encodeSuccessEnvelope(snapshot),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, dynamic target) async {
    final finder = target is Finder ? target : find.text('$target').last;
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder saveButton() => find.textContaining('저장하기');

  /// Starts the window over other apps with [analysis] ready to save.
  Future<void> share(WidgetTester tester, [Map<String, dynamic>? analysis]) {
    answers['initialShare'] = link;
    if (analysis != null) answers['analyze'] = analysis;
    return start(tester);
  }

  Future<void> viewChannel(
    String type,
    void Function(MethodChannel channel, MethodCall call) onCall,
    void Function(MethodChannel) onCreate,
  ) async {
    const views = MethodChannel('flutter/platform_views');
    MethodChannel? channel;
    messenger.setMockMethodCallHandler(views, (call) async {
      if (call.method == 'resize') {
        final size = asMap(call.arguments);
        return {'width': size['width'], 'height': size['height']};
      }
      if (call.method != 'create') return null;
      final made = channel = MethodChannel(
        'com.luverse.fetchy/$type/${asMap(call.arguments)['id']}',
      );
      messenger.setMockMethodCallHandler(made, (call) async {
        onCall(made, call);
        return call.method == 'load';
      });
      onCreate(made);
      return 1;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(views, null);
      if (channel != null) messenger.setMockMethodCallHandler(channel!, null);
    });
  }

  Future<void> native(MethodChannel channel, String method, dynamic args) =>
      messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
        (_) {},
      );

  group('checking a link', () {
    testWidgets('the picture and title appear before saving is possible', (
      tester,
    ) async {
      final analysis = answers['analyze'] = Completer<dynamic>();
      answers['preview'] = {'title': '빠른 미리보기', 'platform': 'YouTube'};
      await share(tester);
      expect(find.text('빠른 미리보기'), findsOneWidget);
      expect(find.text('YouTube에서 확인하는 중'), findsOneWidget);
      expect(saveButton(), findsNothing);
      analysis.complete(post([clip]));
      await tester.pumpAndSettle();
      expect(find.text('여행 기록'), findsOneWidget);
      expect(find.text('저장하기 · 24 MB'), findsOneWidget);
      expect(count('enqueue'), 0);
    });

    testWidgets('a slow check keeps running; retry comes after a failure', (
      tester,
    ) async {
      final analysis = answers['analyze'] = Completer<dynamic>();
      answers['preview'] = {'title': '미리보기 유지', 'platform': 'YouTube'};
      await share(tester);
      await tester.pump(const Duration(seconds: 10));
      expect(find.textContaining('계속 확인하고 있어요'), findsOneWidget);
      expect(find.text('원본 열기'), findsOneWidget);
      expect(find.text('다시 시도'), findsNothing);
      expect(find.text('미리보기 유지'), findsOneWidget);
      analysis.completeError(PlatformException(code: 'analysis_timeout'));
      await tester.pumpAndSettle();
      expect(find.text('YouTube에서 답이 오지 않아요'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      answers['analyze'] = post([clip]);
      await tap(tester, '다시 시도');
      expect(saveButton(), findsOneWidget);
    });

    testWidgets('a late preview cannot replace the finished check', (
      tester,
    ) async {
      final preview = answers['preview'] = Completer<dynamic>();
      await share(tester);
      preview.complete({'title': '늦은 미리보기', 'platform': 'YouTube'});
      await tester.pumpAndSettle();
      expect(find.text('늦은 미리보기'), findsNothing);
      expect(find.text('여행 기록'), findsOneWidget);
    });

    testWidgets('putting a link away ignores its late answers', (tester) async {
      final analysis = answers['analyze'] = Completer<dynamic>();
      final preview = answers['preview'] = Completer<dynamic>();
      answers['copiedLink'] = link;
      await start(tester);
      await tap(tester, find.byTooltip('이 링크 치우기'));
      analysis.complete(post([clip]));
      preview.complete({'title': '이전 요청'});
      await tester.pumpAndSettle();
      expect(count('cancelAnalysis'), 1);
      expect(find.text('여행 기록'), findsNothing);
      expect(find.text('이전 요청'), findsNothing);
      expect(find.text('첫 링크를 넣어 보세요'), findsOneWidget);
    });

    testWidgets('typing something else asks for a link; an error has one fix', (
      tester,
    ) async {
      await start(tester);
      await tap(tester, find.byTooltip('링크 직접 입력, 최근 링크'));
      await tester.enterText(find.byType(TextField), 'ht tp');
      await tap(tester, '확인하기');
      expect(count('analyze'), 1, reason: 'https:// is added for people');
      answers['analyze'] = PlatformException(code: 'unsupported');
      await tap(tester, find.byTooltip('링크 직접 입력, 최근 링크'));
      await tester.enterText(find.byType(TextField), link);
      await tap(tester, '확인하기');
      expect(find.text('글 하나의 링크가 필요해요'), findsOneWidget);
    });

    testWidgets('pasting reads the clipboard once and says when it is empty', (
      tester,
    ) async {
      String? text;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData' && text != null
            ? {'text': text}
            : null,
      );
      await start(tester);
      await tap(tester, '링크 붙여넣기');
      expect(find.textContaining('복사한 링크가 없어요'), findsOneWidget);
      text = '이거 봐 $link 재밌어';
      await tap(tester, '링크 붙여넣기');
      expect(sent('analyze'), {'url': link});
      expect(saveButton(), findsOneWidget);
    });

    testWidgets('a copied link is ready when the app opens', (tester) async {
      answers['copiedLink'] = link;
      await start(tester);
      expect(find.text('방금 복사한 링크예요'), findsOneWidget);
      expect(find.text('저장하기 · 24 MB'), findsOneWidget);
    });

    testWidgets('a recent link is checked with its original address', (
      tester,
    ) async {
      snapshot['recentLinks'] = [
        {'title': '기록된 링크', 'sourceUrl': link, 'platform': 'youtube'},
      ];
      await start(tester);
      await tap(tester, find.byTooltip('링크 직접 입력, 최근 링크'));
      await tap(tester, '기록된 링크');
      expect(sent('analyze'), {'url': link});
    });

    testWidgets('sharing checks before the snapshot but keeps the quality', (
      tester,
    ) async {
      snapshot['settings'] = {...asMap(snapshot['settings']), 'quality': 720};
      final gate = answers['snapshot'] = Completer<void>();
      answers['initialShare'] = link;
      await tester.pumpWidget(const FetchyApp());
      await tester.pump(const Duration(milliseconds: 100));
      expect(count('analyze'), 1);
      gate.complete();
      await tester.pumpAndSettle();
      await tap(tester, saveButton());
      expect(selected()['formatId'], 'v2');
    });
  });

  testWidgets('a second link shared into the open window replaces the first', (
    tester,
  ) async {
    await share(tester);
    const next = 'https://www.instagram.com/p/second/';
    unawaited(native(NativeBridge.methods, 'shared', next));
    await tester.pumpAndSettle();
    expect(count('analyze'), 2);
    expect(sent('analyze')['url'], next);
    expect(saveButton(), findsOneWidget);
  });

  group('choosing and saving', () {
    testWidgets('the best source at the default quality wins', (tester) async {
      Map<String, dynamic> format(String id, int height, [int bitrate = 0]) => {
        'id': id,
        'height': height,
        'bitrate': bitrate,
        'kind': 'video',
        'ext': 'mp4',
      };
      final cases = {
        'full': [
          format('embed', 0),
          {...format('preview', 1080, 500000), 'directUrl': link},
          format('full', 1080, 2100000),
          format('over-limit', 2160, 5000000),
        ],
        'with-sound': [
          {...format('mute', 1080, 900000), 'silent': true},
          {...format('with-sound', 0), 'sound': true},
        ],
        'silent-post': [
          format('unknown', 0),
          {...format('silent-post', 480), 'silent': true},
        ],
        'resolved': [
          format('manifest', 1080),
          {...format('resolved', 1080), 'ext': 'mkv', 'directSources': []},
        ],
        'automatic': [
          format('original', 0),
          {...format('automatic', 0), 'automatic': true},
        ],
        'smallest': [format('large', 4320), format('smallest', 2160)],
      };
      for (final entry in cases.entries) {
        await tester.pumpWidget(const SizedBox());
        await share(
          tester,
          post([
            {'id': 'asset', 'kind': 'video', 'formats': entry.value},
          ]),
        );
        await tap(tester, saveButton());
        expect(selected()['formatId'], entry.key);
      }
      expect(count('analyze'), cases.length);
    });

    testWidgets('sharpest is taken when that is the default', (tester) async {
      snapshot['settings'] = {...asMap(snapshot['settings']), 'quality': 0};
      await share(tester);
      await tap(tester, saveButton());
      expect(selected()['formatId'], 'v1');
    });

    testWidgets('a quality step or an exact format can be chosen', (
      tester,
    ) async {
      final many = {
        ...clip,
        'formats': [
          ...clip['formats'] as List,
          {'id': 'v0', 'height': 2160, 'kind': 'video', 'ext': 'webm'},
          {'id': 'v3', 'height': 480, 'kind': 'video', 'ext': 'mp4'},
        ],
      };
      await share(tester, post([many]));
      expect(find.text('가장 선명'), findsOneWidget);
      expect(find.text('기본'), findsOneWidget);
      await tap(tester, '4K');
      await tap(tester, saveButton());
      expect(selected()['formatId'], 'v0');
      await tester.pumpWidget(const SizedBox());
      await share(tester, post([many]));
      await tap(tester, '화질 전부 보기');
      await tap(tester, '720p');
      await tap(tester, '적용');
      await tap(tester, saveButton());
      expect(sent('enqueue')['selections'], [
        {'assetId': 'asset', 'formatId': 'v2', 'kind': 'video', 'ext': 'mp4'},
      ]);
    });

    testWidgets('sound only sends sound; going back restores the video', (
      tester,
    ) async {
      await share(tester);
      await tap(tester, '소리만');
      await tap(tester, saveButton());
      expect(sent('enqueue')['analysis'], post([clip]));
      expect(sent('enqueue')['selections'], [
        {'assetId': 'asset', 'formatId': 'a1', 'kind': 'audio', 'ext': 'm4a'},
      ]);
      await tester.pumpWidget(const SizedBox());
      await share(tester);
      await tap(tester, '소리만');
      await tap(tester, '영상');
      await tap(tester, saveButton());
      expect(selected()['kind'], 'video');
    });

    testWidgets('photos are all chosen and can be left out one by one', (
      tester,
    ) async {
      final photos = [
        for (var i = 0; i < 3; i++)
          {
            'id': 'image-$i',
            'kind': 'image',
            'formats': [
              {'id': 'original-$i', 'kind': 'image', 'ext': 'jpg'},
            ],
          },
      ];
      final music = {
        'id': 'music',
        'kind': 'audio',
        'formats': [
          {'id': 'photo-audio', 'kind': 'audio', 'ext': 'mp3'},
        ],
      };
      await share(tester, post([...photos, music], platform: 'tiktok'));
      expect(find.text('3개 저장하기'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('2번 사진'));
      await tester.pumpAndSettle();
      expect(find.text('3개 중 2개 골랐어요'), findsOneWidget);
      await tap(tester, '2개 저장하기');
      expect(asMaps(sent('enqueue')['selections']).map((s) => s['assetId']), [
        'image-0',
        'image-2',
      ]);
      // The music of a photo post is its own choice, never an extra file.
      await tester.pumpWidget(const SizedBox());
      await share(tester, post([...photos, music], platform: 'tiktok'));
      await tap(tester, '소리만');
      await tap(tester, saveButton());
      expect(selected(), {
        'assetId': 'music',
        'formatId': 'photo-audio',
        'kind': 'audio',
        'ext': 'mp3',
      });
    });

    testWidgets('leaving everything out disables saving', (tester) async {
      Map<String, dynamic> photo(int i) => {
        'id': '$i',
        'kind': 'image',
        'formats': [
          {'id': '$i', 'kind': 'image', 'ext': 'jpg'},
        ],
      };
      await share(tester, post([photo(1), photo(2)]));
      await tap(tester, '모두 빼기');
      await tap(tester, '받을 것을 골라 주세요');
      expect(count('enqueue'), 0);
    });

    testWidgets('captions go along only when chosen', (tester) async {
      await share(
        tester,
        post([
          {
            ...clip,
            'subtitles': [
              {'language': 'ko', 'name': '한국어', 'automatic': false},
              {'language': 'en', 'name': 'English', 'automatic': true},
            ],
          },
        ]),
      );
      await tap(tester, '자세히');
      await tap(tester, '자막');
      await tap(tester, 'VTT');
      await tap(tester, '한국어');
      await tap(tester, saveButton());
      expect(sent('enqueue')['subtitle'], {
        'language': 'ko',
        'automatic': false,
        'format': 'vtt',
      });
    });

    testWidgets('title, artist and album can be changed for sound', (
      tester,
    ) async {
      await share(tester);
      await tap(tester, '소리만');
      await tap(tester, '자세히');
      await tap(tester, '제목·가수·앨범');
      await tester.enterText(find.byType(TextField).at(1), '아티스트');
      await tap(tester, '적용');
      await tap(tester, saveButton());
      expect(sent('enqueue')['audioTags'], {
        'title': '바다',
        'artist': '아티스트',
        'album': '',
      });
    });

    testWidgets('the folder of the service is named, another can be picked', (
      tester,
    ) async {
      snapshot['folders'] = [
        {'id': 'x', 'name': '내 X 폴더', 'platform': 'X'},
        {'id': 'trip', 'name': '여행'},
      ];
      snapshot['settings'] = {
        ...asMap(snapshot['settings']),
        'platformFolders': true,
      };
      await share(tester, post([clip], platform: 'X (Twitter)'));
      expect(find.text('내 X 폴더'), findsOneWidget);
      await tap(tester, '저장할 곳');
      await tap(tester, '여행');
      await tap(tester, saveButton());
      expect(sent('enqueue')['folderId'], 'trip');
    });

    testWidgets('the first save prepares storage without a picker', (
      tester,
    ) async {
      snapshot['settings'] = {};
      answers['copiedLink'] = link;
      await start(tester);
      await tap(tester, saveButton());
      expect(count('chooseRoot'), 0);
      expect(count('ensureRoot'), 1);
      expect(
        calls.indexWhere((c) => c.method == 'ensureRoot'),
        lessThan(calls.indexWhere((c) => c.method == 'enqueue')),
      );
    });

    testWidgets('a storage problem keeps the choices', (tester) async {
      snapshot['settings'] = {};
      answers['copiedLink'] = link;
      answers['ensureRoot'] = PlatformException(code: 'storage_permission');
      await start(tester);
      await tap(tester, saveButton());
      expect(count('ensureRoot'), 1);
      expect(count('enqueue'), 0);
      expect(find.text('저장하기 · 24 MB'), findsOneWidget);
    });

    testWidgets('one button shows progress, then done, then leaves', (
      tester,
    ) async {
      answers['copiedLink'] = link;
      answers['enqueue'] = ['a', 'b'];
      await start(tester);
      await tap(tester, saveButton());
      await publish(tester, {
        'jobs': [
          {'id': 'a', 'state': 'completed', 'title': 'A', 'progress': 100},
          {'id': 'b', 'state': 'downloading', 'title': 'B', 'progress': 50},
        ],
      });
      expect(find.textContaining('받는 중 75%'), findsOneWidget);
      await publish(tester, {
        'jobs': [
          {'id': 'a', 'state': 'completed', 'title': 'A', 'progress': 100},
          {'id': 'b', 'state': 'completed', 'title': 'B', 'progress': 100},
        ],
      });
      expect(find.text('저장했어요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('저장했어요'), findsNothing);
      expect(find.text('여행 기록'), findsNothing);
    });

    testWidgets('a failed save says why and starts the same record again', (
      tester,
    ) async {
      await share(tester);
      await tap(tester, saveButton());
      await publish(tester, {
        'jobs': [
          {
            'id': 'j1',
            'state': 'failed',
            'platform': 'youtube',
            'errorCode': 'network',
            'progress': 40,
          },
        ],
      });
      expect(find.text('연결이 끊겼어요'), findsOneWidget);
      expect(find.textContaining('40%까지 받아 뒀어요'), findsOneWidget);
      await tap(tester, '이어서 받기');
      expect(sent('command'), {'id': 'j1', 'action': 'retry'});
    });

    testWidgets('the window over other apps closes through native', (
      tester,
    ) async {
      await share(tester);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        Colors.transparent,
      );
      await tap(tester, saveButton());
      expect(find.text('창을 닫아도 계속 받아요'), findsOneWidget);
      await tap(tester, '보관함 열기');
      expect(sent('finishShare'), {'open': true});
      await tap(tester, find.byTooltip('닫기'));
      expect(count('finishShare'), 2);
      expect(count('analyze'), 1);
    });
  });

  group('library and history', () {
    testWidgets('progress fills the tile; the job can be paused and resumed', (
      tester,
    ) async {
      await start(tester);
      Map<String, dynamic> job(String state) => {
        'id': 'j',
        'title': '진행 작업',
        'platform': 'youtube',
        'kind': 'video',
        'state': state,
        'progress': 42,
      };
      await publish(tester, {
        'jobs': [job('downloading')],
      });
      expect(find.text('42%'), findsOneWidget);
      await tap(tester, '42%');
      await tap(tester, '잠깐 멈추기');
      expect(sent('command'), {'id': 'j', 'action': 'pause'});
      await publish(tester, {
        'jobs': [job('paused')],
      });
      await tap(tester, '계속 받기');
      expect(sent('command'), {'id': 'j', 'action': 'resume'});
      expect(tester.takeException(), isNull);
    });

    testWidgets('a waiting job says why and can start now', (tester) async {
      snapshot['jobs'] = [
        {
          'id': 'wait',
          'title': '대기 검증',
          'state': 'queued',
          'progress': 0,
          'queueReason': 'Wi-Fi 연결을 기다리는 중',
        },
      ];
      await start(tester);
      await tap(tester, find.text('기다림'));
      expect(find.textContaining('Wi-Fi 연결을 기다리는 중'), findsOneWidget);
      await tap(tester, '지금 받기');
      expect(sent('command'), {'id': 'wait', 'action': 'resume'});
    });

    testWidgets('failures are announced and fixed from the history', (
      tester,
    ) async {
      snapshot['jobs'] = [
        {
          'id': 'f',
          'title': '실패한 글',
          'state': 'failed',
          'platform': 'instagram',
          'sourceUrl': 'https://www.instagram.com/p/1/',
          'errorCode': 'media_missing',
          'progress': 0,
        },
      ];
      await start(tester);
      expect(find.text('1개를 못 받았어요'), findsOneWidget);
      await tap(tester, '해결하기');
      await tap(tester, '원본 열어 보기');
      expect(sent('openUrl'), {'url': 'https://www.instagram.com/p/1/'});
      await tap(tester, find.byTooltip('더보기'));
      await tap(tester, '기록 지우기');
      expect(sent('command'), {'id': 'f', 'action': 'deleteRecord'});
    });

    testWidgets('files are grouped, filtered, searched and starred by id', (
      tester,
    ) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      snapshot['files'] = [
        {
          'id': 'v',
          'name': '바다.mp4',
          'mime': 'video/mp4',
          'savedAt': now,
          'platform': 'youtube',
        },
        {
          'id': 'p',
          'name': '산.jpg',
          'mime': 'image/jpeg',
          'savedAt': now - 86400000 * 400,
          'platform': 'instagram',
          'favorite': true,
        },
      ];
      final video = find.bySemanticsLabel(RegExp('바다.mp4'));
      final photo = find.bySemanticsLabel(RegExp('산.jpg'));
      await start(tester);
      expect(find.text('오늘'), findsOneWidget);
      await tap(tester, '사진');
      expect(video, findsNothing);
      await tap(tester, '즐겨찾기');
      expect(photo, findsOneWidget);
      await tester.longPress(photo);
      await tester.pumpAndSettle();
      await tap(tester, '즐겨찾기 빼기');
      expect(sent('favorite'), {'kind': 'files', 'id': 'p', 'value': false});
      await tap(tester, '전체');
      await tap(tester, find.byTooltip('이름으로 찾기'));
      await tester.enterText(find.byType(TextField), '바다');
      await tester.pumpAndSettle();
      expect(video, findsOneWidget);
      expect(photo, findsNothing);
    });

    testWidgets('a file that is gone can still be cleared away', (
      tester,
    ) async {
      snapshot['files'] = [
        {
          'id': 'gone',
          'name': 'gone.mp4',
          'mime': 'video/mp4',
          'missing': true,
        },
      ];
      await start(tester);
      await tester.longPress(find.bySemanticsLabel(RegExp('gone.mp4')));
      await tester.pumpAndSettle();
      await tap(tester, '지우기');
      await tap(tester, '지우기');
      expect(sent('fileDelete'), {'id': 'gone'});
    });

    testWidgets('a video plays in place and shows its details', (tester) async {
      final view = <String>[];
      late MethodChannel player;
      await viewChannel(
        'player',
        (_, call) => view.add(call.method),
        (channel) => player = channel,
      );
      snapshot['files'] = [
        {
          'id': 'portrait',
          'name': 'portrait.mp4',
          'mime': 'video/mp4',
          'width': 1080,
          'height': 1920,
          'fps': 30,
          'duration': 61,
        },
      ];
      await start(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('portrait.mp4')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump();
      await tester.pump();
      await native(player, 'state', {
        'ready': true,
        'playing': true,
        'position': 5000,
        'length': 61000,
      });
      await tester.pumpAndSettle();
      expect(find.text('0:05'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.pause_rounded), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(view, contains('pause'));
      await tap(tester, '정보');
      expect(find.text('1080p 30fps'), findsOneWidget);
      await tap(tester, '다른 앱으로 열기');
      expect(sent('fileOpen'), {'id': 'portrait'});
    });
  });

  group('folders', () {
    testWidgets('making one, moving a file back to the default place', (
      tester,
    ) async {
      snapshot['files'] = [
        {'id': 'file', 'name': 'clip.mp4', 'mime': 'video/mp4'},
      ];
      await start(tester);
      await tap(tester, '폴더');
      await tap(tester, '새 폴더');
      await tester.enterText(find.byType(TextField), '여행');
      await tester.pump();
      await tap(tester, '만들기');
      expect(sent('folderCreate'), {'name': '여행', 'color': 0xff1d4ed8});
      await tap(tester, find.text('보관함').first);
      await tester.longPress(find.bySemanticsLabel(RegExp('clip.mp4')));
      await tester.pumpAndSettle();
      await tap(tester, '다른 폴더로 옮기기');
      await tap(tester, '기본 저장 위치');
      expect(sent('fileMove'), {'id': 'file'});
    });

    testWidgets('a folder inside a folder keeps its parent', (tester) async {
      snapshot['folders'] = [
        {'id': 'parent', 'name': '모음', 'parentId': null},
      ];
      await start(tester);
      await tap(tester, '폴더');
      await tap(tester, '모음');
      expect(find.text('빈 폴더예요'), findsOneWidget);
      await tap(tester, find.byTooltip('안에 폴더 만들기'));
      await tester.enterText(find.byType(TextField), '여행');
      await tester.pump();
      await tap(tester, find.bySemanticsLabel('색 3'));
      await tap(tester, '만들기');
      expect(sent('folderCreate'), {
        'name': '여행',
        'parentId': 'parent',
        'color': 0xffb8386a,
      });
    });

    testWidgets('storage is prepared before the first folder', (tester) async {
      snapshot['settings'] = {'onboarded': true};
      await start(tester);
      await tap(tester, '폴더');
      await tap(tester, '새 폴더');
      expect(count('ensureRoot'), 1);
      expect(count('chooseRoot'), 0);
      expect(find.text('만들기'), findsOneWidget);
    });

    testWidgets('the menu acts on the right folder; deleting asks first', (
      tester,
    ) async {
      snapshot['folders'] = [
        {'id': 'a', 'name': '가', 'favorite': true},
        {'id': 'b', 'name': '나'},
      ];
      await start(tester);
      await tap(tester, '폴더');
      await tap(tester, find.byTooltip('가 폴더 관리'));
      await tap(tester, '즐겨찾기 빼기');
      expect(sent('favorite'), {'kind': 'folders', 'id': 'a', 'value': false});
      await tap(tester, find.byTooltip('나 폴더 관리'));
      await tap(tester, '폴더 지우기');
      expect(count('folderDelete'), 0);
      await tap(tester, '지우기');
      expect(sent('folderDelete'), {'id': 'b'});
    });

    testWidgets('a folder removed elsewhere returns to the list', (
      tester,
    ) async {
      snapshot['folders'] = [
        {'id': 'gone', 'name': '여행'},
      ];
      await start(tester);
      await tap(tester, '폴더');
      await tap(tester, '여행');
      await publish(tester, {'folders': []});
      expect(find.text('새 폴더'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('settings and logins', () {
    testWidgets('choices are stored with native keys', (tester) async {
      await start(tester);
      await tap(tester, find.byTooltip('설정'));
      await tap(tester, '기본 화질');
      await tap(tester, '720p');
      expect(sent('settingsSet'), {'key': 'quality', 'value': 720});
      await tap(tester, '파일 날짜');
      await tap(tester, '글이 올라온 시각');
      expect(sent('settingsSet'), {'key': 'fileDate', 'value': 'source'});
      await tap(tester, '받을 수 있는 연결');
      await tap(tester, 'Wi-Fi에서만');
      expect(sent('networkModeSet'), {'mode': 'wifi'});
      await tap(tester, '저장할 곳');
      await tap(tester, '받아 둔 파일도 옮기기');
      expect(sent('chooseRoot'), {'migrate': true});
      await tap(tester, '진단 파일 보내기');
      await tap(tester, '보내기');
      expect(count('diagnosticsShare'), 1);
    });

    testWidgets('a text number from native still reads as a quality', (
      tester,
    ) async {
      snapshot['settings'] = {
        ...asMap(snapshot['settings']),
        'quality': '1080',
      };
      await start(tester);
      await tap(tester, find.byTooltip('설정'));
      expect(find.text('1080p'), findsOneWidget);
    });

    testWidgets('moving files can be continued; the result is kept', (
      tester,
    ) async {
      snapshot['storageMigration'] = {
        'state': 'failed',
        'done': 1,
        'total': 3,
        'destinationName': '새 위치',
        'error': '권한 필요',
      };
      await start(tester);
      await tap(tester, '이어서 옮기기');
      expect(count('migrationRetry'), 1);
      await publish(tester, {
        'storageMigration': {},
        'settings': {
          ...asMap(snapshot['settings']),
          'lastMigration': {'destinationName': '새 위치', 'missing': 2},
        },
      });
      await tap(tester, find.byTooltip('설정'));
      expect(find.textContaining('찾을 수 없는 파일 2개'), findsOneWidget);
    });

    testWidgets('a broken login is marked, checked, imported and removed', (
      tester,
    ) async {
      snapshot['loginStates'] = [
        {'platform': 'youtube', 'state': 'expired'},
      ];
      snapshot['cookies'] = [
        {'platform': 'youtube'},
      ];
      await start(tester);
      await tap(tester, '로그인');
      expect(find.text('로그인이 풀렸어요'), findsOneWidget);
      await tap(tester, 'YouTube');
      expect(find.text('다시 로그인'), findsOneWidget);
      await tap(tester, '지금 확인하기');
      expect(sent('cookiesCheck'), {'platform': 'youtube'});
      await tap(tester, '쿠키 파일로 로그인');
      expect(sent('cookiesImport'), {'platform': 'youtube'});
      await tap(tester, '로그아웃');
      await tap(tester, '로그아웃');
      expect(sent('cookiesDelete'), {'platform': 'youtube'});
      expect(tester.takeException(), isNull);
    });

    testWidgets('every service is reachable, also those without a login', (
      tester,
    ) async {
      await start(tester);
      await tap(tester, '로그인');
      await tap(tester, find.textContaining('곳 보기'));
      await tap(tester, 'Streamable');
      expect(find.text('로그인 없이 받을 수 있는 서비스예요.'), findsOneWidget);
      await tap(tester, 'Streamable 열기');
      expect(sent('openUrl'), {'url': 'https://streamable.com/'});
    });

    testWidgets('logging in happens in place and the post continues', (
      tester,
    ) async {
      late MethodChannel page;
      await viewChannel('login', (_, _) {}, (channel) => page = channel);
      answers['loginVerify'] = {'saved': false};
      answers['analyze'] = PlatformException(code: 'login_required');
      answers['initialShare'] = 'https://www.instagram.com/p/1/';
      await start(tester);
      expect(find.text('Instagram에 로그인하면 받을 수 있어요'), findsOneWidget);
      await tester.tap(find.text('로그인하고 받기'));
      await tester.pumpAndSettle();
      expect(find.text('Instagram에 로그인해 주세요'), findsOneWidget);
      await tester.tap(find.textContaining('확인하기'));
      await tester.pumpAndSettle();
      expect(sent('loginVerify'), {'platform': 'instagram', 'asked': true});
      expect(find.text('아직 로그인된 계정이 안 보여요'), findsOneWidget);
      answers['loginVerify'] = {'saved': true};
      answers['analyze'] = post([clip], platform: 'instagram');
      unawaited(native(page, 'session', null));
      await tester.pump();
      await tester.pump();
      expect(find.text('로그인을 확인했어요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(count('analyze'), 2);
      expect(saveButton(), findsOneWidget);
    });

    testWidgets('leaving the login page unfinished asks once', (tester) async {
      await viewChannel('login', (_, _) {}, (_) {});
      await start(tester);
      await tap(tester, '로그인');
      await tap(tester, 'Instagram');
      await tester.tap(find.text('로그인').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('닫기').last);
      await tester.pumpAndSettle();
      expect(find.text('로그인하지 않고 나갈까요?'), findsOneWidget);
      await tester.tap(find.text('나가기'));
      await tester.pumpAndSettle();
      expect(find.text('Instagram에 로그인해 주세요'), findsNothing);
    });

    testWidgets('the welcome is remembered only after starting', (
      tester,
    ) async {
      snapshot['settings'] = {'onboarded': false};
      answers['copiedLink'] = link;
      await start(tester);
      expect(count('settingsSet'), 0);
      expect(count('copiedLink'), 0);
      await tap(tester, '시작하기');
      expect(sent('settingsSet'), {'key': 'onboarded', 'value': true});
    });
  });

  testWidgets('the browser keeps its page and ignores an older check', (
    tester,
  ) async {
    final loads = <MethodCall>[];
    late MethodChannel browser;
    await viewChannel(
      'browser',
      (_, call) => loads.add(call),
      (channel) => browser = channel,
    );
    Future<void> page(String? post) async {
      await native(browser, 'page', {
        'url': post ?? 'https://www.instagram.com/',
        'post': post,
      });
      await tester.pump(const Duration(milliseconds: 400));
    }

    await start(tester);
    await tap(tester, '로그인');
    await tap(tester, 'Instagram');
    await tester.tap(find.text('Instagram 둘러보기'));
    await tester.pumpAndSettle();
    expect(loads.single.arguments, 'https://www.instagram.com/');

    final first = answers['analyze'] = Completer<dynamic>();
    await page('https://www.instagram.com/p/first/');
    expect(sent('analyze'), {
      'url': 'https://www.instagram.com/p/first/',
      'remember': false,
    });
    answers['analyze'] = post([clip], platform: 'instagram');
    await page(null);
    first.complete(post([clip]));
    await tester.pumpAndSettle();
    expect(saveButton(), findsNothing);
    expect(count('cancelAnalysis'), 1);

    await page('https://www.instagram.com/p/second/');
    await tester.pumpAndSettle();
    await tester.tap(find.text('영상 1개 저장하기'));
    await tester.pumpAndSettle();
    expect(find.text('여행 기록'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('영상 1개 저장하기'), findsOneWidget);
    expect(loads.map((call) => call.method), ['load']);
  });

  for (final (size, scale) in [
    (const Size(320, 700), 1.3),
    (const Size(360, 740), 2.0),
    (const Size(1000, 700), 1.0),
  ]) {
    testWidgets('every screen fits $size at text size $scale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final now = DateTime.now().millisecondsSinceEpoch;
      snapshot
        ..['folders'] = [
          for (var i = 0; i < 5; i++) {'id': 'f$i', 'name': '아주 긴 이름의 폴더 $i'},
        ]
        ..['files'] = [
          for (var i = 0; i < 8; i++)
            {
              'id': '$i',
              'name': '아주 긴 파일 이름이 들어간 영상 $i.mp4',
              'mime': i.isEven ? 'video/mp4' : 'image/jpeg',
              'savedAt': now - i * 40000000,
              'duration': 3725,
              'platform': 'instagram',
              'folderId': i == 0 ? 'f0' : null,
            },
        ]
        ..['jobs'] = [
          {
            'id': 'run',
            'title': '받는 중인 아주 긴 제목의 영상',
            'state': 'merging',
            'progress': 60,
            'platform': 'youtube',
          },
          {
            'id': 'bad',
            'title': '실패한 아주 긴 제목의 영상',
            'state': 'failed',
            'errorCode': 'login_required',
            'platform': 'instagram',
          },
        ];
      answers['copiedLink'] = link;
      screen(tester, size);
      await tester.pumpWidget(const FetchyApp());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tap(tester, '바꾸기');
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      for (final page in ['받기 기록', '설정']) {
        await tap(tester, find.byTooltip(page));
        expect(tester.takeException(), isNull, reason: page);
        await tap(tester, find.byTooltip('뒤로'));
      }
      await tap(tester, '폴더');
      expect(tester.takeException(), isNull);
      await tap(tester, '로그인');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('dark mode reaches the pages', (tester) async {
    snapshot['settings'] = {...asMap(snapshot['settings']), 'theme': 'dark'};
    await start(tester);
    await tap(tester, '폴더');
    expect(
      Theme.of(tester.element(find.text('새 폴더'))).brightness,
      Brightness.dark,
    );
  });

  test('every failure code has its own words and a working button', () {
    const codes = [
      'login_required',
      'bot_check',
      'age_restricted',
      'membership',
      'network',
      'analysis_timeout',
      'private_address',
      'rate_limit',
      'media_missing',
      'format_unavailable',
      'unsupported',
      'drm',
      'storage_space',
      'storage_permission',
      'operation_busy',
      'name_conflict',
      'canceled',
      'engine',
      'operation',
    ];
    final service = serviceOf('instagram');
    final titles = {for (final c in codes) problemFor(c, service).title};
    expect(titles, hasLength(codes.length));
    expect(problemFor('new_code', service, message: '새 안내').title, '새 안내');
    // Without a login of its own a service must not send people to one.
    final streamable = serviceOf('streamable');
    for (final code in codes) {
      expect(problemFor(code, streamable).fix, isNot(Fix.login), reason: code);
    }
    expect(
      problemFor('login_required', service, signedIn: true).action,
      '다른 계정으로 로그인',
    );
  });

  test('native maps with other key types are accepted', () {
    expect(asMap({1: 'value'}), {'1': 'value'});
    expect(
      asMaps([
        {'id': 1},
        null,
      ]).length,
      1,
    );
  });
}
