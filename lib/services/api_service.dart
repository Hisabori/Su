import 'dart:convert';
import 'dart:async';
import '../utils/client_platform.dart';
import '../utils/kiosk_values.dart';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../config/community_config.dart';
import '../models/work_info.dart';
import '../utils/password_utils.dart';
import 'token_storage_service.dart';
import 'diagnostic_log.dart';
import 'kiosk_sync_scope.dart';
import 'service_log_service.dart';

class ApiFailure implements Exception {
  final String message;
  final int? code;
  ApiFailure(this.message, {this.code});
  @override
  String toString() => message;
}

class WorkStatusResponse extends ApiFailure {
  final Map<String, dynamic> response;
  WorkStatusResponse(this.response)
      : super(
            response['message'] is String &&
                    (response['message'] as String).trim().isNotEmpty
                ? (response['message'] as String).trim()
                : '현재 서버에서 새 작업을 시작할 수 없는 상태입니다. 근무 상태를 다시 확인해 주세요.',
            code: 7);
}

class ApiService {
  final http.Client client;
  final TokenStorageService tokens;
  final bool enabled, communityLogin;
  ApiService(
      {http.Client? client,
      TokenStorageService? tokens,
      this.enabled = true,
      this.communityLogin = false})
      : client = client ?? http.Client(),
        tokens = tokens ?? TokenStorageService();
  Uri _uri(String path) {
    if (!enabled) throw ApiFailure('서비스 연결이 비활성화되어 있습니다.');
    final uri = Uri.parse(ApiConfig.baseUrl);
    if (uri.scheme != 'https' || uri.host.isEmpty) {
      throw ApiFailure('서비스 주소를 확인해 주세요.');
    }
    return uri.resolve(path);
  }

  Map<String, dynamic> _decode(http.Response response, String path) {
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw ApiFailure('로그인이 필요하거나 접근 권한이 없습니다.', code: response.statusCode);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiFailure('서버에 연결하지 못했습니다.', code: response.statusCode);
    }
    dynamic data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is String) data = jsonDecode(data);
    } on FormatException {
      throw ApiFailure('서비스 응답을 확인할 수 없습니다.');
    }
    if (data is! Map<String, dynamic>) throw ApiFailure('서비스 응답을 확인할 수 없습니다.');
    final ret = integer(data['ret']);
    // The APK handles work_info ret=7 as a work-status response, not a
    // transport/authentication rejection. Never apply this to result saving.
    if (path == ApiConfig.workInfoPath && ret == 7) {
      throw WorkStatusResponse(data);
    }
    if (!path.endsWith('/login') && ret != null && ret != 0 && ret != 1) {
      throw ApiFailure(
          data['message'] is String && (data['message'] as String).isNotEmpty
              ? data['message'] as String
              : '서버에서 요청을 거절했습니다. (응답 코드: $ret)',
          code: ret);
    }
    return data;
  }

  String _requestTarget(String path) {
    final segments =
        Uri.parse(path).pathSegments.where((s) => s.isNotEmpty).toList();
    return 'work/${segments.isEmpty ? 'api' : segments.last}';
  }

  Future<Map<String, dynamic>> _put(String path, Map<String, dynamic> body,
      {bool auth = true}) async {
    final uri = _uri(path);
    final target = _requestTarget(path);
    final headers = {
      'Content-Type': 'application/json; charset=utf-8',
      'Accept': 'application/json'
    };
    if (auth) {
      final token = await tokens.read();
      if (token == null || token.isEmpty) throw ApiFailure('다시 로그인해 주세요.');
      headers['Authorization'] = 'Bearer $token';
    }
    final watch = Stopwatch()..start();
    final http.Response response;
    try {
      response = await client
          .put(uri,
              headers: headers,
              body: jsonEncode({
                if (!uri.path.endsWith('/kiosk_info'))
                  'packetid':
                      '${uri.path.split('/').last}_${DateTime.now().millisecondsSinceEpoch}',
                ...body
              }))
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      watch.stop();
      ServiceLog.recordRequest(
          method: 'PUT',
          target: target,
          durationMs: watch.elapsedMilliseconds,
          outcome: '응답 시간 초과',
          level: 'warning');
      rethrow;
    } catch (_) {
      watch.stop();
      ServiceLog.recordRequest(
          method: 'PUT',
          target: target,
          durationMs: watch.elapsedMilliseconds,
          outcome: '연결 실패',
          level: 'error');
      rethrow;
    }
    watch.stop();
    try {
      final data = _decode(response, path);
      final ret = integer(data['ret']);
      final rejectedLogin = path.endsWith('/login') && ret != null && ret != 1;
      ServiceLog.recordRequest(
          method: 'PUT',
          target: target,
          statusCode: response.statusCode,
          durationMs: watch.elapsedMilliseconds,
          outcome: ret != null ? 'ret=$ret' : null,
          level: rejectedLogin ? 'warning' : 'info');
      return data;
    } on WorkStatusResponse {
      ServiceLog.recordRequest(
          method: 'PUT',
          target: target,
          statusCode: response.statusCode,
          durationMs: watch.elapsedMilliseconds,
          outcome: 'ret=7 상태 응답',
          level: 'info');
      rethrow;
    } on ApiFailure catch (e) {
      final isRetCode = e.code != null &&
          response.statusCode >= 200 &&
          response.statusCode < 300;
      ServiceLog.recordRequest(
          method: 'PUT',
          target: target,
          statusCode: response.statusCode,
          durationMs: watch.elapsedMilliseconds,
          outcome: isRetCode ? 'ret=${e.code}' : '응답 거절',
          level: response.statusCode >= 500 ? 'error' : 'warning');
      rethrow;
    }
  }

  Future<Map<String, dynamic>> loginData(
      String username, String password) async {
    final body = {
      'username': username,
      'password': encodePassword(password, 'sha256')
    };
    if (communityLogin && enabled) {
      http.Response? response;
      final watch = Stopwatch()..start();
      try {
        response = await client
            .post(Uri.parse(CommunityConfig.endpoint),
                headers: {'Content-Type': 'application/json; charset=utf-8'},
                body: jsonEncode({
                  'action': 'login',
                  ...body,
                  'client': clientPlatform,
                  'trace': DiagnosticLog.traceId
                }))
            .timeout(const Duration(seconds: 25));
      } on http.ClientException {
        watch.stop();
        ServiceLog.recordRequest(
            method: 'POST',
            target: 'community/login',
            durationMs: watch.elapsedMilliseconds,
            outcome: '연결 실패·직접 로그인 전환',
            level: 'warning');
      } on TimeoutException {
        watch.stop();
        ServiceLog.recordRequest(
            method: 'POST',
            target: 'community/login',
            durationMs: watch.elapsedMilliseconds,
            outcome: '시간 초과·직접 로그인 전환',
            level: 'warning');
      }
      watch.stop();
      if (response != null) {
        if ([404, 405, 501, 502, 503, 504].contains(response.statusCode)) {
          ServiceLog.recordRequest(
              method: 'POST',
              target: 'community/login',
              statusCode: response.statusCode,
              durationMs: watch.elapsedMilliseconds,
              outcome: '직접 로그인 전환',
              level: 'warning');
        } else {
          try {
            final data = _decode(response, ApiConfig.loginPath);
            final ret = integer(data['ret']);
            ServiceLog.recordRequest(
                method: 'POST',
                target: 'community/login',
                statusCode: response.statusCode,
                durationMs: watch.elapsedMilliseconds,
                outcome: ret != null ? 'ret=$ret' : null,
                level: ret != null && ret != 1 ? 'warning' : 'info');
            return data;
          } on ApiFailure {
            ServiceLog.recordRequest(
                method: 'POST',
                target: 'community/login',
                statusCode: response.statusCode,
                durationMs: watch.elapsedMilliseconds,
                outcome: '응답 거절',
                level: response.statusCode >= 500 ? 'error' : 'warning');
            rethrow;
          }
        }
      }
    }
    return _put(ApiConfig.loginPath, body, auth: false);
  }

  Future<void> login(String username, String password) async {
    // Previous app reconstruction documents SHA-256 lowercase hex and PUT.
    final data = await loginData(username, password);
    final ret = integer(data['ret']);
    if (ret != 1) {
      DiagnosticLog.record('session', 'login_rejected');
      // Recovered AuthProvider.login branches at 0x428c5c–0x428d24.
      final message = switch (ret) {
        2 => '비밀번호가 올바르지 않습니다.',
        3 => '존재하지 않는 사용자입니다.',
        4 => '로그인 권한이 없습니다.',
        5 => '비활성화된 계정입니다. 관리자에게 문의하세요.',
        6 => '주말 또는 공휴일에는 근무를 시작할 수 없습니다.',
        _ => data['message'] is String &&
                (data['message'] as String).trim().isNotEmpty
            ? data['message'] as String
            : '서버에서 로그인 요청을 거절했습니다.',
      };
      throw ApiFailure('$message (응답 코드: ${ret ?? "미확인"})', code: ret);
    }
    final token = data['access_token'];
    final refresh = data['refresh_token'];
    final userId = integer(data['user_id']);
    if (token is! String ||
        token.isEmpty ||
        userId == null ||
        userId <= 0 ||
        (refresh != null && refresh is! String)) {
      throw ApiFailure('로그인 응답을 확인할 수 없습니다.');
    }
    try {
      await tokens.clear();
      await tokens.saveUserId(userId);
      await tokens.saveDevice(data);
      await tokens.save(token, refresh as String?);
      DiagnosticLog.record('session', 'login_ok');
    } catch (_) {
      DiagnosticLog.record('session', 'save_failed');
      try {
        await tokens.clear();
      } catch (_) {
        // Storage may be entirely unavailable; never treat this as a valid login.
      }
      throw ApiFailure(
          '이 기기에 로그인 정보를 저장하지 못했습니다. 브라우저의 사이트 저장 허용 여부와 기기 저장 공간을 확인해 주세요.');
    }
  }

  Future<WorkInfo> getWorkInfo() async {
    final userId = await tokens.userId();
    if (userId == null) throw ApiFailure('다시 로그인해 주세요.');
    return WorkInfo.fromJson(
        await _put(ApiConfig.workInfoPath, {'user_id': userId}));
  }

  // Fields recovered from WorkResultPayload::toRequestMap, not guessed.
  Future<int?> submitWorkResult(Map<String, dynamic> request) async {
    final userId = await tokens.userId();
    if (userId == null || request['user_id'] != userId) {
      throw ApiFailure('다시 로그인해 주세요.');
    }
    if (integer(request['process_version_id']) == null) {
      throw ApiFailure('업무 버전 정보가 없습니다.');
    }
    final result = await _put('/api/user/work_result', request);
    if (integer(result['ret']) != 1) throw ApiFailure('업무 결과 저장에 실패했습니다.');
    return integer(result['result_id']);
  }

  Future<List<Map<String, dynamic>>> ownKioskResults(String day,
      {required int userId}) async {
    if (!KioskSyncScope.allows(userId) || await tokens.userId() != userId) {
      throw ApiFailure('허용된 사용자가 아닙니다.');
    }
    final reply = await _put('/api/admin/list_work_result', {
      'packetid': 'list_work_result',
      'user_id': userId,
      'start_date': day,
      'end_date': day,
    });
    final rows = reply['results'];
    if (integer(reply['ret']) != 1 || rows is! List) {
      throw ApiFailure('기존 근무 결과를 확인하지 못했습니다.');
    }
    return rows.map((r) => Map<String, dynamic>.from(r as Map)).toList();
  }

  Future<void> deleteOwnKioskDay(String day, {required int userId}) async {
    if (!KioskSyncScope.allows(userId) || await tokens.userId() != userId) {
      throw ApiFailure('허용된 사용자가 아닙니다.');
    }
    final reply = await _put('/api/admin/delete_work_result_manual', {
      'packetid': 'delete_work_result_manual',
      'user_id': userId,
      'work_date': day,
    });
    if (integer(reply['ret']) != 1) throw ApiFailure('기존 결과 삭제를 확인하지 못했습니다.');
  }

  Future<Map<String, dynamic>> kioskInfo(String partnerId,
      {String? kioskId}) async {
    Map<String, dynamic> reply;
    try {
      reply = await _put('/api/admin/kiosk_info', {'partnerId': partnerId});
    } on ApiFailure catch (error) {
      if (error.code != 400 && error.code != 422) rethrow;
      return _put('/api/admin/kiosk_info', {
        'partnerIds': [partnerId]
      });
    }
    final rows = reply['kiosks'];
    final found = rows is List &&
        rows.whereType<Map>().any((row) {
          if (kioskId != null && kioskIdentity(row) != kioskId.trim()) {
            return false;
          }
          return kioskHasUsableCapacity(row);
        });
    if (found) return reply;
    // Verified against the original management portal's public client.
    return _put('/api/admin/kiosk_info', {
      'partnerIds': [partnerId]
    });
  }

  Future<void> logout() async {
    final userId = await tokens.userId();
    try {
      if (userId != null) await _put('/api/user/logout', {'user_id': userId});
    } finally {
      await tokens.clear();
    }
  }

  Future<void> validateToken() async {
    final token = await tokens.read();
    if (token == null) throw ApiFailure('다시 로그인해 주세요.');
    final data = await _put('/api/user/validate_token', {'token': token});
    if (integer(data['ret']) != 1) {
      throw ApiFailure('다시 로그인해 주세요.', code: 401);
    }
  }

  Future<void> logoutLocally() => tokens.clear();
  void close() => client.close();
}
