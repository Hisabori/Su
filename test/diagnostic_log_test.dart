import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/services/diagnostic_log.dart';

void main() {
  setUp(DiagnosticLog.clear);
  test('repeats aggregate and exports remain immutable and sanitized', () {
    DiagnosticLog.record('device_query', 'assignment_missing');
    DiagnosticLog.record('device_query', 'assignment_missing');
    expect(DiagnosticLog.recent.single['count'], '2');
    expect(DiagnosticLog.recent.single['error_id'], 'QUERY-203');
    expect(() => DiagnosticLog.recent.single['code'] = 'secret',
        throwsUnsupportedError);
    DiagnosticLog.record('password', 'secret');
    expect(DiagnosticLog.export(), isNot(contains('secret')));
    DiagnosticLog.clear();
    expect(DiagnosticLog.recent, isEmpty);
  });
  test('diagnostic sink failures cannot escape into login or saving', () {
    final previous = debugPrint;
    try {
      debugPrint = (String? message, {int? wrapWidth}) =>
          throw StateError('sink unavailable');
      expect(() => DiagnosticLog.record('device_history', 'save_failed'),
          returnsNormally);
      expect(DiagnosticLog.traceId, matches(RegExp(r'^[a-f0-9]{32}$')));
      final count = DiagnosticLog.recent.length;
      DiagnosticLog.record('password', 'secret');
      expect(DiagnosticLog.recent.length, count);
      expect(
          DiagnosticLog.recent.last.keys,
          unorderedEquals(
              ['trace', 'area', 'code', 'at', 'error_id', 'count', 'last_at']));
    } finally {
      debugPrint = previous;
    }
  });
}
