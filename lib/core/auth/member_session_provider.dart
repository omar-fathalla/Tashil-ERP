import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_service.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/database/database_provider.dart';

/// Local member source (fake/in-memory in Step 03; swapped to Drift `members`
/// in Step 04 + pull in Step 05 per `03-core-tenancy.md`).
final memberRepositoryProvider = Provider<MemberRepository>(
  (ref) => InMemoryMemberRepository(),
);

/// Per-member PIN lockout tracker (survives navigation and user switches).
final pinLockoutStoreProvider = Provider<PinLockoutStore>(
  (ref) => InMemoryPinLockoutStore(),
);

///PBKDF2 iteration count used when creating a local first-run manager PIN.
///Defaults to [kDefaultPinIterations] (`100000`); overridable in tests.
final pinHashIterationsProvider = Provider<int>((ref) => kDefaultPinIterations);

/// Offline PIN authentication and first-run manager onboarding service.
final memberSessionServiceProvider = Provider<MemberSessionService>(
  (ref) => MemberSessionService(
    repository: ref.watch(memberRepositoryProvider),
    lockoutStore: ref.watch(pinLockoutStoreProvider),
    now: ref.watch(clockProvider),
    hashIterations: ref.watch(pinHashIterationsProvider),
  ),
);

/// Immutable Riverpod state for offline cashier/manager PIN sessions.
class MemberSessionState {
  const new({
    this.members = const <Member>[],
    this.activeMember,
    this.selectedMemberId,
    this.isLoading = true,
    this.isSubmitting = false,
    this.errorMessage,
    this.lockoutRemaining,
  });

  final List<Member> members;
  final Member? activeMember;
  final String? selectedMemberId;
  final bool isLoading;
  final bool isSubmitting;
  final String? errorMessage;
  final Duration? lockoutRemaining;

  bool get isSignedIn => activeMember != null;

  bool get needsFirstRunSetup => !isLoading && members.isEmpty;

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
  MemberSessionState build() {
    unawaited(loadMembers());
    return const MemberSessionState();
  }

  /// Reloads active members for the device's branch (if activated).
  Future<void> loadMembers() async {
    final service = ref.read(memberSessionServiceProvider);
    final branchId = ref.read(deviceActivationProvider).identity?.branchId;
    final members = await service.listAvailableMembers(branchId: branchId);

    var nextSelected = state.selectedMemberId;
    if (nextSelected == null || !members.any((m) => m.id == nextSelected)) {
      nextSelected = members.isNotEmpty ? members.first.id : null;
    }

    final lockedFor = nextSelected != null
        ? service.lockoutRemaining(nextSelected)
        : null;

    state = state.copyWith(
      members: members,
      selectedMemberId: nextSelected,
      clearSelectedMemberId: nextSelected == null,
      isLoading: false,
      lockoutRemaining: lockedFor,
      clearLockout: lockedFor == null,
      errorMessage: lockedFor != null
          ? PinLoginResult.locked(remaining: lockedFor).messageAr
          : null,
      clearError: lockedFor == null,
    );
  }

  /// Selects a member on the PIN screen and refreshes their lockout state.
  void selectMember(String memberId) {
    final service = ref.read(memberSessionServiceProvider);
    final lockedFor = service.lockoutRemaining(memberId);
    state = state.copyWith(
      selectedMemberId: memberId,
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
  void refreshLockout() {
    final selectedId = state.selectedMemberId;
    if (selectedId == null) return;
    final service = ref.read(memberSessionServiceProvider);
    final lockedFor = service.lockoutRemaining(selectedId);
    state = state.copyWith(
      lockoutRemaining: lockedFor,
      clearLockout: lockedFor == null,
      errorMessage: lockedFor != null
          ? PinLoginResult.locked(remaining: lockedFor).messageAr
          : null,
      clearError: lockedFor == null,
    );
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

    if (result.isSuccess && result.member != null) {
      state = state.copyWith(
        activeMember: result.member,
        isSubmitting: false,
        clearError: true,
        clearLockout: true,
      );
    } else if (result.isLocked) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: result.messageAr,
        lockoutRemaining: result.lockoutRemaining,
      );
    } else {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: result.messageAr,
        clearLockout: true,
      );
    }

    return result;
  }

  /// Creates the initial local manager account on first run and signs them in.
  Future<bool> setupInitialManager({
    required String displayName,
    required String pin,
    String? phone,
  }) async {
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
