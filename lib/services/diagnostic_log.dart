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

  static String severity(String code) {
    if (code.endsWith('failed')) return 'error';
    if (const {
      'login_rejected',
      'assignment_missing',
      'response_invalid',
      'duplicate_blocked',
      'access_retry',
    }.contains(code)) {
      return 'warning';
    }
    return 'info';
  }

  static String severityLabel(String code) => switch (severity(code)) {
        'error' => '오류',
        'warning' => '주의',
        _ => '정상',
      };

  static String stage(String code) =>
      const {
        'read_failed': '이력 읽기',
        'save_failed': '기기 저장',
        'backup_failed': '복구 백업',
        'rows_recovered': '손상 행 복구',
        'restore_failed': '세션 복원',
        'login_ok': '비밀번호 인증',
        'restore_ok': '세션 복원',
        'login_rejected': '비밀번호 인증',
        'query_started': '수거기 조회',
        'query_ok': '수거기 조회',
        'query_failed': '수거기 조회',
        'assignment_missing': '수거기 배정 확인',
        'response_invalid': '수거기 응답 검증',
        'auth_failed': '조회 인증',
        'access_recorded': '접속 감사 기록',
        'access_retry': '접속 감사 재시도',
        'submission_started': '근무 결과 제출',
        'submission_ok': '근무 결과 확정',
        'submission_failed': '근무 결과 미확인',
        'duplicate_blocked': '중복 제출 차단',
      }[code] ??
      '일반 진단';

  static String guidance(String area, String code) => switch (code) {
        'read_failed' => '저장된 로컬 이력을 읽지 못했습니다. 손상 행 자동 격리 여부를 확인해 주세요.',
        'save_failed' => '기기 보안 저장소 쓰기에 실패했습니다. 브라우저 저장 허용 및 남은 용량을 확인해 주세요.',
        'backup_failed' => '원본 데이터 보호를 위해 손상 데이터 백업 실패 시 덮어쓰기를 중단했습니다.',
        'rows_recovered' => '일부 손상된 기록 행을 백업 후 제외하고 정상 기록만 안전하게 복원했습니다.',
        'restore_failed' => '저장된 로그인 토큰이 만료되었거나 확인되지 않아 재로그인이 필요합니다.',
        'login_ok' => '원본 근무 서버 비밀번호 해시 인증 및 세션 저장이 정상 완료되었습니다.',
        'restore_ok' => '저장된 인증 토큰 검증으로 자동 로그인이 정상 완료되었습니다.',
        'login_rejected' => '서버에서 계정·비밀번호·권한 또는 근무일 조건으로 로그인을 거절했습니다.',
        'query_started' => '배정된 페트병 수거기 적재율 조회를 시작했습니다.',
        'query_ok' => '수거기 현재 적재량과 최대 용량을 정상 확인했습니다.',
        'query_failed' => '수거기 서버 응답 지연 또는 연결 오류입니다. 근무 진행에는 영향이 없습니다.',
        'assignment_missing' => '계정에 배정된 파트너·키오스크 ID가 없거나 재로그인이 필요합니다.',
        'response_invalid' => '수거기 용량 값이 비어 있거나 범위를 벗어나 추정치 없이 미확인으로 표시합니다.',
        'auth_failed' => '수거기 조회 인증이 만료되었습니다. 근무 종료 후 다시 로그인해 주세요.',
        'access_recorded' => '서버 접속 감사 기록이 정상 저장되었습니다.',
        'access_retry' => '접속 기록 서버 응답이 지연되어 다음 포그라운드 전환 시 재시도합니다.',
        'submission_started' => '근무 결과 단건 전송을 시작했습니다.',
        'submission_ok' => '근무 결과가 원본 서버에 정상 저장되어 영수증이 확정되었습니다.',
        'submission_failed' => '네트워크 지연 등으로 저장 응답을 받지 못했습니다. 중복 제출 방지를 위해 자동 재전송하지 않습니다.',
        'duplicate_blocked' => '동일 배정·일자 근무 결과의 중복 전송을 로컬 가드가 안전하게 차단했습니다.',
        _ => '현재 앱 창의 상태 진단 이벤트입니다.',
      };

  static String exportTextSummary() {
    final events = recent;
    var errCount = 0, warnCount = 0, infoCount = 0;
    for (final e in events) {
      final n = int.tryParse(e['count'] ?? '1') ?? 1;
      switch (severity(e['code'] ?? '')) {
        case 'error':
          errCount += n;
        case 'warning':
          warnCount += n;
        default:
          infoCount += n;
      }
    }
    final buf = StringBuffer()
      ..writeln('[수호천사 창 진단 기록 요약]')
      ..writeln('진단 번호: $traceId')
      ..writeln(
          '집계: 고유 이벤트 ${events.length}종 (정상 $infoCount회 · 주의 $warnCount회 · 오류 $errCount회)');
    for (final e in events.reversed) {
      final code = e['code'] ?? '';
      final area = e['area'] ?? '';
      buf.writeln(
          '- [${severityLabel(code)}] ${e['error_id']} ${title(code)} (${stage(code)}) · ${e['count']}회 · 최근 ${e['last_at']}');
      buf.writeln('  안내: ${guidance(area, code)}');
    }
    return buf.toString().trimRight();
  }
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
