import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/screens/diagnostic_log_screen.dart';
import 'package:suho_angel/services/diagnostic_log.dart';

void main() {
  testWidgets('diagnostics update live and filter without changing records',
      (tester) async {
    DiagnosticLog.clear();
    await tester.pumpWidget(const CupertinoApp(home: DiagnosticLogScreen()));
    expect(find.text('표시할 진단 기록이 없습니다.'), findsOneWidget);
    DiagnosticLog.record('device_query', 'assignment_missing');
    DiagnosticLog.record('access', 'access_retry');
    await tester.pump();
    expect(find.text('수거기 배정 없음'), findsOneWidget);
    expect(find.text('접속 기록 재시도'), findsOneWidget);
    await tester.tap(find.text('접속'));
    await tester.pump();
    expect(find.text('수거기 배정 없음'), findsNothing);
    expect(find.text('접속 기록 재시도'), findsOneWidget);
    expect(DiagnosticLog.recent.length, 2);

    await tester.tap(find.text('접속 기록 재시도'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ACCESS-201'), findsWidgets);
    await tester.tap(find.text('닫기'));
    await tester.pumpAndSettle();
  });
}
