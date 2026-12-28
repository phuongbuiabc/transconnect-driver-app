import '../../../core/network/json.dart';
import '../../../core/session/session_client.dart';
import '../models/trip.dart';

/// Chuyến được phân công cho tài khoản đang đăng nhập (`drivers/me/trips`).
class TripsRepository {
  final SessionClient session;
  TripsRepository(this.session);

  Future<List<Trip>> list(String from, String to) => session.request(
    'GET',
    'drivers/me/trips?from=$from&to=$to',
    decode: (v) => decodeList(v, Trip.fromJson),
  );
  Future<Trip> get(String id) =>
      session.request('GET', 'drivers/me/trips/$id', decode: Trip.fromJson);
  Future<TransportOrder?> order(String id) => session.request(
    'GET',
    'drivers/me/trips/$id/transport-order',
    decode: (v) => v == null ? null : TransportOrder.fromJson(v),
  );
  Future<TransportOrder> acknowledge(String tripId, TransportOrder order) =>
      session.request(
        'POST',
        'drivers/me/trips/$tripId/transport-order/acknowledge',
        body: {'version': order.version},
        decode: TransportOrder.fromJson,
      );
  Future<Trip> delay(Trip trip, int minutes, String reason) => session.request(
    'POST',
    'drivers/me/trips/${trip.id}/delay',
    body: {'delayMinutes': minutes, 'reason': reason, 'version': trip.version},
    decode: Trip.fromJson,
  );
  Future<Trip> action(Trip trip, String action, {int? passengerCount}) =>
      session.request(
        'POST',
        'drivers/me/trips/${trip.id}/$action',
        body: {
          'reason': null,
          'passengerCount': passengerCount,
          'version': trip.version,
        },
        decode: Trip.fromJson,
      );
}
