import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/drift_member_store.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_service.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/database/database_provider.dart';

/// Persistent local member repository (`local_members` SQLite table).
///
/// Overridable in tests with [InMemoryMemberRepository]; populated by Step 05
/// Firestore pull (`TAS2-78`) once sync lands.
final memberRepositoryProvider = Provider<MemberRepository>(
  (ref) => DriftMemberRepository(ref.watch(appDatabaseProvider)),
);

/// Persistent per-member PIN lockout store (`pin_lockouts` SQLite table).
///
/// Survives app restarts and force-stops (`core-schema §2.5`).
final pinLockoutStoreProvider = Provider<PinLockoutStore>(
  (ref) => DriftPinLockoutStore(ref.watch(appDatabaseProvider)),
);

/// PBKDF2 iteration count used when creating a local first-run manager PIN.
/// Defaults to [kDefaultPinIterations] (`100000`); overridable in tests.
final pinHashIterationsProvider = Provider<int>((ref) => kDefaultPinIterations);

/// Async PIN verifier (defaults to off-thread `Isolate.run` [verifyPinAsync]).
final pinVerifierProvider = Provider<PinVerifier>((ref) => verifyPinAsync);

/// Async PIN hasher (defaults to off-thread `Isolate.run` [hashPinAsync]).
final pinHasherProvider = Provider<PinHasherFn>((ref) => hashPinAsync);

/// Offline PIN authentication and first-run manager onboarding service.
final memberSessionServiceProvider = Provider<MemberSessionService>(
  (ref) => MemberSessionService(
    repository: ref.watch(memberRepositoryProvider),
    lockoutStore: ref.watch(pinLockoutStoreProvider),
    now: ref.watch(clockProvider),
    hashIterations: ref.watch(pinHashIterationsProvider),
    pinVerifier: ref.watch(pinVerifierProvider),
    pinHasher: ref.watch(pinHasherProvider),
  ),
);

/// Immutable Riverpod state for offline cashier/manager PIN sessions.
class MemberSessionState {
  const new({
    this.members = const <Member>[],
    this.activeMember,
    this.selectedMemberId,
    this.lockoutsByMember = const <String, Duration>{},
    this.deviceActivated = false,
    this.isLoading = true,
    this.isSubmitting = false,
    this.errorMessage,
    this.lockoutRemaining,
  });

  final List<Member> members;
  final Member? activeMember;
  final String? selectedMemberId;

  /// Active lockout durations keyed by member ULID (hydrated from persistent
  /// [PinLockoutStore] so the UI renders lock badges synchronously).
  final Map<String, Duration> lockoutsByMember;

  /// `true` when the terminal is already linked to a company
  /// (`identity != null`). Activated devices receive members from the server
  /// and must NEVER expose local first-run manager creation.
  final bool deviceActivated;

  final bool isLoading;
  final bool isSubmitting;
  final String? errorMessage;
  final Duration? lockoutRemaining;

  bool get isSignedIn => activeMember != null;

  /// First-run local manager setup is allowed ONLY on unactivated devices with
  /// zero persisted local members (temporary offline bootstrap until Step 05).
  bool get needsFirstRunSetup =>
      !isLoading && members.isEmpty && !deviceActivated;

  /// True when an activated company device has not yet pulled any members from
  /// Firestore.
  bool get awaitingMemberSync =>
      !isLoading && members.isEmpty && deviceActivated;

  bool isMemberLocked(String memberId) =>
      lockoutsByMember.containsKey(memberId);

  bool get isSelectedMemberLocked =>
      lockoutRemaining != null && lockoutRemaining! > Duration.zero;

  Member? get selectedMember {
    final id = selectedMemberId;
    if (id == null) return null;
    for (final m in members) {
      if (m.id == id) return m;
    }
    return null;
  }

  MemberSessionState copyWith({
    List<Member>? members,
    Member? activeMember,
    bool clearActiveMember = false,
    String? selectedMemberId,
    bool clearSelectedMemberId = false,
    Map<String, Duration>? lockoutsByMember,
    bool? deviceActivated,
    bool? isLoading,
    bool? isSubmitting,
    String? errorMessage,
    bool clearError = false,
    Duration? lockoutRemaining,
    bool clearLockout = false,
  }) {
    return MemberSessionState(
      members: members ?? this.members,
      activeMember: clearActiveMember
          ? null
          : (activeMember ?? this.activeMember),
      selectedMemberId: clearSelectedMemberId
          ? null
          : (selectedMemberId ?? this.selectedMemberId),
      lockoutsByMember: lockoutsByMember ?? this.lockoutsByMember,
      deviceActivated: deviceActivated ?? this.deviceActivated,
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      lockoutRemaining: clearLockout
          ? null
          : (lockoutRemaining ?? this.lockoutRemaining),
    );
  }
}

/// Reactive notifier managing the active offline cashier/manager session.
final memberSessionProvider =
    NotifierProvider<MemberSessionNotifier, MemberSessionState>(
      MemberSessionNotifier.new,
    );

/// Convenience provider exposing the active cashier/manager ULID (`createdBy` /
/// `cashierMemberId`) for sales invoices and stock movements.
final activeMemberIdProvider = Provider<String?>(
  (ref) => ref.watch(memberSessionProvider).activeMember?.id,
);

class MemberSessionNotifier extends Notifier<MemberSessionState> {
  @override
  MemberSessionState build() => const MemberSessionState();

  /// Loads persisted members and active lockout state from local storage.
  Future<void> loadMembers() async {
    final service = ref.read(memberSessionServiceProvider);
    final activation = ref.read(deviceActivationProvider);
    final deviceActivated = activation.identity != null;
    final branchId = activation.identity?.branchId;
    final members = await service.listAvailableMembers(branchId: branchId);

    var nextSelected = state.selectedMemberId;
    if (nextSelected == null || !members.any((m) => m.id == nextSelected)) {
      nextSelected = members.isNotEmpty ? members.first.id : null;
    }

    final lockouts = <String, Duration>{};
    for (final m in members) {
      final rem = await service.lockoutRemaining(m.id);
      if (rem != null) {
        lockouts[m.id] = rem;
      }
    }

    final lockedFor = nextSelected != null ? lockouts[nextSelected] : null;

    state = state.copyWith(
      members: members,
      selectedMemberId: nextSelected,
      clearSelectedMemberId: nextSelected == null,
      lockoutsByMember: Map<String, Duration>.unmodifiable(lockouts),
      deviceActivated: deviceActivated,
      isLoading: false,
      lockoutRemaining: lockedFor,
      clearLockout: lockedFor == null,
      errorMessage: lockedFor != null
          ? PinLoginResult.locked(remaining: lockedFor).messageAr
          : null,
      clearError: lockedFor == null,
    );
  }

  /// Selects a member on the PIN screen and refreshes their persisted lockout
  /// status.
  Future<void> selectMember(String memberId) async {
    final service = ref.read(memberSessionServiceProvider);
    final lockedFor = await service.lockoutRemaining(memberId);
    final updatedLockouts = Map<String, Duration>.of(state.lockoutsByMember);
    if (lockedFor != null) {
      updatedLockouts[memberId] = lockedFor;
    } else {
      updatedLockouts.remove(memberId);
    }

    state = state.copyWith(
      selectedMemberId: memberId,
      lockoutsByMember: Map<String, Duration>.unmodifiable(updatedLockouts),
      lockoutRemaining: lockedFor,
      clearLockout: lockedFor == null,
      errorMessage: lockedFor != null
          ? PinLoginResult.locked(remaining: lockedFor).messageAr
          : null,
      clearError: lockedFor == null,
    );
  }

  /// Re-evaluates lockout status for the currently selected member (for
  /// example after the 5-minute window expires).
  Future<void> refreshLockout() async {
    final selectedId = state.selectedMemberId;
    if (selectedId == null) return;
    await selectMember(selectedId);
  }

  /// Submits [pin] for the currently selected member. Returns the full
  /// [PinLoginResult].
  Future<PinLoginResult> submitPin(String pin) async {
    final memberId = state.selectedMemberId;
    if (memberId == null) {
      final result = PinLoginResult.memberUnavailable('اختر المستخدم أولاً.');
      state = state.copyWith(errorMessage: result.messageAr);
      return result;
    }

    state = state.copyWith(isSubmitting: true, clearError: true);

    final service = ref.read(memberSessionServiceProvider);
    final result = await service.signInWithPin(memberId: memberId, pin: pin);

    final updatedLockouts = Map<String, Duration>.of(state.lockoutsByMember);
    if (result.isSuccess && result.member != null) {
      updatedLockouts.remove(memberId);
      state = state.copyWith(
        activeMember: result.member,
        lockoutsByMember: Map<String, Duration>.unmodifiable(updatedLockouts),
        isSubmitting: false,
        clearError: true,
        clearLockout: true,
      );
    } else if (result.isLocked) {
      if (result.lockoutRemaining != null) {
        updatedLockouts[memberId] = result.lockoutRemaining!;
      }
      state = state.copyWith(
        lockoutsByMember: Map<String, Duration>.unmodifiable(updatedLockouts),
        isSubmitting: false,
        errorMessage: result.messageAr,
        lockoutRemaining: result.lockoutRemaining,
      );
    } else {
      updatedLockouts.remove(memberId);
      state = state.copyWith(
        lockoutsByMember: Map<String, Duration>.unmodifiable(updatedLockouts),
        isSubmitting: false,
        errorMessage: result.messageAr,
        clearLockout: true,
      );
    }

    return result;
  }

  /// Creates the initial local manager account on first run (only permitted on
  /// unactivated devices with zero persisted members) and signs them in.
  Future<bool> setupInitialManager({
    required String displayName,
    required String pin,
    String? phone,
  }) async {
    if (ref.read(deviceActivationProvider).identity != null) {
      state = state.copyWith(
        deviceActivated: true,
        errorMessage:
            'الجهاز مفعّل بالفعل — يتم إضافة الموظفين من لوحة الإدارة.',
      );
      return false;
    }

    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final service = ref.read(memberSessionServiceProvider);
      final created = await service.createInitialManager(
        displayName: displayName,
        pin: pin,
        phone: phone,
      );
      final members = await service.listAvailableMembers();
      state = state.copyWith(
        members: members,
        activeMember: created,
        selectedMemberId: created.id,
        deviceActivated: false,
        isLoading: false,
        isSubmitting: false,
        clearError: true,
        clearLockout: true,
      );
      return true;
    } on FormatException catch (err) {
      state = state.copyWith(isSubmitting: false, errorMessage: err.message);
      return false;
    } on Object catch (_) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: 'تعذّر إنشاء حساب المدير. حاول مرة أخرى.',
      );
      return false;
    }
  }

  /// Signs out the current cashier without affecting device activation.
  void signOut() {
    state = state.copyWith(clearActiveMember: true, clearError: true);
  }

  void clearError() {
    if (state.errorMessage != null && !state.isSelectedMemberLocked) {
      state = state.copyWith(clearError: true);
    }
  }
}
