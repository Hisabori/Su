import '../services/device_history_service.dart';

List<DeviceReading> devicePeriodReadings(Iterable<DeviceReading> records,
    {required DateTime now, required bool week}) {
  final local = now.toLocal();
  final start = week
      ? now.subtract(const Duration(days: 7))
      : DateTime(local.year, local.month, local.day);
  return records
      .where((r) => !r.at.isBefore(start) && !r.at.isAfter(now))
      .toList();
}

class DevicePeriodSummary {
  DevicePeriodSummary(Iterable<DeviceReading> readings) {
    final ordered = List<DeviceReading>.of(readings)
      ..sort((a, b) => a.at.compareTo(b.at));
    DeviceReading? previousValid;
    DeviceReading? segmentAnchor;
    for (final reading in ordered) {
      final value = reading.percent;
      if (value == null) {
        unknown++;
        continue;
      }
      valid++;
      latest = value;
      // Incremental mean avoids overflow when adding large finite readings.
      average = (average ?? value) + (value - (average ?? value)) / valid;
      if (maximum == null || value > maximum!) maximum = value;
      if (previousValid != null && value - previousValid.percent! <= -20.0) {
        emptiedCount++;
        lastEmptiedAt = reading.at;
        segmentAnchor = reading;
      } else {
        segmentAnchor ??= reading;
      }
      previousValid = reading;
    }
    if (previousValid != null &&
        segmentAnchor != null &&
        !identical(previousValid, segmentAnchor)) {
      final elapsedMs =
          previousValid.at.difference(segmentAnchor.at).inMilliseconds;
      if (elapsedMs >= 10 * 60 * 1000) {
        final rate = (previousValid.percent! - segmentAnchor.percent!) /
            (elapsedMs / 3600000.0);
        if (rate.isFinite) hourlyRate = rate;
      }
    }
  }

  int valid = 0, unknown = 0, emptiedCount = 0;
  double? average, maximum, latest, hourlyRate;
  DateTime? lastEmptiedAt;

  bool get highLoadAlert => latest != null && latest! >= 80.0;

  /// Reference hours until reaching the 80% high-load threshold based strictly
  /// on observed positive fill rate (>= 0.5%p/h, capped at 72h). Null when data
  /// is insufficient, flat/decreasing, or already >= 80%.
  double? get estimatedHoursTo80 {
    final cur = latest;
    final rate = hourlyRate;
    if (cur == null ||
        cur >= 80.0 ||
        rate == null ||
        !rate.isFinite ||
        rate < 0.5) {
      return null;
    }
    final hours = (80.0 - cur) / rate;
    return hours > 0 && hours <= 72.0 ? hours : null;
  }

  String? get etaTo80Label {
    final hours = estimatedHoursTo80;
    if (hours == null) return null;
    if (hours < 1.0) {
      final mins = (hours * 60).round().clamp(1, 59);
      return '추세 참고 · 약 $mins분 후 80%';
    }
    return '추세 참고 · 약 ${hours.toStringAsFixed(1)}시간 후 80%';
  }

  String? get rateLabel {
    final rate = hourlyRate;
    if (rate == null || !rate.isFinite) return null;
    if (rate.abs() < 0.05) return '변화 거의 없음';
    final sign = rate > 0 ? '+' : '';
    return '시간당 $sign${rate.toStringAsFixed(1)}%p';
  }

  String formatTextReport({
    required String deviceName,
    required bool week,
  }) {
    String fmtStamp(DateTime value) {
      final t = value.toLocal();
      return '${t.month}/${t.day} '
          '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    }

    final out = StringBuffer()
      ..writeln('[수호천사 수거기 현황 요약]')
      ..writeln('기기명: $deviceName')
      ..writeln('조회 기간: ${week ? '최근 7일' : '오늘'}')
      ..writeln('현재 적재율: ${percent(latest)}${highLoadAlert ? ' (고적재 주의)' : ''}')
      ..writeln('측정 평균 / 최고: ${percent(average)} / ${percent(maximum)}');
    if (rateLabel != null) out.writeln('적재 추세: $rateLabel');
    if (etaTo80Label != null) {
      out.writeln('80% 도달 참고치: $etaTo80Label (관측 추세 기준)');
    }
    if (lastEmptiedAt != null) {
      out.writeln('수거 감지: $emptiedCount회 (최근 ${fmtStamp(lastEmptiedAt!)})');
    }
    out.writeln('측정 건수: 유효 $valid회 · 미확인 $unknown회');
    return out.toString().trimRight();
  }

  static String percent(double? value) =>
      value == null ? '측정 전' : '${value.toStringAsFixed(1)}%';
}
