import '../models/work_result.dart';
import '../models/work_schedule.dart';
import 'api_service.dart';

/// Read-only recovery of a confirmed receipt's stored times. Never submits,
/// deletes, or changes a result on the original server.
class ServerWorkHoursService {
  const ServerWorkHoursService(this.api);
  final ApiService api;
  static int? id(Object? value) => value is int && value > 0
      ? value
      : value is String && RegExp(r'^[1-9]\d*$').hasMatch(value)
          ? int.tryParse(value)
          : null;
  static Map? context(Map<String, dynamic> record, int userId) {
    final request = record['request'];
    if (record['server_submitted'] != true ||
        request is! Map ||
        id(request['user_id']) != userId ||
        id(request['work_id']) == null ||
        id(request['process_version_id']) == null ||
        request['start_time'] is! String ||
        request['end_time'] is! String ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch('${request['work_date']}') ||
        DateTime.tryParse('${request['start_time']}') == null ||
        DateTime.tryParse('${request['end_time']}') == null) {
      return null;
    }
    return request;
  }

  static DateTime? actual(Object? raw, DateTime anchor) =>
      raw is String ? WorkSchedule.timeOnDay(raw, anchor) : null;
  static Map<String, dynamic>? match(Map<String, dynamic> record,
      List<Map<String, dynamic>> rows, int userId) {
    final request = context(record, userId);
    if (request == null) return null;
    final expectedStart =
        DateTime.parse(request['start_time'] as String).toLocal();
    final expectedEnd = DateTime.parse(request['end_time'] as String).toLocal();
    if (expectedEnd.isBefore(expectedStart) ||
        expectedEnd.difference(expectedStart) > const Duration(days: 2)) {
      return null;
    }
    final candidates = rows
        .where((r) =>
            id(r['user_id']) == userId &&
            id(r['work_id']) == id(request['work_id']) &&
            id(r['process_version_id']) == id(request['process_version_id']) &&
            r['work_date'] == request['work_date'] &&
            id(r['result_id']) != null)
        .toList();
    final exact = candidates
        .where((r) =>
            id(record['result_id']) != null &&
            id(r['result_id']) == id(record['result_id']))
        .toList();
    // Authorized kiosk sync can replace the result ID. In that case only an
    // unambiguous match of both original submitted timestamps is acceptable.
    final matches = exact.isNotEmpty
        ? exact
        : candidates.where((r) {
            final start = actual(r['actual_start_time'], expectedStart);
            final end = actual(r['actual_end_time'], expectedEnd);
            return start != null &&
                end != null &&
                formatDateTime(start) == formatDateTime(expectedStart) &&
                formatDateTime(end) == formatDateTime(expectedEnd);
          }).toList();
    if (matches.length != 1) return null;
    final row = matches.single;
    final start = actual(row['actual_start_time'], expectedStart);
    final end = actual(row['actual_end_time'], expectedEnd);
    if (start == null ||
        end == null ||
        end.isBefore(start) ||
        end.difference(start) > const Duration(days: 2)) {
      return null;
    }
    return {
      'source': 'list_work_result',
      'user_id': userId,
      'work_id': id(row['work_id']),
      'process_version_id': id(row['process_version_id']),
      'work_date': row['work_date'],
      'result_id': id(row['result_id']),
      'start_at': start.toUtc().toIso8601String(),
      'end_at': end.toUtc().toIso8601String(),
    };
  }

  Future<Map<String, dynamic>?> fetchFor(
      Map<String, dynamic> record, int userId) async {
    final request = context(record, userId);
    if (request == null) return null;
    final rows = await api.ownKioskResults(request['work_date'] as String,
        userId: userId);
    return match(record, rows, userId);
  }
}
