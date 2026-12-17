import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:suho_angel/services/api_service.dart';
import 'package:suho_angel/services/device_history_service.dart';
import 'package:suho_angel/services/kiosk_result_sync.dart';
import 'package:suho_angel/services/kiosk_sync_scope.dart';
import 'api_contract_test.dart' show MemorySession;
import 'storage_submission_test.dart' show MemoryStore;

const fixtureKiosks = <int, String>{
  69: 'VixVL4sPtmkwPaGHBWoR',
  58: '05QzbVT2QtndWtyDQj0O',
  64: '05QzbVT2QtndWtyDQj0O',
  44: 'NerkOOJXXhIEOxEsONfS',
  81: 'Nfwj3VJuxUBdeNcI72ga',
  41: 'iXtg3zJq7KpJeZZUjwv1',
  46: 'BiYKefLhrK54OjIP16FN',
  500: 'unlisted-device',
  901: 'other-company-device'
};
DeviceReading reading({int user = 69}) => DeviceReading(
    userId: user,
    assignedWorkIds: const {2},
    partner: 'greenhug',
    kiosk: 'VixVL4sPtmkwPaGHBWoR',
    name: '여주아울렛06',
    at: DateTime(2026, 11, 27, 13),
    current: 14,
    capacity: 1000,
    available: true);
Map<String, dynamic> row() => {
      'result_id': 1950,
      'user_id': 69,
      'work_id': 2,
      'process_version_id': 25,
      'work_date': '2026-11-27',
      'work_minutes': 5,
      'rest_minutes': 0,
      'actual_start_time': '10:24:29',
      'actual_end_time': '10:29:12',
      'result_json': jsonEncode([
        {'stepid': 74, '비고': 1}
      ])
    };

void main() {
  test('missing fresh assignment never queries or deletes results', () async {
    final api = ApiService(
        tokens: MemorySession()..id = 69,
        client: MockClient(
            (_) async => fail('unassigned query must not call API')));
    final cached = DeviceReading.fromJson(reading().toJson());
    expect(
        await KioskResultSync(api, store: MemoryStore())
            .sync(cached, workActive: false),
        contains('업무 배정을 확인하지 못해'));
  });
  test(
      'arbitrary authenticated accounts synchronize only their own assigned result and keys',
      () async {
    final store = MemoryStore();
    for (final user in fixtureKiosks.keys) {
      final sample = DeviceReading(
          userId: user,
          partner: user == 901 ? 'other-company' : 'greenhug',
          assignedWorkIds: {user == 901 ? 7 : 2},
          kiosk: fixtureKiosks[user]!,
          name: '배정 기기',
          at: DateTime(2026, 11, 27, 13),
          current: 14,
          capacity: 1000,
          available: true);
      var rows = [
        {...row(), 'user_id': user, 'work_id': user == 901 ? 7 : 2}
      ];
      var deletes = 0, creates = 0;
      final api = ApiService(
          tokens: MemorySession()
            ..id = user
            ..token = 'mock',
          client: MockClient((request) async {
            final body =
                Map<String, dynamic>.from(jsonDecode(request.body) as Map);
            expect(body['user_id'], user);
            if (request.url.path.endsWith('list_work_result')) {
              return http.Response(jsonEncode({'ret': 1, 'results': rows}), 200,
                  headers: {'content-type': 'application/json; charset=utf-8'});
            }
            expect(await store.read(KioskResultSync.pendingKeyFor(user)),
                isNotNull);
            if (request.url.path.endsWith('delete_work_result_manual')) {
              deletes++;
              rows = [];
              return http.Response('{"ret":1}', 200);
            }
            creates++;
            rows = [
              {
                ...body,
                'result_id': 2000 + user,
                'actual_start_time': body['start_time'],
                'actual_end_time': body['end_time']
              }
            ];
            return http.Response(
                jsonEncode({'ret': 1, 'result_id': 2000 + user}), 200);
          }));
      expect(
          await KioskResultSync(api, store: store)
              .sync(sample, workActive: false),
          '1.4% 관리자 기록 저장·대조 완료');
      expect(deletes, 1);
      expect(creates, 1);
      expect(await store.read(KioskResultSync.pendingKeyFor(user)), isNull);
      expect(await store.read(KioskResultSync.backupKeyFor(user)), isNotNull);
      final mismatch = ApiService(
          tokens: MemorySession()..id = 31,
          client:
              MockClient((_) async => fail('wrong session must not call API')));
      expect(
          await KioskResultSync(mismatch, store: store)
              .sync(sample, workActive: false),
          isNull);
    }
    expect(KioskSyncScope.allows(500000), isTrue);
    expect(KioskSyncScope.allows(0), isFalse);
    expect(KioskSyncScope.allows(-1), isFalse);
    expect(KioskSyncScope.allows(null), isFalse);
    expect(fixtureKiosks.keys.map(KioskResultSync.pendingKeyFor).toSet().length,
        9);
    expect(KioskResultSync.pendingKeyFor(69), 'kiosk_result_sync69_pending_v1');
  });
  test('allowed user cannot query or delete another allowed user result',
      () async {
    final api = ApiService(
        tokens: MemorySession()..id = 58,
        client: MockClient((_) async => fail('cross user API request')));
    expect(() => api.ownKioskResults('2026-11-27', userId: 64),
        throwsA(isA<ApiFailure>()));
    expect(() => api.deleteOwnKioskDay('2026-11-27', userId: 64),
        throwsA(isA<ApiFailure>()));
    expect(
        KioskSyncScope.assignedWorkIds({
          'assignedWorkers': [
            {'user_id': 58, 'work_id': 7}
          ]
        }, 64),
        isEmpty);
    expect(
        KioskSyncScope.assignedWorkIds({
          'assignedWorkers': [
            {'user_id': 58, 'work_id': 7}
          ]
        }, 58),
        {7});
    expect(KioskSyncScope.assignedWorkIds({}, 58), isEmpty);
    expect(DeviceReading.fromJson(reading().toJson()).assignedWorkIds, isEmpty);
  });
  for (final count in [0, 2]) {
    test('$count existing results never triggers deletion', () async {
      final api = ApiService(
          tokens: MemorySession()
            ..id = 69
            ..token = 'mock',
          client: MockClient((request) async {
            expect(request.url.path, '/api/admin/list_work_result');
            return http.Response(
                jsonEncode(
                    {'ret': 1, 'results': List.generate(count, (_) => row())}),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }));
      final store = MemoryStore();
      await KioskResultSync(api, store: store)
          .sync(reading(), workActive: false);
      expect(await store.read(KioskResultSync.key), isNull);
    });
  }
  test('concurrent server edit cancels before destructive request', () async {
    var reads = 0;
    final api = ApiService(
        tokens: MemorySession()
          ..id = 69
          ..token = 'mock',
        client: MockClient((request) async {
          expect(request.url.path, '/api/admin/list_work_result');
          reads++;
          return http.Response(
              jsonEncode({
                'ret': 1,
                'results': [
                  {...row(), if (reads > 1) 'work_minutes': 99}
                ]
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }));
    final store = MemoryStore();
    expect(
        await KioskResultSync(api, store: store)
            .sync(reading(), workActive: false),
        contains('변경돼'));
    expect(reads, 2);
    expect(await store.read(KioskResultSync.key), isNull);
  });
  test('preserves answers/times, merges point and rejects scope changes', () {
    final body = KioskResultSync.candidate(row(), reading());
    expect(body['start_time'], '2026-11-27 10:24:29');
    expect(() => KioskResultSync.candidate({...row(), 'work_id': 3}, reading()),
        throwsA(isA<ApiFailure>()));
    final items = jsonDecode(body['result_json'] as String) as List;
    expect(items.first, {'stepid': 74, '비고': 1});
    expect(items.last['기기상태체크'], '1.4%');
    expect(() => KioskResultSync.candidate(row(), reading(user: 31)),
        throwsA(isA<ApiFailure>()));
    expect(
        () => KioskResultSync.candidate(
            {...row(), 'work_date': '2026-11-26'}, reading()),
        throwsA(isA<ApiFailure>()));
    final replay = KioskResultSync.candidate(
        {...row(), 'result_json': body['result_json']}, reading());
    expect(replay['result_json'], body['result_json']);
  });

  test(
      'authenticated mock delete/create/readback, storage backup before delete',
      () async {
    final store = MemoryStore();
    var rows = [row()];
    var deletes = 0, creates = 0;
    final api = ApiService(
        tokens: MemorySession()
          ..id = 69
          ..token = 'mock',
        client: MockClient((request) async {
          final body = jsonDecode(request.body) as Map;
          expect(request.headers['Authorization'], 'Bearer mock');
          expect(body['user_id'], 69);
          if (request.url.path.endsWith('list_work_result')) {
            return http.Response(jsonEncode({'ret': 1, 'results': rows}), 200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }
          expect(await store.read(KioskResultSync.key), isNotNull);
          if (request.url.path.endsWith('delete_work_result_manual')) {
            deletes++;
            rows = [];
            return http.Response('{"ret":1}', 200);
          }
          creates++;
          rows = [
            {
              ...body.cast<String, dynamic>(),
              'result_id': 2000,
              'actual_start_time': body['start_time'],
              'actual_end_time': body['end_time']
            }
          ];
          return http.Response('{"ret":1,"result_id":2000}', 200);
        }));
    final service = KioskResultSync(api, store: store);
    expect(await service.sync(reading(), workActive: false),
        equals('1.4% 관리자 기록 저장·대조 완료'));
    expect(deletes, 1);
    expect(creates, 1);
    expect(await store.read(KioskResultSync.key), isNull);
    expect(await store.read(KioskResultSync.backupKey), isNotNull);
    await service.sync(reading(), workActive: false);
    expect(deletes, 1);
    expect(creates, 1);
  });

  test('uncertain delete keeps backup and blocks replay', () async {
    var deletes = 0;
    final store = MemoryStore();
    final api = ApiService(
        tokens: MemorySession()
          ..id = 69
          ..token = 'mock',
        client: MockClient((request) async {
          if (request.url.path.endsWith('list_work_result')) {
            return http.Response(
                jsonEncode({
                  'ret': 1,
                  'results': [row()]
                }),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }
          deletes++;
          throw http.ClientException('simulated disconnect');
        }));
    final service = KioskResultSync(api, store: store);
    await service.sync(reading(), workActive: false);
    await service.sync(reading(), workActive: false);
    expect(deletes, 1);
    expect(await store.read(KioskResultSync.key), isNotNull);
  });

  test('other user and active work never call administrator API', () async {
    final tokens = MemorySession()..id = 69;
    final api = ApiService(
        tokens: tokens,
        client: MockClient((_) async => fail('No network allowed')));
    final service = KioskResultSync(api, store: MemoryStore());
    expect(await service.sync(reading(user: 31), workActive: false), isNull);
    expect(await service.sync(reading(), workActive: true), contains('근무 완료'));
  });

  test(
      'recoverPending reconciles intact, completed, deleted-only, and conflicting server states',
      () async {
    // 1. Delete failed before reaching server: original row still intact -> clears lock without writes.
    {
      final store = MemoryStore();
      var rows = [row()];
      var failDelete = true, creates = 0;
      final api = ApiService(
          tokens: MemorySession()
            ..id = 69
            ..token = 'mock',
          client: MockClient((request) async {
            if (request.url.path.endsWith('list_work_result')) {
              return http.Response(jsonEncode({'ret': 1, 'results': rows}), 200,
                  headers: {'content-type': 'application/json; charset=utf-8'});
            }
            if (request.url.path.endsWith('delete_work_result_manual') &&
                failDelete) {
              throw http.ClientException('disconnect before delete');
            }
            creates++;
            return http.Response('{"ret":1,"result_id":2000}', 200);
          }));
      final service = KioskResultSync(api, store: store);
      await service.sync(reading(), workActive: false);
      expect(await service.hasPending(69), isTrue);
      expect(await service.recoverPending(69), contains('그대로 보존'));
      expect(creates, 0);
      expect(await service.hasPending(69), isFalse);
    }

    // 2. Delete succeeded on server, create disconnected -> recoverPending restores from journal once.
    {
      final store = MemoryStore();
      var rows = [row()];
      var failCreate = true, creates = 0;
      final api = ApiService(
          tokens: MemorySession()
            ..id = 69
            ..token = 'mock',
          client: MockClient((request) async {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            if (request.url.path.endsWith('list_work_result')) {
              return http.Response(jsonEncode({'ret': 1, 'results': rows}), 200,
                  headers: {'content-type': 'application/json; charset=utf-8'});
            }
            if (request.url.path.endsWith('delete_work_result_manual')) {
              rows = [];
              return http.Response('{"ret":1}', 200);
            }
            if (failCreate) {
              throw http.ClientException('disconnect after delete');
            }
            creates++;
            rows = [
              {
                ...body,
                'result_id': 2069,
                'actual_start_time': body['start_time'],
                'actual_end_time': body['end_time']
              }
            ];
            return http.Response('{"ret":1,"result_id":2069}', 200);
          }));
      final service = KioskResultSync(api, store: store);
      await service.sync(reading(), workActive: false);
      expect(rows, isEmpty);
      expect(await service.hasPending(69), isTrue);
      failCreate = false;
      expect(await service.recoverPending(69), contains('복구·대조 완료'));
      expect(creates, 1);
      expect(rows.length, 1);
      expect(await service.hasPending(69), isFalse);
      expect(await store.read(KioskResultSync.backupKey), isNotNull);
    }

    // 3. External edit on server -> keeps pending lock and backup intact without overwriting.
    {
      final store = MemoryStore();
      var rows = [row()];
      var deleted = false;
      final api = ApiService(
          tokens: MemorySession()
            ..id = 69
            ..token = 'mock',
          client: MockClient((request) async {
            if (request.url.path.endsWith('list_work_result')) {
              return http.Response(jsonEncode({'ret': 1, 'results': rows}), 200,
                  headers: {'content-type': 'application/json; charset=utf-8'});
            }
            if (!deleted) {
              deleted = true;
              rows = [
                {...row(), 'work_minutes': 99}
              ];
              throw http.ClientException('disconnect');
            }
            fail('must not write when server record differs');
          }));
      final service = KioskResultSync(api, store: store);
      await service.sync(reading(), workActive: false);
      expect(await service.recoverPending(69), contains('자동 복구하지 않았습니다'));
      expect(await service.hasPending(69), isTrue);
    }
  });
}
