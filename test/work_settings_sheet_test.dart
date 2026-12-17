import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/services/app_preferences.dart';
import 'package:suho_angel/widgets/work_settings_sheet.dart';

void main() {
  Widget buildSheet({
    required bool pwaAdmin,
    bool kioskSyncPending = false,
    Future<bool> Function()? onRecoverKioskSync,
  }) =>
      MaterialApp(
        home: Scaffold(
          body: WorkSettingsSheet(
            preferences: AppPreferences(),
            autoLoginEnabled: true,
            speechEnabled: true,
            speechSpeed: 1.0,
            canReplayQuestion: false,
            pwaAdmin: pwaAdmin,
            kioskSyncPending: kioskSyncPending,
            checkedOut: false,
            completedHistory: const [],
            isAccessRecording: () => false,
            isAccessRecorded: () => true,
            accessError: () => null,
            onAutoLoginChanged: (_) {},
            onSpeechEnabledChanged: (_) {},
            onSpeechSpeedChanged: (_) {},
            onStopAudio: () async {},
            onReplayQuestion: () {},
            onOpenDeviceHistory: () {},
            onRecoverKioskSync: onRecoverKioskSync,
            onOpenCommunity: () {},
            onLockApp: () {},
            onLogout: () {},
            onRetryAccess: () async {},
            onNotice: (_) {},
          ),
        ),
      );

  testWidgets('WorkSettingsSheet shows PWA admin entry only when pwaAdmin is true',
      (tester) async {
    await tester.pumpWidget(buildSheet(pwaAdmin: false));
    expect(find.text('PWA 관리페이지'), findsNothing);
    expect(find.text('관리자 동기화 복구 확인'), findsNothing);

    await tester.pumpWidget(buildSheet(pwaAdmin: true));
    expect(find.text('PWA 관리페이지'), findsOneWidget);
  });

  testWidgets('WorkSettingsSheet exposes kiosk sync recovery until cleared',
      (tester) async {
    var remaining = true;
    await tester.pumpWidget(buildSheet(
      pwaAdmin: false,
      kioskSyncPending: true,
      onRecoverKioskSync: () async => remaining,
    ));
    await tester.scrollUntilVisible(
      find.text('관리자 동기화 복구 확인'),
      200,
    );
    expect(find.text('관리자 동기화 복구 확인'), findsOneWidget);
    await tester.tap(find.text('관리자 동기화 복구 확인'));
    await tester.pumpAndSettle();
    expect(find.text('관리자 동기화 복구 확인'), findsOneWidget);

    remaining = false;
    await tester.tap(find.text('관리자 동기화 복구 확인'));
    await tester.pumpAndSettle();
    expect(find.text('관리자 동기화 복구 확인'), findsNothing);
  });
}
