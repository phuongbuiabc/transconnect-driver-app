import 'dart:async';
import 'package:http/http.dart' as http;
import '../../core/network/api_client.dart';
import '../../core/session/session_client.dart';
import '../../core/storage/token_store.dart';
import '../../core/storage/secure_token_store.dart';
import '../../features/auth/presentation/controllers/auth_controller.dart';
import '../../features/driver_profile/data/driver_profile_repository.dart';
import '../../features/driver_profile/models/driver_profile.dart';
import '../../features/driver_profile/presentation/controllers/driver_profile_controller.dart';
import '../../features/invitations/data/invitation_repository.dart';
import '../../features/invitations/presentation/controllers/invitation_controller.dart';
import '../../features/foundation/data/foundation_repository.dart';
import '../../features/foundation/presentation/controllers/foundation_controller.dart';
import '../../features/boarding/data/boarding_repository.dart';
import '../../features/boarding/presentation/controllers/boarding_sync.dart';
import '../../features/trips/data/trips_repository.dart';
import '../../features/trips/presentation/controllers/trips_controller.dart';

/// Where the driver stands in onboarding; derived from server data only.
enum DriverStage {
  verifyEmail,
  submitProfile,
  pendingReview,
  rejected,
  awaitingInvitation,
  collaborating,
}

/// Composition of independent auth, profile and invitation controllers.
class DriverController extends AuthController {
  late final DriverProfileController profiles;
  late final InvitationController invitations;
  late final FoundationController foundation;
  late final TripsController trips;

  /// Danh sách vé lưu trên máy để soát khi mất sóng; xóa khi đăng xuất.
  final BoardingStore boardingStore;
  late final BoardingSync boarding;
  DriverController({
    required String baseUrl,
    http.Client? client,
    TokenStore? store,
    BoardingStore? boardingStore,
  }) : boardingStore = boardingStore ?? SecureBoardingStore(),
       super(
         SessionClient(
           transport: ApiClient(baseUrl: baseUrl, client: client),
           store: store ?? SecureTokenStore(),
           accountGroup: 'Operator',
         ),
       ) {
    profiles = DriverProfileController(DriverProfileRepository(session))
      ..addListener(changed);
    foundation = FoundationController(FoundationRepository(session))
      ..addListener(changed);
    trips = TripsController(TripsRepository(session));
    boarding = BoardingSync(BoardingRepository(session), this.boardingStore);
    invitations = InvitationController(InvitationRepository(session))
      ..addListener(_invitationChanged);
  }
  DriverProfile? get driver => profiles.profile;
  bool get canAccept => verified && driver?.isApproved == true;
  DriverStage get stage {
    if (!verified) return DriverStage.verifyEmail;
    final profile = driver;
    if (profile == null) return DriverStage.submitProfile;
    if (profile.reviewStatus == 'Rejected') return DriverStage.rejected;
    if (!profile.isApproved) return DriverStage.pendingReview;
    return foundation.hasActiveCollaboration
        ? DriverStage.collaborating
        : DriverStage.awaitingInvitation;
  }

  /// Reload collaboration data after a token acceptance changed it on the server.
  void _invitationChanged() {
    final profile = driver;
    if (invitations.receipt != null && profile != null) {
      foundation.load(profile.id);
    }
    changed();
  }

  /// Refresh the foundation data (collaborations, invitations, documents).
  Future<void> loadFoundation() async {
    final profile = driver;
    if (profile == null) {
      foundation.clear();
      return;
    }
    await foundation.load(profile.id);
  }

  /// Gửi vé soát lúc mất sóng còn lại trên máy, không phụ thuộc việc tải hồ sơ có lỗi hay không.
  Future<void> resumeBoarding() async {
    if (!signedIn) return;
    try {
      await boarding.resume();
    } catch (_) {
      // Không đọc được kho lưu trên máy: màn hình soát vé sẽ báo khi mở.
    }
  }

  @override
  Future<void> restore() async {
    await session.restore();
    if (!signedIn) return;
    unawaited(resumeBoarding());
    await load();
  }

  @override
  void sessionChanged() {
    if (!signedIn) {
      profiles.clear();
      invitations.clear();
      foundation.clear();
      trips.clear();
      boardingStore.clearAll().catchError((Object _) {});
    }
    super.sessionChanged();
  }

  @override
  Future<void> load() async {
    final started = session.generation;
    await super.load();
    if (started != session.generation || !signedIn) return;
    profileLoaded = false;
    try {
      if (verified) {
        await profiles.load();
      } else {
        profiles.clear();
      }
      if (started != session.generation) return;
      profileLoaded = true;
      await loadFoundation();
      if (stage == DriverStage.collaborating) {
        await trips.load();
      } else {
        trips.clear();
      }
    } finally {
      changed();
    }
  }

  @override
  void dispose() {
    profiles.removeListener(changed);
    invitations.removeListener(_invitationChanged);
    foundation.removeListener(changed);
    profiles.dispose();
    invitations.dispose();
    foundation.dispose();
    trips.dispose();
    boarding.dispose();
    super.dispose();
  }
}
