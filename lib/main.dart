import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screens/login_screen.dart';
import 'services/app_preferences.dart';
import 'services/connectivity_service.dart';
import 'services/diagnostic_log.dart';
import 'services/service_log_service.dart';
import 'theme/app_style.dart';
import 'theme/appearance_scope.dart';
import 'theme/glass_surface.dart';
import 'widgets/connectivity_banner.dart';

void installRuntimeGuards() {
  final previousFlutterError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    ServiceLog.record(
      category: 'startup',
      level: 'error',
      code: 'FLUTTER-ERR',
      message: '화면 처리 예외 보호됨 (${details.exception.runtimeType})',
    );
    if (previousFlutterError != null) {
      previousFlutterError(details);
    } else {
      FlutterError.presentError(details);
    }
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    ServiceLog.record(
      category: 'startup',
      level: 'error',
      code: 'PLATFORM-ERR',
      message: '비동기 런타임 예외 보호됨 (${error.runtimeType})',
    );
    return true;
  };

  ErrorWidget.builder = (FlutterErrorDetails details) => Material(
        color: Colors.transparent,
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 420),
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFF2F2F7),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0x33000000)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.healing_outlined,
                    size: 32, color: Color(0xFF0066CC)),
                const SizedBox(height: 10),
                const Text(
                  '화면 일부를 표시하는 중 문제가 발생했습니다.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1C1C1E)),
                ),
                const SizedBox(height: 6),
                Text(
                  '진단 번호: ${DiagnosticLog.traceId.substring(0, 8)}',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF636366)),
                ),
              ],
            ),
          ),
        ),
      );
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  installRuntimeGuards();
  ConnectivityService.start();
  ServiceLog.record(
    category: 'startup',
    code: 'BOOT-START',
    message: '수호천사 앱 구동을 시작했습니다.',
  );
  runApp(const SuhoAngelApp());
}

class SuhoAngelApp extends StatefulWidget {
  const SuhoAngelApp({super.key, this.preferences});
  final AppPreferences? preferences;
  @override
  State<SuhoAngelApp> createState() => _SuhoAngelAppState();
}

class _SuhoAngelAppState extends State<SuhoAngelApp> {
  late final preferences = widget.preferences ?? AppPreferences();
  bool beta = true, saving = false, restoring = true;
  ThemeMode mode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    unawaited(ServiceLog.ensureLoaded());
    restoreAppearance();
  }

  static ThemeMode _parseThemeMode(String name) {
    for (final candidate in ThemeMode.values) {
      if (candidate.name == name) return candidate;
    }
    return ThemeMode.system;
  }

  Future<void> restoreAppearance() async {
    final watch = Stopwatch()..start();
    var enabled = true;
    var selectedMode = ThemeMode.system;
    var fallback = false;
    try {
      final results = await Future.wait<Object>([
        preferences.betaEnabled(),
        preferences.colorMode(),
      ]).timeout(const Duration(seconds: 3));
      enabled = results[0] == true;
      selectedMode = _parseThemeMode('${results[1]}');
    } catch (_) {
      fallback = true;
    } finally {
      watch.stop();
      if (mounted) {
        setState(() {
          beta = enabled;
          mode = selectedMode;
          restoring = false;
        });
      }
      ServiceLog.record(
        category: 'startup',
        level: fallback ? 'warning' : 'info',
        code: fallback ? 'BOOT-PREF-FALLBACK' : 'BOOT-READY',
        durationMs: watch.elapsedMilliseconds,
        message: fallback
            ? '저장소 응답 지연으로 기본 화면 설정으로 시작했습니다.'
            : '초기 화면 설정을 불러왔습니다. (${selectedMode.name})',
      );
    }
  }

  Future<bool> setBeta(bool enabled) async {
    if (saving || restoring) return false;
    setState(() => saving = true);
    try {
      await preferences
          .setBetaEnabled(enabled)
          .timeout(const Duration(seconds: 3));
      if (!mounted) return false;
      setState(() => beta = enabled);
      return true;
    } catch (_) {
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<bool> setMode(ThemeMode next) async {
    if (saving || restoring) return false;
    setState(() => saving = true);
    try {
      await preferences
          .setColorMode(next.name)
          .timeout(const Duration(seconds: 3));
      if (!mounted) return false;
      setState(() => mode = next);
      return true;
    } catch (_) {
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppearanceScope(
      enabled: beta,
      saving: saving || restoring,
      setEnabled: setBeta,
      mode: mode,
      setMode: setMode,
      child: MaterialApp(
        title: '수호천사',
        debugShowCheckedModeBanner: false,
        darkTheme: beta ? AppStyle.darkTheme() : AppStyle.legacyDarkTheme(),
        themeMode: mode,
        theme: beta ? AppStyle.theme() : AppStyle.legacyTheme(),
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: Theme.of(context).brightness == Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            child: GlassBackdrop(
                enabled: true,
                child: ConnectivityBanner(
                    child: child ?? const SizedBox.shrink()))),
        home: const LoginScreen(),
      ));
}
