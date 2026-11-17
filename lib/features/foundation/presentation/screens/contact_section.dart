import 'package:flutter/material.dart';
import '../../../../shared/widgets/notice.dart';
import '../../../../shared/widgets/panel.dart';
import '../controllers/foundation_controller.dart';

/// Driver contact details and review history shown in the account tab.
class ContactSection extends StatefulWidget {
  final FoundationController controller;
  final String driverId;
  const ContactSection({
    super.key,
    required this.controller,
    required this.driverId,
  });
  @override
  State<ContactSection> createState() => _ContactSectionState();
}

class _ContactSectionState extends State<ContactSection> {
  final phone = TextEditingController(), address = TextEditingController();
  final form = GlobalKey<FormState>();
  bool initialized = false;
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(changed);
    changed();
  }

  void changed() {
    if (!mounted) return;
    final contact = widget.controller.contact;
    if (!initialized && contact != null) {
      initialized = true;
      phone.text = contact.phone ?? '';
      address.text = contact.address ?? '';
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(changed);
    phone.dispose();
    address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.controller, busy = state.busy;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Liên hệ tài xế', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        const Text(
          'Đơn vị đang cộng tác dùng thông tin này để liên hệ với bạn.',
          style: TextStyle(height: 1.5),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: phone,
                  maxLength: 20,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Số liên hệ'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Nhập số liên hệ'
                      : null,
                ),
                TextFormField(
                  controller: address,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Địa chỉ liên hệ',
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Nhập địa chỉ liên hệ'
                      : null,
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: busy || state.loading
                      ? null
                      : () {
                          if (form.currentState!.validate()) {
                            state.updateContact(
                              widget.driverId,
                              phone.text.trim(),
                              address.text.trim(),
                            );
                          }
                        },
                  child: const Text('Lưu liên hệ'),
                ),
              ],
            ),
          ),
        ),
        if (state.error != null) ...[
          const SizedBox(height: 12),
          Notice(state.error!, failure: true),
        ],
        const SizedBox(height: 24),
        Text('Lịch sử xét duyệt hồ sơ', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        if (!state.loading && state.reviews.isEmpty)
          const Text('Chưa có lần xét duyệt được ghi nhận.'),
        for (final item in state.reviews)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(_status(item.status)),
            subtitle: Text(
              [
                DateTime.tryParse(item.createdAt)?.toLocal().toString() ??
                    item.createdAt,
                if ((item.note ?? '').isNotEmpty) item.note!,
              ].join('\n'),
            ),
          ),
      ],
    );
  }
}

String _status(String value) => switch (value) {
  'Approved' => 'Đã duyệt',
  'Rejected' => 'Từ chối',
  'Pending' => 'Chờ duyệt',
  _ => value,
};
