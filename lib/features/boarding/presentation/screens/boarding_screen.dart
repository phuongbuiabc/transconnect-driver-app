import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../shared/widgets/notice.dart';
import '../../../trips/models/trip.dart' show vietnamDateTime, vietnamTime;
import '../../models/manifest.dart';
import '../controllers/boarding_controller.dart';

/// Danh sách vé + soát vé (QR hoặc gõ mã), dùng được khi mất sóng.
class BoardingScreen extends StatefulWidget {
  final BoardingController controller;
  final bool canScanWithCamera;
  const BoardingScreen({
    super.key,
    required this.controller,
    this.canScanWithCamera = true,
  });
  @override
  State<BoardingScreen> createState() => _BoardingScreenState();
}

class _BoardingScreenState extends State<BoardingScreen> {
  final code = TextEditingController();
  String action = actionBoard;
  String filter = '';

  @override
  void initState() {
    super.initState();
    widget.controller.open();
  }

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> submit(String value) async {
    if (value.trim().isEmpty) return;
    await widget.controller.scan(value, action);
    code.clear();
  }

  Future<void> camera() async {
    final value = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const _QrScannerPage()));
    if (value != null && mounted) await submit(value);
  }

  Future<void> ticketActions(ManifestTicket t) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('Ghế ${t.seatLabel} · ${t.contactName}'),
              subtitle: Text(
                '${t.fromName} → ${t.toName} · ${t.statusLabel} · vé ${t.ticketCode}',
              ),
            ),
            for (final a in [actionBoard, actionAlight, actionNoShow])
              ListTile(
                enabled: nextStatus(a, t.boardingStatus) != null,
                leading: Icon(
                  a == actionBoard
                      ? Icons.login
                      : a == actionAlight
                      ? Icons.logout
                      : Icons.person_off_outlined,
                ),
                title: Text(actionLabels[a]!),
                onTap: () => Navigator.pop(c, a),
              ),
            if (t.contactPhone.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.call_outlined),
                title: Text('Gọi ${t.contactPhone}'),
                onTap: () {
                  Navigator.pop(c);
                  launchUrl(Uri(scheme: 'tel', path: t.contactPhone));
                },
              ),
          ],
        ),
      ),
    );
    if (chosen != null) await widget.controller.scan(t.ticketCode, chosen);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Soát vé'),
      actions: [
        ListenableBuilder(
          listenable: widget.controller,
          builder: (_, _) => IconButton(
            tooltip: 'Tải lại danh sách vé',
            onPressed: widget.controller.loading
                ? null
                : widget.controller.refresh,
            icon: const Icon(Icons.sync),
          ),
        ),
      ],
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: _body(context),
          ),
        ),
      ),
    ),
  );

  Widget _body(BuildContext context) {
    final c = widget.controller;
    final theme = Theme.of(context);
    final m = c.manifest;
    if (m == null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (c.loading) const LinearProgressIndicator(),
          if (c.ended)
            const Notice(
              'Chuyến đã kết thúc, bị hủy hoặc bạn không còn trong tổ lái. Danh sách vé trên máy đã được xóa.',
            )
          else if (c.offline)
            const Notice(
              'Chưa có danh sách vé trên máy và không kết nối được máy chủ. Hãy tải khi còn mạng, trước giờ xuất bến.',
              failure: true,
            ),
          if (c.error != null) Notice(c.error!, failure: true),
        ],
      );
    }
    final counts = boardingCounts(m.tickets);
    final q = filter.trim().toLowerCase();
    final shown = m.tickets
        .where(
          (t) =>
              q.isEmpty ||
              t.seatLabel.toLowerCase().contains(q) ||
              t.contactName.toLowerCase().contains(q) ||
              t.contactPhone.contains(q) ||
              t.ticketCode.toLowerCase().contains(q) ||
              t.bookingCode.toLowerCase().contains(q),
        )
        .toList();
    final byStop = <int, List<ManifestTicket>>{};
    for (final t in shown) {
      byStop.putIfAbsent(t.fromSequence, () => []).add(t);
    }
    for (final list in byStop.values) {
      list.sort((a, b) => a.seatLabel.compareTo(b.seatLabel));
    }
    final stopName = {for (final s in m.stops) s.sequence: s};
    final last = c.last;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          m.routeName,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          'Xuất bến ${vietnamDateTime(m.departureAt)} · xe ${m.vehiclePlate ?? '—'}',
        ),
        Text(
          'Danh sách tải lúc ${vietnamDateTime(m.generatedAt)}',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (c.loading || c.syncing) const LinearProgressIndicator(),
        if (c.offline || c.pending.isNotEmpty) ...[
          Notice(
            c.offline
                ? 'Đang mất kết nối — vẫn soát vé bình thường. ${c.pending.length} lần quét chờ gửi.'
                : '${c.pending.length} lần quét đang chờ gửi.',
          ),
          const SizedBox(height: 8),
        ],
        if (c.error != null) ...[
          Notice(c.error!, failure: true),
          const SizedBox(height: 8),
        ],
        for (final r in c.issues.reversed.take(3)) ...[
          Notice(
            'Máy chủ báo vé ${r.ticketCode ?? ''}: ${resultLabels[r.result] ?? r.result}.',
            failure: true,
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Chip(label: Text('${m.tickets.length} vé')),
            for (final e in counts.entries)
              if (e.value > 0)
                Chip(label: Text('${boardingLabels[e.key]}: ${e.value}')),
          ],
        ),
        const SizedBox(height: 16),
        SegmentedButton<String>(
          segments: [
            for (final a in [actionBoard, actionAlight, actionNoShow])
              ButtonSegment(value: a, label: Text(actionLabels[a]!)),
          ],
          selected: {action},
          onSelectionChanged: (v) => setState(() => action = v.first),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: code,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                onSubmitted: submit,
                decoration: const InputDecoration(
                  labelText: 'Mã vé hoặc nội dung QR',
                  prefixIcon: Icon(Icons.confirmation_number_outlined),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Ghi nhận mã',
              onPressed: () => submit(code.text),
              icon: const Icon(Icons.check),
            ),
          ],
        ),
        if (widget.canScanWithCamera) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: camera,
            icon: const Icon(Icons.qr_code_scanner),
            label: Text('Quét QR · ${actionLabels[action]}'),
          ),
        ],
        if (last != null) ...[
          const SizedBox(height: 12),
          _LastResult(check: last),
        ],
        const SizedBox(height: 20),
        TextField(
          onChanged: (v) => setState(() => filter = v),
          decoration: const InputDecoration(
            labelText: 'Tìm theo ghế, tên, SĐT, mã',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 8),
        if (m.tickets.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Chuyến chưa có vé đã xác nhận.'),
          ),
        for (final seq in byStop.keys.toList()..sort()) ...[
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 4),
            child: Text(
              'Đón tại ${stopName[seq]?.name ?? 'điểm $seq'}'
              '${stopName[seq] == null ? '' : ' · ${vietnamTime(stopName[seq]!.plannedAt)}'}'
              ' (${byStop[seq]!.length})',
              style: theme.textTheme.titleSmall,
            ),
          ),
          for (final t in byStop[seq]!)
            ListTile(
              contentPadding: EdgeInsets.zero,
              onTap: () => ticketActions(t),
              leading: CircleAvatar(
                backgroundColor: _statusColor(t.boardingStatus),
                child: Text(
                  t.seatLabel,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              title: Text(t.contactName),
              subtitle: Text(
                '${t.statusLabel} · xuống ${t.toName} · ${t.contactPhone}',
              ),
              trailing: const Icon(Icons.more_vert),
            ),
        ],
      ],
    );
  }
}

Color _statusColor(String status) => switch (status) {
  'Boarded' => const Color(0xFF247347),
  'Alighted' => const Color(0xFF626963),
  'NoShow' => const Color(0xFFA72732),
  _ => const Color(0xFF826014),
};

class _LastResult extends StatelessWidget {
  final LocalCheck check;
  const _LastResult({required this.check});
  @override
  Widget build(BuildContext context) {
    final ok = check.result == 'Applied';
    final t = check.ticket;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: ok ? const Color(0xFFEDF8F1) : const Color(0xFFFDEFEF),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: ok ? const Color(0xFFC5E6D3) : const Color(0xFFF2CDD0),
          ),
        ),
        child: Row(
          children: [
            Icon(
              ok ? Icons.check_circle : Icons.error_outline,
              color: ok ? const Color(0xFF247347) : const Color(0xFFA72732),
              size: 32,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t == null
                        ? check.label
                        : 'Ghế ${t.seatLabel} · ${t.contactName}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (t != null)
                    Text(
                      '${check.label} · ${t.statusLabel} · ${t.fromName} → ${t.toName}',
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QrScannerPage extends StatefulWidget {
  const _QrScannerPage();
  @override
  State<_QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<_QrScannerPage> {
  final scanner = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool done = false;

  @override
  void dispose() {
    scanner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Quét mã QR vé'),
      actions: [
        IconButton(
          tooltip: 'Bật/tắt đèn',
          onPressed: scanner.toggleTorch,
          icon: const Icon(Icons.flashlight_on_outlined),
        ),
      ],
    ),
    body: MobileScanner(
      controller: scanner,
      errorBuilder: (context, error) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Notice(
            'Không mở được camera (${error.errorCode.name}). Hãy cấp quyền camera hoặc gõ mã vé.',
            failure: true,
          ),
        ),
      ),
      onDetect: (capture) {
        if (done) return;
        final value = capture.barcodes
            .map((b) => b.rawValue)
            .whereType<String>()
            .firstOrNull;
        if (value == null) return;
        done = true;
        Navigator.of(context).pop(value);
      },
    ),
  );
}
