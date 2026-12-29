import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:suho_angel/main.dart';
import 'package:suho_angel/screens/service_log_screen.dart';
import 'package:suho_angel/services/api_service.dart';
import 'package:suho_angel/services/app_preferences.dart';
import 'package:suho_angel/services/bus_service.dart';
import 'package:suho_angel/services/local_store.dart';
import 'package:suho_angel/services/service_log_service.dart';
import 'package:suho_angel/services/token_storage_service.dart';
import 'package:suho_angel/services/weather_service.dart';
import 'api_contract_test.dart' show MemorySession;
import 'storage_submission_test.dart' show MemoryStore;

class _StalledStore implements LocalStore {
  @override
  Future<String?> read(String key) => Completer<String?>().future;
  @override
  Future<void> write(String key, String value) => Completer<void>().future;
  @override
  Future<void> delete(String key) => Completer<void>().future;
}

void main() {
  test(
      'ServiceLog persists entries, recovers from malformed data, aggregates repeats, and redacts secrets',
      () async {
    final store = MemoryStore();
    await store.write(ServiceLog.storageKey, '{corrupted-json');
    ServiceLog.configureStore(store);
    await ServiceLog.ensureLoaded();
    expect(ServiceLog.entries, isEmpty);

    ServiceLog.record(
      category: 'auth',
      level: 'warning',
      code: 'AUTH-TEST',
      message:
          '토큰 Bearer super-secret-jwt 및 ${"a" * 64} 는 마스킹됩니다.',
    );
    ServiceLog.record(
      category: 'auth',
      level: 'warning',
      code: 'AUTH-TEST',
      message: '반복 이벤트 집계 확인',
    );
    expect(ServiceLog.entries.length, 1);
    expect(ServiceLog.entries.single.count, 2);

    final exported = ServiceLog.exportJson(
      traceId: 'trace-1',
      appVersion: '1.31.0+62',
    );
    expect(exported.contains('super-secret-jwt'), isFalse);
    expect(exported.contains('a' * 64), isFalse);

    await ServiceLog.flush();
    // Reload into a fresh state from the same backing store.
    ServiceLog.configureStore(store);
    await ServiceLog.ensureLoaded();
    expect(ServiceLog.entries.length, 1);
    expect(ServiceLog.entries.single.code, 'AUTH-TEST');

    await ServiceLog.clear();
    expect(ServiceLog.entries, isEmpty);
  });

  test('TokenStorageService.device survives corrupted JSON without throwing',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (call) async => call.method == 'read' ? '{broken-json' : null);
    final tokens = TokenStorageService();
    expect(await tokens.device(), isEmpty);
  });

  testWidgets(
      'SuhoAngelApp recovers from stalled startup storage within 3s and unlocks theme controls',
      (tester) async {
    final store = MemoryStore();
    ServiceLog.configureStore(store);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (_) async => null);

    await tester.pumpWidget(
      SuhoAngelApp(preferences: AppPreferences(store: _StalledStore())),
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(
      ServiceLog.entries.any((e) => e.code == 'BOOT-PREF-FALLBACK'),
      isTrue,
    );
    expect(find.text('서비스 로그 · 연결 점검'), findsOneWidget);
  });

  testWidgets(
      'ServiceLogScreen filters events, runs read-only health check, and clears logs',
      (tester) async {
    final store = MemoryStore();
    ServiceLog.configureStore(store);
    ServiceLog.record(
      category: 'startup',
      code: 'BOOT-READY',
      message: '초기 구동 완료',
    );
    ServiceLog.record(
      category: 'work',
      level: 'error',
      code: 'WORK-ERR',
      message: '근무 정보 조회 실패',
    );

    final mockClient = MockClient((request) async {
      if (request.url.path == '/api/maintenance') {
        return http.Response('{"active":false}', 200);
      }
      if (request.url.path.endsWith('/community')) {
        return http.Response('{"message":"auth"}', 401);
      }
      return http.Response('{"source":"kma"}', 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: ServiceLogScreen(client: mockClient, store: store),
    ));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.text('초기 구동 완료'), findsOneWidget);
    expect(find.text('근무 정보 조회 실패'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, 320));
    await tester.pumpAndSettle();
    await tester.tap(find.text('오류'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(find.text('초기 구동 완료'), findsNothing);
    expect(find.text('근무 정보 조회 실패'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, 320));
    await tester.pumpAndSettle();
    await tester.tap(find.text('모든 상태'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('지금 서비스 연결 점검'));
    await tester.pumpAndSettle();
    expect(find.text('기기 보안 저장소'), findsOneWidget);

    await tester.tap(find.byTooltip('서비스 로그 비우기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('비우기'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.text('표시할 서비스 로그가 없습니다.'), findsOneWidget);
  });

  test(
      'outbound HTTP services record sanitized server request logs without credentials or coordinates',
      () async {
    final store = MemoryStore();
    ServiceLog.configureStore(store);

    final session = MemorySession();
    final api = ApiService(
      tokens: session,
      client: MockClient((_) async => http.Response(
            jsonEncode({
              'ret': 1,
              'user_id': 42,
              'access_token': 'secret-bearer-token-value',
            }),
            200,
          )),
    );
    await api.login('worker42', 'plain-password-secret');
    api.close();

    final weather = WeatherService(
      client: MockClient((_) async =>
          http.Response('{"error_code":"WX-AUTH"}', 503)),
    );
    weather.setSessionKey('WeatherSecretKey1234567890');
    await expectLater(
      weather.fetch(37.5665, 126.9780),
      throwsA(isA<WeatherUnavailable>()),
    );
    WeatherService.clearSessionKey();
    weather.dispose();

    final bus = BusService(
      client: MockClient((_) async => http.Response(
            '{"error_code":"BUS-KEY-UNREGISTERED"}',
            503,
          )),
    );
    await expectLater(
      bus.nearby(37.30123, 127.64123),
      throwsA(isA<BusFailure>()),
    );
    bus.dispose();

    await ServiceLog.flush();
    final requestEntries =
        ServiceLog.entries.where((e) => e.category == 'request').toList();
    expect(requestEntries.length, 3);
    expect(
      requestEntries.map((e) => e.code),
      containsAll(const [
        'REQ-PUT-WORK-LOGIN',
        'REQ-GET-WEATHER-KMA',
        'REQ-GET-BUS-STOPS',
      ]),
    );
    expect(requestEntries.every((e) => e.durationMs != null), isTrue);

    final exported = ServiceLog.exportJson(
      traceId: 'trace-req',
      appVersion: '1.31.0+62',
    );
    final decoded = jsonDecode(exported) as Map<String, dynamic>;
    final reqSummary = decoded['request_summary'] as Map<String, dynamic>;
    expect(reqSummary['total'], 3);
    expect(reqSummary['errors'], 1);
    expect(reqSummary['avg_duration_ms'], isA<int>());
    expect(exported.contains('secret-bearer-token-value'), isFalse);
    expect(exported.contains('plain-password-secret'), isFalse);
    expect(exported.contains('WeatherSecretKey1234567890'), isFalse);
    expect(exported.contains('37.56'), isFalse);
    expect(exported.contains('37.30123'), isFalse);
  });

  test(
      'ServiceLog coalesces burst writes, deduplicates interleaved events, prunes info only, and exports text summary',
      () async {
    final store = MemoryStore();
    ServiceLog.configureStore(store);

    // Fire 6 events synchronously in one turn — must coalesce into 1 disk write.
    ServiceLog.recordRequest(
        method: 'GET', target: 'weather/kma', statusCode: 200, durationMs: 120);
    ServiceLog.record(
        category: 'startup', code: 'BOOT-READY', message: '초기 구동 완료');
    ServiceLog.recordRequest(
        method: 'GET',
        target: 'weather/kma',
        statusCode: 200,
        durationMs: 3400);
    ServiceLog.record(
        category: 'work',
        level: 'warning',
        code: 'WORK-WARN',
        message: '근무 시간 확인 필요');
    ServiceLog.record(
        category: 'auth',
        level: 'error',
        code: 'AUTH-ERR',
        message: '인증 토큰 Bearer hidden-token 만료');
    ServiceLog.record(
        category: 'startup', code: 'BOOT-READY', message: '초기 구동 완료 재확인');

    await ServiceLog.flush();
    expect(ServiceLog.debugWriteCount, 1);

    // Interleaved weather/kma + BOOT-READY collapsed into 4 unique entries.
    expect(ServiceLog.entries.length, 4);
    final weatherEntry =
        ServiceLog.entries.firstWhere((e) => e.code == 'REQ-GET-WEATHER-KMA');
    expect(weatherEntry.count, 2);
    expect(weatherEntry.durationMs, 3400);
    expect(weatherEntry.maxDurationMs, 3400);
    expect(weatherEntry.message, contains('지연 응답'));

    final textReport = ServiceLog.exportTextSummary(
      traceId: 'trace-summary',
      appVersion: '1.31.0+62',
    );
    expect(textReport, contains('[수호천사 서비스 진단 요약]'));
    expect(textReport, contains('지연 1건'));
    expect(textReport, contains('WORK-WARN'));
    expect(textReport, contains('AUTH-ERR'));
    expect(textReport.contains('hidden-token'), isFalse);

    final removed = await ServiceLog.clearInfoOnly();
    expect(removed, 2);
    expect(ServiceLog.entries.length, 2);
    expect(ServiceLog.entries.every((e) => e.level != 'info'), isTrue);
  });

  testWidgets(
      'ServiceLog tracks structured HTTP stats, cause/guidance detail, and opens detail sheet in ServiceLogScreen',
      (tester) async {
    final store = MemoryStore();
    ServiceLog.configureStore(store);

    ServiceLog.recordRequest(
      method: 'GET',
      target: 'weather/kma',
      statusCode: 200,
      durationMs: 100,
    );
    ServiceLog.recordRequest(
      method: 'GET',
      target: 'weather/kma',
      statusCode: 200,
      durationMs: 300,
    );
    ServiceLog.recordRequest(
      method: 'GET',
      target: 'bus/stops',
      statusCode: 503,
      durationMs: 450,
      outcome: 'BUS-KEY-UNREGISTERED',
    );

    final wx =
        ServiceLog.entries.firstWhere((e) => e.code == 'REQ-GET-WEATHER-KMA');
    expect(wx.count, 2);
    expect(wx.minDurationMs, 100);
    expect(wx.avgDurationMs, 200);
    expect(wx.maxDurationMs, 300);
    expect(wx.method, 'GET');
    expect(wx.target, 'weather/kma');
    expect(wx.statusCode, 200);

    final busEntry =
        ServiceLog.entries.firstWhere((e) => e.code == 'REQ-GET-BUS-STOPS');
    final desc = ServiceLog.describeEntry(busEntry);
    expect(desc.cause, contains('TAGO'));
    expect(
      ServiceLog.formatEntryDetail(busEntry),
      contains('권장 조치:'),
    );

    final summary = ServiceLog.computeSummary();
    final reqSummary = summary['request_summary'] as Map<String, dynamic>;
    final buckets = reqSummary['status_buckets'] as Map<String, int>;
    expect(buckets['ok_2xx'], 2);
    expect(buckets['server_5xx'], 1);
    expect(reqSummary['p95_duration_ms'], 450);

    await tester.pumpWidget(
      MaterialApp(
        home: ServiceLogScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('상세 통계 · 대상별 분석 보기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('HTTP 상태 분포: 2xx 2건'), findsOneWidget);
    expect(find.text('weather/kma'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('BUS-KEY-UNREGISTERED'));
    await tester.pumpAndSettle();
    expect(find.text('로그 상세 분석'), findsOneWidget);
    expect(find.textContaining('TAGO'), findsWidgets);
    await tester.tap(find.byTooltip('상세 닫기'));
    await tester.pumpAndSettle();
    expect(find.text('로그 상세 분석'), findsNothing);
  });
}
