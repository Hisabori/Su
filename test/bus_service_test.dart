import 'package:flutter/material.dart';
import 'package:suho_angel/theme/app_style.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:suho_angel/services/bus_service.dart';
import 'package:suho_angel/screens/bus_info_screen.dart';

void main() {
  test(
      'provider errors use fixed codes and never expose arbitrary response details',
      () async {
    for (final code in ['BUS-KEY-UNREGISTERED', 'private-response-detail']) {
      final service = BusService(
          client: MockClient((_) async => http.Response(
              jsonEncode({'error_code': code, 'private': 'secret-body'}),
              503)));
      try {
        await service.nearby(36.35, 127.38);
        fail('expected failure');
      } on BusFailure catch (error) {
        expect(
            error.code, code == 'BUS-KEY-UNREGISTERED' ? code : 'BUS-UPSTREAM');
        expect(error.message, isNot(contains('secret-body')));
        if (code == 'BUS-KEY-UNREGISTERED') {
          expect(error.message, contains('등록되지 않았습니다'));
        }
      } finally {
        service.dispose();
      }
    }
  });

  test(
      'missing time differs from soon and minute rounding never promises early arrival',
      () {
    expect(BusService.arrivalLabel(null), '도착 시간 미제공');
    expect(BusService.arrivalLabel(-1), '도착 시간 미제공');
    expect(BusService.arrivalLabel(0), '곧 도착');
    expect(BusService.arrivalLabel(61), '약 2분');
  });
  testWidgets(
      'location is opt-in and selected stop fetches actual arrival endpoint',
      (tester) async {
    var calls = 0, locations = 0;
    var fail = false;
    final service = BusService(client: MockClient((request) async {
      calls++;
      if (fail) return http.Response('{"error_code":"BUS-AUTH"}', 503);
      final nearby = request.url.queryParameters['mode'] == 'stops';
      return http.Response(
          jsonEncode({
            'source': 'tago',
            'fetchedAt': DateTime.now().toUtc().toIso8601String(),
            'items': nearby
                ? [
                    {
                      'name': '테스트 정류장',
                      'number': '1',
                      'nodeId': 'DJB1',
                      'cityCode': '25'
                    }
                  ]
                : [
                    {
                      'route': '10',
                      'type': '일반',
                      'seconds': 120,
                      'stopsAway': 2
                    }
                  ]
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: BusInfoScreen(
            service: service,
            locate: () async {
              locations++;
              return (36.35, 127.38);
            })));
    expect(
        DefaultTextStyle.of(tester.element(find.textContaining('버튼을 누르면')))
            .style
            .fontSize,
        17);
    expect(calls, 0);
    expect(locations, 0);
    await tester.tap(find.text('내 주변 정류장 찾기'));
    await tester.pumpAndSettle();
    expect(locations, 1);
    expect(calls, 1);
    await tester.tap(find.text('테스트 정류장 · 1'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('약 2분'), findsOneWidget);
    fail = true;
    await tester.ensureVisible(find.text('도착정보 새로고침'));
    await tester.tap(find.text('도착정보 새로고침'));
    await tester.pumpAndSettle();
    expect(find.text('약 2분'), findsNothing);
    expect(find.textContaining('BUS-AUTH'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('도착정보 새로고침'));
    await tester.pumpAndSettle();
    expect(find.text('약 2분'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    service.dispose();
  });
}
