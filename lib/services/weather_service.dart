import 'dart:convert';
import 'package:http/http.dart' as http;

enum WeatherKind { clear, cloud, fog, rain, snow, storm }

class WeatherNow {
  const WeatherNow(
      {required this.temperature,
      required this.feelsLike,
      required this.wind,
      required this.rain,
      required this.code,
      required this.isDay,
      required this.time});
  final double temperature, feelsLike, wind, rain;
  final int code;
  final bool isDay;
  final DateTime time;
  WeatherKind get kind => switch (code) {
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
      };
  bool staleAt(DateTime now) => now.difference(time).inMinutes > 45;
  factory WeatherNow.fromJson(Map<String, dynamic> json) {
    final c = json['current'] as Map;
    double number(String key) {
      final v = c[key];
      if (v is! num || !v.isFinite) {
        throw const FormatException('weather value');
      }
      return v.toDouble();
    }

    final code = number('weather_code').toInt();
    if (!const {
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
        temperature: number('temperature_2m'),
        feelsLike: number('apparent_temperature'),
        wind: number('wind_speed_10m'),
        rain: number('precipitation'),
        code: code,
        isDay: number('is_day') == 1,
        time: DateTime.fromMillisecondsSinceEpoch((seconds * 1000).round(),
            isUtc: true));
  }
}

class WeatherService {
  WeatherService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  Future<WeatherNow> fetch(double latitude, double longitude) async {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      throw const FormatException('coordinates');
    }
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': latitude.toStringAsFixed(2),
      'longitude': longitude.toStringAsFixed(2),
      'current':
          'temperature_2m,apparent_temperature,is_day,precipitation,weather_code,wind_speed_10m',
      'wind_speed_unit': 'ms',
      'timeformat': 'unixtime',
      'forecast_days': '1',
    });
    final response =
        await _client.get(uri).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw const FormatException('weather unavailable');
    }
    return WeatherNow.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>);
  }

  void dispose() => _client.close();
}
