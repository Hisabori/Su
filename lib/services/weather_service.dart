import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'service_log_service.dart';

enum WeatherKind { clear, cloud, fog, rain, snow, sleet, storm, unknown }

class WeatherNow {
  const WeatherNow(
      {required this.temperature,
      required this.feelsLike,
      required this.wind,
      required this.rain,
      required this.code,
      required this.isDay,
      required this.time,
      this.humidity,
      this.windDirection,
      this.source = 'open-meteo'});
  final double temperature, wind, rain;
  final double? feelsLike, humidity, windDirection;
  String get directionLabel {
    final degrees = windDirection;
    if (degrees == null) return '풍향 자료 없음';
    if (wind == 0) return '바람 없음';
    const names = ['북', '북동', '동', '남동', '남', '남서', '서', '북서'];
    return '${names[((degrees + 22.5) / 45).floor() % 8]}풍';
  }

  List<String> usefulNotes(DateTime now) {
    if (staleAt(now)) return const ['이전 관측 자료입니다. 새로고침 후 현재 상황을 확인해 주세요.'];
    return [
      if (rain > 0 || [WeatherKind.rain, WeatherKind.sleet].contains(kind))
        '강수가 관측됐어요. 우산과 방수용품을 챙겨 주세요.',
      if (kind == WeatherKind.snow || kind == WeatherKind.sleet)
        '눈·진눈깨비가 관측됐어요. 이동 전 노면 상태를 확인해 주세요.',
      if (temperature <= 5) '기온이 낮아요. 이동할 때 겉옷을 챙겨 주세요.',
      if (wind >= 5) '바람이 불고 있어요. 야외 이동 전 현장 상황을 확인해 주세요.',
      if (rain == 0 &&
          ![WeatherKind.rain, WeatherKind.snow, WeatherKind.sleet]
              .contains(kind))
        '현재 관측 강수량은 0mm예요. 이후 날씨는 예보를 확인해 주세요.',
    ];
  }

  final String source;
  final int code;
  final bool isDay;
  final DateTime time;
  WeatherKind get kind => switch (code) {
        -1 => WeatherKind.unknown,
        -2 => WeatherKind.sleet,
        0 || 1 => WeatherKind.clear,
        2 || 3 => WeatherKind.cloud,
        45 || 48 => WeatherKind.fog,
        71 || 73 || 75 || 77 || 85 || 86 => WeatherKind.snow,
        95 || 96 || 99 => WeatherKind.storm,
        _ => WeatherKind.rain,
      };
  String get label => switch (kind) {
        WeatherKind.clear => isDay ? '맑음' : '맑은 밤',
        WeatherKind.cloud => '구름 많음',
        WeatherKind.fog => '안개',
        WeatherKind.rain => '비',
        WeatherKind.snow => '눈',
        WeatherKind.storm => '뇌우',
        WeatherKind.sleet => '비와 눈',
        WeatherKind.unknown => '강수 없음 · 하늘 미확인',
      };
  String get observationSummary {
    final feel = feelsLike;
    if (feel != null && (feel - temperature).abs() >= 1) {
      return '체감온도는 현재 기온보다 ${(feel - temperature).abs().round()}° ${feel < temperature ? '낮아요' : '높아요'}.';
    }
    return feel == null ? '체감온도 자료는 제공되지 않았어요.' : '체감온도와 실제 기온이 비슷해요.';
  }

  bool staleAt(DateTime now) =>
      now.difference(time).inMinutes > (source == 'kma' ? 120 : 45);
  factory WeatherNow.fromJson(Map<String, dynamic> json) {
    final c = json['current'] as Map;
    double number(String key) {
      final v = c[key];
      if (v is! num || !v.isFinite) {
        throw const FormatException('weather value');
      }
      return v.toDouble();
    }

    double? optional(String key, double max) {
      final value = c[key];
      return value is num && value.isFinite && value >= 0 && value <= max
          ? value.toDouble()
          : null;
    }

    final code = number('weather_code').toInt();
    if (!const {
      -1,
      -2,
      0,
      1,
      2,
      3,
      45,
      48,
      51,
      53,
      55,
      56,
      57,
      61,
      63,
      65,
      66,
      67,
      71,
      73,
      75,
      77,
      80,
      81,
      82,
      85,
      86,
      95,
      96,
      99
    }.contains(code)) {
      throw const FormatException('weather code');
    }
    final seconds = number('time');
    return WeatherNow(
        source: json['source'] == 'kma' ? 'kma' : 'open-meteo',
        humidity: optional('relative_humidity_2m', 100),
        windDirection: optional('wind_direction_10m', 360),
        temperature: number('temperature_2m'),
        feelsLike: c['apparent_temperature'] == null
            ? null
            : number('apparent_temperature'),
        wind: number('wind_speed_10m'),
        rain: number('precipitation'),
        code: code,
        isDay: number('is_day') == 1,
        time: DateTime.fromMillisecondsSinceEpoch((seconds * 1000).round(),
            isUtc: true));
  }
}

class WeatherService {
  WeatherService(
      {http.Client? client,
      this.provider = const String.fromEnvironment('WEATHER_PROVIDER',
          defaultValue: 'kma')})
      : _client = client ?? http.Client();
  final http.Client _client;
  final String provider;
  final Map<String, Future<WeatherNow>> _inflight = {};
  static String? _sessionKey;
  static void clearSessionKey() {
    _sessionKey = null;
  }

  bool get hasSessionKey => _sessionKey != null;
  void setSessionKey(String value) {
    final key = value.trim();
    if (key.isNotEmpty &&
        !RegExp(r'^[A-Za-z0-9+/=%_-]{20,400}$').hasMatch(key)) {
      throw const FormatException('key format');
    }
    _sessionKey = key.isEmpty ? null : key;
  }

  Future<WeatherNow> fetch(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      return Future<WeatherNow>.error(const FormatException('coordinates'));
    }
    final latKey = latitude.toStringAsFixed(2);
    final lonKey = longitude.toStringAsFixed(2);
    final flightKey = '$provider|${_sessionKey ?? ''}|$latKey,$lonKey';
    final existing = _inflight[flightKey];
    if (existing != null) return existing;
    final task = _fetchOnce(latKey, lonKey).whenComplete(() {
      _inflight.remove(flightKey);
    });
    _inflight[flightKey] = task;
    return task;
  }

  Future<WeatherNow> _fetchOnce(String latFixed, String lonFixed) async {
    final uri = provider == 'open-meteo'
        ? Uri.https('api.open-meteo.com', '/v1/forecast', {
            'latitude': latFixed,
            'longitude': lonFixed,
            'current':
                'temperature_2m,apparent_temperature,is_day,precipitation,weather_code,wind_speed_10m,relative_humidity_2m,wind_direction_10m',
            'wind_speed_unit': 'ms',
            'timeformat': 'unixtime',
            'forecast_days': '1',
          })
        : Uri.base
            .replace(path: '/api/weather', fragment: '', queryParameters: {
            'lat': latFixed,
            'lon': lonFixed,
          });
    final target =
        provider == 'open-meteo' ? 'weather/open-meteo' : 'weather/kma';
    final watch = Stopwatch()..start();
    final http.Response response;
    try {
      response = await _client
          .get(uri,
              headers: provider != 'open-meteo' && _sessionKey != null
                  ? {'X-Weather-Key': _sessionKey!}
                  : null)
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      watch.stop();
      ServiceLog.recordRequest(
          method: 'GET',
          target: target,
          durationMs: watch.elapsedMilliseconds,
          outcome: '응답 시간 초과',
          level: 'warning');
      rethrow;
    } catch (_) {
      watch.stop();
      ServiceLog.recordRequest(
          method: 'GET',
          target: target,
          durationMs: watch.elapsedMilliseconds,
          outcome: '연결 실패',
          level: 'error');
      rethrow;
    }
    watch.stop();
    if (response.statusCode != 200) {
      String? wxCode;
      if (provider != 'open-meteo') {
        try {
          final code = (jsonDecode(response.body) as Map)['error_code'];
          if (code is String && RegExp(r'^WX-[A-Z-]+$').hasMatch(code)) {
            wxCode = code;
          }
          if (code == 'WX-NOT-CONFIGURED') {
            ServiceLog.recordRequest(
                method: 'GET',
                target: target,
                statusCode: response.statusCode,
                durationMs: watch.elapsedMilliseconds,
                outcome: wxCode,
                level: 'warning');
            throw const WeatherUnavailable('날씨 설정에서 공공데이터포털 인증키를 입력해 주세요.');
          }
          if (code == 'WX-AUTH') {
            ServiceLog.recordRequest(
                method: 'GET',
                target: target,
                statusCode: response.statusCode,
                durationMs: watch.elapsedMilliseconds,
                outcome: wxCode,
                level: 'warning');
            throw const WeatherUnavailable(
                '기상청 이용 권한을 확인해 주세요. 인증키와 단기예보 활용승인이 필요합니다.');
          }
        } on WeatherUnavailable {
          rethrow;
        } catch (_) {/* Never expose upstream payloads. */}
      }
      ServiceLog.recordRequest(
          method: 'GET',
          target: target,
          statusCode: response.statusCode,
          durationMs: watch.elapsedMilliseconds,
          outcome: wxCode);
      throw const FormatException('weather unavailable');
    }
    final parsed =
        WeatherNow.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
    ServiceLog.recordRequest(
        method: 'GET',
        target: target,
        statusCode: response.statusCode,
        durationMs: watch.elapsedMilliseconds);
    return parsed;
  }

  void dispose() {
    _inflight.clear();
    _client.close();
  }
}

class WeatherUnavailable implements Exception {
  const WeatherUnavailable(this.message);
  final String message;
}
