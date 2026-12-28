import 'package:flutter/material.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/notice.dart';
import '../../../../shared/widgets/panel.dart';
import '../../models/trip.dart';
import '../controllers/trips_controller.dart';
import 'trip_detail_screen.dart';

/// Trang chính: thẻ chuyến sắp tới + danh sách chuyến được phân công (14 ngày).
class TripsSection extends StatefulWidget {
  final TripsController controller;

  /// Mở màn soát vé của chuyến (app lắp ghép từ feature boarding).
  final void Function(BuildContext context, Trip trip)? onOpenBoarding;

  /// Số vé đã soát trong bản lưu trên máy của chuyến (feature boarding).
  final Future<int?> Function(String tripId)? localBoardedCount;
  const TripsSection({
    super.key,
    required this.controller,
    this.onOpenBoarding,
    this.localBoardedCount,
  });
  @override
  State<TripsSection> createState() => _TripsSectionState();
}

class _TripsSectionState extends State<TripsSection> {
  @override
  void initState() {
    super.initState();
    if (!widget.controller.loaded && !widget.controller.loading) {
      widget.controller.load();
    }
  }

  Future<void> _open(Trip trip) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TripDetailScreen(
          controller: widget.controller,
          tripId: trip.id,
          onOpenBoarding: widget.onOpenBoarding,
          localBoardedCount: widget.localBoardedCount,
        ),
      ),
    );
    if (mounted) await widget.controller.load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final c = widget.controller;
      final next = c.upcoming;
      final others = c.trips.where((t) => t.id != next?.id).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Chuyến của tôi',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              if (c.loading && c.trip == null)
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (c.error != null && c.trip == null) ...[
            Notice(c.error!, failure: true),
            TextButton(onPressed: c.load, child: const Text('Tải lại')),
          ] else if (c.loaded && c.trips.isEmpty)
            const Notice(
              'Chưa có chuyến nào được phân công trong 14 ngày tới. Nhà xe phân công ở cổng quản lý; chuyến mới sẽ hiện ở đây.',
            ),
          if (next != null) ...[
            _UpcomingCard(trip: next, onOpen: () => _open(next)),
            const SizedBox(height: 12),
          ],
          for (final t in others)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                onTap: () => _open(t),
                title: Text(
                  '${t.routeCode} · ${vietnamDateTime(t.departureAt)}',
                ),
                subtitle: Text('${t.roleLabel} · ${t.statusLabel}'),
                trailing: const Icon(Icons.chevron_right),
              ),
            ),
        ],
      );
    },
  );
}

class _UpcomingCard extends StatelessWidget {
  final Trip trip;
  final VoidCallback onOpen;
  const _UpcomingCard({required this.trip, required this.onOpen});
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.directions_bus_outlined, color: red, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                trip.status == 'Departed' ? 'Đang chạy' : 'Chuyến sắp tới',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '${trip.routeCode} · ${trip.routeName}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          'Xuất bến ${vietnamDateTime(trip.departureAt)} · đến dự kiến ${vietnamTime(trip.plannedArrivalAt)}',
        ),
        Text(
          '${trip.roleLabel} · xe ${trip.vehiclePlate ?? 'chưa gán'}'
          '${trip.organizationName == null ? '' : ' · ${trip.organizationName}'}',
        ),
        if (trip.delayMinutes > 0)
          Text(
            'Trễ ${trip.delayMinutes} phút',
            style: const TextStyle(color: red),
          ),
        if (trip.isPrimary && trip.orderStatus == 'Issued')
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Notice('Nhà xe đã cấp lệnh vận chuyển, bạn cần nhận lệnh.'),
          ),
        const SizedBox(height: 16),
        FilledButton(onPressed: onOpen, child: const Text('Mở chuyến')),
      ],
    ),
  );
}
