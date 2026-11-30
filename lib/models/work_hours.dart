import 'work_info.dart';
import 'work_schedule.dart';

/// A server schedule is separate from the time spent answering in the app.
class WorkHours {
  const WorkHours(this.start, this.end,
      {this.recorded = false, this.configured = false});
  final DateTime? start, end;
  final bool recorded;
  final bool configured;
  factory WorkHours.forWork(WorkInfo work, DateTime day) {
    final start = WorkSchedule.timeOnDay(work.startTime, day);
    var end = WorkSchedule.timeOnDay(work.endTime, day);
    if (start != null && end != null && end.isBefore(start)) {
      if (RegExp(r'^\d{1,2}:\d{2}(?::\d{2})?$')
          .hasMatch(work.endTime?.trim() ?? '')) {
        end = DateTime(
            end.year, end.month, end.day + 1, end.hour, end.minute, end.second);
      } else {
        end = null;
      }
    }
    return WorkHours(start, end);
  }
  factory WorkHours.fromRecord(Map<String, dynamic> record) => WorkHours(
      DateTime.tryParse('${record['scheduled_start_at'] ?? ''}')?.toLocal(),
      DateTime.tryParse('${record['scheduled_end_at'] ?? ''}')?.toLocal());
  bool get isComplete => start != null && end != null && !end!.isBefore(start!);
  factory WorkHours.forDisplay(Map<String, dynamic> record) {
    // User-confirmed shift policy is display-only; never changes API timestamps
    // or automatic start/finish scheduling.
    final name = '${record['work_name'] ?? ''}'.replaceAll(RegExp(r'\s+'), '');
    final requestForDay = record['request'];
    final rawDay = requestForDay is Map ? requestForDay['work_date'] : null;
    final day = DateTime.tryParse('$rawDay') ??
        DateTime.tryParse('${record['started_at'] ?? ''}')?.toLocal();
    if (day != null && (name == '오전근무' || name == '오후근무')) {
      final morning = name == '오전근무';
      return WorkHours(
          DateTime(
              day.year, day.month, day.day, morning ? 9 : 12, morning ? 0 : 15),
          DateTime(day.year, day.month, day.day, morning ? 12 : 15,
              morning ? 0 : 30),
          configured: true);
    }
    final schedule = WorkHours.fromRecord(record);
    if (schedule.isComplete) return schedule;
    final data = record['server_recorded_hours'], request = record['request'];
    if (record['server_submitted'] != true ||
        data is! Map ||
        request is! Map ||
        data['source'] != 'list_work_result' ||
        data['result_id'] is! int ||
        data['result_id'] <= 0 ||
        ['user_id', 'work_id', 'process_version_id', 'work_date']
            .any((k) => '${data[k]}' != '${request[k]}' || data[k] == null)) {
      return schedule;
    }
    final start = DateTime.tryParse('${data['start_at']}')?.toLocal();
    final end = DateTime.tryParse('${data['end_at']}')?.toLocal();
    if (start == null ||
        end == null ||
        end.isBefore(start) ||
        end.difference(start) > const Duration(days: 2)) {
      return schedule;
    }
    return WorkHours(start, end, recorded: true);
  }

  /// Fill missing bounds only; preserve the schedule captured for a receipt.
  WorkHours fillMissing(WorkHours fresh) =>
      WorkHours(start ?? fresh.start, end ?? fresh.end);

  Map<String, dynamic> get snapshot => {
        'schedule_source': 'server',
        'scheduled_start_at': start?.toUtc().toIso8601String(),
        'scheduled_end_at': end?.toUtc().toIso8601String(),
      };
  String get durationLabel {
    if (start == null || end == null || end!.isBefore(start!)) return '미확인';
    final minutes = end!.difference(start!).inMinutes,
        h = minutes ~/ 60,
        m = minutes % 60;
    if (h == 0) return '$m분';
    return m == 0 ? '$h시간' : '$h시간 $m분';
  }
}
