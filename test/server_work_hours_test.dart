import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:suho_angel/models/work_hours.dart';
import 'package:suho_angel/services/server_work_hours_service.dart';
import 'package:suho_angel/services/api_service.dart';
import 'package:suho_angel/services/token_storage_service.dart';

Map<String, dynamic> receipt() => {
      'server_submitted': true,
      'result_id': 100,
      'request': {
        'user_id': 69,
        'work_id': 2,
        'process_version_id': 27,
        'work_date': '2026-11-30',
        'start_time': '2026-11-30 08:10:00',
        'end_time': '2026-11-30 08:20:00'
      },
    };
Map<String, dynamic> row({int resultId = 100}) => {
      'user_id': 69,
      'work_id': 2,
      'process_version_id': 27,
      'work_date': '2026-11-30',
      'result_id': resultId,
      'actual_start_time': '08:10:00',
      'actual_end_time': '08:20:00',
    };

class Session extends TokenStorageService {
  @override
  Future<int?> userId() async => 69;
  @override
  Future<String?> read() async => 'test-only';
}

void main() {
  test('reads original stored timestamps without fabricating a schedule', () {
    final r = receipt(), requestBefore = jsonEncode(receipt()['request']);
    r['server_recorded_hours'] = ServerWorkHoursService.match(r, [row()], 69);
    final h = WorkHours.forDisplay(r);
    expect(h.recorded, isTrue);
    expect(h.start!.hour, 8);
    expect(h.end!.minute, 20);
    expect(h.durationLabel, '10분');
    expect(WorkHours.fromRecord(r).isComplete, isFalse);
    expect(jsonEncode(r['request']), requestBefore);
  });
  test(
      'known ID trusts actual canonical server time; replaced ID requires exact range',
      () {
    final canonical = row()
      ..['actual_start_time'] = '09:00:00'
      ..['actual_end_time'] = '12:00:00';
    expect(ServerWorkHoursService.match(receipt(), [canonical], 69), isNotNull);
    expect(
        ServerWorkHoursService.match(
            receipt(), [row(resultId: 101)], 69)?['result_id'],
        101);
    canonical['result_id'] = 101;
    expect(ServerWorkHoursService.match(receipt(), [canonical], 69), isNull);
    expect(
        ServerWorkHoursService.match(
            receipt(), [row(resultId: 101), row(resultId: 102)], 69),
        isNull);
  });
  test(
      'rejects foreign user, date, assignment, version, unconfirmed and invalid time',
      () {
    for (final change in [
      {'user_id': 31},
      {'work_id': 3},
      {'process_version_id': 28},
      {'work_date': '2026-11-29'},
      {'actual_start_time': null},
      {'actual_end_time': 'bad'},
      {'actual_end_time': '07:00:00'}
    ]) {
      expect(
          ServerWorkHoursService.match(
              receipt(),
              [
                {...row(), ...change}
              ],
              69),
          isNull);
    }
    expect(
        ServerWorkHoursService.match(
            {...receipt(), 'server_submitted': false}, [row()], 69),
        isNull);
    expect(ServerWorkHoursService.match(receipt(), [row()], 31), isNull);
  });
  test(
      'overnight stored times anchor to submitted dates rather than adding a false day',
      () {
    final r = receipt();
    (r['request'] as Map)['start_time'] = '2026-11-29 23:00:00';
    (r['request'] as Map)['end_time'] = '2026-11-30 02:00:00';
    r['server_recorded_hours'] = ServerWorkHoursService.match(
        r,
        [
          {
            ...row(),
            'actual_start_time': '23:00:00',
            'actual_end_time': '02:00:00'
          }
        ],
        69);
    final h = WorkHours.forDisplay(r);
    expect(h.durationLabel, '3시간');
    expect(h.start!.day, 29);
    expect(h.end!.day, 30);
  });
  test(
      'keeps a complete server schedule and rejects foreign cached result metadata',
      () {
    final r = receipt();
    r['server_recorded_hours'] = ServerWorkHoursService.match(r, [row()], 69);
    (r['server_recorded_hours'] as Map)['user_id'] = 31;
    expect(WorkHours.forDisplay(r).isComplete, isFalse);
    r.addAll(WorkHours(DateTime(2026, 11, 30, 9), DateTime(2026, 11, 30, 12))
        .snapshot);
    expect(WorkHours.forDisplay(r).durationLabel, '3시간');
    expect(WorkHours.forDisplay(r).recorded, isFalse);
  });
  test('network recovery only calls the existing same-user read endpoint',
      () async {
    final paths = <String>[];
    final api = ApiService(
        tokens: Session(),
        client: MockClient((r) async {
          paths.add(r.url.path);
          final body = jsonDecode(r.body) as Map;
          expect(r.url.path, '/api/admin/list_work_result');
          expect(body['user_id'], 69);
          expect(body['start_date'], '2026-11-30');
          expect(body['end_date'], '2026-11-30');
          return http.Response(
              jsonEncode({
                'ret': 1,
                'results': [row()]
              }),
              200);
        }));
    expect(
        await ServerWorkHoursService(api).fetchFor(receipt(), 69), isNotNull);
    expect(await ServerWorkHoursService(api).fetchFor(receipt(), 31), isNull);
    expect(paths, ['/api/admin/list_work_result']);
    api.close();
  });
}
