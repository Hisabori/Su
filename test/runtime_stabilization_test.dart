import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:suho_angel/models/work_info.dart';
import 'package:suho_angel/screens/access_log_screen.dart';
import 'package:suho_angel/screens/device_history_screen.dart';
import 'package:suho_angel/screens/work_screen.dart' show clampRestSeconds;
import 'package:suho_angel/services/access_service.dart';
import 'package:suho_angel/services/device_history_service.dart';
import 'package:suho_angel/services/local_store.dart';
import 'package:suho_angel/services/speech_service.dart';
import 'package:suho_angel/services/tts_service.dart';
import 'package:suho_angel/services/work_draft_service.dart';
import 'package:suho_angel/theme/app_style.dart';
import 'package:suho_angel/utils/community_utils.dart';
import 'package:suho_angel/widgets/work_video.dart';

class _ThrowingReadStore implements LocalStore {
  @override
  Future<String?> read(String key) async =>
      throw StateError('transient storage lock');

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> delete(String key) async {}
}

class _FastMemoryStore implements LocalStore {
  final _map = <String, String>{};
  @override
  Future<String?> read(String key) async => _map[key];
  @override
  Future<void> write(String key, String value) async => _map[key] = value;
  @override
  Future<void> delete(String key) async => _map.remove(key);
}

class _FakeTts implements FlutterTts {
  int getVoicesCalls = 0;
  int setVoiceCalls = 0;
  Map<String, String>? lastVoice;
  List<dynamic> voices = const [];
  bool throwOnStop = false;

  @override
  Future<dynamic> get getVoices async {
    getVoicesCalls++;
    return voices;
  }

  @override
  Future<dynamic> setVoice(Map<String, String> voice) async {
    setVoiceCalls++;
    lastVoice = voice;
    return 1;
  }

  @override
  Future<dynamic> stop() async {
    if (throwOnStop) throw StateError('tts stop failed');
    return 1;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (const {
      #setStartHandler,
      #setCompletionHandler,
      #setCancelHandler,
      #setErrorHandler,
    }.contains(invocation.memberName)) {
      return null;
    }
    return Future<dynamic>.value(1);
  }
}

class _FakeSpeech implements SpeechToText {
  bool listening = false;
  bool throwOnCancel = false;
  bool hangOnListen = false;

  @override
  bool get isListening => listening;

  @override
  Future<void> cancel() async {
    listening = false;
    if (throwOnCancel) throw StateError('speech cancel failed');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #initialize) {
      return Future<bool>.value(true);
    }
    if (invocation.memberName == #listen) {
      if (hangOnListen) return Completer<dynamic>().future;
      listening = true;
      return Future<dynamic>.value(true);
    }
    return null;
  }
}

class _TrackedAccessService extends AccessService {
  bool closed = false;

  @override
  Future<Map<String, dynamic>> list({String? cursor}) async => {
        'records': [
          {
            'user_id': 1,
            'name': '관리자',
            'event_id': 'evt-1',
            'at': '2026-12-20T09:00:00Z',
            'kind': 'password_login',
            'client': 'web',
            'os': 'windows',
            'browser': 'chrome',
          }
        ],
        'cursor': null,
      };

  @override
  void close() {
    closed = true;
    super.close();
  }
}

void main() {
  test('safeVideoAspectRatio guards zero, negative, NaN, and infinite values',
      () {
    expect(safeVideoAspectRatio(0), closeTo(16 / 9, 1e-9));
    expect(safeVideoAspectRatio(-1.2), closeTo(16 / 9, 1e-9));
    expect(safeVideoAspectRatio(double.nan), closeTo(16 / 9, 1e-9));
    expect(safeVideoAspectRatio(double.infinity), closeTo(16 / 9, 1e-9));
    expect(safeVideoAspectRatio(4 / 3), closeTo(4 / 3, 1e-9));
    expect(safeVideoAspectRatio(9 / 16), closeTo(9 / 16, 1e-9));
  });

  test(
      'WorkDraftService memoizes WorkInfo signature and tolerates storage read errors',
      () async {
    final workA = WorkInfo(
      id: 'w1',
      name: '오전 근무',
      processVersionId: 3,
      workMinutes: 180,
      restMinutes: 15,
      steps: [
        WorkStep(
          id: 's1',
          name: '점검',
          prompt: '수거기 외관을 확인해 주세요.',
          order: 1,
          workSeconds: 60,
          questions: const ['이상이 없나요?'],
        ),
      ],
    );
    final workB = WorkInfo(
      id: 'w1',
      name: '오전 근무',
      processVersionId: 3,
      workMinutes: 180,
      restMinutes: 15,
      steps: [
        WorkStep(
          id: 's1',
          name: '점검',
          prompt: '변경된 안내 문구입니다.',
          order: 1,
          workSeconds: 60,
          questions: const ['이상이 없나요?'],
        ),
      ],
    );
    final service = WorkDraftService(store: _ThrowingReadStore());
    final first = service.signature(workA);
    final second = service.signature(workA);
    expect(identical(first, second), isTrue);
    expect(first, isNot(equals(service.signature(workB))));
    expect(await service.load(42, workA), isNull);
  });

  test('TtsService caches discovered Korean voice and resets speaking on stop',
      () async {
    final engine = _FakeTts();
    final states = <bool>[];
    final tts = TtsService(engine: engine)..onSpeakingChanged = states.add;

    // Empty voice list during cold boot must not permanently lock out retries.
    await tts.speak('첫 번째 안내');
    expect(engine.getVoicesCalls, 1);
    expect(engine.setVoiceCalls, 0);

    engine.voices = const [
      {'name': 'Yuna', 'locale': 'ko-KR', 'quality': 'default'},
      {'name': 'Yuna Premium', 'locale': 'ko-KR', 'quality': 'premium'},
    ];
    await tts.speak('두 번째 안내');
    expect(engine.getVoicesCalls, 2);
    expect(engine.setVoiceCalls, 1);
    expect(engine.lastVoice?['name'], 'Yuna Premium');

    // Subsequent prompts reuse cached voice without re-querying platform IPC.
    await tts.speak('세 번째 안내');
    expect(engine.getVoicesCalls, 2);
    expect(engine.setVoiceCalls, 2);

    tts.resetVoiceCache();
    await tts.speak('네 번째 안내');
    expect(engine.getVoicesCalls, 3);

    engine.throwOnStop = true;
    await tts.stop();
    expect(states.last, isFalse);
  });

  test('SpeechService resets listening state even when platform cancel throws',
      () async {
    final engine = _FakeSpeech()
      ..listening = true
      ..throwOnCancel = true;
    final states = <bool>[];
    final service = SpeechService(engine: engine)
      ..onListeningChanged = states.add;

    await service.stop();
    expect(states, [false]);
  });

  test('SpeechService bounds hung platform listen startup with a timeout',
      () async {
    final engine = _FakeSpeech()..hangOnListen = true;
    final service = SpeechService(engine: engine);
    await expectLater(
      service.listen((_) {}),
      throwsA(isA<TimeoutException>()),
    );
  });

  test(
      'CommunityPhotoBytesCache preserves Uint8List identity and handles bad base64',
      () {
    final cache = CommunityPhotoBytesCache();
    final encodedA = base64Encode(const [0xFF, 0xD8, 0xFF, 0xD9]);
    final encodedB = base64Encode(const [0x89, 0x50, 0x4E, 0x47]);

    final (first, invalid: invalidFirst) =
        cache.resolve({'mime': 'image/jpeg', 'data': encodedA});
    final (second, invalid: invalidSecond) =
        cache.resolve({'mime': 'image/jpeg', 'data': encodedA});
    expect(invalidFirst, isFalse);
    expect(invalidSecond, isFalse);
    expect(first, isNotNull);
    expect(identical(first, second), isTrue);

    final (third, invalid: invalidThird) =
        cache.resolve({'mime': 'image/png', 'data': encodedB});
    expect(invalidThird, isFalse);
    expect(third, isNotNull);
    expect(identical(first, third), isFalse);

    final (bad, invalid: invalidBad) =
        cache.resolve({'mime': 'image/jpeg', 'data': '%%%not-base64%%%'});
    expect(bad, isNull);
    expect(invalidBad, isTrue);

    final (cleared, invalid: invalidCleared) = cache.resolve(null);
    expect(cleared, isNull);
    expect(invalidCleared, isFalse);
  });

  testWidgets(
      'AccessLogScreen preserves caller-owned AccessService client on dispose',
      (tester) async {
    final injected = _TrackedAccessService();

    await tester.pumpWidget(MaterialApp(
      theme: AppStyle.theme(),
      home: AccessLogScreen(service: injected),
    ));
    await tester.pumpAndSettle();
    expect(find.text('관리자 · ID 1'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(injected.closed, isFalse);

    injected.close();
    expect(injected.closed, isTrue);
  });

  test(
      'WorkInfo.fromJson canonically sorts steps by display_order so ret=7 signatures match',
      () {
    final sorted = WorkInfo.fromJson({
      'work': {'work_id': 9, 'work_name': '오전'},
      'steps': [
        {'step_id': 'a', 'step_name': '1단계', 'display_order': 1},
        {'step_id': 'b', 'step_name': '2단계', 'display_order': 2},
      ],
    });
    final unsorted = WorkInfo.fromJson({
      'work': {'work_id': 9, 'work_name': '오전'},
      'steps': [
        {'step_id': 'b', 'step_name': '2단계', 'display_order': 2},
        {'step_id': 'a', 'step_name': '1단계', 'display_order': 1},
      ],
    });
    final drafts = WorkDraftService();
    expect(unsorted.steps.map((s) => s.id).toList(), ['a', 'b']);
    expect(drafts.signature(sorted), equals(drafts.signature(unsorted)));
  });

  test(
      'clampRestSeconds prevents negative rest durations on device clock rollback',
      () {
    final began = DateTime.utc(2026, 12, 21, 9, 0, 0);
    final until = DateTime.utc(2026, 12, 21, 9, 10, 0);
    expect(
      clampRestSeconds(began, until, DateTime.utc(2026, 12, 21, 8, 59, 55)),
      0,
    );
    expect(
      clampRestSeconds(began, until, DateTime.utc(2026, 12, 21, 9, 4, 30)),
      270,
    );
    expect(
      clampRestSeconds(began, until, DateTime.utc(2026, 12, 21, 9, 25, 0)),
      600,
    );
  });

  testWidgets(
      'DeviceHistoryScreen ignores stale loadOlder completion after a newer refresh',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final olderCompleter = Completer<List<DeviceReading>?>();
    final baseTime = DateTime.now().subtract(const Duration(minutes: 20));
    var currentRows = <DeviceReading>[
      DeviceReading(
        userId: 31,
        partner: 'P1',
        kiosk: 'K1',
        name: '테스트 수거기',
        at: baseTime,
        current: 20,
        capacity: 100,
        available: true,
      ),
    ];

    final history = DeviceHistoryService(
      store: _FastMemoryStore(),
      remoteLoad: () async => currentRows,
      remoteLoadMore: () => olderCompleter.future,
      remoteHasMore: () => true,
    );
    final monitor = DeviceMonitor(
      fetch: () async => currentRows.last,
      history: history,
    );
    addTearDown(monitor.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppStyle.theme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: DeviceHistoryScreen(
          monitor: monitor,
          userId: 31,
          partner: 'P1',
          kiosk: 'K1',
          onRefresh: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('이전 서버 기록 불러오기'));
    await tester.pump();

    // Newer monitor reading arrives before the older page resolves.
    currentRows = [
      ...currentRows,
      DeviceReading(
        userId: 31,
        partner: 'P1',
        kiosk: 'K1',
        name: '최신 수거기 상태',
        at: baseTime.add(const Duration(minutes: 10)),
        current: 85,
        capacity: 100,
        available: true,
      ),
    ];
    await monitor.poll(force: true);
    await tester.pumpAndSettle();
    expect(find.text('최신 수거기 상태'), findsWidgets);

    // Stale loadOlder resolves with old data only — must be ignored.
    olderCompleter.complete([currentRows.first]);
    await tester.pumpAndSettle();
    expect(find.text('최신 수거기 상태'), findsWidgets);
  });
}
