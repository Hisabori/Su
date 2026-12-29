import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:suho_angel/screens/access_log_screen.dart';
import 'package:suho_angel/screens/community_screen.dart';
import 'package:suho_angel/screens/device_history_screen.dart';
import 'package:suho_angel/services/access_service.dart';
import 'package:suho_angel/services/bus_service.dart';
import 'package:suho_angel/services/community_bookmark_service.dart';
import 'package:suho_angel/services/community_service.dart';
import 'package:suho_angel/services/device_history_service.dart';
import 'package:suho_angel/services/local_store.dart';
import 'package:suho_angel/services/weather_service.dart';
import 'package:suho_angel/theme/app_style.dart';
import 'package:suho_angel/utils/device_summary.dart';
import 'package:suho_angel/widgets/completion_panel.dart';
import 'package:suho_angel/widgets/ios_controls.dart';
import 'package:suho_angel/widgets/question_panel.dart';
import 'api_contract_test.dart' show MemorySession;

class _MultiAccessFixture extends AccessService {
  @override
  Future<Map<String, dynamic>> list({String? cursor}) async => {
        'records': [
          {
            'user_id': 31,
            'name': '관리자',
            'event_id': 'e1',
            'at': '2026-12-29T01:00:00Z',
            'kind': 'password_login',
            'client': 'web',
            'os': 'windows',
            'browser': 'chrome',
          },
          {
            'user_id': 42,
            'name': '동료 직원',
            'event_id': 'e2',
            'at': '2026-12-29T01:05:00Z',
            'kind': 'session_open',
            'client': 'ios',
            'os': 'ios',
            'browser': 'safari',
          },
        ],
        'cursor': null,
      };
}

class _SyncMemoryStore implements LocalStore {
  final _data = <String, String>{};
  @override
  Future<String?> read(String key) async => _data[key];
  @override
  Future<void> write(String key, String value) async => _data[key] = value;
  @override
  Future<void> delete(String key) async => _data.remove(key);
}

class _ListFixtureCommunity extends CommunityService {
  _ListFixtureCommunity({required super.tokens});

  @override
  Future<Map<String, dynamic>> request(String action,
      [Map<String, dynamic> data = const {}]) async {
    return {
      'posts': [
        {
          'id': '1700000002000-aaaaaaaa',
          'title': '중요 안내 글',
          'body': '수거기 점검 시간 안내입니다.',
          'author': '동료 A',
          'createdAt': 1700000002000,
          'mine': false,
          'pinned': false,
          'hasImage': false,
        },
        {
          'id': '1700000001000-bbbbbbbb',
          'title': '일상 인사 글',
          'body': '오늘도 파이팅입니다.',
          'author': '동료 B',
          'createdAt': 1700000001000,
          'mine': false,
          'pinned': false,
          'hasImage': false,
        },
      ],
      'me': {'name': '테스트', 'isAdmin': false},
      'cursor': null,
    };
  }
}

void main() {
  test(
      'DevicePeriodSummary computes 80% reference ETA only on positive fill trends and formats report',
      () {
    final t0 = DateTime.utc(2026, 12, 22, 1, 0);
    final rising = DevicePeriodSummary([
      DeviceReading(
        userId: 1,
        partner: 'P',
        kiosk: 'K',
        name: '여주 1호기',
        at: t0,
        current: 40,
        capacity: 100,
        available: true,
      ),
      DeviceReading(
        userId: 1,
        partner: 'P',
        kiosk: 'K',
        name: '여주 1호기',
        at: t0.add(const Duration(hours: 1)),
        current: 60,
        capacity: 100,
        available: true,
      ),
    ]);
    expect(rising.estimatedHoursTo80, closeTo(1.0, 1e-6));
    expect(rising.etaTo80Label, '추세 참고 · 약 1.0시간 후 80%');
    final report = rising.formatTextReport(deviceName: '여주 1호기', week: false);
    expect(report, contains('[수호천사 수거기 현황 요약]'));
    expect(report, contains('기기명: 여주 1호기'));
    expect(report, contains('현재 적재율: 60.0%'));
    expect(report, contains('80% 도달 참고치: 추세 참고 · 약 1.0시간 후 80%'));

    // Already >= 80% or flat trend must never invent an ETA.
    final high = DevicePeriodSummary([
      DeviceReading(
        userId: 1,
        partner: 'P',
        kiosk: 'K',
        name: '여주 1호기',
        at: t0,
        current: 70,
        capacity: 100,
        available: true,
      ),
      DeviceReading(
        userId: 1,
        partner: 'P',
        kiosk: 'K',
        name: '여주 1호기',
        at: t0.add(const Duration(hours: 1)),
        current: 85,
        capacity: 100,
        available: true,
      ),
    ]);
    expect(high.highLoadAlert, isTrue);
    expect(high.etaTo80Label, isNull);
  });

  testWidgets(
      'QuestionPanel displays stepName badge and toggles large prompt font size',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppStyle.theme(),
        home: Scaffold(
          body: QuestionPanel(
            prompt: '투입구 주변이 깨끗하게 정리되어 있나요?',
            stepName: '1단계 외관 점검',
            current: 1,
            total: 5,
            speaking: false,
            listening: false,
            onReplay: () {},
            onSpeech: () {},
            onYes: () {},
            onNo: () {},
            onSettings: () {},
            onDevice: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1단계 외관 점검'), findsOneWidget);
    final normalSize = tester
        .widget<Text>(find.text('투입구 주변이 깨끗하게 정리되어 있나요?'))
        .style
        ?.fontSize;
    expect(normalSize, 26);

    await tester.tap(find.byTooltip('질문 크게 보기'));
    await tester.pumpAndSettle();
    final largeSize = tester
        .widget<Text>(find.text('투입구 주변이 깨끗하게 정리되어 있나요?'))
        .style
        ?.fontSize;
    expect(largeSize, 32);

    await tester.tap(find.byTooltip('기본 글자 크기'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(find.text('투입구 주변이 깨끗하게 정리되어 있나요?'))
          .style
          ?.fontSize,
      26,
    );
  });

  testWidgets(
      'CompletionPanel exposes instant summary copy while keeping portrait actions within viewport',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var copied = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppStyle.theme(),
        home: Scaffold(
          body: CompletionPanel(
            name: '홍길동',
            start: DateTime(2026, 12, 22, 9),
            end: DateTime(2026, 12, 22, 12),
            onCopySummary: () => copied++,
            onHistory: () {},
            onCheckout: () {},
            onDevice: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getBottomRight(find.text('밀어서 퇴근')).dy,
      lessThanOrEqualTo(844),
    );
    await tester.ensureVisible(find.text('요약 복사'));
    await tester.tap(find.text('요약 복사'));
    await tester.pump();
    expect(copied, 1);
  });

  testWidgets(
      'CommunityBookmarkService isolates accounts and filters saved posts on CommunityScreen',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final store = _SyncMemoryStore();
    final bookmarks = CommunityBookmarkService(store: store);

    await bookmarks.toggle(31, '1700000002000-aaaaaaaa');
    expect(await bookmarks.load(31), {'1700000002000-aaaaaaaa'});
    expect(await bookmarks.load(42), isEmpty);

    // Reload from a fresh service instance sharing the same store.
    final reloaded = CommunityBookmarkService(store: store);
    expect(await reloaded.load(31), {'1700000002000-aaaaaaaa'});

    final session = MemorySession()
      ..id = 31
      ..token = 'valid';
    final service = _ListFixtureCommunity(tokens: session);
    addTearDown(service.close);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppStyle.theme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: CommunityScreen(
          service: service,
          bookmarks: reloaded,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('중요 안내 글'), findsOneWidget);
    expect(find.text('일상 인사 글'), findsOneWidget);
    expect(find.text('저장한 글 1'), findsOneWidget);

    await tester.tap(find.text('저장한 글 1'));
    await tester.pumpAndSettle();
    expect(find.text('중요 안내 글'), findsOneWidget);
    expect(find.text('일상 인사 글'), findsNothing);
  });

  test(
      'WeatherService and BusService coalesce concurrent identical requests without caching across sequential refreshes',
      () async {
    var weatherCalls = 0;
    final weatherGate = Completer<void>();
    final weather = WeatherService(
      client: MockClient((_) async {
        weatherCalls++;
        await weatherGate.future;
        return http.Response(
          jsonEncode({
            'source': 'kma',
            'current': {
              'temperature_2m': 3.5,
              'apparent_temperature': null,
              'wind_speed_10m': 2.0,
              'precipitation': 0.0,
              'weather_code': 0,
              'is_day': 1,
              'time': DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
            },
          }),
          200,
        );
      }),
    );

    final f1 = weather.fetch(37.566, 126.978);
    final f2 = weather.fetch(37.569, 126.981); // Same 2-decimal grid (37.57, 126.98)
    weatherGate.complete();
    final results = await Future.wait([f1, f2]);
    expect(weatherCalls, 1);
    expect(results[0].temperature, 3.5);
    expect(results[1].temperature, 3.5);

    // Subsequent refresh performs a fresh request.
    await weather.fetch(37.566, 126.978);
    expect(weatherCalls, 2);
    weather.dispose();

    var busCalls = 0;
    final busGate = Completer<void>();
    final bus = BusService(
      client: MockClient((_) async {
        busCalls++;
        await busGate.future;
        return http.Response(
          jsonEncode({
            'source': 'tago',
            'fetchedAt': '2026-12-29T01:00:00Z',
            'items': [
              {'route': '100', 'type': '일반', 'seconds': 90, 'stopsAway': 2}
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final b1 = bus.arrivals('25', 'NODE1');
    final b2 = bus.arrivals('25', 'NODE1');
    busGate.complete();
    await Future.wait([b1, b2]);
    expect(busCalls, 1);
    await bus.arrivals('25', 'NODE1');
    expect(busCalls, 2);
    bus.dispose();
  });

  testWidgets(
      'AccessLogScreen filters by access kind and formats sanitized summary report',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final service = _MultiAccessFixture();
    addTearDown(service.close);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppStyle.theme(),
        home: AccessLogScreen(service: service),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('관리자 · ID 31'), findsOneWidget);
    expect(find.text('동료 직원 · ID 42'), findsOneWidget);

    await tester.tap(find.widgetWithText(AppChoiceChip, '비밀번호 로그인'));
    await tester.pumpAndSettle();
    expect(find.text('관리자 · ID 31'), findsOneWidget);
    expect(find.text('동료 직원 · ID 42'), findsNothing);

    final summary = formatAccessLogSummary(
      const [
        {
          'user_id': 31,
          'name': '관리자',
          'at': '2026-12-29T01:00:00Z',
          'kind': 'password_login',
          'client': 'web',
        }
      ],
      totalLoaded: 2,
      formatStamp: (v) => '$v',
      formatDevice: (_) => '웹',
    );
    expect(summary, contains('[수호천사 접속 기록 요약]'));
    expect(summary, contains('고유 사용자 1명'));
    expect(summary, contains('비밀번호 로그인 1건'));
  });

  testWidgets(
      'DeviceHistoryScreen filters high-load and error readings with virtualized list',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final rows = [
      DeviceReading(
        userId: 31,
        partner: 'P1',
        kiosk: 'K1',
        name: '여주 1호기',
        at: now.subtract(const Duration(minutes: 30)),
        current: 25,
        capacity: 100,
        available: true,
      ),
      DeviceReading(
        userId: 31,
        partner: 'P1',
        kiosk: 'K1',
        name: '여주 1호기',
        at: now.subtract(const Duration(minutes: 20)),
        current: 88,
        capacity: 100,
        available: true,
      ),
      DeviceReading(
        userId: 31,
        partner: 'P1',
        kiosk: 'K1',
        name: '여주 1호기',
        at: now.subtract(const Duration(minutes: 10)),
        current: null,
        capacity: null,
        available: false,
        error: '통신 점검',
        errorCode: 'DVC-101',
      ),
    ];

    final history = DeviceHistoryService(
      store: _SyncMemoryStore(),
      remoteLoad: () async => rows,
    );
    final monitor = DeviceMonitor(
      fetch: () async => rows.last,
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

    expect(find.text('조회 기록 3회'), findsOneWidget);
    await tester.tap(find.widgetWithText(AppChoiceChip, '80% 이상'));
    await tester.pumpAndSettle();
    expect(find.text('조회 기록 1 / 3회'), findsOneWidget);
    expect(find.text('88 / 100'), findsOneWidget);
    expect(find.text('25 / 100'), findsNothing);

    await tester.tap(find.widgetWithText(AppChoiceChip, '오류·사용불가'));
    await tester.pumpAndSettle();
    expect(find.text('조회 기록 1 / 3회'), findsOneWidget);
    expect(find.text('통신 점검 [DVC-101]'), findsWidgets);
  });
}
