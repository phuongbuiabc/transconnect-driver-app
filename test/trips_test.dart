import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:transconnect_driver_app/core/network/api_client.dart';
import 'package:transconnect_driver_app/core/session/session_client.dart';
import 'package:transconnect_driver_app/features/trips/data/trips_repository.dart';
import 'package:transconnect_driver_app/features/trips/models/trip.dart';
import 'package:transconnect_driver_app/features/trips/presentation/controllers/trips_controller.dart';
import 'package:transconnect_driver_app/features/trips/presentation/screens/trip_detail_screen.dart';
import 'package:transconnect_driver_app/features/trips/presentation/screens/trips_section.dart';
import 'package:transconnect_driver_app/shared/theme/app_theme.dart';
import 'helpers/memory_token_store.dart';

Map<String, Object?> tripJson({
  String id = 'trip-1',
  String status = 'Scheduled',
  String role = 'Primary',
  Object? order,
  String departureAt = '2026-12-01T01:00:00',
  int version = 1,
  int? boardedCount,
  String? reasonRequiredBefore,
}) => {
  'id': id,
  'routeCode': 'HN-HP',
  'routeName': 'Hà Nội - Hải Phòng',
  'serviceDate': '2026-12-01',
  'departureAt': departureAt,
  'plannedArrivalAt': '2026-12-01T03:30:00Z',
  'status': status,
  'delayMinutes': 0,
  'vehiclePlate': '29B-123.45',
  'myRole': role,
  'organizationName': 'Nhà xe minh họa',
  'crew': [
    {'driverId': 'd1', 'name': 'Tài xế A', 'role': role},
  ],
  'order': order,
  'stops': [
    {
      'sequence': 1,
      'name': 'Bến xe minh họa',
      'addressDetail': 'Địa chỉ công cộng',
      'allowPickup': true,
      'allowDropoff': false,
      'plannedAt': '2026-12-01T01:00:00Z',
    },
  ],
  'version': version,
  'boardedCount': boardedCount,
  'reasonRequiredBefore': reasonRequiredBefore,
};

final orderJson = {
  'id': 'order-1',
  'number': 'LVC-2026-ABCDEF-000001',
  'status': 'Issued',
  'chainValid': true,
  'version': 1,
  'notice': 'Bản mô phỏng',
  'events': [
    {
      'sequence': 1,
      'action': 'Issued',
      'actorKind': 'Organization',
      'hash': 'abc',
      'occurredAt': '2026-11-30T10:00:00Z',
    },
  ],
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
  test('UTC times without suffix are shown in Vietnam time', () {
    final t = Trip.fromJson(tripJson());
    expect(vietnamTime(t.departureAt), '08:00');
    expect(vietnamDateTime(parseUtc('2026-11-30T17:05:00Z')), '01/12 00:05');
  });

  test('departure blockers mirror backend rules', () {
    final issued = Trip.fromJson(tripJson(order: {'status': 'Issued'}));
    final early = DateTime.utc(2026, 11, 30, 23, 0);
    expect(issued.departBlockers(early), [
      'Bạn cần nhận lệnh vận chuyển trước.',
      'Chỉ xuất bến sớm nhất 60 phút trước giờ chạy.',
    ]);
    final ready = Trip.fromJson(tripJson(order: {'status': 'Acknowledged'}));
    expect(ready.departBlockers(DateTime.utc(2026, 12, 1, 0, 30)), isEmpty);
    final departed = Trip.fromJson(tripJson(status: 'Departed'));
    expect(departed.departBlockers(early), isEmpty);
  });

  test('passenger count is optional and limited to 0-100', () {
    expect(parsePassengerCount(''), (valid: true, count: null));
    expect(parsePassengerCount(' 18 '), (valid: true, count: 18));
    expect(parsePassengerCount('100'), (valid: true, count: 100));
    expect(parsePassengerCount('101').valid, false);
    expect(parsePassengerCount('-1').valid, false);
    expect(parsePassengerCount('2.5').valid, false);
  });

  test('passenger count suggestion uses the larger boarded count', () {
    expect(suggestedPassengerText(null, null), '');
    expect(suggestedPassengerText(0, 0), '');
    expect(suggestedPassengerText(12, null), '12');
    expect(suggestedPassengerText(12, 15), '15');
    expect(suggestedPassengerText(15, 3), '15');
    expect(suggestedPassengerText(120, null), '');
    expect(Trip.fromJson(tripJson(boardedCount: 7)).boardedCount, 7);
    expect(Trip.fromJson(tripJson()).boardedCount, isNull);
  });

  testWidgets('depart dialog is prefilled from boarded tickets and editable', (
    tester,
  ) async {
    Map<String, dynamic>? body;
    final api = await session((r) async {
      if (r.method == 'POST') {
        body = jsonDecode(r.body) as Map<String, dynamic>;
        return ok(tripJson(status: 'Departed'));
      }
      if (r.url.path.endsWith('/transport-order')) {
        return ok({...orderJson, 'status': 'Acknowledged'});
      }
      return ok(tripJson(order: {'status': 'Acknowledged'}, boardedCount: 3));
    });
    final c = TripsController(
      TripsRepository(api),
      now: () => DateTime.utc(2026, 12, 1, 0, 30),
    );
    addTearDown(c.dispose);
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: TripDetailScreen(
          controller: c,
          tripId: 'trip-1',
          localBoardedCount: (_) async => 5,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Xuất bến'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Gợi ý từ 5 vé'), findsOneWidget);
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).controller!.text, '5');
    await tester.enterText(field, '6');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Xác nhận'));
    await tester.pumpAndSettle();
    expect(body?['passengerCount'], 6);
  });

  testWidgets(
    'TC-DLG-001 passenger field label stays clear of the text above',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = await session((r) async {
        if (r.url.path.endsWith('/transport-order')) {
          return ok({...orderJson, 'status': 'Acknowledged'});
        }
        return ok(tripJson(order: {'status': 'Acknowledged'}, boardedCount: 3));
      });
      final c = TripsController(
        TripsRepository(api),
        now: () => DateTime.utc(2026, 12, 1, 0, 30),
      );
      addTearDown(c.dispose);
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: TripDetailScreen(controller: c, tripId: 'trip-1'),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.widgetWithText(FilledButton, 'Xuất bến');
      await tester.scrollUntilVisible(
        button,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      final hint = tester.getRect(find.textContaining('Gợi ý từ 3 vé'));
      final label = tester.getRect(find.textContaining('Số khách thực tế'));
      expect(label.top, greaterThanOrEqualTo(hint.bottom));
      expect(tester.takeException(), isNull);
    },
  );

  for (final early in [true, false]) {
    testWidgets('TC-EARLY driver ends a trip, early: $early', (tester) async {
      Map<String, dynamic>? body;
      final api = await session((r) async {
        if (r.method == 'POST') {
          body = jsonDecode(r.body) as Map<String, dynamic>;
          return ok(tripJson(status: 'Completed'));
        }
        if (r.url.path.endsWith('/transport-order')) return ok(null);
        return ok(
          tripJson(
            status: 'Departed',
            reasonRequiredBefore: '2026-12-01T02:15:00',
          ),
        );
      });
      final c = TripsController(
        TripsRepository(api),
        now: () => DateTime.utc(2026, 12, 1, early ? 1 : 3),
      );
      addTearDown(c.dispose);
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: TripDetailScreen(controller: c, tripId: 'trip-1'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Kết thúc chuyến'));
      await tester.pumpAndSettle();
      final confirm = find.widgetWithText(FilledButton, 'Xác nhận');
      if (early) {
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        final reason = find.widgetWithText(TextField, 'Lý do kết thúc sớm');
        await tester.enterText(reason, '   ');
        await tester.pump();
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.enterText(reason, ' Xe hỏng ');
        await tester.pump();
      } else {
        expect(find.text('Lý do kết thúc sớm'), findsNothing);
      }
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(body, isNotNull);
      expect(body!['reason'], early ? 'Xe hỏng' : isNull);
      expect(tester.takeException(), isNull);
    });
  }

  test('depart sends the passenger count to the backend', () async {
    Map<String, dynamic>? body;
    final api = await session((r) async {
      if (r.method == 'POST') {
        body = jsonDecode(r.body) as Map<String, dynamic>;
        return ok(tripJson(status: 'Departed'));
      }
      if (r.url.path.endsWith('/transport-order')) return ok(null);
      return ok(tripJson());
    });
    final c = TripsController(TripsRepository(api));
    addTearDown(c.dispose);
    addTearDown(api.dispose);
    await c.open('trip-1');
    expect(await c.depart(passengerCount: 20), true);
    expect(body?['passengerCount'], 20);
  });

  test('list asks for yesterday to +14 days in Vietnam dates', () async {
    Uri? asked;
    final api = await session((r) async {
      asked = r.url;
      return ok([tripJson()]);
    });
    final c = TripsController(
      TripsRepository(api),
      now: () => DateTime.utc(2026, 11, 30, 18), // 01/12 01:00 giờ VN
    );
    addTearDown(c.dispose);
    addTearDown(api.dispose);
    await c.load();
    expect(asked!.queryParameters['from'], '2026-11-30');
    expect(asked!.queryParameters['to'], '2026-12-15');
    expect(c.upcoming?.id, 'trip-1');
  });

  test('acknowledge sends the order version and reloads the trip', () async {
    final calls = <String>[];
    var acknowledged = false;
    final api = await session((r) async {
      calls.add('${r.method} ${r.url.path}');
      if (r.url.path.endsWith('/acknowledge')) {
        expect(jsonDecode(r.body), {'version': 1});
        acknowledged = true;
        return ok({...orderJson, 'status': 'Acknowledged', 'version': 2});
      }
      if (r.url.path.endsWith('/transport-order')) {
        return ok(
          acknowledged
              ? {...orderJson, 'status': 'Acknowledged', 'version': 2}
              : orderJson,
        );
      }
      return ok(tripJson());
    });
    final c = TripsController(TripsRepository(api));
    addTearDown(c.dispose);
    addTearDown(api.dispose);
    await c.open('trip-1');
    expect(c.order!.status, 'Issued');
    expect(await c.acknowledge(), true);
    expect(c.order!.status, 'Acknowledged');
    expect(c.busy, false);
    expect(
      calls,
      contains('POST /drivers/me/trips/trip-1/transport-order/acknowledge'),
    );
  });

  test('a rejected action keeps the trip and shows the error', () async {
    final api = await session((r) async {
      if (r.method == 'POST') {
        return http.Response(
          jsonEncode({
            'succeeded': false,
            'message': 'Chỉ tài xế chính được xuất bến.',
            'errorCode': 'FORBIDDEN',
          }),
          403,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (r.url.path.endsWith('/transport-order')) return ok(null);
      return ok(tripJson(role: 'Secondary'));
    });
    final c = TripsController(TripsRepository(api));
    addTearDown(c.dispose);
    addTearDown(api.dispose);
    await c.open('trip-1');
    expect(c.order, isNull);
    expect(await c.depart(), false);
    expect(c.trip, isNotNull);
    expect(c.error, contains('tài xế chính'));
    expect(c.busy, false);
  });

  test('logout discards a pending trip list', () async {
    final pending = Completer<http.Response>();
    final api = await session((_) => pending.future);
    final c = TripsController(TripsRepository(api));
    addTearDown(c.dispose);
    addTearDown(api.dispose);
    final loading = c.load();
    await api.clear();
    pending.complete(ok([tripJson()]));
    await loading;
    expect(c.trips, isEmpty);
    expect(c.loading, false);
  });

  for (final width in [360.0, 800.0]) {
    testWidgets('upcoming trip card fits width $width at enlarged text', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = await session(
        (_) async => ok([
          tripJson(order: {'status': 'Issued', 'number': 'LVC'}),
          tripJson(id: 'trip-2', role: 'Secondary'),
        ]),
      );
      final c = TripsController(TripsRepository(api));
      addTearDown(c.dispose);
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [TripsSection(controller: c)],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chuyến sắp tới'), findsOneWidget);
      expect(find.text('Mở chuyến'), findsOneWidget);
      expect(find.textContaining('bạn cần nhận lệnh'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
