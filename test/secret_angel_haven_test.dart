import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/screens/secret_angel_haven_screen.dart';
import 'package:suho_angel/theme/app_style.dart';

void main() {
  testWidgets(
      'EasterEggTrigger opens SecretAngelHavenScreen only on 5th tap without pending timers',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppStyle.theme(),
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => EasterEggTrigger(
                key: const ValueKey('test-easter-trigger'),
                onTriggered: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SecretAngelHavenScreen(seed: 7),
                  ),
                ),
                child: const Text('수호천사 v1.31.0'),
              ),
            ),
          ),
        ),
      ),
    );

    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(const ValueKey('test-easter-trigger')));
      await tester.pump();
    }
    expect(find.text('비밀 수호천사 쉼터'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('test-easter-trigger')));
    await tester.pumpAndSettle();
    expect(find.text('비밀 수호천사 쉼터'), findsOneWidget);
    expect(find.text('오늘의 응원 뽑기'), findsOneWidget);
  });

  testWidgets(
      'SecretAngelHavenScreen draws non-repeating fortunes and tracks wing warmth mini-game',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppStyle.theme(),
        home: const SecretAngelHavenScreen(seed: 42),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('easter-egg-sparkles')), findsOneWidget);
    final initialTitle = tester
        .widget<Text>(find.byKey(const ValueKey('angel-fortune-title')))
        .data;

    await tester.tap(find.text('새 응원 카드 뽑기'));
    await tester.pumpAndSettle();
    final nextTitle = tester
        .widget<Text>(find.byKey(const ValueKey('angel-fortune-title')))
        .data;
    expect(nextTitle, isNot(equals(initialTitle)));

    await tester.drag(find.byType(ListView), const Offset(0, -360));
    await tester.pumpAndSettle();
    expect(find.text('모은 온기 0'), findsOneWidget);
    final wingTarget = find.byKey(const ValueKey('angel-wing-target'));
    for (var i = 0; i < 5; i++) {
      await tester.tap(wingTarget);
      await tester.pumpAndSettle();
    }
    expect(find.text('모은 온기 5'), findsOneWidget);
    expect(find.text('포근한 날개짓'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -120));
    await tester.pumpAndSettle();
    await tester.tap(find.text('온기 초기화'));
    await tester.pumpAndSettle();
    expect(find.text('모은 온기 0'), findsOneWidget);
  });

  testWidgets('SecretAngelHavenScreen disables sparkle painter in reduced motion',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppStyle.theme(),
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: SecretAngelHavenScreen(seed: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('easter-egg-sparkles')), findsNothing);
    expect(find.text('잠깐 숨 고르고 가세요'), findsOneWidget);
  });
}
