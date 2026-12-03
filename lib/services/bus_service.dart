import 'dart:convert';
import 'package:http/http.dart' as http;

class BusFailure implements Exception {
  const BusFailure(this.code);
  final String code;
  String get message => switch (code) {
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
  BusService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  Future<BusInfo> nearby(double lat, double lon) => _get({
        'mode': 'stops',
        'lat': lat.toStringAsFixed(5),
        'lon': lon.toStringAsFixed(5)
      });
  Future<BusInfo> arrivals(String city, String node) =>
      _get({'mode': 'arrivals', 'cityCode': city, 'nodeId': node});
  Future<BusInfo> _get(Map<String, String> query) async {
    try {
      final response = await _client
          .get(Uri.base
              .replace(path: '/api/bus', queryParameters: query, fragment: ''))
          .timeout(const Duration(seconds: 12));
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw BusFailure(data is Map && data['error_code'] is String
            ? data['error_code'] as String
            : 'BUS-UPSTREAM');
      }
      if (data is! Map || data['source'] != 'tago' || data['items'] is! List) {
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
        throw const BusFailure('BUS-RESPONSE');
      }
      return BusInfo(
          (data['items'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList(),
          DateTime.parse(data['fetchedAt'] as String),
          data['truncated'] == true);
    } on BusFailure {
      rethrow;
    } catch (_) {
      throw const BusFailure('BUS-UPSTREAM');
    }
  }

  static String arrivalLabel(dynamic value) {
    if (value is! num || !value.isFinite || value < 0) return '도착 시간 미제공';
    if (value < 60) return '곧 도착';
    return '약 ${(value / 60).ceil()}분';
  }

  void dispose() => _client.close();
}
