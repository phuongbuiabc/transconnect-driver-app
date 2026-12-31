import 'package:flutter/foundation.dart';
import '../../data/trips_repository.dart';
import '../../models/trip.dart';

String _date(DateTime v) =>
    '${v.year.toString().padLeft(4, '0')}-${v.month.toString().padLeft(2, '0')}-${v.day.toString().padLeft(2, '0')}';

/// Danh sách chuyến (hôm qua → 14 ngày tới) và chi tiết chuyến đang mở.
/// Đổi phiên/đăng xuất thì bỏ mọi kết quả đang chờ.
class TripsController extends ChangeNotifier {
  final TripsRepository repository;
  final DateTime Function() now;
  List<Trip> trips = [];
  Trip? trip;
  TransportOrder? order;
  String? error;
  bool loading = false, busy = false, loaded = false, _disposed = false;
  int _revision = 0, _epoch = 0;
  late int _generation;
  TripsController(this.repository, {DateTime Function()? now})
    : now = now ?? DateTime.now {
    _generation = repository.session.generation;
    repository.session.addListener(_sessionChanged);
  }

  void _sessionChanged() {
    if (_generation == repository.session.generation) return;
    _generation = repository.session.generation;
    clear();
  }

  void clear() {
    _revision++;
    _epoch++;
    trips = [];
    trip = null;
    order = null;
    error = null;
    loading = busy = loaded = false;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Chuyến chưa kết thúc gần nhất, để hiện thẻ "Chuyến sắp tới" ở Trang chính.
  Trip? get upcoming {
    for (final t in trips) {
      if (t.isOpen) return t;
    }
    return null;
  }

  Future<void> load() async {
    final revision = ++_revision;
    loading = true;
    error = null;
    _notify();
    final today = toVietnam(now().toUtc());
    try {
      final result = await repository.list(
        _date(today.subtract(const Duration(days: 1))),
        _date(today.add(const Duration(days: 14))),
      );
      if (_disposed || revision != _revision) return;
      trips = result;
      loaded = true;
    } catch (failure) {
      if (!_disposed && revision == _revision) error = failure.toString();
    } finally {
      if (!_disposed && revision == _revision) {
        loading = false;
        _notify();
      }
    }
  }

  Future<void> open(String id) async {
    final revision = ++_revision;
    trip = null;
    order = null;
    loading = true;
    error = null;
    _notify();
    try {
      final results = await Future.wait([
        repository.get(id),
        repository.order(id),
      ]);
      if (_disposed || revision != _revision) return;
      trip = results[0] as Trip;
      order = results[1] as TransportOrder?;
    } catch (failure) {
      if (!_disposed && revision == _revision) error = failure.toString();
    } finally {
      if (!_disposed && revision == _revision) {
        loading = false;
        _notify();
      }
    }
  }

  /// Thao tác ghi; `_epoch` chỉ đổi khi đổi phiên nên tải lại chi tiết bên trong không làm kẹt `busy`.
  Future<bool> _run(Future<void> Function() work) async {
    if (busy) return false;
    final epoch = _epoch;
    busy = true;
    error = null;
    _notify();
    try {
      await work();
      return true;
    } catch (failure) {
      if (!_disposed && epoch == _epoch) error = failure.toString();
      return false;
    } finally {
      if (!_disposed && epoch == _epoch) {
        busy = false;
        _notify();
      }
    }
  }

  Future<void> _reloadOpen() async {
    final current = trip;
    if (current != null) await open(current.id);
  }

  Future<bool> acknowledge() => _run(() async {
    await repository.acknowledge(trip!.id, order!);
    await _reloadOpen();
  });
  Future<bool> delay(int minutes, String reason) => _run(() async {
    await repository.delay(trip!, minutes, reason);
    await _reloadOpen();
  });
  Future<bool> depart({int? passengerCount}) => _run(() async {
    await repository.action(trip!, 'depart', passengerCount: passengerCount);
    await _reloadOpen();
  });
  Future<bool> complete({int? passengerCount, String? reason}) =>
      _run(() async {
        await repository.action(
          trip!,
          'complete',
          passengerCount: passengerCount,
          reason: reason,
        );
        await _reloadOpen();
      });

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    _epoch++;
    repository.session.removeListener(_sessionChanged);
    super.dispose();
  }
}
