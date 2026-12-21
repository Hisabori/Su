import 'package:suho_angel/widgets/ios_controls.dart';
import 'package:flutter/material.dart';
import 'package:suho_angel/widgets/feature_card.dart';
import 'package:suho_angel/widgets/app_icon.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/models/work_info.dart';
import 'package:suho_angel/theme/app_style.dart';
import 'package:suho_angel/widgets/work_home_panel.dart';

void main() {
  testWidgets('feature card keeps one named action and respects reduced motion',
      (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.darkTheme(),
        home: MediaQuery(
            data: const MediaQueryData(
                disableAnimations: true,
                highContrast: true,
                textScaler: TextScaler.linear(2)),
            child: Scaffold(
                body: Center(
                    child: SizedBox(
                        width: 280,
                        child: FeatureCard(
                            label: '수거기 기록',
                            description: '적재율 그래프와 조회 기록을 한눈에',
                            kind: AppIconKind.collector,
                            onTap: () => taps++)))))));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('수거기 기록'), findsOneWidget);
    final gesture =
        await tester.startGesture(tester.getCenter(find.byType(FeatureCard)));
    await tester.pump();
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('home uses server assignment and preserves start restrictions',
      (tester) async {
    final info = WorkInfo(
        id: '1',
        name: '서버 근무',
        startTime: '09:30',
        endTime: '12:30',
        steps: [WorkStep(id: '1', name: '확인', prompt: '확인')]);
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: Scaffold(
            body: WorkHomePanel(
          info: info,
          name: '서버 이름',
          onStart: null,
          waitText: '작업 시작까지 10:00',
          onCollector: () {},
          onCommunity: () {},
          onHistory: () {},
        ))));
    await tester.pumpAndSettle();
    expect(find.text('서버 근무'), findsOneWidget);
    expect(find.text('09:30'), findsOneWidget);
    expect(find.text('12:30'), findsOneWidget);
    expect(find.textContaining('서버 이름'), findsOneWidget);
    expect(
        tester
            .widget<AppButton>(
                find.byWidgetPredicate((w) => w is AppButton && w.kind == 0))
            .onPressed,
        isNull);
  });
  testWidgets(
      'large text home keeps shortcut actions reachable without invented times',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var history = 0;
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: MediaQuery(
          data: const MediaQueryData(
              size: Size(320, 568), textScaler: TextScaler.linear(2)),
          child: Scaffold(
              body: WorkHomePanel(
                  info: WorkInfo(id: '1', name: '오늘의 배정'),
                  name: null,
                  onStart: () {},
                  onCollector: () {},
                  onCommunity: () {},
                  onHistory: () => history++)),
        )));
    await tester.pumpAndSettle();
    expect(find.text('근무 시간 정보가 없습니다.'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('내 근무기록'), 250);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('내 근무기록'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('내 근무기록'));
    expect(history, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'home checklist preview expands and collapses with genuine server step fields',
      (tester) async {
    final info = WorkInfo(
      id: '9',
      name: '오전 환경 점검',
      steps: [
        WorkStep(
          id: 's1',
          name: '투입구 확인',
          prompt: '투입구를 확인해 주세요.',
          workSeconds: 90,
          startTime: '09:30',
          videoPath: '/videos/guide.mp4',
          questions: const ['투입구가 깨끗한가요?', '이물질이 없나요?'],
        ),
        WorkStep(
          id: 's2',
          name: '주변 정리',
          prompt: '주변을 정리해 주세요.',
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppStyle.theme(),
        home: Scaffold(
          body: WorkHomePanel(
            info: info,
            name: '홍길동',
            onStart: () {},
            onCollector: () {},
            onCommunity: () {},
            onHistory: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('단계 미리보기 (2개)'), findsOneWidget);
    expect(find.text('투입구 확인'), findsNothing);

    await tester.tap(find.text('단계 미리보기 (2개)'));
    await tester.pumpAndSettle();
    expect(find.text('투입구 확인'), findsOneWidget);
    expect(find.textContaining('질문 2개 · 작업 1분 30초 · 예정 09:30 · 영상 안내'),
        findsOneWidget);
    expect(find.text('주변 정리'), findsOneWidget);

    await tester.tap(find.text('단계 미리보기 접기'));
    await tester.pumpAndSettle();
    expect(find.text('투입구 확인'), findsNothing);
  });
}
