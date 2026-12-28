import 'package:flutter/material.dart';
import '../../features/auth/presentation/screens/email_verification_screen.dart';
import '../../features/driver_profile/presentation/screens/driver_profile_screen.dart';
import '../../features/boarding/data/boarding_repository.dart';
import '../../features/boarding/presentation/controllers/boarding_controller.dart';
import '../../features/boarding/presentation/screens/boarding_screen.dart';
import '../../features/trips/models/trip.dart';
import '../../features/trips/presentation/screens/trips_section.dart';
import '../../shared/theme/app_colors.dart';
import '../../shared/widgets/flow_steps.dart';
import '../../shared/widgets/notice.dart';
import '../../shared/widgets/panel.dart';
import '../session/driver_controller.dart';

Future<void> _openBoardingFor(
  DriverController api,
  BuildContext context,
  Trip trip,
) async {
  final controller = BoardingController(
    BoardingRepository(api.session),
    api.boardingStore,
    trip.id,
  );
  try {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BoardingScreen(controller: controller),
      ),
    );
  } finally {
    controller.dispose();
  }
}

/// Home tab: one step-driven path from e-mail verification to collaboration.
class DriverHome extends StatelessWidget {
  final DriverController api;
  final VoidCallback onOpenCollaboration, onOpenDocuments;
  const DriverHome({
    super.key,
    required this.api,
    required this.onOpenCollaboration,
    required this.onOpenDocuments,
  });

  static const steps = [
    'Xác thực email',
    'Khai hồ sơ tài xế',
    'Chờ nền tảng duyệt',
    'Nhận lời mời từ nhà xe',
    'Đang cộng tác',
  ];

  int get _current => switch (api.stage) {
    DriverStage.verifyEmail => 0,
    DriverStage.submitProfile || DriverStage.rejected => 1,
    DriverStage.pendingReview => 2,
    DriverStage.awaitingInvitation => 3,
    DriverStage.collaborating => 4,
  };

  void _openBoarding(BuildContext context, Trip trip) =>
      _openBoardingFor(api, context, trip);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Xin chào, ${api.user?.fullName ?? ''}',
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Làm theo từng bước để bắt đầu cộng tác với đơn vị vận tải.',
          style: TextStyle(color: Color(0xFF66666B), height: 1.5),
        ),
        const SizedBox(height: 20),
        Panel(
          child: FlowSteps(steps: steps, current: _current),
        ),
        const SizedBox(height: 20),
        ..._content(context),
      ],
    );
  }

  List<Widget> _content(BuildContext context) {
    final foundation = api.foundation;
    switch (api.stage) {
      case DriverStage.verifyEmail:
        return [EmailVerificationScreen(api: api)];
      case DriverStage.submitProfile:
      case DriverStage.rejected:
      case DriverStage.pendingReview:
        return [
          DriverProfileScreen(
            api: api.profiles,
            fullName: api.driver?.fullName ?? api.user?.fullName ?? '',
          ),
        ];
      case DriverStage.awaitingInvitation:
        final open = foundation.openInvitationCount;
        return [
          _ActionPanel(
            icon: Icons.mail_outline,
            title: open > 0
                ? 'Bạn có $open lời mời đang chờ'
                : 'Hồ sơ đã được duyệt',
            text: open > 0
                ? 'Mở mục Cộng tác để xem và nhận lời mời của nhà xe.'
                : 'Nhà xe sẽ mời bạn qua email đăng nhập. Lời mời mới sẽ hiện ở mục Cộng tác.',
            action: open > 0 ? 'Xem lời mời' : 'Mở Cộng tác',
            onPressed: onOpenCollaboration,
          ),
          const SizedBox(height: 16),
          _ActionPanel(
            icon: Icons.badge_outlined,
            title: 'Giấy phép lái xe',
            text:
                'Tải bản GPLX giả lập để nhà xe cộng tác xem. Bản demo chưa xác minh giấy thật.',
            action: 'Mở Giấy tờ',
            onPressed: onOpenDocuments,
          ),
          if (foundation.error != null) ...[
            const SizedBox(height: 16),
            Notice(foundation.error!, failure: true),
          ],
        ];
      case DriverStage.collaborating:
        final active = foundation.collaborations.where((x) => x.isActive);
        return [
          TripsSection(
            controller: api.trips,
            onOpenBoarding: _openBoarding,
            localBoardedCount: (tripId) async => (await BoardingCache.load(
              api.boardingStore,
              tripId,
            )).manifest?.boardedCount,
          ),
          const SizedBox(height: 20),
          _ActionPanel(
            icon: Icons.handshake_outlined,
            title: 'Đang cộng tác',
            text: active.map((x) => x.organizationName).join(', '),
            action: 'Quản lý cộng tác',
            onPressed: onOpenCollaboration,
          ),
          if (foundation.openInvitationCount > 0) ...[
            const SizedBox(height: 16),
            Notice(
              'Có ${foundation.openInvitationCount} lời mời mới đang chờ ở mục Cộng tác.',
            ),
          ],
        ];
    }
  }
}

class _ActionPanel extends StatelessWidget {
  final IconData icon;
  final String title, text, action;
  final VoidCallback onPressed;
  const _ActionPanel({
    required this.icon,
    required this.title,
    required this.text,
    required this.action,
    required this.onPressed,
  });
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: red, size: 36),
        const SizedBox(height: 12),
        Text(
          title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(text, style: const TextStyle(height: 1.5)),
        const SizedBox(height: 16),
        FilledButton(onPressed: onPressed, child: Text(action)),
      ],
    ),
  );
}
