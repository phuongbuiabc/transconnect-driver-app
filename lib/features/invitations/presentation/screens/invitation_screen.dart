import 'package:flutter/material.dart';
import 'package:transconnect_driver_app/features/invitations/presentation/controllers/invitation_controller.dart';
import 'package:transconnect_driver_app/shared/widgets/panel.dart';
import 'package:transconnect_driver_app/shared/widgets/notice.dart';
import 'package:transconnect_driver_app/shared/validation/form_validators.dart';

class InvitationScreen extends StatefulWidget {
  final InvitationController api;
  final bool canAccept;
  const InvitationScreen({
    super.key,
    required this.api,
    required this.canAccept,
  });
  @override
  State<InvitationScreen> createState() => _InvitationScreenState();
}

class _InvitationScreenState extends State<InvitationScreen> {
  final token = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Dùng khi lời mời chưa hiện trong danh sách. Mã chỉ hợp lệ với đúng email tài khoản này.',
        style: TextStyle(color: Color(0xFF66666B), height: 1.5),
      ),
      const SizedBox(height: 16),
      if (!widget.canAccept)
        const Notice(
          'Hồ sơ tài xế cần được duyệt trước khi bạn chấp nhận lời mời.',
        )
      else
        Panel(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: token,
                  maxLength: 128,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'Mã lời mời',
                    hintText: 'Dán mã từ email',
                  ),
                  validator: requiredText,
                ),
                const SizedBox(height: 16),
                if (error != null) ...[
                  Notice(error!, failure: true),
                  const SizedBox(height: 16),
                ],
                FilledButton(
                  onPressed: busy ? null : accept,
                  child: Text(busy ? 'Đang xác nhận…' : 'Chấp nhận lời mời'),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Chấp nhận đồng nghĩa với việc xác nhận cộng tác cùng đơn vị đã gửi lời mời.',
                  style: TextStyle(height: 1.5),
                ),
              ],
            ),
          ),
        ),
      if (widget.api.receipt != null) ...[
        const SizedBox(height: 16),
        const Notice('Đã nhận lời mời. Danh sách cộng tác đã được cập nhật.'),
      ],
    ],
  );
  Future<void> accept() async {
    if (busy || !widget.canAccept || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.accept(token.text.trim());
      token.clear();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
