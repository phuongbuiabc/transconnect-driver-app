import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../shared/widgets/notice.dart';
import '../../../../shared/widgets/panel.dart';
import '../controllers/foundation_controller.dart';

/// Synthetic driver-licence demo (SIMULATED / NOT_VERIFIED); no real document verification.
class DocumentsSection extends StatefulWidget {
  final FoundationController controller;
  final String driverId;
  const DocumentsSection({
    super.key,
    required this.controller,
    required this.driverId,
  });
  @override
  State<DocumentsSection> createState() => _DocumentsSectionState();
}

class _DocumentsSectionState extends State<DocumentsSection> {
  bool confirmed = false, picking = false;
  String? localError;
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

  Future<void> upload() async {
    if (!confirmed || picking || widget.controller.busy) return;
    setState(() {
      picking = true;
      localError = null;
    });
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (file == null || !mounted) return;
      if (await file.length() > 5 * 1024 * 1024) {
        throw Exception('Tệp tối đa 5 MB.');
      }
      await widget.controller.upload(
        widget.driverId,
        await file.readAsBytes(),
        file.name,
      );
    } catch (error) {
      if (mounted) setState(() => localError = error.toString());
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> preview(String id) async {
    try {
      final bytes = await widget.controller.preview(id);
      if (!mounted || !widget.controller.signedIn) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Ảnh giấy tờ demo'),
          content: Image.memory(
            Uint8List.fromList(bytes),
            errorBuilder: (_, _, _) =>
                const Text('Tệp này không phải ảnh xem trực tiếp.'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Đóng'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) setState(() => localError = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.controller, busy = state.busy || picking;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.loading) const LinearProgressIndicator(),
        Text('Giấy phép lái xe (demo)', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        const Notice(
          'Chỉ dùng ảnh giả lập. Quét/OCR và duyệt đều là mô phỏng: giấy tờ luôn ở trạng thái NOT_VERIFIED, không cấp điều kiện vận tải thật.',
        ),
        const SizedBox(height: 16),
        if (state.documentError != null) ...[
          Notice(state.documentError!, failure: true),
          const SizedBox(height: 12),
        ],
        if (localError != null) ...[
          Notice(localError!, failure: true),
          const SizedBox(height: 12),
        ],
        if (state.error != null) ...[
          Notice(state.error!, failure: true),
          const SizedBox(height: 12),
        ],
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: confirmed,
                onChanged: busy
                    ? null
                    : (value) => setState(() => confirmed = value ?? false),
                title: const Text('Tôi xác nhận ảnh chỉ chứa dữ liệu giả.'),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: busy || !confirmed ? null : upload,
                icon: const Icon(Icons.upload_file_outlined),
                label: Text(picking ? 'Đang tải…' : 'Chọn ảnh và tải lên'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (!state.loading && state.documents.isEmpty)
          const Text('Chưa có phiên bản nào được tải lên.'),
        for (final item in state.documents)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Phiên bản ${item.version}',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text('${item.status} · NOT_VERIFIED'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: busy ? null : () => preview(item.id),
                        child: const Text('Xem ảnh'),
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => state.documentAction(
                                widget.driverId,
                                item.id,
                                'simulate',
                              ),
                        child: const Text('Mô phỏng xử lý'),
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => state.documentAction(
                                widget.driverId,
                                item.id,
                                'review',
                              ),
                        child: const Text('Duyệt demo'),
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => state.documentAction(
                                widget.driverId,
                                item.id,
                                'delete',
                              ),
                        child: const Text('Xóa tệp giả'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
