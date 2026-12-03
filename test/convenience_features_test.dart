import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/theme/app_style.dart';
import 'package:suho_angel/screens/result_log_screen.dart';
import 'package:suho_angel/services/weather_service.dart';
import 'package:suho_angel/models/work_info.dart';
import 'package:suho_angel/widgets/ios_work_home.dart';

void main() {
  testWidgets(
      'history query and status filters work in signed-out read-only mode',
      (tester) async {
    final now = DateTime.now().toIso8601String();
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: ResultLogScreen(readOnlyRecords: [
          {
            'work_name': '오전근무',
            'ended_at': now,
            'server_submitted': true,
            'result_id': 101
          },
          {
            'work_name': '오후근무',
            'ended_at': now,
            'server_submitted': false,
            'result_id': 9191
          },
        ])));
    await tester.pumpAndSettle();
    expect(find.text('표시 중 2건'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), '9191');
    await tester.pumpAndSettle();
    expect(find.text('표시 중 1건'), findsOneWidget);
    await tester.tap(find.text('저장 완료'));
    await tester.pumpAndSettle();
    expect(find.text('표시 중 0건'), findsOneWidget);
    await tester.tap(find.byTooltip('기록 검색 지우기'));
    await tester.pumpAndSettle();
    expect(find.text('표시 중 1건'), findsOneWidget);
    expect(find.byTooltip('결과 재전송'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  test('weather summary describes observed feels-like difference', () {
    final weather = WeatherNow(
        temperature: 8,
        feelsLike: 5,
        wind: 3,
        rain: 1,
        code: 61,
        isDay: true,
        time: DateTime.now());
    expect(weather.observationSummary, '체감온도는 현재 기온보다 3° 낮아요.');
    final missing = WeatherNow(
        temperature: 8,
        feelsLike: null,
        wind: 3,
        rain: 0,
        code: -1,
        isDay: true,
        time: DateTime.now());
    expect(missing.observationSummary, '체감온도 자료는 제공되지 않았어요.');
  });
  testWidgets(
      'home shows assigned checklist count and afternoon display schedule',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: Scaffold(
            body: IosWorkHome(
                info: WorkInfo(
                    id: '2',
                    name: '오후근무',
                    steps: List.generate(19,
                        (i) => WorkStep(id: '$i', name: '질문', prompt: '확인'))),
                name: '테스트',
                onStart: () {},
                onCollector: () {},
                onCommunity: () {},
                onHistory: () {}))));
    await tester.pumpAndSettle();
    expect(find.text('체크리스트 19단계'), findsOneWidget);
    expect(find.text('오후 12:15'), findsOneWidget);
    expect(find.text('오후 3:30'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
