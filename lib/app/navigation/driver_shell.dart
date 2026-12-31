import '../../shared/widgets/adaptive_scaffold.dart';
import '../../features/places/data/places_repository.dart';
import '../../features/places/presentation/controllers/places_controller.dart';
import '../../features/places/presentation/screens/places_screen.dart';
import 'package:flutter/material.dart';
import 'package:transconnect_driver_app/app/session/driver_controller.dart';
import 'package:transconnect_driver_app/shared/widgets/brand.dart';
import 'package:transconnect_driver_app/shared/widgets/notice.dart';
import 'package:transconnect_driver_app/features/auth/presentation/screens/auth_screen.dart';
import 'package:transconnect_driver_app/features/invitations/presentation/screens/invitation_screen.dart';
import 'package:transconnect_driver_app/features/account/presentation/screens/account_screen.dart';
import 'package:transconnect_driver_app/features/foundation/presentation/screens/collaboration_section.dart';
import 'package:transconnect_driver_app/features/foundation/presentation/screens/contact_section.dart';
import 'package:transconnect_driver_app/features/foundation/presentation/screens/documents_section.dart';
import 'driver_home.dart';

class DriverShell extends StatefulWidget {
  final DriverController api;
  const DriverShell({super.key, required this.api});
  @override
  State<DriverShell> createState() => _DriverShellState();
}

class _DriverShellState extends State<DriverShell> {
  bool starting = true;
  String? error;
  int tab = 0;
  late final places = PlacesController(PlacesRepository(widget.api.session));
  late final AppLifecycleListener lifecycle;
  @override
  void initState() {
    super.initState();
    widget.api.addListener(changed);
    lifecycle = AppLifecycleListener(onResume: widget.api.resumeBoarding);
    restore();
  }

  @override
  void dispose() {
    lifecycle.dispose();
    places.dispose();
    widget.api.removeListener(changed);
    super.dispose();
  }

  void changed() {
    if (mounted) setState(() {});
  }

  Future<void> restore() async {
    try {
      await widget.api.restore();
    } catch (e) {
      error = e.toString();
    }
    if (mounted) setState(() => starting = false);
  }

  Future<void> reload() async {
    try {
      await widget.api.load();
      if (mounted) setState(() => error = null);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = widget.api;
    if (starting) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!api.signedIn) return AuthScreen(api: api);
    return AdaptiveScaffold(
      selectedIndex: tab,
      onSelected: (value) => setState(() => tab = value),
      destinations: [
        const NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Trang chính',
        ),
        NavigationDestination(
          icon: Badge(
            isLabelVisible: api.foundation.openInvitationCount > 0,
            label: Text('${api.foundation.openInvitationCount}'),
            child: const Icon(Icons.handshake_outlined),
          ),
          label: 'Cộng tác',
        ),
        const NavigationDestination(
          icon: Icon(Icons.badge_outlined),
          label: 'Giấy tờ',
        ),
        const NavigationDestination(
          icon: Icon(Icons.travel_explore),
          label: 'Địa điểm',
        ),
        const NavigationDestination(
          icon: Icon(Icons.person_outline),
          label: 'Tài khoản',
        ),
      ],
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: RefreshIndicator(
              onRefresh: reload,
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Row(
                    children: [
                      const Brand(),
                      const Spacer(),
                      IconButton(
                        onPressed: reload,
                        tooltip: 'Làm mới',
                        icon: const Icon(Icons.refresh),
                      ),
                      IconButton(
                        onPressed: logout,
                        tooltip: 'Đăng xuất',
                        icon: const Icon(Icons.logout),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  if (error != null) ...[
                    Notice(error!, failure: true),
                    const SizedBox(height: 20),
                  ],
                  ..._tab(api),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _tab(DriverController api) {
    if (tab == 3) return [PlacesScreen(controller: places)];
    if (!api.profileLoaded) {
      return [
        const Notice('Chưa tải được hồ sơ. Vui lòng thử lại.'),
        TextButton(onPressed: reload, child: const Text('Tải lại')),
      ];
    }
    if (tab == 0) {
      return [
        DriverHome(
          api: api,
          onOpenCollaboration: () => setState(() => tab = 1),
          onOpenDocuments: () => setState(() => tab = 2),
        ),
      ];
    }
    final driver = api.driver;
    if (tab == 4) {
      return [
        AccountScreen(api: api),
        if (driver != null) ...[
          const SizedBox(height: 28),
          ContactSection(
            key: ValueKey('contact-${driver.id}'),
            controller: api.foundation,
            driverId: driver.id,
          ),
        ],
      ];
    }
    if (driver == null) {
      return [
        Notice(
          api.verified
              ? 'Khai hồ sơ tài xế ở Trang chính trước khi dùng mục này.'
              : 'Xác thực email ở Trang chính trước khi dùng mục này.',
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => setState(() => tab = 0),
          child: const Text('Về Trang chính'),
        ),
      ];
    }
    if (tab == 1) {
      return [
        Text(
          'Cộng tác',
          style: Theme.of(
            context,
          ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 20),
        CollaborationSection(
          key: ValueKey('collaboration-${driver.id}'),
          controller: api.foundation,
          driverId: driver.id,
          canAccept: api.canAccept,
        ),
        const SizedBox(height: 24),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Nhận bằng mã trong email'),
          childrenPadding: const EdgeInsets.only(bottom: 16),
          children: [
            InvitationScreen(api: api.invitations, canAccept: api.canAccept),
          ],
        ),
      ];
    }
    return [
      DocumentsSection(
        key: ValueKey('documents-${driver.id}'),
        controller: api.foundation,
        driverId: driver.id,
      ),
    ];
  }

  Future<void> logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Đăng xuất?'),
        content: const Text('Bạn có thể đăng nhập lại để theo dõi hồ sơ.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Ở lại'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.logout();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Đã xóa phiên trên thiết bị. Chưa xác nhận thu hồi phiên ở máy chủ.',
            ),
          ),
        );
      }
    }
  }
}
