import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/widgets/completion_panel.dart';
import 'package:suho_angel/theme/app_style.dart';

void main() {
  testWidgets('stored actual hours have a distinct source label',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: Scaffold(
            body: CompletionPanel(
                name: '테스트',
                start: DateTime(2026, 11, 30, 9),
                end: DateTime(2026, 11, 30, 12),
                recordedHours: true,
                onHistory: () {},
                onCheckout: () {},
                onDevice: () {}))));
    await tester.pumpAndSettle();
    expect(find.text('서버 저장 근무시간'), findsOneWidget);
    expect(find.text('근무시간 확인이 필요해요'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('iOS unconfirmed schedule never claims a successful result save',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: Scaffold(
            body: CompletionPanel(
                name: '확인 중',
                start: null,
                end: null,
                scheduled: true,
                serverHours: true,
                onHistory: () {},
                onCheckout: () {},
                onDevice: () {}))));
    await tester.pumpAndSettle();
    expect(find.textContaining('작업 결과는 저장되어 있습니다.'), findsNothing);
    expect(find.text('서버에 작업 결과를 저장했습니다.'), findsNothing);
    expect(find.textContaining('근무기록에서 저장 상태를 확인'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('large text completion keeps both actions reachable',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var checkout = false;
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: MediaQuery(
            data: const MediaQueryData(
                size: Size(320, 568), textScaler: TextScaler.linear(2)),
            child: Scaffold(
                body: CompletionPanel(
              name: '이름이 긴 사용자',
              start: DateTime(2026, 10, 28, 9),
              end: DateTime(2026, 10, 28, 12),
              onHistory: () {},
              onCheckout: () => checkout = true,
              onDevice: () {},
            )))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('밀어서 퇴근'));
    final track = find.byKey(const ValueKey('checkout-slide-track'));
    final rect = tester.getRect(track);
    await tester.dragFrom(
        Offset(rect.left + 30, rect.center.dy), Offset(rect.width - 64, 0));
    await tester.pump();
    expect(checkout, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'modern completion actions fit a portrait phone without scrolling',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: Scaffold(
            body: CompletionPanel(
          name: '서버 이름',
          start: DateTime(2026, 10, 27, 9),
          end: DateTime(2026, 10, 27, 12),
          onHistory: () {},
          onCheckout: () {},
          onDevice: () {},
        ))));
    await tester.pumpAndSettle();
    expect(
        tester.getBottomRight(find.text('밀어서 퇴근')).dy, lessThanOrEqualTo(844));
    expect(tester.getTopLeft(find.text('근무기록 자세히 보기')).dy, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reentry schedule never claims an unconfirmed saved result',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CompletionPanel(
      name: '서버 이름',
      start: DateTime(2026, 10, 23, 11, 20),
      end: DateTime(2026, 10, 23, 14, 20),
      scheduled: true,
      onHistory: () {},
      onCheckout: () {},
      onDevice: () {},
    ))));
    await tester.pumpAndSettle();
    expect(find.textContaining('서버 이름', findRichText: true), findsOneWidget);
    expect(find.textContaining('마무리할 예정', findRichText: true), findsOneWidget);
    expect(find.text('서버에 작업 결과를 저장했습니다.'), findsNothing);
    await tester.ensureVisible(find.text('밀어서 퇴근'));
    expect(tester.takeException(), isNull);
  });

  test('Korean completion times distinguish noon, midnight and minutes', () {
    expect(completionTime(DateTime(2026, 10, 16, 9)), '오전 9:00');
    expect(completionTime(DateTime(2026, 10, 16, 12)), '오후 12:00');
    expect(completionTime(DateTime(2026, 10, 16, 0, 7)), '오전 12:07');
  });
  testWidgets(
      'reference completion retains both actions on narrow and landscape screens',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var history = 0, checkout = 0;
    for (final size in [
      const Size(390, 844),
      const Size(320, 568),
      const Size(844, 390)
    ]) {
      await tester.pumpWidget(const SizedBox());
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: CompletionPanel(
        name: '테스트 사용자',
        start: DateTime(2026, 10, 16, 9),
        end: DateTime(2026, 10, 16, 12),
        onHistory: () => history++,
        onCheckout: () => checkout++,
        onDevice: () {},
      ))));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('근무기록 자세히 보기'));
      await tester.tap(find.text('근무기록 자세히 보기'));
      await tester.ensureVisible(find.text('밀어서 퇴근'));
      final track = find.byKey(const ValueKey('checkout-slide-track'));
      final rect = tester.getRect(track);
      await tester.dragFrom(
          Offset(rect.left + 30, rect.center.dy), Offset(rect.width - 64, 0));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    expect(history, 3);
    expect(checkout, 3);
  });
}
