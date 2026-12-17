import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'service_log_service.dart';

/// Only fixed codes are accepted: never pass server messages or record contents.
abstract final class DiagnosticLog {
  static final traceId = _newTrace();
  static String _newTrace() {
    Random random;
    try {
      random = Random.secure();
    } catch (_) {
      random = Random();
    }
    return List.generate(16, (_) => random.nextInt(256))
        .map((n) => n.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  static const areas = {
    'session',
    'work_history',
    'device_history',
    'access',
    'device_query',
    'work_submit'
  };
  static const codes = {
    'read_failed',
    'save_failed',
    'backup_failed',
    'rows_recovered',
    'restore_failed',
    'login_ok',
    'restore_ok',
    'login_rejected',
    'query_started',
    'query_ok',
    'query_failed',
    'assignment_missing',
    'response_invalid',
    'auth_failed',
    'access_recorded',
    'access_retry',
    'submission_started',
    'submission_ok',
    'submission_failed',
    'duplicate_blocked'
  };
  static final _recent = <Map<String, String>>[];
  static final revision = ValueNotifier<int>(0);
  static List<Map<String, String>> get recent => List.unmodifiable(
      _recent.map((entry) => Map<String, String>.unmodifiable(entry)));
  static String export() => const JsonEncoder.withIndent('  ').convert(
      {'scope': 'current_app_window', 'trace': traceId, 'events': recent});
  static void clear() {
    _recent.clear();
    _sent.clear();
    revision.value++;
  }

  static String title(String code) =>
      const {
        'read_failed': '기기 기록 읽기 실패',
        'save_failed': '기기 저장 실패',
        'backup_failed': '복구 백업 실패',
        'rows_recovered': '기록 복구',
        'restore_failed': '세션 복구 실패',
        'login_ok': '로그인 성공',
        'restore_ok': '세션 복구 성공',
        'login_rejected': '로그인 거절',
        'query_started': '수거기 조회 시작',
        'query_ok': '수거기 값 확인',
        'query_failed': '수거기 조회 실패',
        'assignment_missing': '수거기 배정 없음',
        'response_invalid': '수거기 값 미확인',
        'auth_failed': '조회 인증 실패',
        'access_recorded': '접속 기록 저장 확인',
        'access_retry': '접속 기록 재시도',
        'submission_started': '근무 결과 전송 시작',
        'submission_ok': '근무 결과 서버 저장 확인',
        'submission_failed': '근무 결과 전송 미확인',
        'duplicate_blocked': '중복 전송 방지',
      }[code] ??
      '진단 기록';
  static final _sent = <String, DateTime>{};
  static void record(String area, String code) {
    try {
      _record(area, code);
    } catch (_) {
      // Even a broken diagnostic sink must not turn a saved session into failure.
    }
  }

  static void _record(String area, String code) {
    if (!areas.contains(area) || !codes.contains(code)) return;
    final now = DateTime.now();
    final key = '$area/$code';
    if (_sent[key] != null &&
        now.difference(_sent[key]!) < const Duration(minutes: 1)) {
      final index =
          _recent.lastIndexWhere((e) => e['area'] == area && e['code'] == code);
      if (index >= 0) {
        _recent[index] = {
          ..._recent[index],
          'count': '${(int.tryParse(_recent[index]['count'] ?? '1') ?? 1) + 1}',
          'last_at': now.toUtc().toIso8601String()
        };
        revision.value++;
      }
      return;
    }
    _sent[key] = now;
    final event = {
      'trace': traceId,
      'area': area,
      'code': code,
      'error_id': errorId(area, code)
    };
    _recent.add({
      ...event,
      'at': now.toUtc().toIso8601String(),
      'last_at': now.toUtc().toIso8601String(),
      'count': '1'
    });
    if (_recent.length > 100) _recent.removeAt(0);
    revision.value++;
    ServiceLog.recordDiagnostic(
        area, code, event['error_id']!, title(code));
    debugPrint(jsonEncode({'event': 'suho_diagnostic', ...event}));
    if (kIsWeb &&
        Uri.base.scheme == 'https' &&
        Uri.base.host == 'suho-angel.vercel.app') {
      unawaited(_send(event));
    }
  }

  static String errorId(String area, String code) {
    final prefix = {
          'session': 'AUTH',
          'access': 'ACCESS',
          'work_history': 'WORK',
          'device_history': 'DEVICE',
          'device_query': 'QUERY',
          'work_submit': 'SUBMIT'
        }[area] ??
        'APP';
    final number = {
          'read_failed': '101',
          'save_failed': '102',
          'backup_failed': '103',
          'restore_failed': '104',
          'login_rejected': '105',
          'rows_recovered': '010',
          'login_ok': '000',
          'restore_ok': '001',
          'query_started': '200',
          'query_ok': '201',
          'query_failed': '202',
          'assignment_missing': '203',
          'response_invalid': '204',
          'auth_failed': '205',
          'access_recorded': '200',
          'access_retry': '201',
          'submission_started': '200',
          'submission_ok': '201',
          'submission_failed': '202',
          'duplicate_blocked': '203'
        }[code] ??
        '999';
    return '$prefix-$number';
  }

  static Future<void> _send(Map<String, String> event) async {
    final client = http.Client();
    try {
      await client
          .post(Uri.parse('https://suho-angel.vercel.app/api/diagnostics'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(event))
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      // Diagnostics must never block login, saving or recovery.
    } finally {
      client.close();
    }
  }
}
