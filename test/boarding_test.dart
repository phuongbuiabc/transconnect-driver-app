import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:transconnect_driver_app/core/network/api_client.dart';
import 'package:transconnect_driver_app/core/session/session_client.dart';
import 'package:transconnect_driver_app/features/boarding/data/boarding_repository.dart';
import 'package:transconnect_driver_app/features/boarding/models/manifest.dart';
import 'package:transconnect_driver_app/features/boarding/presentation/controllers/boarding_controller.dart';
import 'package:transconnect_driver_app/features/boarding/presentation/screens/boarding_screen.dart';
import 'package:transconnect_driver_app/shared/theme/app_theme.dart';
import 'helpers/memory_token_store.dart';

Map<String, Object?> ticket(
  String code,
  String seat, {
  String status = 'NotBoarded',
}) => {
  'ticketCode': code,
  'qrPayload': 'VG1.$code.0123456789abcdef0123',
  'seatLabel': seat,
  'bookingCode': 'BK$code',
  'channel': 'VieGo',
  'fromSequence': 1,
  'toSequence': 3,
  'fromName': 'Bến A',
  'toName': 'Bến C',
  'contactName': 'Khách $seat',
  'contactPhone': '0912345678',
  'boardingStatus': status,
};

Map<String, Object?> manifest(List<Map<String, Object?>> tickets) => {
  'tripId': 'trip-1',
  'departureAt': '2026-12-01T01:00:00Z',
  'routeName': 'A - C',
  'vehiclePlate': '29B-123.45',
  'generatedAt': '2026-12-01T00:00:00Z',
  'stops': [
    {
      'sequence': 1,
      'locationId': 'l1',
      'name': 'Bến A',
      'addressDetail': '',
      'allowPickup': true,
      'allowDropoff': false,
      'plannedAt': '2026-12-01T01:00:00Z',
    },
  ],
  'tickets': tickets,
};

http.Response ok(Object? data) => http.Response(
  jsonEncode({'succeeded': true, 'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<SessionClient> session(
  Future<http.Response> Function(http.Request) respond,
) async {
  final value = SessionClient(
    transport: ApiClient(
      baseUrl: 'https://example.test',
      client: MockClient(respond),
    ),
    store: MemoryStore()
      ..value = jsonEncode({
        'accountGroup': 'Operator',
        'accessToken': 'fixture',
        'refreshToken': 'fixture',
      }),
    accountGroup: 'Operator',
  );
  await value.restore();
  return value;
}

void main() {
  test('boarded count includes alighted tickets only', () {
    final m = Manifest.fromJson(
      manifest([
        ticket('T1', 'A01', status: 'Boarded'),
        ticket('T2', 'A02', status: 'Alighted'),
        ticket('T3', 'A03'),
        ticket('T4', 'A04', status: 'NoShow'),
      ]),
    );
    expect(m.boardedCount, 2);
  });

  test('transitions and lookup mirror the backend rules', () {
    expect(nextStatus(actionBoard, 'NotBoarded'), 'Boarded');
    expect(nextStatus(actionBoard, 'NoShow'), 'Boarded');
    expect(nextStatus(actionBoard, 'Boarded'), isNull);
    expect(nextStatus(actionAlight, 'NotBoarded'), isNull);
    expect(nextStatus(actionAlight, 'Boarded'), 'Alighted');
    expect(nextStatus(actionNoShow, 'Boarded'), isNull);
    final list = [ManifestTicket.fromJson(ticket('T1', 'A01'))];
    expect(findTicket(list, 'VG1.T1.0123456789abcdef0123')?.seatLabel, 'A01');
    expect(findTicket(list, 'VG1.T1.0123456789abcdef0124'), isNull);
    expect(findTicket(list, ' t1 ')?.seatLabel, 'A01');
    expect(
      newCheckId(),
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
  });

  test(
    'scans offline are kept, resent with the same checkId and survive restart',
    () async {
      var online = true;
      final sent = <List<dynamic>>[];
      final api = await session((request) async {
        if (!online) throw http.ClientException('offline');
        if (request.url.path.endsWith('/manifest')) {
          return ok(manifest([ticket('T1', 'A01'), ticket('T2', 'A02')]));
        }
        final checks = (jsonDecode(request.body) as Map)['checks'] as List;
        sent.add(checks);
        return ok([
          for (final c in checks)
            {
              'checkId': c['checkId'],
              'ticketCode': 'T1',
              'seatLabel': 'A01',
              'result': 'Applied',
              'boardingStatus': 'Boarded',
            },
        ]);
      });
      addTearDown(api.dispose);
      final store = MemoryBoardingStore();
      final c = BoardingController(BoardingRepository(api), store, 'trip-1');
      addTearDown(c.dispose);
      await c.open();
      expect(c.manifest!.tickets, hasLength(2));

      online = false;
      final r = await c.scan('VG1.T1.0123456789abcdef0123', actionBoard);
      await Future<void>.delayed(Duration.zero);
      expect(r.result, 'Applied');
      expect(c.offline, isTrue);
      expect(c.pending, hasLength(1));
      expect((await c.scan('T1', actionBoard)).result, 'AlreadyDone');
      expect((await c.scan('T9', actionBoard)).result, 'Invalid');
      expect(c.pending, hasLength(1));

      // Mở lại khi vẫn mất mạng: dùng bản lưu, giữ hàng chờ.
      final again = BoardingController(
        BoardingRepository(api),
        store,
        'trip-1',
      );
      addTearDown(again.dispose);
      await again.open();
      expect(again.manifest!.tickets.first.boardingStatus, 'Boarded');
      expect(again.pending.single.checkId, c.pending.single.checkId);

      online = true;
      await again.refresh();
      expect(sent.single.single['checkId'], c.pending.single.checkId);
      expect(again.pending, isEmpty);
      expect(again.offline, isFalse);
      expect(store.values.containsKey('pending:trip-1'), isFalse);
    },
  );

  test('ended trip (404) clears the stored manifest', () async {
    var ended = false;
    final api = await session((request) async {
      if (ended) {
        return http.Response(
          jsonEncode({'succeeded': false, 'message': 'Không tìm thấy.'}),
          404,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return ok(manifest([ticket('T1', 'A01')]));
    });
    addTearDown(api.dispose);
    final store = MemoryBoardingStore();
    final c = BoardingController(BoardingRepository(api), store, 'trip-1');
    addTearDown(c.dispose);
    await c.open();
    expect(store.values.containsKey('manifest:trip-1'), isTrue);
    ended = true;
    await c.refresh();
    expect(c.ended, isTrue);
    expect(c.manifest, isNull);
    expect(store.values, isEmpty);
  });

  testWidgets('boarding screen marks a typed ticket and fits a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = await session((request) async {
      if (request.url.path.endsWith('/manifest')) {
        return ok(manifest([ticket('T1', 'A01'), ticket('T2', 'A02')]));
      }
      final checks = (jsonDecode(request.body) as Map)['checks'] as List;
      return ok([
        for (final c in checks)
          {
            'checkId': c['checkId'],
            'ticketCode': 'T2',
            'result': 'Applied',
            'boardingStatus': 'Boarded',
          },
      ]);
    });
    addTearDown(api.dispose);
    final c = BoardingController(
      BoardingRepository(api),
      MemoryBoardingStore(),
      'trip-1',
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: BoardingScreen(controller: c, canScanWithCamera: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 vé'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 't2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Ghế A02 · Khách A02'), findsOneWidget);
    expect(find.text('Đã lên xe: 1'), findsOneWidget);
    expect(c.pending, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
