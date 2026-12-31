import '../../data/boarding_repository.dart';
import 'boarding_controller.dart';

/// Giữ controller soát vé của các chuyến còn lần quét chưa gửi, để việc gửi bù
/// tiếp tục khi đã rời màn hình soát vé hoặc sau khi mở lại app.
class BoardingSync {
  final BoardingRepository repository;
  final BoardingStore store;
  final Duration retryEvery;
  final _controllers = <String, BoardingController>{};
  final _onScreen = <String>{};
  bool _disposed = false;

  BoardingSync(
    this.repository,
    this.store, {
    this.retryEvery = BoardingController.defaultRetryEvery,
  });

  /// Màn hình soát vé dùng; gọi [close] khi rời màn hình.
  BoardingController open(String tripId) {
    _onScreen.add(tripId);
    return _controller(tripId);
  }

  void close(String tripId) {
    _onScreen.remove(tripId);
    _releaseIdle();
  }

  /// Gửi ngay phần còn lại của mọi chuyến: khi mở app và khi app trở lại màn hình.
  Future<void> resume() async {
    final waiting = await store.tripsWithPending();
    if (_disposed) return;
    await Future.wait([
      for (final id in {...waiting, ..._controllers.keys})
        _controller(id).resume(),
    ]);
    _releaseIdle();
  }

  BoardingController _controller(String tripId) => _controllers.putIfAbsent(
    tripId,
    () =>
        BoardingController(repository, store, tripId, retryEvery: retryEvery)
          ..addListener(_releaseIdle),
  );

  bool _releasing = false;
  void _releaseIdle() {
    if (_releasing || _disposed) return;
    _releasing = true;
    // Chờ controller báo xong cho mọi người nghe rồi mới hủy.
    Future.microtask(() {
      _releasing = false;
      if (_disposed) return;
      _controllers.removeWhere((id, c) {
        if (_onScreen.contains(id) || !c.idle) return false;
        c.dispose();
        return true;
      });
    });
  }

  void dispose() {
    _disposed = true;
    for (final c in _controllers.values) {
      c.dispose();
    }
    _controllers.clear();
  }
}
