import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/screens/community_screen.dart';
import 'package:suho_angel/services/community_bookmark_service.dart';
import 'package:suho_angel/services/community_service.dart';
import 'package:suho_angel/services/device_history_service.dart';
import 'package:suho_angel/services/local_store.dart';
import 'package:suho_angel/theme/app_style.dart';
import 'package:suho_angel/utils/device_summary.dart';
import 'package:suho_angel/widgets/completion_panel.dart';
import 'package:suho_angel/widgets/question_panel.dart';
import 'api_contract_test.dart' show MemorySession;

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
}
