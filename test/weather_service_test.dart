import 'package:flutter/cupertino.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:suho_angel/services/weather_service.dart';
import 'package:suho_angel/services/local_store.dart';
import 'package:suho_angel/widgets/weather_card.dart';
import 'package:suho_angel/theme/app_style.dart';

Map<String, dynamic> sample(int code, {int day = 1}) => {
      'current': <String, dynamic>{
        'temperature_2m': 8.4,
        'apparent_temperature': 5.1,
        'wind_speed_10m': 3.2,
        'precipitation': 1.2,
        'weather_code': code,
        'is_day': day,
        'time': DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
      }
    };

class Store implements LocalStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

void main() {
  test(
      'public observation extras validate ranges and stale notes do not claim current conditions',
      () {
    final data = sample(61);
    (data['current'] as Map).addAll(<String, dynamic>{
      'relative_humidity_2m': 0,
      'wind_direction_10m': 360
    });
    final w = WeatherNow.fromJson(data);
    expect(w.humidity, 0);
    expect(w.directionLabel, '북풍');
    expect(w.usefulNotes(DateTime.now()).join(), contains('강수가 관측'));
    expect(w.usefulNotes(DateTime.now().add(const Duration(days: 1))).single,
        contains('이전 관측'));
    (data['current'] as Map).addAll(<String, dynamic>{
      'relative_humidity_2m': -999,
      'wind_direction_10m': 361
    });
    final missing = WeatherNow.fromJson(data);
    expect(missing.humidity, isNull);
    expect(missing.directionLabel, '풍향 자료 없음');
  });

  setUp(WeatherService.clearSessionKey);
  testWidgets('modern weather settings use cancellable iOS action sheet',
      (tester) async {
    var calls = 0;
    final service = WeatherService(client: MockClient((_) async {
      calls++;
      return http.Response('{}', 503);
    }));
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: Scaffold(
            body: SingleChildScrollView(
                child: WeatherCard(service: service, store: Store())))));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.byType(WeatherCard))).platform,
        TargetPlatform.iOS);
    await tester.tap(find.byTooltip('날씨 설정'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoActionSheet), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoActionSheet), findsNothing);
    expect(calls, 0);
    await tester.pumpWidget(const SizedBox());
    service.dispose();
  });

  testWidgets('old observations show stale status without sky effects',
      (tester) async {
    final store = Store()..values['suho_weather_city'] = '서울';
    final data = sample(61);
    (data['current'] as Map)['time'] = DateTime.now()
            .subtract(const Duration(days: 1))
            .millisecondsSinceEpoch ~/
        1000;
    final service = WeatherService(
        client: MockClient((_) async => http.Response(jsonEncode(data), 200)));
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: Scaffold(
            body: SingleChildScrollView(
                child: WeatherCard(service: service, store: store)))));
    await tester.pumpAndSettle();
    expect(find.text('이전 관측 자료 · 새로고침해 주세요'), findsOneWidget);
    expect(find.byKey(const ValueKey('weather-effects')), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(const SizedBox());
    service.dispose();
  });

  test(
      'weather codes use actual condition and distinguish night; stale data is marked',
      () {
    for (final pair in [
      (0, WeatherKind.clear),
      (3, WeatherKind.cloud),
      (45, WeatherKind.fog),
      (61, WeatherKind.rain),
      (85, WeatherKind.snow),
      (95, WeatherKind.storm)
    ]) {
      expect(WeatherNow.fromJson(sample(pair.$1)).kind, pair.$2);
    }
    expect(WeatherNow.fromJson(sample(0, day: 0)).label, '맑은 밤');
    final w = WeatherNow.fromJson(sample(0));
    expect(w.staleAt(w.time.add(const Duration(minutes: 46))), isTrue);
    expect(w.staleAt(w.time.add(const Duration(minutes: 10))), isFalse);
    final bad = sample(0);
    (bad['current'] as Map).remove('temperature_2m');
    expect(() => WeatherNow.fromJson(bad), throwsFormatException);
    expect(() => WeatherNow.fromJson(sample(100)), throwsFormatException);
  });
  test('weather requests only rounded coordinates and no work authentication',
      () async {
    final service = WeatherService(
        provider: 'open-meteo',
        client: MockClient((r) async {
          expect(r.url.host, 'api.open-meteo.com');
          expect(r.url.queryParameters['latitude'], '37.57');
          expect(r.url.queryParameters['longitude'], '126.98');
          expect(r.headers.containsKey('authorization'), isFalse);
          return http.Response(jsonEncode(sample(61)), 200);
        }));
    expect((await service.fetch(37.568, 126.978)).kind, WeatherKind.rain);
    await expectLater(service.fetch(91, 126), throwsFormatException);
    service.dispose();
  });
  test('failed provider response does not manufacture sunny weather', () async {
    final service = WeatherService(
        client: MockClient((_) async => http.Response('{}', 503)));
    await expectLater(service.fetch(37, 127), throwsFormatException);
    service.dispose();
  });
  test('KMA missing sky remains unknown and apparent temperature is optional',
      () {
    final data = sample(-1);
    data['source'] = 'kma';
    (data['current'] as Map)['apparent_temperature'] = null;
    final w = WeatherNow.fromJson(data);
    expect(w.kind, WeatherKind.unknown);
    expect(w.feelsLike, isNull);
    expect(w.staleAt(w.time.add(const Duration(minutes: 100))), isFalse);
    expect(w.staleAt(w.time.add(const Duration(minutes: 121))), isTrue);
    expect(WeatherNow.fromJson(sample(-2)).label, '비와 눈');
  });
  test('personal KMA key is a transient header and removed when cleared',
      () async {
    var keyed = true;
    final service = WeatherService(client: MockClient((r) async {
      expect(r.url.path, '/api/weather');
      expect(r.url.toString().contains('mock-weather-key'), isFalse);
      expect(r.headers['X-Weather-Key'],
          keyed ? 'mock-weather-key-1234567890' : null);
      expect(r.headers.containsKey('authorization'), isFalse);
      return http.Response(jsonEncode({...sample(0), 'source': 'kma'}), 200);
    }));
    service.setSessionKey('mock-weather-key-1234567890');
    expect(service.hasSessionKey, isTrue);
    await service.fetch(37.3, 127.64);
    service.setSessionKey('');
    keyed = false;
    await service.fetch(37.3, 127.64);
    expect(service.hasSessionKey, isFalse);
    service.dispose();
  });
  testWidgets(
      'effects repaint without rebuilding painter; covered routes do not fetch',
      (tester) async {
    final visible = ValueNotifier(false);
    addTearDown(visible.dispose);
    final store = Store()..values['suho_weather_city'] = '서울';
    var calls = 0;
    final service = WeatherService(client: MockClient((_) async {
      calls++;
      return http.Response(jsonEncode(sample(61)), 200);
    }));
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: Scaffold(
            body: ValueListenableBuilder<bool>(
                valueListenable: visible,
                builder: (_, shown, child) =>
                    TickerMode(enabled: shown, child: child!),
                child: WeatherCard(service: service, store: store)))));
    await tester.pump();
    expect(calls, 0);
    visible.value = true;
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(calls, 1);
    expect(tester.hasRunningAnimations, isTrue);
    final painter = tester
        .widget<CustomPaint>(find.byKey(const ValueKey('weather-effects')))
        .painter;
    await tester.pump(const Duration(milliseconds: 80));
    expect(
        identical(
            painter,
            tester
                .widget<CustomPaint>(
                    find.byKey(const ValueKey('weather-effects')))
                .painter),
        isTrue);
    visible.value = false;
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pump(const Duration(minutes: 10));
    expect(calls, 1);
    visible.value = true;
    await tester.pump();
    await tester.pump(const Duration(minutes: 10));
    await tester.pump();
    expect(calls, 2);
    await tester.pumpWidget(const SizedBox());
    service.dispose();
  });
  testWidgets(
      'opt in, persisted region, failure retains old data, effect toggle and reduced motion',
      (tester) async {
    final store = Store();
    var calls = 0;
    var fail = false;
    final service = WeatherService(client: MockClient((_) async {
      calls++;
      return http.Response(
          fail ? '{}' : jsonEncode(sample(71)), fail ? 503 : 200);
    }));
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: MediaQuery(
            data: const MediaQueryData(
                disableAnimations: true, size: Size(390, 844)),
            child: Scaffold(
                body: SingleChildScrollView(
                    child: WeatherCard(service: service, store: store))))));
    await tester.pumpAndSettle();
    expect(calls, 0);
    await tester.tap(find.byTooltip('날씨 설정'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(CupertinoActionSheet), matching: find.text('서울')));
    await tester.pumpAndSettle();
    expect(find.text('눈'), findsOneWidget);
    expect(store.values['suho_weather_city'], '서울');
    expect(tester.hasRunningAnimations, isFalse);
    await tester.tap(find.text('효과 켜짐'));
    await tester.pumpAndSettle();
    expect(store.values['suho_weather_effects'], 'false');
    await tester.pump(const Duration(minutes: 10));
    await tester.pumpAndSettle();
    expect(calls, 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 10));
    expect(calls, 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    fail = true;
    await tester.tap(find.text('새로고침'));
    await tester.pumpAndSettle();
    expect(find.text('눈'), findsOneWidget);
    expect(find.textContaining('갱신하지 못했어요'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    service.dispose();
  });
}
