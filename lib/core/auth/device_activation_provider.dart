import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../telemetry/telemetry_provider.dart';
import 'device_activation_payload.dart';
import 'device_activation_service.dart';
import 'device_identity.dart';
import 'device_storage.dart';

/// Lifecycle states of POS device activation.
enum DeviceActivationStatus {
  /// Not yet linked to a company/branch; POS still works fully offline.
  unactivated,

  /// Signing in with the activation token and verifying custom claims.
  activating,

  /// Device is bound to a company & branch with a reserved invoice prefix.
  activated,

  /// Device was revoked by an owner/manager; local data remains read-only.
  revoked,
}

/// Immutable state exposed by [deviceActivationProvider].
class DeviceActivationState {
  const DeviceActivationState({
    required this.status,
    this.identity,
    this.offlineBypass = false,
    this.errorMessage,
  });

  factory DeviceActivationState.fromIdentity(DeviceIdentity? identity) {
    if (identity == null) {
      return const DeviceActivationState(
        status: DeviceActivationStatus.unactivated,
      );
    }
    return DeviceActivationState(
      status: identity.isRevoked
          ? DeviceActivationStatus.revoked
          : DeviceActivationStatus.activated,
      identity: identity,
    );
  }

  final DeviceActivationStatus status;
  final DeviceIdentity? identity;

  /// `true` when the operator explicitly chose to continue using the POS
  /// offline without activating yet (`TAS2-30` acceptance criterion #3).
  final bool offlineBypass;
  final String? errorMessage;

  bool get isActivated =>
      status == DeviceActivationStatus.activated && identity != null;

  bool get isActivating => status == DeviceActivationStatus.activating;

  bool get isRevoked => status == DeviceActivationStatus.revoked;

  DeviceActivationState copyWith({
    DeviceActivationStatus? status,
    DeviceIdentity? identity,
    bool clearIdentity = false,
    bool? offlineBypass,
    String? errorMessage,
    bool clearError = false,
  }) {
    return DeviceActivationState(
      status: status ?? this.status,
      identity: clearIdentity ? null : (identity ?? this.identity),
      offlineBypass: offlineBypass ?? this.offlineBypass,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Initial [DeviceIdentity] loaded fail-open during [buildBootstrappedApp].
final initialDeviceIdentityProvider = Provider<DeviceIdentity?>((ref) => null);

/// Hardware-backed secure storage for the device identity (overridable in tests
/// or future Drift `sync_state` mirror in Step 04).
final deviceIdentityStorageProvider = Provider<DeviceIdentityStorage>(
  (ref) => SecureDeviceIdentityStorage(),
);

/// Firebase Auth boundary for device custom-token sign-in.
final deviceAuthClientProvider = Provider<DeviceAuthClient>(
  (ref) => FirebaseDeviceAuthClient(),
);

/// Active [DeviceActivationService] wired to storage, auth, and telemetry.
final deviceActivationServiceProvider = Provider<DeviceActivationService>(
  (ref) => DeviceActivationService(
    storage: ref.watch(deviceIdentityStorageProvider),
    authClient: ref.watch(deviceAuthClientProvider),
    telemetry: ref.watch(telemetryServiceProvider),
  ),
);

/// Reactive Riverpod notifier managing POS device activation state.
final deviceActivationProvider =
    NotifierProvider<DeviceActivationNotifier, DeviceActivationState>(
      DeviceActivationNotifier.new,
    );

class DeviceActivationNotifier extends Notifier<DeviceActivationState> {
  @override
  DeviceActivationState build() {
    final initial = ref.watch(initialDeviceIdentityProvider);
    return DeviceActivationState.fromIdentity(initial);
  }

  /// Reloads stored identity from [DeviceIdentityStorage] (useful if storage
  /// was populated outside bootstrap).
  Future<void> reload() async {
    final service = ref.read(deviceActivationServiceProvider);
    final stored = await service.loadStoredIdentity();
    state = DeviceActivationState.fromIdentity(stored);
  }

  /// Activates the device using a QR/text activation code.
  /// Returns `true` on success and `false` on validation/auth/network failure.
  Future<bool> activate(String rawCode) async {
    final previousStatus = state.identity == null
        ? DeviceActivationStatus.unactivated
        : (state.identity!.isRevoked
              ? DeviceActivationStatus.revoked
              : DeviceActivationStatus.activated);

    state = state.copyWith(
      status: DeviceActivationStatus.activating,
      clearError: true,
    );

    try {
      final service = ref.read(deviceActivationServiceProvider);
      final identity = await service.activateFromCode(rawCode);
      state = DeviceActivationState(
        status: DeviceActivationStatus.activated,
        identity: identity,
        offlineBypass: false,
      );
      return true;
    } on DeviceActivationException catch (error) {
      state = state.copyWith(
        status: previousStatus,
        errorMessage: error.message,
      );
      return false;
    } catch (_) {
      state = state.copyWith(
        status: previousStatus,
        errorMessage: 'حدث خطأ غير متوقع أثناء تفعيل الجهاز. حاول مرة أخرى.',
      );
      return false;
    }
  }

  /// Marks offline-only mode so the operator can keep selling without internet
  /// or prior device activation.
  void continueOffline() {
    state = state.copyWith(offlineBypass: true, clearError: true);
  }

  /// Marks the active device as revoked while keeping local identity metadata.
  Future<void> markRevoked() async {
    final service = ref.read(deviceActivationServiceProvider);
    final revoked = await service.markRevoked();
    if (revoked != null) {
      state = DeviceActivationState(
        status: DeviceActivationStatus.revoked,
        identity: revoked,
      );
    }
  }

  /// Unlinks the device locally and signs out Firebase Auth.
  Future<void> deactivate() async {
    final service = ref.read(deviceActivationServiceProvider);
    await service.deactivate();
    state = const DeviceActivationState(
      status: DeviceActivationStatus.unactivated,
    );
  }

  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(clearError: true);
    }
  }
}
