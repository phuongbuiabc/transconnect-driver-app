import 'package:flutter/material.dart';
import '../../../../shared/widgets/notice.dart';
import '../../../../shared/widgets/panel.dart';
import '../../models/trip.dart';
import '../controllers/trips_controller.dart';

/// Chi tiết chuyến cho tổ lái: điểm dừng, lệnh vận chuyển, báo trễ;
/// tài xế chính nhận lệnh, xuất bến và kết thúc chuyến.
class TripDetailScreen extends StatefulWidget {
  final TripsController controller;
  final String tripId;
  final void Function(BuildContext context, Trip trip)? onOpenBoarding;
  const TripDetailScreen({
    super.key,
    required this.controller,
    required this.tripId,
    this.onOpenBoarding,
  });
  @override
  State<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends State<TripDetailScreen> {
  @override
  void initState() {
    super.initState();
    widget.controller.open(widget.tripId);
  }

  Future<bool> _confirm(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Thôi'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Xác nhận'),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _delay(Trip trip) async {
    final minutes = TextEditingController(
      text: trip.delayMinutes > 0 ? '${trip.delayMinutes}' : '',
    );
    final reason = TextEditingController(text: trip.delayReason ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Báo trễ'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: minutes,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Số phút trễ (0 = hết trễ)',
              ),
            ),
            TextField(
              controller: reason,
              maxLength: 500,
              decoration: const InputDecoration(labelText: 'Lý do'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Thôi'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Gửi'),
          ),
        ],
      ),
    );
    final value = int.tryParse(minutes.text.trim()) ?? 0;
    final text = reason.text.trim();
    minutes.dispose();
    reason.dispose();
    if (ok == true) await widget.controller.delay(value.clamp(0, 1440), text);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Chuyến')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final c = widget.controller;
          final trip = c.trip;
          if (trip == null) {
            return Center(
              child: c.error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Notice(c.error!, failure: true),
                    )
                  : const CircularProgressIndicator(),
            );
          }
          final order = c.order;
          final blockers = trip.departBlockers(DateTime.now().toUtc());
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    '${trip.routeCode} · ${trip.routeName}',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${trip.statusLabel} · ${trip.roleLabel} · xe ${trip.vehiclePlate ?? 'chưa gán'}',
                  ),
                  Text(
                    'Xuất bến ${vietnamDateTime(trip.departureAt)} · đến ${vietnamTime(trip.plannedArrivalAt)}',
                  ),
                  if (trip.delayMinutes > 0)
                    Text(
                      'Trễ ${trip.delayMinutes} phút${trip.delayReason == null ? '' : ': ${trip.delayReason}'}',
                    ),
                  if (trip.cancelReason != null)
                    Text('Đã hủy: ${trip.cancelReason}'),
                  if (c.error != null) ...[
                    const SizedBox(height: 12),
                    Notice(c.error!, failure: true),
                  ],
                  const SizedBox(height: 16),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Lệnh vận chuyển (mô phỏng)',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        if (order == null || order.status == 'Revoked')
                          const Text('Nhà xe chưa cấp lệnh cho chuyến này.')
                        else ...[
                          Text('Số lệnh ${order.number}'),
                          Text(order.statusLabel),
                          Text(
                            order.chainValid
                                ? 'Chuỗi ghi nhận toàn vẹn (${order.events.length} sự kiện)'
                                : 'Chuỗi ghi nhận bị sai lệch — báo nhà xe',
                          ),
                          if (trip.isPrimary && order.status == 'Issued') ...[
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: c.busy
                                  ? null
                                  : () async {
                                      if (await _confirm(
                                        'Nhận lệnh vận chuyển?',
                                        'Bạn xác nhận đã nhận lệnh ${order.number} cho xe ${trip.vehiclePlate ?? ''}.',
                                      )) {
                                        await c.acknowledge();
                                      }
                                    },
                              icon: const Icon(Icons.assignment_turned_in),
                              label: const Text('Nhận lệnh'),
                            ),
                          ],
                        ],
                        if (order != null && order.notice.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            order.notice,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (trip.isOpen)
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        if (trip.isPrimary && trip.status == 'Scheduled')
                          FilledButton(
                            onPressed: c.busy || blockers.isNotEmpty
                                ? null
                                : () async {
                                    if (await _confirm(
                                      'Xuất bến?',
                                      'Ghi nhận xe bắt đầu chạy chuyến này.',
                                    )) {
                                      await c.depart();
                                    }
                                  },
                            child: const Text('Xuất bến'),
                          ),
                        if (trip.isPrimary && trip.status == 'Departed')
                          FilledButton(
                            onPressed: c.busy
                                ? null
                                : () async {
                                    if (await _confirm(
                                      'Kết thúc chuyến?',
                                      'Ghi nhận chuyến đã đến điểm cuối.',
                                    )) {
                                      await c.complete();
                                    }
                                  },
                            child: const Text('Kết thúc chuyến'),
                          ),
                        OutlinedButton(
                          onPressed: c.busy ? null : () => _delay(trip),
                          child: const Text('Báo trễ'),
                        ),
                      ],
                    ),
                  if (trip.isOpen && widget.onOpenBoarding != null) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => widget.onOpenBoarding!(context, trip),
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('Danh sách vé · soát vé'),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Mở trước giờ xuất bến khi còn mạng để lưu danh sách vé trên máy.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (trip.isPrimary && blockers.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Notice(blockers.join('\n')),
                  ],
                  if (!trip.isPrimary && trip.isOpen) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Tài xế chính nhận lệnh, xuất bến và kết thúc chuyến; bạn có thể báo trễ.',
                    ),
                  ],
                  const SizedBox(height: 20),
                  const Text(
                    'Tổ lái',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final m in trip.crew)
                    Text('${crewRoleLabels[m.role] ?? m.role}: ${m.name}'),
                  const SizedBox(height: 20),
                  const Text(
                    'Điểm dừng',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final s in trip.stops)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Text(vietnamTime(s.plannedAt)),
                      title: Text(s.name),
                      subtitle: Text(
                        [
                          if (s.address.isNotEmpty) s.address,
                          [if (s.pickup) 'đón', if (s.dropoff) 'trả'].join('/'),
                        ].join(' · '),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}
