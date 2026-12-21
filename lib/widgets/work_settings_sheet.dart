import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../screens/diagnostic_log_screen.dart';
import '../screens/passkey_screen.dart';
import '../screens/result_log_screen.dart';
import '../screens/secret_angel_haven_screen.dart';
import '../screens/service_log_screen.dart';
import '../services/app_preferences.dart';
import '../services/passkey_service.dart';
import '../theme/appearance_mode_picker.dart';
import '../theme/appearance_scope.dart';
import '../widgets/app_icon.dart';
import '../widgets/app_switch_tile.dart';
import '../widgets/ios_controls.dart';

class WorkSettingsSheet extends StatefulWidget {
  final AppPreferences preferences;
  final bool autoLoginEnabled;
  final bool speechEnabled;
  final double speechSpeed;
  final bool canReplayQuestion;
  final bool pwaAdmin;
  final bool kioskSyncPending;
  final bool checkedOut;
  final List<Map<String, dynamic>> completedHistory;
  final bool Function() isAccessRecording;
  final bool Function() isAccessRecorded;
  final String? Function() accessError;
  final ValueChanged<bool> onAutoLoginChanged;
  final ValueChanged<bool> onSpeechEnabledChanged;
  final ValueChanged<double> onSpeechSpeedChanged;
  final Future<void> Function() onStopAudio;
  final VoidCallback onReplayQuestion;
  final VoidCallback onOpenDeviceHistory;
  final Future<bool> Function()? onRecoverKioskSync;
  final VoidCallback onOpenCommunity;
  final VoidCallback onLockApp;
  final VoidCallback onLogout;
  final Future<void> Function() onRetryAccess;
  final ValueChanged<String> onNotice;

  const WorkSettingsSheet({
    super.key,
    required this.preferences,
    required this.autoLoginEnabled,
    required this.speechEnabled,
    required this.speechSpeed,
    required this.canReplayQuestion,
    required this.pwaAdmin,
    this.kioskSyncPending = false,
    required this.checkedOut,
    required this.completedHistory,
    required this.isAccessRecording,
    required this.isAccessRecorded,
    required this.accessError,
    required this.onAutoLoginChanged,
    required this.onSpeechEnabledChanged,
    required this.onSpeechSpeedChanged,
    required this.onStopAudio,
    required this.onReplayQuestion,
    required this.onOpenDeviceHistory,
    this.onRecoverKioskSync,
    required this.onOpenCommunity,
    required this.onLockApp,
    required this.onLogout,
    required this.onRetryAccess,
    required this.onNotice,
  });

  @override
  State<WorkSettingsSheet> createState() => _WorkSettingsSheetState();
}

class _WorkSettingsSheetState extends State<WorkSettingsSheet> {
  bool preferenceSaving = false;
  bool recoveringSync = false;
  late bool autoLoginEnabled = widget.autoLoginEnabled;
  late bool speechEnabled = widget.speechEnabled;
  late double speechSpeed = widget.speechSpeed;
  late bool kioskSyncPending = widget.kioskSyncPending;

  @override
  Widget build(BuildContext context) {
    final appearance = AppearanceScope.of(context);
    final accessRecording = widget.isAccessRecording();
    final accessRecorded = widget.isAccessRecorded();
    final accessError = widget.accessError();

    return ConstrainedBox(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .85),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '설정',
                        style: TextStyle(
                            fontSize: 24, fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      tooltip: '설정 닫기',
                      onPressed: () => Navigator.pop(context),
                      icon: const AppSymbol(Icons.close),
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: AppSymbol(appearance?.enabled == true
                    ? Icons.toggle_off
                    : Icons.toggle_on),
                title: Text(
                    appearance?.enabled == true ? '레거시 모드 켜기' : '레거시 모드 끄기'),
                subtitle: Text(appearance?.enabled == true
                    ? '이전 글래스 디자인으로 전환합니다.'
                    : '기본 iOS 스타일로 돌아갑니다.'),
                enabled: appearance?.saving != true,
                onTap: () async {
                  final current = AppearanceScope.of(context);
                  if (current == null) return;
                  final saved = await current.setEnabled(!current.enabled);
                  if (!saved) {
                    widget.onNotice('화면 설정을 저장하지 못했습니다. 다시 시도해 주세요.');
                  }
                },
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: AppearanceModePicker(),
              ),
              AppSwitchTile(
                title: const Text('자동 로그인'),
                subtitle: const Text('앱을 다시 열 때 저장된 세션을 서버에서 확인합니다.'),
                value: autoLoginEnabled,
                onChanged: preferenceSaving
                    ? null
                    : (value) async {
                        setState(() => preferenceSaving = true);
                        try {
                          await widget.preferences.setAutoLoginEnabled(value);
                          if (mounted) setState(() => autoLoginEnabled = value);
                          widget.onAutoLoginChanged(value);
                        } catch (_) {
                          widget.onNotice('자동 로그인 설정을 저장하지 못했습니다.');
                        } finally {
                          if (mounted) setState(() => preferenceSaving = false);
                        }
                      },
              ),
              AppSwitchTile(
                title: const Text('질문 자동 읽기'),
                subtitle: Text(
                    speechEnabled ? '질문을 자동으로 읽습니다.' : '자동 읽기가 꺼져 있습니다.'),
                value: speechEnabled,
                onChanged: preferenceSaving
                    ? null
                    : (value) async {
                        setState(() => preferenceSaving = true);
                        try {
                          await widget.preferences.setSpeechEnabled(value);
                          if (mounted) setState(() => speechEnabled = value);
                          widget.onSpeechEnabledChanged(value);
                          if (!value) await widget.onStopAudio();
                        } catch (_) {
                          widget.onNotice('음성 설정을 저장하지 못했습니다. 다시 시도해 주세요.');
                        } finally {
                          if (mounted) setState(() => preferenceSaving = false);
                        }
                      },
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: AppSelectionField<double>(
                  key: ValueKey(speechSpeed),
                  initialValue: speechSpeed,
                  decoration: const InputDecoration(labelText: '읽기 속도'),
                  items: const [
                    DropdownMenuItem(value: .85, child: Text('천천히')),
                    DropdownMenuItem(value: 1.0, child: Text('보통')),
                    DropdownMenuItem(value: 1.1, child: Text('조금 빠르게')),
                  ],
                  onChanged: preferenceSaving
                      ? null
                      : (value) async {
                          if (value == null) return;
                          setState(() => preferenceSaving = true);
                          try {
                            await widget.preferences.setSpeechSpeed(value);
                            if (mounted) setState(() => speechSpeed = value);
                            widget.onSpeechSpeedChanged(value);
                            await widget.onStopAudio();
                          } catch (_) {
                            widget.onNotice('읽기 속도를 저장하지 못했습니다.');
                          } finally {
                            if (mounted) {
                              setState(() => preferenceSaving = false);
                            }
                          }
                        },
                ),
              ),
              if (widget.canReplayQuestion)
                ListTile(
                  leading: const AppSymbol(Icons.volume_up),
                  title: const Text('현재 질문 다시 듣기'),
                  onTap: () {
                    Navigator.pop(context);
                    widget.onReplayQuestion();
                  },
                ),
              const Divider(),
              ListTile(
                leading: const AppIcon(AppIconKind.chart),
                title: const Text('기기 기록 · 그래프'),
                onTap: () {
                  Navigator.pop(context);
                  widget.onOpenDeviceHistory();
                },
              ),
              if (kioskSyncPending && widget.onRecoverKioskSync != null)
                ListTile(
                  leading: const AppSymbol(Icons.restore_outlined),
                  title: const Text('관리자 동기화 복구 확인'),
                  subtitle: Text(recoveringSync
                      ? '서버 기록과 백업을 대조하는 중…'
                      : '중단된 수거기 점검 갱신을 서버 기록과 대조해 복구합니다.'),
                  enabled: !recoveringSync && !widget.checkedOut,
                  onTap: () async {
                    setState(() => recoveringSync = true);
                    var stillPending = kioskSyncPending;
                    try {
                      stillPending = await widget.onRecoverKioskSync!();
                    } finally {
                      if (mounted) {
                        setState(() {
                          recoveringSync = false;
                          kioskSyncPending = stillPending;
                        });
                      }
                    }
                  },
                ),
              if (widget.pwaAdmin)
                ListTile(
                  leading: const AppSymbol(Icons.admin_panel_settings_outlined),
                  title: const Text('PWA 관리페이지'),
                  subtitle: const Text('점검·접속기록·커뮤니티 관리'),
                  onTap: () => launchUrl(
                      Uri.parse('https://suho-angel.vercel.app/pwa-admin.html'),
                      webOnlyWindowName: '_blank'),
                ),
              ListTile(
                leading: const AppIcon(AppIconKind.community),
                title: const Text('커뮤니티'),
                onTap: () {
                  Navigator.pop(context);
                  widget.onOpenCommunity();
                },
              ),
              ListTile(
                leading: const AppIcon(AppIconKind.passkey),
                title: const Text('패스키 로그인 설정'),
                onTap: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  navigator.push(MaterialPageRoute<void>(
                      builder: (_) => const PasskeyScreen()));
                },
              ),
              ListTile(
                leading: const AppIcon(AppIconKind.history),
                title: const Text('근무 기록'),
                onTap: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  navigator.push(MaterialPageRoute<void>(
                      builder: (_) => ResultLogScreen(
                          readOnlyRecords: widget.checkedOut
                              ? widget.completedHistory
                              : null)));
                },
              ),
              if (PasskeyService().enrolled)
                ListTile(
                  leading: const AppSymbol(Icons.lock_outline),
                  title: const Text('앱 잠그기'),
                  onTap: () {
                    Navigator.pop(context);
                    widget.onLockApp();
                  },
                ),
              ListTile(
                leading: const AppSymbol(Icons.logout),
                title: const Text('로그아웃'),
                onTap: () {
                  Navigator.pop(context);
                  widget.onLogout();
                },
              ),
              const SizedBox(height: 8),
              ListTile(
                title: const Text('접속 기록'),
                subtitle: Text(accessRecording
                    ? '서버 기록 확인 중…'
                    : accessRecorded
                        ? '서버에 접속 기록 저장됨'
                        : accessError ?? '접속 기록 확인 필요'),
                trailing: IconButton(
                  tooltip: '접속 기록 다시 저장',
                  onPressed: accessRecording || widget.checkedOut
                      ? null
                      : () async {
                          final saving = widget.onRetryAccess();
                          setState(() {});
                          await saving;
                          if (mounted) setState(() {});
                        },
                  icon: const AppSymbol(Icons.refresh),
                ),
              ),
              ListTile(
                leading: const AppSymbol(Icons.monitor_heart_outlined),
                title: const Text('서비스 로그'),
                subtitle: const Text('구동·인증·근무 상태 이력 및 연결 점검'),
                onTap: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  navigator.push(MaterialPageRoute<void>(
                      builder: (_) => const ServiceLogScreen()));
                },
              ),
              ListTile(
                title: const Text('진단 기록'),
                subtitle: const Text('조회·접속·전송 상태 확인 및 복사'),
                onTap: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  navigator.push(CupertinoPageRoute<void>(
                      builder: (_) => const DiagnosticLogScreen()));
                },
              ),
              EasterEggTrigger(
                key: const ValueKey('settings-version-easter-egg'),
                onTriggered: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  navigator.push(MaterialPageRoute<void>(
                      builder: (_) => const SecretAngelHavenScreen()));
                },
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                  child: Text('수호천사 v1.31.0',
                      style: TextStyle(color: Colors.grey)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
