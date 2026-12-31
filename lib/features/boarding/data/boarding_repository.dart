import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../../core/network/json.dart';
import '../../../core/session/session_client.dart';
import '../models/manifest.dart';

class CheckResult {
  final String checkId, result;
  final String? ticketCode, boardingStatus;
  CheckResult.fromJson(Object? value)
    : checkId = requiredString(decodeObject(value), 'checkId'),
      result = requiredString(decodeObject(value), 'result'),
      ticketCode = decodeObject(value)['ticketCode'] as String?,
      boardingStatus = decodeObject(value)['boardingStatus'] as String?;
}

/// API tổ lái: tải danh sách vé, gửi các lần quét (tối đa 500 mỗi lần).
class BoardingRepository {
  static const maxPerSync = 500;
  final SessionClient session;
  BoardingRepository(this.session);

  Future<Manifest> manifest(String tripId) => session.request(
    'GET',
    'drivers/me/trips/${Uri.encodeComponent(tripId)}/manifest',
    decode: Manifest.fromJson,
  );

  Future<List<CheckResult>> sync(String tripId, List<PendingCheck> checks) =>
      session.request(
        'POST',
        'drivers/me/trips/${Uri.encodeComponent(tripId)}/checks',
        body: {
          'checks': [for (final c in checks) c.toJson()],
        },
        decode: (v) => decodeList(v, CheckResult.fromJson),
      );
}

/// Lưu danh sách vé + lần quét chờ gửi trên thiết bị để soát khi mất sóng.
/// Có tên và SĐT khách nên dùng kho mã hóa; xóa hết khi đăng xuất.
abstract class BoardingStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);

  /// Các chuyến còn lần quét chưa gửi.
  Future<List<String>> tripsWithPending();
  Future<void> clearAll();
}

const _pendingKey = 'pending:';

List<String> _pendingTrips(Iterable<String> keys) => [
  for (final k in keys)
    if (k.startsWith(_pendingKey)) k.substring(_pendingKey.length),
];

class SecureBoardingStore implements BoardingStore {
  static const prefix = 'boarding:';
  final FlutterSecureStorage storage;
  SecureBoardingStore([this.storage = const FlutterSecureStorage()]);
  @override
  Future<String?> read(String key) => storage.read(key: prefix + key);
  @override
  Future<void> write(String key, String value) =>
      storage.write(key: prefix + key, value: value);
  @override
  Future<void> delete(String key) => storage.delete(key: prefix + key);
  @override
  Future<List<String>> tripsWithPending() async => _pendingTrips(
    (await storage.readAll()).keys
        .where((k) => k.startsWith(prefix))
        .map((k) => k.substring(prefix.length)),
  );
  @override
  Future<void> clearAll() async {
    final all = await storage.readAll();
    for (final key in all.keys.where((k) => k.startsWith(prefix))) {
      await storage.delete(key: key);
    }
  }
}

class MemoryBoardingStore implements BoardingStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
  @override
  Future<List<String>> tripsWithPending() async => _pendingTrips(values.keys);
  @override
  Future<void> clearAll() async => values.clear();
}

/// Bản lưu của một chuyến: danh sách vé (đã áp dụng các lần quét cục bộ) và hàng chờ gửi.
class BoardingCache {
  final Manifest? manifest;
  final List<PendingCheck> pending;
  const BoardingCache(this.manifest, this.pending);

  static Future<BoardingCache> load(BoardingStore store, String tripId) async {
    Manifest? manifest;
    var pending = <PendingCheck>[];
    try {
      final raw = await store.read('manifest:$tripId');
      if (raw != null) manifest = Manifest.fromJson(jsonDecode(raw));
      final queue = await store.read('pending:$tripId');
      if (queue != null) {
        pending = decodeList(jsonDecode(queue), PendingCheck.fromJson).toList();
      }
    } catch (_) {
      // Bản lưu hỏng thì bỏ, tải lại từ máy chủ.
      manifest = null;
      pending = [];
    }
    return BoardingCache(manifest, pending);
  }

  static Future<void> save(
    BoardingStore store,
    String tripId,
    Manifest? manifest,
    List<PendingCheck> pending,
  ) async {
    if (manifest == null) {
      await store.delete('manifest:$tripId');
    } else {
      await store.write('manifest:$tripId', jsonEncode(manifest.toJson()));
    }
    if (pending.isEmpty) {
      await store.delete('pending:$tripId');
    } else {
      await store.write(
        'pending:$tripId',
        jsonEncode([for (final p in pending) p.toJson()]),
      );
    }
  }
}
