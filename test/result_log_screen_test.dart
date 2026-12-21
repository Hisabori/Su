import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/screens/result_log_screen.dart';

void main() {
  testWidgets(
      'today retains old unconfirmed records; all shows older saved history',
      (tester) async {
    final old =
        DateTime.now().subtract(const Duration(days: 3)).toIso8601String();
    await tester.pumpWidget(MaterialApp(
        home: ResultLogScreen(readOnlyRecords: [
      {'work_name': '예전 저장 기록', 'ended_at': old, 'server_submitted': true},
      {
        'work_name': '미확인 기록',
        'ended_at': old,
        'server_submitted': false,
        'answers': ['invalid', null]
      },
    ])));
    await tester.pumpAndSettle();
    expect(find.text('예전 저장 기록'), findsNothing);
    expect(find.text('미확인 기록'), findsOneWidget);
    expect(find.byTooltip('결과 재전송'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('답변 기록 보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('답변 기록 보기'));
    await tester.pumpAndSettle();
    expect(find.text('일일 근무 성과'), findsOneWidget);
    await tester.tap(find.text('확인했어요'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 600));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('전체'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('전체'));
    await tester.pumpAndSettle();
    expect(find.text('예전 저장 기록'), findsOneWidget);
    expect(find.textContaining('서버 저장 1건'), findsOneWidget);
    expect(find.textContaining('확인 필요 1건'), findsOneWidget);
    expect(find.byTooltip('근무 요약 복사'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  test('formatRecordSummary includes work status and steps without tokens', () {
    final text = ResultLogScreen.formatRecordSummary({
      'work_name': '오전 점검',
      'server_submitted': true,
      'result_id': 2048,
      'started_at': '2026-12-17T00:00:00Z',
      'ended_at': '2026-12-17T03:00:00Z',
      'jwt_access_token': 'never-include-secret',
      'answers': [
        {'step_name': '1단계 청결 확인', 'answer': 'yes', 'answer_label': '예'},
        {'step_name': '휴식', 'answer': 'rest', 'answer_label': '휴식'},
      ],
    });
    expect(text, contains('[수호천사 근무 기록 요약]'));
    expect(text, contains('업무명: 오전 점검'));
    expect(text, contains('서버 저장 완료 (#2048)'));
    expect(text, contains('단계 기록: 1건 · 휴식 1회'));
    expect(text, contains('- 1단계 청결 확인: 예'));
    expect(text.contains('never-include-secret'), isFalse);
  });

  test('formatBatchSummary aggregates multiple work records without tokens',
      () {
    final summary = ResultLogScreen.formatBatchSummary(
      [
        {
          'work_name': '오전 점검',
          'server_submitted': true,
          'result_id': 101,
          'work_start_at': '2026-12-20T00:00:00Z',
          'work_end_at': '2026-12-20T03:00:00Z',
          'ended_at': '2026-12-20T03:00:00Z',
          'jwt_access_token': 'secret-1',
        },
        {
          'work_name': '오후 점검',
          'server_submitted': false,
          'ended_at': '2026-12-21T06:00:00Z',
        },
      ],
      scopeLabel: '전체',
    );
    expect(summary, contains('[수호천사 근무 기록 목록 요약]'));
    expect(summary, contains('범위: 전체 (2건)'));
    expect(summary, contains('서버 저장 1건 · 확인 필요 1건'));
    expect(summary, contains('오전 점검'));
    expect(summary, contains('저장완료(#101)'));
    expect(summary, contains('오후 점검'));
    expect(summary.contains('secret-1'), isFalse);
  });
}
