import 'package:flutter/material.dart';
import '../../../../shared/widgets/notice.dart';
import '../../../../shared/widgets/panel.dart';
import '../../models/foundation_data.dart';
import '../controllers/foundation_controller.dart';

/// Invitations and collaborations with in-place acceptance; data is loaded by the app.
class CollaborationSection extends StatefulWidget {
  final FoundationController controller;
  final String driverId;
  final bool canAccept;
  const CollaborationSection({
    super.key,
    required this.controller,
    required this.driverId,
    required this.canAccept,
  });
  @override
  State<CollaborationSection> createState() => _CollaborationSectionState();
}

class _CollaborationSectionState extends State<CollaborationSection> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(changed);
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(changed);
    super.dispose();
  }

  Future<void> confirmEnd(Collaboration item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Kết thúc cộng tác?'),
        content: Text(
          '${item.organizationName} sẽ không còn xem hồ sơ đầy đủ của bạn.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Giữ cộng tác'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Kết thúc'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.end(widget.driverId, item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.controller, busy = state.busy;
    final theme = Theme.of(context);
    final pendingDirect = state.collaborations.where((x) => x.isPending());
    final openEmail = state.invitations.where((x) => x.isDriver && x.isOpen());
    final others = state.collaborations.where((x) => !x.isPending()).toList();
    final hasOpen = pendingDirect.isNotEmpty || openEmail.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.loading) const LinearProgressIndicator(),
        if (state.error != null) ...[
          Notice(state.error!, failure: true),
          const SizedBox(height: 16),
        ],
        Text('Lời mời đang chờ', style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        if (!widget.canAccept && hasOpen)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Notice(
              'Hồ sơ tài xế cần được duyệt trước khi bạn nhận lời mời.',
            ),
          ),
        if (!state.loading && !hasOpen)
          const Text('Chưa có lời mời mới từ đơn vị vận tải.'),
        for (final item in openEmail)
          _InvitationCard(
            title: item.organizationName,
            subtitle: 'Lời mời qua email · hạn ${_date(item.expiresAt)}',
            busy: busy,
            enabled: widget.canAccept,
            onAccept: () => state.acceptInvitation(widget.driverId, item.id),
          ),
        for (final item in pendingDirect)
          _InvitationCard(
            title: item.organizationName,
            subtitle: 'Lời mời trực tiếp · hạn ${_date(item.expiresAt)}',
            busy: busy,
            enabled: widget.canAccept,
            onAccept: () => state.acceptCollaboration(widget.driverId, item.id),
          ),
        const SizedBox(height: 28),
        Text('Đơn vị cộng tác', style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        if (!state.loading && others.isEmpty)
          const Text('Chưa có quan hệ cộng tác.'),
        for (final item in others)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Panel(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.organizationName,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(item.label),
                      ],
                    ),
                  ),
                  if (item.isActive)
                    OutlinedButton(
                      onPressed: busy ? null : () => confirmEnd(item),
                      child: const Text('Kết thúc'),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

String _date(String? value) {
  final parsed = value == null ? null : DateTime.tryParse(value)?.toLocal();
  if (parsed == null) return 'không rõ';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(parsed.day)}/${two(parsed.month)}/${parsed.year} ${two(parsed.hour)}:${two(parsed.minute)}';
}

class _InvitationCard extends StatelessWidget {
  final String title, subtitle;
  final bool busy, enabled;
  final Future<void> Function() onAccept;
  const _InvitationCard({
    required this.title,
    required this.subtitle,
    required this.busy,
    required this.enabled,
    required this.onAccept,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(subtitle),
          const SizedBox(height: 12),
          const Text(
            'Nhận lời mời đồng nghĩa với xác nhận cộng tác cùng đơn vị này.',
            style: TextStyle(height: 1.5),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy || !enabled ? null : onAccept,
            child: Text(busy ? 'Đang xử lý…' : 'Nhận lời mời'),
          ),
        ],
      ),
    ),
  );
}
