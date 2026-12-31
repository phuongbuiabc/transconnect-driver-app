import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../../../core/errors/api_exception.dart';
import '../../data/boarding_repository.dart';
import '../../models/manifest.dart';

/// Soát vé một chuyến, chạy được khi mất sóng:
/// - mở: đọc bản lưu trên máy rồi tải bản mới nếu có mạng;
/// - quét: áp dụng ngay trên máy theo quy tắc Backend, xếp vào hàng chờ;
/// - đồng bộ: gửi hàng chờ (checkId giữ nguyên nên gửi lại không bị ghi trùng);
///   mất mạng hoặc máy chủ lỗi tạm thời thì tự thử lại, bị từ chối thì dừng.
class BoardingController extends ChangeNotifier {
  static const defaultRetryEvery = Duration(seconds: 10);
  final BoardingRepository repository;
  final BoardingStore store;
  final String tripId;
  final DateTime Function() now;
  final Duration retryEvery;
  Manifest? manifest;
  List<PendingCheck> pending = [];
  LocalCheck? last;
  String? error;
  List<CheckResult> issues = [];
  bool loading = false, syncing = false, offline = false, ended = false;
  DateTime? syncedAt;
  bool _disposed = false;
  late int _generation;
  int _epoch = 0;
  int _opening = 0;
  Timer? _retry;

  BoardingController(
    this.repository,
    this.store,
    this.tripId, {
    DateTime Function()? now,
    this.retryEvery = defaultRetryEvery,
  }) : now = now ?? DateTime.now {
    _generation = repository.session.generation;
    repository.session.addListener(_sessionChanged);
  }

  void _sessionChanged() {
    if (_generation == repository.session.generation) return;
    _generation = repository.session.generation;
    _epoch++;
    _retry?.cancel();
    manifest = null;
    pending = [];
    last = null;
    issues = [];
    error = null;
    loading = syncing = false;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _save() => BoardingCache.save(store, tripId, manifest, pending);

  /// Không còn gì để gửi và không đang làm gì: có thể hủy khi đã rời màn hình.
  bool get idle => pending.isEmpty && !syncing && !loading && _opening == 0;

  Future<void> open() async {
    loading = true;
    _notify();
    if (await _restore()) await refresh();
  }

  /// Gửi phần còn lại mà không tải lại danh sách vé.
  Future<void> resume() async {
    if (await _restore()) await sync();
  }

  /// Đọc bản lưu trên máy; false khi phiên đã đổi hoặc controller đã hủy.
  Future<bool> _restore() async {
    // Đang giữ hàng chờ trong bộ nhớ thì đó là bản mới nhất.
    if (manifest != null || pending.isNotEmpty) return true;
    final epoch = _epoch;
    _opening++;
    try {
      final cache = await BoardingCache.load(store, tripId);
      if (epoch != _epoch || _disposed) return false;
      if (manifest == null && pending.isEmpty) {
        manifest = cache.manifest;
        pending = cache.pending;
      }
      _notify();
      return true;
    } finally {
      _opening--;
    }
  }

  static bool _temporary(int status) =>
      status == 0 || status == 408 || status == 429 || status >= 500;

  void _retryLater() {
    _retry?.cancel();
    if (!_disposed && pending.isNotEmpty) _retry = Timer(retryEvery, sync);
  }

  /// Tải danh sách vé mới; áp lại các lần quét chưa gửi lên bản mới.
  Future<void> refresh() async {
    final epoch = _epoch;
    loading = true;
    error = null;
    _notify();
    try {
      await sync();
      final fresh = await repository.manifest(tripId);
      if (epoch != _epoch || _disposed) return;
      manifest = _reapply(fresh, pending);
      offline = false;
      ended = false;
      await _save();
    } on ApiException catch (e) {
      if (epoch != _epoch || _disposed) return;
      if (e.status == 404) {
        // Chuyến đã kết thúc/hủy hoặc không còn trong tổ lái: xóa bản lưu.
        ended = true;
        manifest = null;
        if (pending.isEmpty) await _save();
      } else {
        offline = e.status == 0;
        error = offline ? null : e.toString();
      }
    } catch (e) {
      if (epoch == _epoch && !_disposed) offline = true;
    } finally {
      if (epoch == _epoch && !_disposed) {
        loading = false;
        _notify();
      }
    }
  }

  static Manifest _reapply(Manifest fresh, List<PendingCheck> pending) {
    var tickets = fresh.tickets.toList();
    for (final p in pending) {
      final t = findTicket(tickets, p.code);
      if (t == null) continue;
      final next = nextStatus(p.action, t.boardingStatus);
      if (next != null) {
        tickets = [
          for (final x in tickets)
            x.ticketCode == t.ticketCode ? x.withStatus(next) : x,
        ];
      }
    }
    return fresh.withTickets(tickets);
  }

  /// Quét/gõ một mã: trả kết quả cục bộ ngay, rồi thử gửi nền.
  Future<LocalCheck> scan(String code, String action) async {
    final m = manifest;
    final ticket = m == null ? null : findTicket(m.tickets, code);
    LocalCheck result;
    if (m == null || ticket == null) {
      result = const LocalCheck('Invalid', null);
    } else {
      final next = nextStatus(action, ticket.boardingStatus);
      if (next == null) {
        result = LocalCheck('AlreadyDone', ticket);
      } else {
        final updated = ticket.withStatus(next);
        manifest = m.withTickets([
          for (final t in m.tickets)
            t.ticketCode == ticket.ticketCode ? updated : t,
        ]);
        pending = [
          ...pending,
          PendingCheck(newCheckId(), code.trim(), action, now().toUtc()),
        ];
        await _save();
        result = LocalCheck('Applied', updated);
      }
    }
    last = result;
    _notify();
    if (result.result == 'Applied') sync();
    return result;
  }

  /// Gửi hàng chờ theo lô; lỗi mạng thì giữ nguyên để gửi lại sau.
  Future<void> sync() async {
    if (syncing || pending.isEmpty) return;
    final epoch = _epoch;
    _retry?.cancel();
    syncing = true;
    _notify();
    try {
      while (pending.isNotEmpty) {
        final batch = pending.take(BoardingRepository.maxPerSync).toList();
        final results = await repository.sync(tripId, batch);
        if (epoch != _epoch || _disposed) return;
        final sent = batch.map((c) => c.checkId).toSet();
        pending = pending.where((c) => !sent.contains(c.checkId)).toList();
        final m = manifest;
        if (m != null) {
          final byCode = {
            for (final r in results)
              if (r.ticketCode != null && r.boardingStatus != null)
                r.ticketCode!: r.boardingStatus!,
          };
          manifest = _reapply(
            m.withTickets([
              for (final t in m.tickets)
                byCode.containsKey(t.ticketCode)
                    ? t.withStatus(byCode[t.ticketCode]!)
                    : t,
            ]),
            pending,
          );
        }
        issues = [
          ...issues,
          ...results.where((r) => r.result == 'Invalid' || r.result == 'Void'),
        ];
        await _save();
      }
      offline = false;
      error = null;
      syncedAt = now().toUtc();
    } on ApiException catch (e) {
      if (epoch == _epoch && !_disposed) {
        offline = e.status == 0;
        if (!offline) error = e.toString();
        if (_temporary(e.status)) _retryLater();
      }
    } catch (_) {
      if (epoch == _epoch && !_disposed) {
        offline = true;
        _retryLater();
      }
    } finally {
      if (epoch == _epoch && !_disposed) {
        syncing = false;
        _notify();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _retry?.cancel();
    repository.session.removeListener(_sessionChanged);
    super.dispose();
  }
}
