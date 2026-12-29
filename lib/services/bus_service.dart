import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'service_log_service.dart';

class BusFailure implements Exception {
  const BusFailure(this.code);
  final String code;
  String get message => switch (code) {
        'BUS-KEY-UNREGISTERED' =>
          '버스 정보 인증키가 제공기관에 등록되지 않았습니다. 관리자에게 승인·키 설정 확인을 요청해 주세요.',
        'BUS-ACCESS-DENIED' =>
          '버스 서비스 이용 권한이 확인되지 않았습니다. 관리자에게 연결 설정을 요청해 주세요.',
        'BUS-IP-DENIED' => '제공기관이 현재 서버의 연결을 허용하지 않았습니다. 관리자에게 문의해 주세요.',
        'BUS-KEY-EXPIRED' => '버스 정보 인증키의 사용 기간이 만료됐습니다. 관리자에게 문의해 주세요.',
        'BUS-BUSY' => '조회 요청이 많습니다. 잠시 후 다시 시도해 주세요.',
        'BUS-AUTH' => '버스 API 활용승인 또는 인증 설정을 확인해야 합니다.',
        'BUS-NOT-CONFIGURED' => '버스 정보 연결이 준비되지 않았습니다.',
        'BUS-LIMIT' => '공공 API 요청 한도에 도달했습니다. 잠시 후 다시 확인해 주세요.',
        'BUS-LOCATION' => '국내 위치를 확인해 주세요.',
        _ => '버스 정보를 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.',
      };
}

class BusInfo {
  const BusInfo(this.items, this.at, this.truncated);
  final List<Map<String, dynamic>> items;
  final DateTime at;
  final bool truncated;
}

class BusService {
  static const errorCodes = {
    'BUS-AUTH',
    'BUS-NOT-CONFIGURED',
    'BUS-LIMIT',
    'BUS-LOCATION',
    'BUS-STOP',
    'BUS-REQUEST',
    'BUS-UPSTREAM',
    'BUS-RESPONSE',
    'BUS-KEY-FORMAT',
    'BUS-KEY-UNREGISTERED',
    'BUS-ACCESS-DENIED',
    'BUS-IP-DENIED',
    'BUS-KEY-EXPIRED',
    'BUS-BUSY'
  };
  BusService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  final Map<String, Future<BusInfo>> _inflight = {};
  Future<BusInfo> nearby(double lat, double lon) => _get({
        'mode': 'stops',
        'lat': lat.toStringAsFixed(5),
        'lon': lon.toStringAsFixed(5)
      });
  Future<BusInfo> arrivals(String city, String node) =>
      _get({'mode': 'arrivals', 'cityCode': city, 'nodeId': node});
  Future<BusInfo> _get(Map<String, String> query) {
    final flightKey =
        '${query['mode']}|${query['lat'] ?? query['cityCode'] ?? ''}|${query['lon'] ?? query['nodeId'] ?? ''}';
    final existing = _inflight[flightKey];
    if (existing != null) return existing;
    final task = _getOnce(query).whenComplete(() {
      _inflight.remove(flightKey);
    });
    _inflight[flightKey] = task;
    return task;
  }

  Future<BusInfo> _getOnce(Map<String, String> query) async {
    final target = query['mode'] == 'stops' ? 'bus/stops' : 'bus/arrivals';
    final watch = Stopwatch()..start();
    http.Response? response;
    try {
      response = await _client
          .get(Uri.base
              .replace(path: '/api/bus', queryParameters: query, fragment: ''))
          .timeout(const Duration(seconds: 12));
      watch.stop();
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = data is Map ? data['error_code'] : null;
        final safeCode =
            code is String && errorCodes.contains(code) ? code : 'BUS-UPSTREAM';
        ServiceLog.recordRequest(
            method: 'GET',
            target: target,
            statusCode: response.statusCode,
            durationMs: watch.elapsedMilliseconds,
            outcome: safeCode,
            level: response.statusCode >= 500 ? 'error' : 'warning');
        throw BusFailure(safeCode);
      }
      if (data is! Map || data['source'] != 'tago' || data['items'] is! List) {
        ServiceLog.recordRequest(
            method: 'GET',
            target: target,
            statusCode: response.statusCode,
            durationMs: watch.elapsedMilliseconds,
            outcome: 'BUS-RESPONSE',
            level: 'error');
        throw const BusFailure('BUS-RESPONSE');
      }
      final rows = data['items'] as List;
      if (rows.length > 100 ||
          rows.any((item) =>
              item is! Map ||
              (query['mode'] == 'stops'
                  ? item['name'] is! String ||
                      item['nodeId'] is! String ||
                      item['cityCode'] is! String
                  : item['route'] is! String))) {
        ServiceLog.recordRequest(
            method: 'GET',
            target: target,
            statusCode: response.statusCode,
            durationMs: watch.elapsedMilliseconds,
            outcome: 'BUS-RESPONSE',
            level: 'error');
        throw const BusFailure('BUS-RESPONSE');
      }
      final parsed = BusInfo(
          (data['items'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList(),
          DateTime.parse(data['fetchedAt'] as String),
          data['truncated'] == true);
      ServiceLog.recordRequest(
          method: 'GET',
          target: target,
          statusCode: response.statusCode,
          durationMs: watch.elapsedMilliseconds);
      return parsed;
    } on BusFailure {
      rethrow;
    } on TimeoutException {
      watch.stop();
      ServiceLog.recordRequest(
          method: 'GET',
          target: target,
          durationMs: watch.elapsedMilliseconds,
          outcome: '응답 시간 초과',
          level: 'warning');
      throw const BusFailure('BUS-UPSTREAM');
    } catch (_) {
      watch.stop();
      ServiceLog.recordRequest(
          method: 'GET',
          target: target,
          statusCode: response?.statusCode,
          durationMs: watch.elapsedMilliseconds,
          outcome: 'BUS-UPSTREAM',
          level: 'error');
      throw const BusFailure('BUS-UPSTREAM');
    }
  }

  static String arrivalLabel(dynamic value) {
    if (value is! num || !value.isFinite || value < 0) return '도착 시간 미제공';
    if (value < 60) return '곧 도착';
    return '약 ${(value / 60).ceil()}분';
  }

  void dispose() {
    _inflight.clear();
    _client.close();
  }
}
