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

  String? get rateLabel {
    final rate = hourlyRate;
    if (rate == null || !rate.isFinite) return null;
    if (rate.abs() < 0.05) return '변화 거의 없음';
    final sign = rate > 0 ? '+' : '';
    return '시간당 $sign${rate.toStringAsFixed(1)}%p';
  }

  static String percent(double? value) =>
      value == null ? '측정 전' : '${value.toStringAsFixed(1)}%';
}
