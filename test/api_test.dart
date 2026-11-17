import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:transconnect_driver_app/app/session/driver_controller.dart';
import 'package:transconnect_driver_app/core/network/json.dart';
import 'package:transconnect_driver_app/core/errors/api_exception.dart';
import 'helpers/memory_token_store.dart';

Json session(String token) => {
  'accessToken': token,
  'refreshToken': 'refresh-' + token,
  'accountGroup': 'Operator',
  'emailVerified': true,
  'email': 'driver@example.test',
  'fullName': 'Tài xế',
};
http.Response ok(Json data) => http.Response(
  jsonEncode({'succeeded': true, 'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
http.Response okList(List<Object?> data) => http.Response(
  jsonEncode({'succeeded': true, 'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
http.Response failure(int status) => http.Response(
  jsonEncode({'succeeded': false, 'message': 'Failure'}),
  status,
);
void main() {
  test('simultaneous unauthorized requests rotate refresh once', () async {
    final store = MemoryStore()..value = jsonEncode(session('old'));
    var refreshes = 0;
    final gate = Completer<void>();
    final api = DriverController(
      baseUrl: 'https://example.test',
      store: store,
      client: MockClient((r) async {
        if (r.url.path == '/auth/me') return ok(session('old'));
        if (r.url.path == '/drivers/me') return failure(404);
        if (r.url.path == '/auth/refresh') {
          refreshes++;
          await gate.future;
          return ok(session('new'));
        }
        return r.headers['Authorization'] == 'Bearer old'
            ? failure(401)
            : ok({'value': true});
      }),
    );
    addTearDown(api.dispose);
    await api.restore();
    final a = api.session.request('GET', 'protected', decode: decodeObject);
    final b = api.session.request('GET', 'protected', decode: decodeObject);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    gate.complete();
    await Future.wait([a, b]);
    expect(refreshes, 1);
    expect(jsonDecode(store.value!)['refreshToken'], 'refresh-new');
  });
  test('logout refreshes expired access and revokes rotated refresh', () async {
    final store = MemoryStore()..value = jsonEncode(session('old'));
    final revoked = <String>[];
    final api = DriverController(
      baseUrl: 'https://example.test',
      store: store,
      client: MockClient((r) async {
        if (r.url.path == '/auth/me') return ok(session('old'));
        if (r.url.path == '/drivers/me') return failure(404);
        if (r.url.path == '/auth/refresh') return ok(session('new'));
        if (r.url.path == '/auth/logout') {
          if (r.headers['Authorization'] == 'Bearer old') return failure(401);
          revoked.add(jsonDecode(r.body)['refreshToken'] as String);
          return ok({});
        }
        return failure(500);
      }),
    );
    addTearDown(api.dispose);
    await api.restore();
    await api.logout();
    expect(revoked, ['refresh-new']);
    expect(store.value, isNull);
    expect(api.signedIn, isFalse);
  });
  test('missing driver is distinct from failed driver load', () async {
    for (final status in [404, 500]) {
      final store = MemoryStore()..value = jsonEncode(session('old'));
      final api = DriverController(
        baseUrl: 'https://example.test',
        store: store,
        client: MockClient(
          (r) async =>
              r.url.path == '/auth/me' ? ok(session('old')) : failure(status),
        ),
      );
      if (status == 404) {
        await api.restore();
        expect(api.profileLoaded, isTrue);
        expect(api.driver, isNull);
      } else {
        await expectLater(api.restore(), throwsA(isA<ApiException>()));
        expect(api.profileLoaded, isFalse);
      }
      api.dispose();
    }
  });
  test('late refresh cannot restore a cleared session', () async {
    final store = MemoryStore()..value = jsonEncode(session('old'));
    final gate = Completer<void>();
    final entered = Completer<void>();
    final api = DriverController(
      baseUrl: 'https://example.test',
      store: store,
      client: MockClient((r) async {
        if (r.url.path == '/auth/me') return ok(session('old'));
        if (r.url.path == '/drivers/me') return failure(404);
        if (r.url.path == '/auth/refresh') {
          entered.complete();
          await gate.future;
          return ok(session('new'));
        }
        return failure(401);
      }),
    );
    addTearDown(api.dispose);
    await api.restore();
    final request = api.session.request(
      'GET',
      'protected',
      decode: decodeObject,
    );
    final assertion = expectLater(request, throwsA(isA<ApiException>()));
    await entered.future;
    await api.clear();
    gate.complete();
    await assertion;
    expect(api.signedIn, isFalse);
    expect(store.value, isNull);
  });
  test('approved driver is guided from invitation to collaboration', () async {
    final store = MemoryStore()..value = jsonEncode(session('old'));
    final posts = <String>[];
    var accepted = false;
    final future = DateTime.now()
        .add(const Duration(days: 1))
        .toIso8601String();
    final api = DriverController(
      baseUrl: 'https://example.test',
      store: store,
      client: MockClient((r) async {
        final path = r.url.path;
        if (path == '/auth/me') return ok(session('old'));
        if (path == '/drivers/me') {
          return ok({
            'id': 'd1',
            'fullName': 'Tài xế',
            'reviewStatus': 'Approved',
          });
        }
        if (path == '/drivers/me/collaborations') {
          return okList([
            if (accepted)
              {
                'id': 'e1',
                'organizationId': 'o1',
                'organizationName': 'Nhà xe A',
                'expiresAt': future,
                'acceptedAt': '2026-11-10T00:00:00Z',
              },
          ]);
        }
        if (path == '/operator/invitations') {
          return okList([
            {
              'id': 'i1',
              'organizationId': 'o1',
              'organizationName': 'Nhà xe A',
              'role': 'Driver',
              'email': 'driver@example.test',
              'expiresAt': future,
              'acceptedAt': accepted ? '2026-11-10T00:00:00Z' : null,
            },
          ]);
        }
        if (r.method == 'POST') {
          posts.add(path);
          accepted = true;
          return ok({'id': 'e1', 'organizationId': 'o1'});
        }
        return okList([]);
      }),
    );
    addTearDown(api.dispose);
    await api.restore();
    expect(api.stage, DriverStage.awaitingInvitation);
    expect(api.foundation.openInvitationCount, 1);
    await api.foundation.acceptInvitation('d1', 'i1');
    expect(posts, ['/drivers/invitations/i1/accept']);
    expect(api.stage, DriverStage.collaborating);
    expect(api.foundation.openInvitationCount, 0);
  });
}
