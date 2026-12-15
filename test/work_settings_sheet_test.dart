import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/services/app_preferences.dart';
import 'package:suho_angel/widgets/work_settings_sheet.dart';

void main() {
  Widget buildSheet({required bool pwaAdmin}) => MaterialApp(
        home: Scaffold(
          body: WorkSettingsSheet(
            preferences: AppPreferences(),
            autoLoginEnabled: true,
            speechEnabled: true,
            speechSpeed: 1.0,
            canReplayQuestion: false,
            pwaAdmin: pwaAdmin,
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

    await tester.pumpWidget(buildSheet(pwaAdmin: true));
    expect(find.text('PWA 관리페이지'), findsOneWidget);
  });
}
