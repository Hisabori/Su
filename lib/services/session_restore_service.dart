import 'dart:async';
import 'api_service.dart';
import 'diagnostic_log.dart';
import 'app_preferences.dart';
import 'service_log_service.dart';

enum SessionRestoreResult { disabled, missing, restored, expired }

/// Restores an existing session only; it never retains a password or skips
/// server verification. Locked passkey vaults return no readable token.
class SessionRestoreService {
  SessionRestoreService({
    required this.api,
    required this.preferences,
    this.storageTimeout = const Duration(seconds: 4),
  });
  final ApiService api;
  final AppPreferences preferences;
  final Duration storageTimeout;

  Future<SessionRestoreResult> restore() async {
    final watch = Stopwatch()..start();
    final autoEnabled = await preferences
        .autoLoginEnabled()
        .timeout(storageTimeout, onTimeout: () => false);
    if (!autoEnabled) {
      return SessionRestoreResult.disabled;
    }
    final String? token;
    final int? userId;
    try {
      token = await api.tokens.read().timeout(storageTimeout);
      if (token == null || token.isEmpty) return SessionRestoreResult.missing;
      userId = await api.tokens.userId().timeout(storageTimeout);
    } on TimeoutException {
      ServiceLog.record(
        category: 'startup',
        level: 'warning',
        code: 'SESSION-STORAGE-TIMEOUT',
        durationMs: watch.elapsedMilliseconds,
        message: '저장된 로그인 확인 시간이 초과되어 수동 로그인으로 전환했습니다.',
      );
      rethrow;
    }
    if (userId == null || userId <= 0) {
      await api.tokens.clear();
      return SessionRestoreResult.expired;
    }
    try {
      await api.validateToken();
      if (await api.tokens.read().timeout(storageTimeout) != token ||
          await api.tokens.userId().timeout(storageTimeout) != userId) {
        return SessionRestoreResult.missing;
      }
      DiagnosticLog.record('session', 'restore_ok');
      return SessionRestoreResult.restored;
    } on ApiFailure catch (e) {
      if (e.code != 401 && e.code != 403) rethrow;
      // Do not erase a newer session if the current account changed meanwhile.
      if (await api.tokens.read().timeout(storageTimeout) == token &&
          await api.tokens.userId().timeout(storageTimeout) == userId) {
        await api.tokens.clear();
      }
      ServiceLog.record(
        category: 'auth',
        level: 'warning',
        code: 'AUTH-EXPIRED',
        durationMs: watch.elapsedMilliseconds,
        message: '저장된 세션이 만료되어 다시 로그인이 필요합니다.',
      );
      return SessionRestoreResult.expired;
    }
  }
}
