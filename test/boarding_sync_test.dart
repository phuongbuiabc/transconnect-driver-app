import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:transconnect_driver_app/app/session/driver_controller.dart';
import 'package:transconnect_driver_app/core/network/api_client.dart';
import 'package:transconnect_driver_app/core/session/session_client.dart';
import 'package:transconnect_driver_app/features/boarding/data/boarding_repository.dart';
import 'package:transconnect_driver_app/features/boarding/models/manifest.dart';
import 'package:transconnect_driver_app/features/boarding/presentation/controllers/boarding_sync.dart';
import 'helpers/memory_token_store.dart';

// RECON-01 — vé soát lúc mất sóng tự gửi khi có mạng (TC-SYNC trong trip-reconciliation-spec).

const retry = Duration(milliseconds: 20);

http.Response json(Object? data, [int status = 200]) => http.Response(
  jsonEncode(
    status == 200
        ? {'succeeded': true, 'data': data}
        : {'succeeded': false, 'message': data},
  ),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Object? manifestJson() => {
  'tripId': 'trip-1',
  'departureAt': '2026-12-01T01:00:00Z',
  'routeName': 'A - C',
  'vehiclePlate': '29B-123.45',
  'generatedAt': '2026-12-01T00:00:00Z',
  'stops': <Object?>[],
  'tickets': [
    for (final n in ['1', '2', '3'])
      {
        'ticketCode': 'T$n',
        'qrPayload': 'VG1.T$n.0123456789abcdef0123',
        'seatLabel': 'A0$n',
        'bookingCode': 'BKT$n',
        'channel': 'VieGo',
        'fromSequence': 1,
        'toSequence': 3,
        'fromName': 'Bến A',
        'toName': 'Bến C',
        'contactName': 'Khách $n',
        'contactPhone': '0912345678',
        'boardingStatus': 'NotBoarded',
      },
  ],
};

/// Máy chủ giả: ghi mọi lần quét nhận được; `online`/`status` điều khiển mạng và mã trả về.
class FakeServer {
  bool online = true;
  int status = 200, attempts = 0;
  final received = <Map<String, dynamic>>[];

  Future<http.Response> call(http.Request r) async {
    if (r.url.path.endsWith('/checks')) attempts++;
    if (!online) throw http.ClientException('offline');
    if (r.url.path.endsWith('/manifest')) return json(manifestJson());
    if (r.url.path.endsWith('/checks')) {
      if (status != 200) return json('Bạn không thuộc tổ lái.', status);
      final checks = (jsonDecode(r.body) as Map)['checks'] as List;
      received.addAll(checks.cast<Map<String, dynamic>>());
      return json([
        for (final c in checks)
          {
            'checkId': c['checkId'],
            'ticketCode': c['code'],
            'result': 'Applied',
            'boardingStatus': 'Boarded',
          },
      ]);
    }
    return json('Không có trong test.', 404);
  }

  List<String> get codes => [for (final c in received) c['code'] as String];
}

final token = jsonEncode({
  'accountGroup': 'Operator',
  'accessToken': 'fixture',
  'refreshToken': 'fixture',
});

Future<SessionClient> signedIn(FakeServer server) async {
  final value = SessionClient(
    transport: ApiClient(
      baseUrl: 'https://example.test',
      client: MockClient(server.call),
    ),
    store: MemoryStore()..value = token,
    accountGroup: 'Operator',
  );
  await value.restore();
  addTearDown(value.dispose);
  return value;
}

Future<void> until(bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(done(), isTrue, reason: 'Chờ 1 giây vẫn chưa xong.');
}

Future<void> pause() => Future<void>.delayed(retry * 6);

void main() {
  late FakeServer server;
  late MemoryBoardingStore store;
  setUp(() {
    server = FakeServer();
    store = MemoryBoardingStore();
  });

  Future<BoardingSync> start(SessionClient session) async {
    final sync = BoardingSync(
      BoardingRepository(session),
      store,
      retryEvery: retry,
    );
    addTearDown(sync.dispose);
    return sync;
  }

  test('TC-SYNC-001 three offline checks are sent once, untouched', () async {
    final sync = await start(await signedIn(server));
    final c = sync.open('trip-1');
    await c.open();
    server.online = false;
    for (final code in ['T1', 'T2', 'T3']) {
      expect((await c.scan(code, actionBoard)).result, 'Applied');
    }
    await pause();
    expect(c.offline, isTrue);
    expect(c.pending, hasLength(3));
    final ids = c.pending.map((p) => p.checkId).toList();

    server.online = true;
    await until(() => c.pending.isEmpty);
    await pause();
    expect(server.codes, ['T1', 'T2', 'T3']);
    expect(server.received.map((r) => r['checkId']), ids);
    expect(c.offline, isFalse);
    expect(store.values.containsKey('pending:trip-1'), isFalse);
  });

  test('TC-SYNC-002 leaving the screen does not stop resending', () async {
    final sync = await start(await signedIn(server));
    final c = sync.open('trip-1');
    await c.open();
    server.online = false;
    await c.scan('T1', actionBoard);
    sync.close('trip-1');
    await pause();
    expect(server.received, isEmpty);

    // Mở lại màn hình khi chưa gửi xong: cùng một hàng chờ, không gửi trùng.
    final again = sync.open('trip-1');
    await again.scan('T2', actionBoard);
    sync.close('trip-1');
    server.online = true;
    await until(() => server.received.length == 2);
    await pause();
    expect(server.codes, ['T1', 'T2']);
    expect(store.values.containsKey('pending:trip-1'), isFalse);
  });

  test('TC-SYNC-003 checks left by a closed app are sent on restart', () async {
    final first = await start(await signedIn(server));
    final c = first.open('trip-1');
    await c.open();
    server.online = false;
    await c.scan('T1', actionBoard);
    await pause();
    first.dispose();
    await pause(); // để lần gửi đang dở của app cũ kết thúc

    server.online = true;
    final api = DriverController(
      baseUrl: 'https://example.test',
      client: MockClient(server.call),
      store: MemoryStore()..value = token,
      boardingStore: store,
    );
    addTearDown(api.dispose);
    // Tải hồ sơ lỗi cũng không được chặn việc gửi bù.
    await api.restore().catchError((Object _) {});
    await until(() => server.received.isNotEmpty);
    expect(server.codes, ['T1']);
  });

  test('TC-SYNC-004 a refusal stops retrying and keeps the checks', () async {
    final sync = await start(await signedIn(server));
    final c = sync.open('trip-1');
    await c.open();
    server.status = 403;
    await c.scan('T1', actionBoard);
    await until(() => c.error != null);
    final attempts = server.attempts;
    await pause();
    expect(server.attempts, attempts);
    expect(c.pending, hasLength(1));
    expect(c.error, contains('tổ lái'));
    expect(store.values.containsKey('pending:trip-1'), isTrue);

    // Máy chủ lỗi tạm thời (5xx) thì vẫn thử lại.
    server.status = 503;
    await c.refresh();
    final before = server.attempts;
    await until(() => server.attempts > before);
    server.status = 200;
    await until(() => c.pending.isEmpty);
    expect(c.error, isNull);
  });

  test('TC-SYNC-005 signing out stops resending', () async {
    final session = await signedIn(server);
    final sync = await start(session);
    final c = sync.open('trip-1');
    await c.open();
    server.online = false;
    await c.scan('T1', actionBoard);
    sync.close('trip-1');
    // Chờ lần gửi đầu thất bại để hẹn giờ gửi lại đã được đặt.
    await until(() => server.attempts > 0 && c.offline);
    await session.clear();
    final attempts = server.attempts;
    server.online = true;
    await pause();
    expect(server.attempts, attempts);
    expect(server.received, isEmpty);
  });
}
